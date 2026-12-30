import Foundation
import AuthenticationServices
import CryptoKit
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

struct PlayerAccountProfile: Codable, Equatable {
    var uid: String
    var username: String
    var usernameLower: String
    var displayName: String
    var email: String?
    var authProvider: String   // "apple", "google", "email"
    var age: Int
    var dob: String            // YYYY-MM-DD
    var region: String
    var appVersion: String
    var osVersion: String
    var preferredSetting: String
    var totalSessions: Int
}

/// Manages Firebase Auth (Apple, Google, Email) and Firestore user/username/telemetry writes.
/// Safe against pre-configure access: `Auth.auth()` and `Firestore.firestore()` are lazy.
@MainActor
final class AccountService: NSObject, ObservableObject {
    static let shared = AccountService()

    @Published private(set) var currentUser: FirebaseAuth.User?
    @Published private(set) var authProvider: String = "email"
    @Published private(set) var profile: PlayerAccountProfile?
    @Published var authError: String?
    @Published var isBusy = false

    private lazy var auth = Auth.auth()
    private lazy var db = Firestore.firestore()
    private var authHandle: AuthStateDidChangeListenerHandle?
    private var appleNonce: String?
    private var appleContinuation: CheckedContinuation<ASAuthorization, Error>?

    private override init() { super.init() }

