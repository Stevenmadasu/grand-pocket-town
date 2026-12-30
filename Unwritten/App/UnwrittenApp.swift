import SwiftUI
import FirebaseCore

@main
struct UnwrittenApp: App {
    @StateObject private var store: GameStore

    init() {
        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
        AccountService.shared.configureListener()
        _store = StateObject(wrappedValue: GameStore())
    }

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store)
        }
    }
}
