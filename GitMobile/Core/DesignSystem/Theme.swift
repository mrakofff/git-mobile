import SwiftUI
import UIKit

enum Theme {
    static func configureUIKitAppearance() {
        let navigationAppearance =
            UINavigationBarAppearance()
        navigationAppearance
            .configureWithOpaqueBackground()
        navigationAppearance.backgroundColor =
            .appBrandChrome
        navigationAppearance.shadowColor = .clear
        navigationAppearance.titleTextAttributes = [
            .foregroundColor: UIColor.label,
            .font:
                scaledFont(
                    named: "Lato-SemiBold",
                    size: 17,
                    textStyle: .headline
                ),
        ]
        navigationAppearance.largeTitleTextAttributes = [
            .foregroundColor: UIColor.label,
            .font:
                scaledFont(
                    named: "Lato-Bold",
                    size: 34,
                    textStyle: .largeTitle
                ),
        ]

        let navigationBar =
            UINavigationBar.appearance()
        navigationBar.standardAppearance =
            navigationAppearance
        navigationBar.scrollEdgeAppearance =
            navigationAppearance
        navigationBar.compactAppearance =
            navigationAppearance
        navigationBar.compactScrollEdgeAppearance =
            navigationAppearance
        navigationBar.tintColor = UIColor(named: "AppAccent")

        UIBarButtonItem.appearance(
            whenContainedInInstancesOf: [
                UINavigationBar.self,
            ]
        ).tintColor = UIColor(named: "AppAccent")
    }

    private static func scaledFont(
        named name: String,
        size: CGFloat,
        textStyle: UIFont.TextStyle
    ) -> UIFont {
        let baseFont =
            UIFont(name: name, size: size)
            ?? UIFont.systemFont(
                ofSize: size,
                weight: .semibold
            )
        return UIFontMetrics(forTextStyle: textStyle)
            .scaledFont(for: baseFont)
    }
}

struct PlainList<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        List {
            content()
                .listRowBackground(
                    Color.appSurface
                )
                .listRowSeparatorTint(
                    Color.appSeparator
                )
        }
        .listSurface()
    }
}

extension Color {
    static let appBrandChrome = Color("AppBrandChrome")
    static let appCanvas = Color("AppCanvas")
    static let appSurface = Color("AppSurface")
    static let appRaisedSurface = Color("AppRaisedSurface")
    static let appSeparator = Color("AppSeparator")
    static let appBrandWarm = Color("AppBrandWarm")
}

extension UIColor {
    static var appBrandChrome: UIColor {
        UIColor(named: "AppBrandChrome")
            ?? .systemBlue
    }

    static var appSurface: UIColor {
        UIColor(named: "AppSurface")
            ?? .systemBackground
    }

    static var appRaisedSurface: UIColor {
        UIColor(named: "AppRaisedSurface")
            ?? .secondarySystemBackground
    }
}

extension Font {
    static let appLargeTitle =
        Font.custom(
            "Lato",
            size: 34,
            relativeTo: .largeTitle
        )

    static let appTitle =
        Font.custom(
            "Lato",
            size: 28,
            relativeTo: .title
        )

    static let appTitle2 =
        Font.custom(
            "Lato",
            size: 22,
            relativeTo: .title2
        )

    static let appTitle3 =
        Font.custom(
            "Lato",
            size: 20,
            relativeTo: .title3
        )

    static let appHeadline =
        Font.custom(
            "Lato",
            size: 17,
            relativeTo: .headline
        )
        .weight(.semibold)

    static let appBody =
        Font.custom(
            "Lato",
            size: 17,
            relativeTo: .body
        )

    static let appCallout =
        Font.custom(
            "Lato",
            size: 16,
            relativeTo: .callout
        )

    static let appSubheadline =
        Font.custom(
            "Lato",
            size: 15,
            relativeTo: .subheadline
        )

    static let appFootnote =
        Font.custom(
            "Lato",
            size: 13,
            relativeTo: .footnote
        )

    static let appCaption =
        Font.custom(
            "Lato",
            size: 12,
            relativeTo: .caption
        )

    static let appCaption2 =
        Font.custom(
            "Lato",
            size: 11,
            relativeTo: .caption2
        )
}

extension View {
    func appTheme() -> some View {
        font(.appBody)
            .scrollContentBackground(.hidden)
            .background(
                Color.appCanvas
                    .ignoresSafeArea()
            )
            .navigationChrome()
    }

    func navigationChrome() -> some View {
        toolbarBackground(
            Color.appBrandChrome,
            for: .navigationBar
        )
        .toolbarBackground(
            .visible,
            for: .navigationBar
        )
    }

    func listSurface() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.appCanvas)
    }
}