    func configureListener() {
        guard FirebaseApp.app() != nil, authHandle == nil else { return }
        authHandle = auth.addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in
                self?.currentUser = user
                if let uid = user?.uid {
                    await self?.loadProfile(uid: uid)
                } else {
                    self?.profile = nil
                }
            }
        }
    }

    // MARK: - Sign in with Apple

    func signInWithApple() async -> Bool {
        isBusy = true
        authError = nil
        defer { isBusy = false }
        do {
            let nonce = randomNonce()
            appleNonce = nonce
            let provider = ASAuthorizationAppleIDProvider()
            let request = provider.createRequest()
            request.requestedScopes = [.fullName, .email]
            request.nonce = sha256(nonce)

            let authorization: ASAuthorization = try await withCheckedThrowingContinuation { cont in
                appleContinuation = cont
                let controller = ASAuthorizationController(authorizationRequests: [request])
                controller.delegate = self
                controller.presentationContextProvider = self
                controller.performRequests()
            }
            guard let cred = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = cred.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                authError = "Could not read Apple ID token."
                return false
            }
            let firebaseCred = OAuthProvider.appleCredential(withIDToken: idToken, rawNonce: nonce, fullName: cred.fullName)
            let result = try await auth.signIn(with: firebaseCred)
            currentUser = result.user
            authProvider = "apple"
            return true
        } catch {
            authError = error.localizedDescription
            return false
        }
    }

    // MARK: - Sign in with Google (Firebase OAuth)

    func signInWithGoogle() async -> Bool {
        isBusy = true
        authError = nil
        defer { isBusy = false }
        do {
            let provider = OAuthProvider(providerID: "google.com")
            provider.scopes = ["profile", "email"]
            let credential = try await provider.credential(with: nil)
            let result = try await auth.signIn(with: credential)
            currentUser = result.user
            authProvider = "google"
            return true
        } catch {
            authError = error.localizedDescription
            return false
        }
    }

    // MARK: - Email & Password

    func signUpEmail(email: String, password: String) async -> Bool {
        isBusy = true
        authError = nil
        defer { isBusy = false }
        do {
            let result = try await auth.createUser(withEmail: email, password: password)
            currentUser = result.user
            authProvider = "email"
            return true
        } catch {
            authError = error.localizedDescription
            return false
        }
    }

    func signInEmail(email: String, password: String) async -> Bool {
        isBusy = true
        authError = nil
        defer { isBusy = false }
        do {
            let result = try await auth.signIn(withEmail: email, password: password)
            currentUser = result.user
            authProvider = "email"
            return true
        } catch {
            authError = error.localizedDescription
            return false
        }
    }

    func signOut() {
        try? auth.signOut()
        currentUser = nil
        profile = nil
    }

    /// Permanently deletes the user's username reservation, Firestore profile, and Firebase Auth account
    /// (required for App Store Guideline 5.1.1(v)).
    func deleteAccount() async -> String? {
        guard let user = currentUser else { return "Not signed in." }
        isBusy = true
        defer { isBusy = false }
        do {
            var unameLower = profile?.usernameLower
            if unameLower == nil, let doc = try? await db.collection("users").document(user.uid).getDocument() {
                unameLower = doc.data()?["usernameLower"] as? String
            }
            if let unameLower, !unameLower.isEmpty {
                try? await db.collection("usernames").document(unameLower).delete()
            }
            try? await db.collection("users").document(user.uid).delete()
            try await user.delete()
            currentUser = nil
            profile = nil
            return nil
        } catch {
            return "Please sign out and sign back in, then try deleting again. (\(error.localizedDescription))"
        }
    }

    // MARK: - Firestore Username, Profile & Telemetry

    func isUsernameAvailable(_ username: String) async -> Bool {
        let lower = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.count >= 3, lower.count <= 20, currentUser != nil else { return false }
        do {
            let doc = try await db.collection("usernames").document(lower).getDocument()
            if !doc.exists { return true }
            return (doc.data()?["uid"] as? String) == currentUser?.uid
        } catch {
            return true
        }
    }

    func saveProfileAndTelemetry(username: String, dob: Date, region: String, displayName: String, setting: SettingPreset) async -> String? {
        guard let user = currentUser else { return "Not signed in." }
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = cleanUser.lowercased()
        guard cleanUser.count >= 3, cleanUser.count <= 20 else {
            return "Username must be 3–20 characters."
        }
        let age = Calendar.current.dateComponents([.year], from: dob, to: Date()).year ?? 18
        guard age >= 13 && age <= 120 else {
            return "Age must be at least 13."
        }

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        let dobStr = fmt.string(from: dob)
        let appVer = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString

        do {
            // Reserve username if not already reserved by this uid
            let unameRef = db.collection("usernames").document(lower)
            let existing = try await unameRef.getDocument()
            if existing.exists, (existing.data()?["uid"] as? String) != user.uid {
                return "Username '\(cleanUser)' is already taken."
            }
            if !existing.exists {
                try await unameRef.setData([
                    "uid": user.uid,
                    "createdAt": FieldValue.serverTimestamp()
                ])
            }

            var userData: [String: Any] = [
                "uid": user.uid,
                "username": cleanUser,
                "usernameLower": lower,
                "displayName": displayName,
                "authProvider": authProvider,
                "age": age,
                "dob": dobStr,
                "region": region,
                "appVersion": appVer,
                "osVersion": osVer,
                "preferredSetting": setting.rawValue,
                "totalSessions": (profile?.totalSessions ?? 0) + 1,
                "updatedAt": FieldValue.serverTimestamp()
            ]
            if let email = user.email { userData["email"] = email }

            let userRef = db.collection("users").document(user.uid)
            let userDoc = try await userRef.getDocument()
            if !userDoc.exists {
                userData["createdAt"] = FieldValue.serverTimestamp()
                try await userRef.setData(userData)
            } else {
                try await userRef.updateData(userData)
            }

            self.profile = PlayerAccountProfile(
                uid: user.uid, username: cleanUser, usernameLower: lower,
                displayName: displayName, email: user.email, authProvider: authProvider,
                age: age, dob: dobStr, region: region, appVersion: appVer,
                osVersion: osVer, preferredSetting: setting.rawValue,
                totalSessions: (profile?.totalSessions ?? 0) + 1
            )

            await logTelemetry(event: "onboarding_complete", extra: [
                "setting": setting.rawValue,
                "age": age,
                "region": region,
                "provider": authProvider
            ])
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func logTelemetry(event: String, extra: [String: Any] = [:]) async {
        guard let uid = currentUser?.uid else { return }
        var payload: [String: Any] = [
            "uid": uid,
            "event": event,
            "createdAt": FieldValue.serverTimestamp()
        ]
        for (k, v) in extra { payload[k] = v }
        _ = try? await db.collection("telemetryEvents").addDocument(data: payload)
    }

    func loadProfile(uid: String) async {
        guard let doc = try? await db.collection("users").document(uid).getDocument(),
              let data = doc.data() else { return }
        profile = PlayerAccountProfile(
            uid: uid,
            username: data["username"] as? String ?? "",
            usernameLower: data["usernameLower"] as? String ?? "",
            displayName: data["displayName"] as? String ?? "",
            email: data["email"] as? String,
            authProvider: data["authProvider"] as? String ?? "email",
            age: data["age"] as? Int ?? 18,
            dob: data["dob"] as? String ?? "",
            region: data["region"] as? String ?? "",
            appVersion: data["appVersion"] as? String ?? "1.0",
            osVersion: data["osVersion"] as? String ?? "",
            preferredSetting: data["preferredSetting"] as? String ?? "meadow",
            totalSessions: data["totalSessions"] as? Int ?? 1
        )
    }

    // MARK: - Helpers

    private func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        var remaining = length
        while remaining > 0 {
            var bytes = [UInt8](repeating: 0, count: 16)
            _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
            for b in bytes where remaining > 0 {
                if b < charset.count { result.append(charset[Int(b)]); remaining -= 1 }
            }
        }
        return result
    }

    private func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension AccountService: ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
                .first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        Task { @MainActor in
            appleContinuation?.resume(returning: authorization)
            appleContinuation = nil
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        Task { @MainActor in
            appleContinuation?.resume(throwing: error)
            appleContinuation = nil
        }
    }
}
