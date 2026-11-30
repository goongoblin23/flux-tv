import SwiftUI

enum Theme {
    static let background = Color(red: 0.035, green: 0.035, blue: 0.043)
    static let surface = Color(red: 0.11, green: 0.11, blue: 0.125)
    static let surfaceRaised = Color(red: 0.16, green: 0.16, blue: 0.185)
    static let accent = Color(red: 0.490, green: 0.361, blue: 1.0)
    static let live = Color(red: 1.0, green: 0.27, blue: 0.33)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.68)
    static let textTertiary = Color.white.opacity(0.42)
    static let hairline = Color.white.opacity(0.08)
    static let warning = Color(red: 1.0, green: 0.72, blue: 0.28)
}

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case home, live, movies, series, search, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .live: "Live TV"
        case .movies: "Movies"
        case .series: "Series"
        case .search: "Search"
        case .settings: "Settings"
        }
    }

    var shortTitle: String {
        switch self {
        case .home: "Home"
        case .live: "Live"
        case .movies: "Movies"
        case .series: "Series"
        case .search: "Search"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .live: "tv.fill"
        case .movies: "film.fill"
        case .series: "rectangle.stack.fill"
        case .search: "magnifyingglass"
        case .settings: "gearshape.fill"
        }
    }
}

enum AppStorageKey {
    static let activeProfile = "activeProfileID"
    static let userAgent = "playback.userAgent"
}

enum LumenUserAgent {
    static let fallback = "Lumen/1.0"
}

extension View {
    func lumenScreen() -> some View {
        self
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
    }
}
