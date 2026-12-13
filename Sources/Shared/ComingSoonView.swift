import SwiftUI

/// Placeholder for features that are not implemented yet.
struct ComingSoonView: View {
    let feature: Feature

    var body: some View {
        VStack(spacing: Spacing.medium) {
            Image(systemName: feature.systemImage).font(.system(size: 44)).foregroundStyle(.secondary)
            Text(feature.title).font(.title2).fontWeight(.semibold)
            Text(feature.summary).foregroundStyle(.secondary)
            Text("Coming soon").font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
                .background(.quaternary, in: Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(feature.title)
    }
}
