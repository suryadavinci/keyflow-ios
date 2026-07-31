import SwiftUI
import SwiftData
import KeyFlowLessons
import KeyFlowDesign
import KeyFlowStorage
import KeyFlowRecognition

struct LibraryView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedCategory: ContentCategory = .lesson
    @State private var selectedDifficulty: Difficulty?
    @State private var selectedItem: CatalogItem?

    private let library = SongLibrary.shared
    private let factory = LessonContentFactory()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                InputModeBar(recognition: appState.recognition, compact: true)
                    .padding()
                categoryPicker
                difficultyFilter
                List(filteredItems) { item in
                    let playable = factory.score(for: item) != nil
                    Button {
                        guard playable else { return }
                        selectedItem = item
                    } label: {
                        LibraryRow(item: item, isPlayable: playable)
                    }
                    .disabled(!playable)
                }
            }
            .navigationTitle("Library")
            .fullScreenCover(item: $selectedItem) { item in
                if let score = factory.score(for: item) {
                    PracticeSessionView(score: score, libraryItem: item)
                        .environmentObject(appState)
                }
            }
        }
    }

    private var categoryPicker: some View {
        Picker("Category", selection: $selectedCategory) {
            ForEach(ContentCategory.allCases, id: \.self) { cat in
                Text(cat.rawValue.capitalized).tag(cat)
            }
        }
        .pickerStyle(.segmented)
        .padding()
    }

    private var difficultyFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                FilterChip(title: "All", isSelected: selectedDifficulty == nil) {
                    selectedDifficulty = nil
                }
                ForEach(Difficulty.allCases, id: \.self) { diff in
                    FilterChip(title: diff.displayName, isSelected: selectedDifficulty == diff) {
                        selectedDifficulty = diff
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private var filteredItems: [CatalogItem] {
        var items = library.items(for: selectedCategory)
        if let diff = selectedDifficulty {
            items = items.filter { $0.difficulty == diff }
        }
        return items
    }
}

struct LibraryRow: View {
    let item: CatalogItem
    var isPlayable: Bool = true

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(item.title)
                    .font(KeyFlowTypography.title)
                HStack {
                    Text(item.difficulty.displayName)
                    if let artist = item.artist {
                        Text("· \(artist)")
                    }
                    if !isPlayable {
                        Text("· Coming soon")
                    }
                }
                .font(KeyFlowTypography.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if item.isPremium {
                Image(systemName: "star.fill")
                    .foregroundStyle(.yellow)
            }
            if isPlayable {
                Image(systemName: "play.circle.fill")
                    .foregroundStyle(KeyFlowColors.primary)
            }
            Text(formatDuration(item.durationSeconds))
                .font(KeyFlowTypography.caption)
                .foregroundStyle(.secondary)
        }
        .opacity(isPlayable ? 1 : 0.65)
        .accessibilityElement(children: .combine)
    }

    private func formatDuration(_ seconds: Int) -> String {
        "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(KeyFlowTypography.caption)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(isSelected ? KeyFlowColors.primary : KeyFlowColors.surface)
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
    }
}

struct PracticeView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                InputModeBar(recognition: appState.recognition, compact: true)
                    .padding(.horizontal)

                PianoKeyboardView(
                    highlightedNotes: [],
                    pressedNotes: appState.pressedNotes,
                    onKeyPress: { pitch, isDown in
                        let event = NoteEvent(
                            pitch: pitch,
                            velocity: isDown ? 0.85 : 0,
                            timestamp: CFAbsoluteTimeGetCurrent(),
                            phase: isDown ? .attack : .release,
                            source: .midi,
                            confidence: 1.0
                        )
                        appState.handleScreenPianoNote(event)
                    }
                )
                .padding(.horizontal)

                Text("Play freely — the microphone keeps listening in the background.")
                    .font(KeyFlowTypography.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                Spacer()
            }
            .padding(.top)
            .navigationTitle("Free Practice")
        }
    }
}

struct ProfileView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.modelContext) private var context
    @Query private var profiles: [UserProfile]

    var body: some View {
        NavigationStack {
            List {
                Section("Input") {
                    InputModeBar(recognition: appState.recognition, compact: true)
                }

                Section("Family Profiles") {
                    if profiles.isEmpty {
                        Button("Create Profile") {
                            let profile = UserProfile(name: "Player 1")
                            context.insert(profile)
                        }
                    } else {
                        ForEach(profiles, id: \.id) { profile in
                            HStack {
                                Text(profile.avatarEmoji)
                                    .font(.largeTitle)
                                VStack(alignment: .leading) {
                                    Text(profile.name)
                                        .font(KeyFlowTypography.title)
                                    Text("Level \(profile.level) · \(profile.totalPracticeMinutes) min")
                                        .font(KeyFlowTypography.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section("Settings") {
                    Toggle("Keep microphone listening", isOn: Binding(
                        get: { appState.recognition.isListening && !appState.userDisabledListening },
                        set: { enabled in
                            Task {
                                if enabled {
                                    await appState.userStartListening()
                                } else {
                                    appState.userStopListening()
                                }
                            }
                        }
                    ))

                    if appState.recognition.inputMode == .microphone {
                        Button {
                            Task {
                                _ = await appState.recognition.calibrateNoiseFloor()
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(appState.recognition.isCalibratingNoise ? "Stay quiet…" : "Measure room noise")
                                    Text("Don’t play — 2 quiet seconds")
                                        .font(KeyFlowTypography.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if appState.recognition.isCalibratingNoise {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(appState.recognition.isCalibratingNoise)

                        if let message = appState.recognition.noiseCalibrationMessage {
                            Text(message)
                                .font(KeyFlowTypography.caption)
                                .foregroundStyle(.secondary)
                        }

                        if appState.recognition.hasNoiseCalibration {
                            Button("Reset noise measurement", role: .destructive) {
                                appState.recognition.clearNoiseCalibration()
                            }
                        }
                    }

                    Button("Reset onboarding") {
                        appState.hasCompletedOnboarding = false
                        UserDefaults.standard.set(false, forKey: "hasCompletedOnboarding")
                    }
                }
            }
            .navigationTitle("Profile")
        }
    }
}
