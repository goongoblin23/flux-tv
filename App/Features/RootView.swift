import IPTVCore
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage(AppStorageKey.activeProfile) private var activeProfileID = ""
    @State private var store = CatalogStore()
    @State private var playback = PlaybackRouter()
    @State private var tabs = TabRouter()
    @State private var showingAddSource = false

    var body: some View {
        Group {
            if sizeClass == .regular {
                NavigationSplitView {
                    List(selection: Binding<AppTab?>(
                    get: { tabs.tab },
                    set: { if let tab = $0 { tabs.tab = tab } }
                )) {
                        ForEach(AppTab.allCases) { tab in
                            Label(tab.title, systemImage: tab.symbol)
                                .tag(tab)
                        }
                    }
                    .navigationTitle("Lumen")
                    .listStyle(.sidebar)
                    .scrollContentBackground(.hidden)
                    .background(Theme.background)
                } detail: {
                    tabContent
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Add source", systemImage: "plus") { showingAddSource = true }
                            }
                        }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                VStack(spacing: 0) {
                    tabContent
                    LumenTabBar(selection: Binding(get: { tabs.tab }, set: { tabs.tab = $0 }))
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .environment(store)
        .environment(playback)
        .environment(tabs)
        .environment(\.addSource, AddSourceAction { showingAddSource = true })
        .sheet(isPresented: $showingAddSource) {
            AddSourceView()
                .environment(store)
        }
        .fullScreenCover(item: Binding(get: { playback.current }, set: { playback.current = $0 })) { item in
            PlayerScreen(item: item, channels: playback.channels)
        }
        .task {
            store.bootstrap()
            LibraryActions.ensureProfile(context: context, profiles: profiles, activeID: &activeProfileID)
        }
        .onChange(of: profiles.count) { _, _ in
            LibraryActions.ensureProfile(context: context, profiles: profiles, activeID: &activeProfileID)
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tabs.tab {
        case .home: HomeView()
        case .live: LiveTVView()
        case .movies: MoviesView()
        case .series: SeriesView()
        case .search: SearchView()
        case .settings: SettingsView()
        }
    }
}

struct AddSourceAction {
    var call: () -> Void
    init(_ call: @escaping () -> Void = {}) { self.call = call }
    func callAsFunction() { call() }
}

private struct AddSourceKey: EnvironmentKey {
    static let defaultValue = AddSourceAction {}
}

extension EnvironmentValues {
    var addSource: AddSourceAction {
        get { self[AddSourceKey.self] }
        set { self[AddSourceKey.self] = newValue }
    }
}
