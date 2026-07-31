import SwiftUI
import KeyFlowLessons
import KeyFlowDesign

struct HomeView: View {
    @EnvironmentObject var appState: AppState
    @State private var showPractice = false
    @State private var selectedItem: LibraryItem?

    private let factory = LessonContentFactory()
    private let library = SongLibrary.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    continueLearning
                    recommendedLessons
                }
                .padding()
            }
            .navigationTitle("KeyFlow")
            .fullScreenCover(item: $selectedItem) { item in
                if let score = factory.score(for: item) {
                    PracticeSessionView(score: score, libraryItem: item)
                        .environmentObject(appState)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ready to play?")
                .font(KeyFlowTypography.largeTitle)
            ListeningIndicator(
                isListening: appState.recognition.isListening,
                inputLevel: appState.recognition.audioEngineRef.inputLevel,
                source: appState.recognition.activeSource?.rawValue
            )
        }
    }

    private var continueLearning: some View {
        Group {
            if let first = library.items(for: .lesson).first {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Continue Learning")
                        .font(KeyFlowTypography.title)
                    LessonCard(item: first) {
                        selectedItem = first
                    }
                }
            }
        }
    }

    private var recommendedLessons: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recommended")
                .font(KeyFlowTypography.title)
            ForEach(library.items(for: .beginner).prefix(4)) { item in
                LessonCard(item: item) {
                    selectedItem = item
                }
            }
        }
    }
}

struct LessonCard: View {
    let item: LibraryItem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(KeyFlowTypography.title)
                        .foregroundStyle(.primary)
                    HStack {
                        Text(item.difficulty.displayName)
                        Text("·")
                        Text("\(item.durationSeconds / 60) min")
                    }
                    .font(KeyFlowTypography.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "play.circle.fill")
                    .font(.title)
                    .foregroundStyle(KeyFlowColors.primary)
            }
            .padding()
            .background(KeyFlowColors.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .accessibilityLabel("\(item.title), \(item.difficulty.displayName)")
    }
}
