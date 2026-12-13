import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var features: FeatureManager

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: Spacing.medium)], spacing: Spacing.medium) {
                ForEach(Feature.allCases) { feature in
                    HStack(alignment: .top, spacing: Spacing.medium) {
                        Image(systemName: feature.systemImage)
                            .font(.title2)
                            .frame(width: 32)
                            .foregroundStyle(features.isEnabled(feature) ? Color.accentColor : .secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(feature.title).font(.headline)
                            Text(feature.summary).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Toggle("", isOn: features.binding(for: feature))
                            .toggleStyle(.pilotPlain)
                            .labelsHidden()
                    }
                    .padding(Spacing.medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(Spacing.large)
        }
        .navigationTitle("Overview")
    }
}
