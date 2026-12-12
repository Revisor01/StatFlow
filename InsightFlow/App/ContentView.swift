import SwiftUI

struct ContentView: View {
    @ObservedObject private var accountManager = AccountManager.shared
    @AppStorage("colorScheme") private var colorScheme: String = "system"
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var showOnboarding = false
    @State private var wasAway = false
    @Environment(\.scenePhase) private var scenePhase

    private var preferredColorScheme: ColorScheme? {
        switch colorScheme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some View {
        Group {
            if accountManager.activeAccount != nil {
                MainTabView()
            } else {
                LoginView()
            }
        }
        .animation(.smooth, value: accountManager.activeAccount != nil)
        .preferredColorScheme(preferredColorScheme)
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView(isPresented: $showOnboarding)
        }
        .onAppear {
            if !hasSeenOnboarding {
                showOnboarding = true
            }
            SupportManager.shared.appLaunched()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                wasAway = true
            } else if phase == .active, wasAway {
                wasAway = false
                SupportManager.shared.appOpened()
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(NotificationManager())
}
