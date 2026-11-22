import SwiftUI

/// `group / subgroup / project` path whose namespace segments open
/// their group (or the owner's profile). Long paths scroll
/// horizontally instead of wrapping, so the header stays one line.
struct GitLabBreadcrumbView: View {
    let segments: [GitLabBreadcrumbSegment]
    var font: Font = .appSubheadline

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 5) {
                ForEach(
                    Array(segments.enumerated()),
                    id: \.element.id
                ) { index, segment in
                    if index > 0 {
                        Text("/")
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    segmentView(segment)
                }
            }
            .font(font)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("breadcrumb")
    }

    @ViewBuilder
    private func segmentView(
        _ segment: GitLabBreadcrumbSegment
    ) -> some View {
        switch segment.target {
        case let .group(route):
            link(segment, to: .group(route))
        case let .user(route):
            link(segment, to: .user(route))
        case .none:
            Text(segment.title)
                .foregroundStyle(.secondary)
        }
    }

    private func link(
        _ segment: GitLabBreadcrumbSegment,
        to route: GitLabNativeRoute
    ) -> some View {
        NavigationLink(value: route) {
            Text(segment.title)
                .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens \(segment.title)")
    }
}
