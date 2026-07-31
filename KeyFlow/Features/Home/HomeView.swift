import SwiftUI
import KeyFlowLessons
import KeyFlowDesign
import KeyFlowRecognition

struct HomeView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedItem: CatalogItem?

    private let factory = LessonContentFactory()
    private let library = SongLibrary.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    InputModeBar(recognition: appState.recognition)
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
            Text("Your microphone stays on while you browse lessons.")
                .font(KeyFlowTypography.caption)
                .foregroundStyle(.secondary)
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
                LessonCard(item: item, isPlayable: factory.score(for: item) != nil) {
                    if factory.score(for: item) != nil {
                        selectedItem = item
                    }
                }
            }
        }
    }
}

struct LessonCard: View {
    let item: CatalogItem
    var isPlayable: Bool = true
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
                        Text("\(max(1, item.durationSeconds / 60)) min")
                        if !isPlayable {
                            Text("· Coming soon")
                        }
                    }
                    .font(KeyFlowTypography.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: isPlayable ? "play.circle.fill" : "clock")
                    .font(.title)
                    .foregroundStyle(isPlayable ? KeyFlowColors.primary : .secondary)
            }
            .padding()
            .background(KeyFlowColors.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .opacity(isPlayable ? 1 : 0.7)
        }
        .disabled(!isPlayable)
        .accessibilityLabel("\(item.title), \(item.difficulty.displayName)")
    }
}
