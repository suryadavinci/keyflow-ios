import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#endif
import KeyFlowRecognition
import KeyFlowLessons
import KeyFlowDesign
import KeyFlowStorage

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
    @Published var pressedNotes: Set<Int> = []
    @Published var stableDisplayPitch: Int?
    @Published var showMicPermissionAlert = false
    @Published var userDisabledListening = false
    @Published var requestFirstLesson = false

    let recognition = RecognitionCoordinator()
    let lessonEngine = LessonEngine()

    /// Active practice session routes note events here without stopping the mic.
    var practiceNoteHandler: ((NoteEvent) -> Void)?

    private var lastUIUpdateTime: TimeInterval = 0
    private let minUIConfidence: Float = 0.45

    init() {
        recognition.onNoteEvent = { [weak self] event in
            self?.handleNoteEvent(event)
        }
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        Task { await ensureListening() }
    }

    func ensureListening() async {
        guard hasCompletedOnboarding, !userDisabledListening else { return }
        if !recognition.isListening {
            let ok = await recognition.startListening()
            if !ok, recognition.lastError == .microphonePermissionDenied {
                showMicPermissionAlert = true
            }
        }
    }

    func userStopListening() {
        userDisabledListening = true
        recognition.stopListening()
    }

    func userStartListening() async {
        userDisabledListening = false
        await ensureListening()
    }

    private func handleNoteEvent(_ event: NoteEvent) {
        guard event.confidence >= minUIConfidence || event.source == .onscreen else { return }

        if event.phase == .attack {
            pressedNotes.insert(event.pitch)
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastUIUpdateTime > 0.08 {
                stableDisplayPitch = event.pitch
                lastUIUpdateTime = now
            }
        } else if event.phase == .release {
            pressedNotes.remove(event.pitch)
            if pressedNotes.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, self.pressedNotes.isEmpty else { return }
                    self.stableDisplayPitch = nil
                }
            }
        }
        practiceNoteHandler?(event)
    }

    func handleScreenPianoNote(_ event: NoteEvent) {
        handleNoteEvent(event)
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
    @EnvironmentObject var appState: AppState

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
        .environmentObject(appState)
        .task { await appState.ensureListening() }
        .alert("Microphone Access Needed", isPresented: $appState.showMicPermissionAlert) {
            Button("Open Settings") {
                #if os(iOS)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
                #endif
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("KeyFlow needs microphone access to hear your piano. You can enable it in Settings.")
        }
    }
}
