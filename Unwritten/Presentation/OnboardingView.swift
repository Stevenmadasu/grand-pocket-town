import SwiftUI
import AuthenticationServices

struct OnboardingView: View {
    @EnvironmentObject var store: GameStore
    @ObservedObject private var account = AccountService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var step = 0
    @State private var skippedAuth = false

    // Account & Telemetry
    @State private var email = ""
    @State private var password = ""
    @State private var isSignInMode = false
    @State private var username = ""
    @State private var dob = Calendar.current.date(byAdding: .year, value: -21, to: Date()) ?? Date()
    @State private var region = Locale.current.region?.identifier ?? "US"
    @State private var profileError: String?
    @State private var savingProfile = false

    // World & Character
    @State private var setting: SettingPreset = .meadow
    @State private var seedInput: String
    @State private var name = ""
    @State private var skin = 1
    @State private var hair = 1
    @State private var shirt = 1
    @State private var hairStyle = 0

    init(initialSeed: String = "") {
        _seedInput = State(initialValue: initialSeed)
    }

    private var look: Appearance {
        Appearance(skin: skin, hair: hair, shirt: shirt, hairStyle: hairStyle)
    }

    private var displayName: String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return u.isEmpty ? "Traveler" : u
    }

    private var computedAge: Int {
        Calendar.current.dateComponents([.year], from: dob, to: Date()).year ?? 0
    }

    private var totalSteps: Int { 5 }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Step indicator
                HStack(spacing: 6) {
                    ForEach(0..<totalSteps, id: \.self) { i in
                        Capsule()
                            .fill(i <= step ? Palette.gold : Color.white.opacity(0.18))
                            .frame(height: 5)
                    }
                }
                .padding(.top, 8)

                switch step {
                case 0: accountStep
                case 1: profileStep
                case 2: settingStep
                case 3: characterStep
                default: briefingStep
                }

                Spacer()

                HStack(spacing: 12) {
                    if step > 0 {
                        Button("Back") {
                            if step == 2 && skippedAuth { step = 0 } else { step -= 1 }
                        }
                        .font(.pixel(14, .heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    }
                    if step > 0 || account.currentUser != nil {
                        Button {
                            handleNext()
                        } label: {
                            Text(step < 4 ? (savingProfile ? "Saving..." : "Next ▶︎") : "Begin Your Life")
                                .font(.pixel(16, .heavy)).foregroundStyle(Palette.ink)
                                .frame(maxWidth: .infinity).padding(.vertical, 13)
                                .background(step < 4 ? Palette.gold : Palette.mint, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .disabled(savingProfile || (step == 1 && !canAdvanceProfile))
                    }
                }
            }
            .padding(20)
            .background(Palette.ink)
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }.font(.pixel(12, .medium))
                }
            }
            .onAppear {
                if let p = account.profile {
                    username = p.username
                    region = p.region
                }
            }
        }
    }

    private var navTitle: String {
        switch step {
        case 0: return "Create Account"
        case 1: return "Player Profile"
        case 2: return "Choose Setting"
        case 3: return "Create Character"
        default: return "Before You Arrive"
        }
    }

    private var canAdvanceProfile: Bool {
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return u.count >= 3 && u.count <= 20 && computedAge >= 13
    }

    private func handleNext() {
        SoundFX.shared.play(.tap)
        if step == 1 && account.currentUser != nil {
            savingProfile = true
            profileError = nil
            Task {
                let avail = await account.isUsernameAvailable(username)
                if !avail {
                    profileError = "That username is already taken."
                    savingProfile = false
                    return
                }
                savingProfile = false
                step = 2
            }
            return
        }
        if step < 4 {
            step += 1
        } else {
            let s = UInt64(seedInput.trimmingCharacters(in: .whitespaces))
            if account.currentUser != nil {
                savingProfile = true
                Task {
                    _ = await account.saveProfileAndTelemetry(
                        username: username.isEmpty ? displayName : username,
                        dob: dob,
                        region: region,
                        displayName: displayName,
                        setting: setting
                    )
                    savingProfile = false
                    dismiss()
                    store.newGame(seed: s, setting: setting, playerName: displayName, playerLook: look)
                }
            } else {
                dismiss()
                store.newGame(seed: s, setting: setting, playerName: displayName, playerLook: look)
            }
        }
    }

    // MARK: Step 0 — OAuth & Email Account

    private var accountStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Reserve your username for future multiplayer & cloud saves.")
                    .font(.pixel(12, .medium)).foregroundStyle(.white.opacity(0.8))

                if let user = account.currentUser {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Signed in").font(.pixel(13, .heavy)).foregroundStyle(Palette.mint)
                            Text(user.email ?? user.uid).font(.pixel(10)).foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer()
                        Button("Sign out") { account.signOut() }
                            .font(.pixel(11, .heavy)).foregroundStyle(Palette.rose)
                    }
                    .padding(12).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                } else {
                    // Sign in with Apple
                    Button {
                        Task {
                            if await account.signInWithApple() { step = 1 }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "apple.logo")
                            Text("Continue with Apple").font(.pixel(14, .heavy))
                        }
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .disabled(account.isBusy)

                    // Sign in with Google
                    Button {
                        Task {
                            if await account.signInWithGoogle() { step = 1 }
                        }
                    } label: {
                        HStack {
                            Text("G").font(.pixel(16, .black)).foregroundStyle(Palette.sky)
                            Text("Continue with Google").font(.pixel(14, .heavy)).foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.25)))
                    }
                    .disabled(account.isBusy)

                    Divider().overlay(Color.white.opacity(0.15)).padding(.vertical, 4)

                    // Email & Password
                    VStack(spacing: 8) {
                        TextField("Email", text: $email)
                            .keyboardType(.emailAddress).textInputAutocapitalization(.never)
                            .font(.pixel(13)).padding(10)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.white)
                        SecureField("Password (6+ chars)", text: $password)
                            .font(.pixel(13)).padding(10)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.white)
                        Button {
                            Task {
                                let ok = isSignInMode
                                    ? await account.signInEmail(email: email, password: password)
                                    : await account.signUpEmail(email: email, password: password)
                                if ok { step = 1 }
                            }
                        } label: {
                            Text(isSignInMode ? "Sign In with Email" : "Create Account with Email")
                                .font(.pixel(13, .heavy)).foregroundStyle(Palette.ink)
                                .frame(maxWidth: .infinity).padding(.vertical, 11)
                                .background(Palette.gold, in: RoundedRectangle(cornerRadius: 8))
                        }
                        .disabled(account.isBusy || email.isEmpty || password.count < 6)

                        Button(isSignInMode ? "Need an account? Sign Up" : "Already have an account? Sign In") {
                            isSignInMode.toggle()
                        }
                        .font(.pixel(11, .medium)).foregroundStyle(Palette.sky)
                    }
                }

                if let err = account.authError {
                    Text(err).font(.pixel(11, .medium)).foregroundStyle(Palette.rose)
                }

                Button("Skip for now (Play Offline)") {
                    skippedAuth = true
                    step = 2
                }
                .font(.pixel(11, .medium)).foregroundStyle(.white.opacity(0.65))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 6)
            }
        }
    }

    // MARK: Step 1 — Username, DOB / Age & Telemetry

    private var profileStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Set up your player handle & telemetry profile.")
                    .font(.pixel(12, .medium)).foregroundStyle(.white.opacity(0.8))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Username (3–20 chars)").font(.pixel(11, .heavy)).foregroundStyle(.white.opacity(0.8))
                    TextField("e.g. steven_m", text: $username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .font(.pixel(14)).padding(10)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Date of Birth").font(.pixel(11, .heavy)).foregroundStyle(.white.opacity(0.8))
                        Spacer()
                        Text("Age: \(computedAge)").font(.pixel(11, .heavy))
                            .foregroundStyle(computedAge >= 13 ? Palette.mint : Palette.rose)
                    }
                    DatePicker("", selection: $dob, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.compact)
                        .labelsHidden()
                        .colorScheme(.dark)
                    if computedAge < 13 {
                        Text("Players must be 13 or older to create an account.")
                            .font(.pixel(10)).foregroundStyle(Palette.rose)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Region").font(.pixel(11, .heavy)).foregroundStyle(.white.opacity(0.8))
                    TextField("US", text: $region)
                        .textInputAutocapitalization(.characters)
                        .font(.pixel(13)).padding(10)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.white)
                }

                Text("Telemetry saved: username, age, DOB, region, OS/app version, and session events for future multiplayer & game balance.")
                    .font(.pixel(10)).foregroundStyle(.white.opacity(0.6))
                    .padding(10).background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))

                if let err = profileError {
                    Text(err).font(.pixel(11, .medium)).foregroundStyle(Palette.rose)
                }
            }
        }
    }

    // MARK: Step 2 — Setting

    private var settingStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Where does your story begin?").font(.pixel(14, .medium)).foregroundStyle(.white.opacity(0.85))
            ForEach(SettingPreset.allCases) { preset in
                let selected = setting == preset
                Button {
                    setting = preset
                    SoundFX.shared.play(.tap)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(preset.title).font(.pixel(16, .heavy))
                            Spacer()
                            if selected { Text("SELECTED").font(.pixel(9, .heavy)).foregroundStyle(Palette.ink).padding(.horizontal, 7).padding(.vertical, 3).background(Palette.gold, in: Capsule()) }
                        }
                        Text(preset.subtitle).font(.pixel(11, .medium)).foregroundStyle(.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(selected ? Palette.sky.opacity(0.28) : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Palette.gold : .clear, lineWidth: 2))
                }
                .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("World Seed (optional)").font(.pixel(11, .medium)).foregroundStyle(.white.opacity(0.7))
                TextField("Leave blank for a fresh world", text: $seedInput)
                    .keyboardType(.numberPad)
                    .font(.pixel(13))
                    .padding(10)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(.white)
            }
            .padding(.top, 6)
        }
    }

    // MARK: Step 3 — Character

    private var characterStep: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 16) {
                    Image(decorative: PixelArt.characterImage(look, frame: 0, isPlayer: true), scale: 1)
                        .interpolation(.none).resizable()
                        .frame(width: 96, height: 96)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Character name", text: $name)
                            .font(.pixel(16, .heavy))
                            .padding(10)
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.white)
                        Button("🎲 Randomize look") {
                            skin = Int.random(in: 0..<PixelArt.skins.count)
                            hair = Int.random(in: 0..<PixelArt.hairs.count)
                            shirt = Int.random(in: 0..<PixelArt.shirts.count)
                            hairStyle = Int.random(in: 0..<3)
                            SoundFX.shared.play(.tap)
                        }
                        .font(.pixel(11, .heavy)).foregroundStyle(Palette.gold)
                    }
                }

                swatchRow("Skin Tone", colors: PixelArt.skins, selected: $skin)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Hair Style").font(.pixel(11, .heavy)).foregroundStyle(.white.opacity(0.8))
                    HStack(spacing: 8) {
                        ForEach([(0, "Short"), (1, "Long"), (2, "Top Knot")], id: \.0) { idx, label in
                            Button(label) { hairStyle = idx; SoundFX.shared.play(.tap) }
                                .font(.pixel(12, .heavy))
                                .foregroundStyle(hairStyle == idx ? Palette.ink : .white)
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(hairStyle == idx ? Palette.gold : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                swatchRow("Hair Color", colors: PixelArt.hairs, selected: $hair)
                swatchRow("Clothes", colors: PixelArt.shirts, selected: $shirt)
            }
        }
    }

    private func swatchRow(_ title: String, colors: [UInt32], selected: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.pixel(11, .heavy)).foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 10) {
                ForEach(Array(colors.enumerated()), id: \.offset) { idx, hex in
                    Button {
                        selected.wrappedValue = idx
                        SoundFX.shared.play(.tap)
                    } label: {
                        Circle()
                            .fill(Color(PixelArt.hex(hex)))
                            .frame(width: 28, height: 28)
                            .overlay(Circle().stroke(selected.wrappedValue == idx ? Palette.gold : Color.white.opacity(0.2), lineWidth: selected.wrappedValue == idx ? 3 : 1))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Step 4 — Briefing & Narrative

    private var briefingStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(setting.title.uppercased()).font(.pixel(10, .heavy)).foregroundStyle(Palette.gold)
                    Text(setting.openingLine(town: "town", name: displayName))
                        .font(.pixel(13, .medium)).foregroundStyle(.white)
                        .lineSpacing(3)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.sky.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.sky.opacity(0.6)))

                Text("How Grand Pocket Town Works").font(.pixel(14, .heavy)).foregroundStyle(Palette.mint)

                briefRow("🚶", "Tap to Explore", "Tap streets to walk, tap doors to step inside buildings, and tap NPCs to chat or help.")
                briefRow("💬", "Living Townsfolk", "18+ villagers have their own jobs, goals, and relationships—they live their lives even when you're away.")
                briefRow("🔨", "Work & Study", "Apply at 5 workplaces, complete tasks from your character's POV, and read bookshelf volumes to build skill.")
                briefRow("🪑", "Design Your Home", "Buy furniture at the Market or Workshop, then tap Design at home to arrange your space.")
            }
        }
    }

    private func briefRow(_ icon: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(icon).font(.system(size: 20))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.pixel(12, .heavy)).foregroundStyle(.white)
                Text(body).font(.pixel(11, .regular)).foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }
}
