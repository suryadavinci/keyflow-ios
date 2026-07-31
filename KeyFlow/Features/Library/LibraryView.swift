import SwiftUI
import SwiftData
import KeyFlowLessons
import KeyFlowDesign
import KeyFlowStorage

struct LibraryView: View {
    @State private var selectedCategory: ContentCategory = .lesson
    @State private var selectedDifficulty: Difficulty?
    @State private var selectedItem: CatalogItem?
    @State private var isLoading = true

    private let library = SongLibrary.shared
    private let factory = LessonContentFactory()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                categoryPicker
                difficultyFilter
                if isLoading {
                    LibrarySkeletonList()
                } else {
                    List(filteredItems) { item in
                        Button {
                            selectedItem = item
                        } label: {
                            LibraryRow(item: item)
                        }
                    }
                }
            }
            .navigationTitle("Library")
            .task { await loadLibrary() }
            .fullScreenCover(item: $selectedItem) { item in
                if let score = factory.score(for: item) {
                    PracticeSessionView(score: score, libraryItem: item)
                } else {
                    Text("Coming soon")
                        .font(KeyFlowTypography.title)
                }
            }
        }
    }

    private func loadLibrary() async {
        try? await Task.sleep(for: .milliseconds(350))
        isLoading = false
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
                }
                .font(KeyFlowTypography.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if item.isPremium {
                Image(systemName: "star.fill")
                    .foregroundStyle(.yellow)
            }
            Text(formatDuration(item.durationSeconds))
                .font(KeyFlowTypography.caption)
                .foregroundStyle(.secondary)
        }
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
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Free Practice",
                systemImage: "pianokeys",
                description: Text("Choose a song from the library or continue a lesson from the home screen.")
            )
            .navigationTitle("Practice")
        }
    }
}

struct ProfileView: View {
    @Environment(\.modelContext) private var context
    @Query private var profiles: [UserProfile]

    var body: some View {
        NavigationStack {
            List {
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
                    Label("Offline Mode", systemImage: "arrow.down.circle")
                    Label("Accessibility", systemImage: "accessibility")
                    Label("About KeyFlow", systemImage: "info.circle")
                }
            }
            .navigationTitle("Profile")
        }
    }
}
