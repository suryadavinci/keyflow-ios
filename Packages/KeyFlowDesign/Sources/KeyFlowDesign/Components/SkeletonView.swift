import SwiftUI

/// Shimmer placeholder for loading list rows.
public struct SkeletonRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shimmer = false

    public init() {}

    public var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8)
                .fill(KeyFlowColors.skeleton)
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(KeyFlowColors.skeleton)
                    .frame(height: 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 60)

                RoundedRectangle(cornerRadius: 4)
                    .fill(KeyFlowColors.skeleton)
                    .frame(width: 120, height: 12)
            }
        }
        .opacity(shimmer && !reduceMotion ? 0.5 : 1.0)
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
            value: shimmer
        )
        .accessibilityLabel("Loading")
        .accessibilityAddTraits(.updatesFrequently)
        .onAppear { shimmer = true }
    }
}

public struct LibrarySkeletonList: View {
    public let rowCount: Int

    public init(rowCount: Int = 6) {
        self.rowCount = rowCount
    }

    public var body: some View {
        List {
            ForEach(0..<rowCount, id: \.self) { _ in
                SkeletonRow()
            }
        }
        .redacted(reason: .placeholder)
    }
}
