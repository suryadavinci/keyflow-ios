import SwiftUI
import SwiftData
import KeyFlowRecognition
import KeyFlowLessons
import KeyFlowMusic
import KeyFlowStorage
import KeyFlowDesign

@main
struct KeyFlowApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .modelContainer(try! StorageContainer.make())
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var hasCompletedOnboarding = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
    @Published var selectedProfileId: UUID?
    let recognition = RecognitionCoordinator()
    let lessonEngine = LessonEngine()

    func completeOnboarding() {
        hasCompletedOnboarding = true
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
    }
}

struct RootView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if appState.hasCompletedOnboarding {
                MainTabView()
            } else {
                OnboardingView()
            }
        }
        .animation(KeyFlowAnimation.easeInOut(duration: 0.3, reduceMotion: reduceMotion), value: appState.hasCompletedOnboarding)
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Learn", systemImage: "music.note.list") }
            LibraryView()
                .tabItem { Label("Library", systemImage: "books.vertical") }
            PracticeView()
                .tabItem { Label("Practice", systemImage: "pianokeys") }
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.circle") }
        }
    }
}
