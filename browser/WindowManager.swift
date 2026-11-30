import Foundation
import SwiftUI
internal import Combine

private func isBuiltInHomepageMarker(_ url: URL) -> Bool {
    ["default-home", "balance://home"].contains(url.absoluteString)
}

private func matchesConfiguredHomepage(_ url: URL) -> Bool {
    guard let homepage = Config.defaults.string(forKey: "homepage").flatMap(URL.init(string:)),
          let saved = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let configured = URLComponents(url: homepage, resolvingAgainstBaseURL: false),
          let scheme = saved.scheme?.lowercased(),
          ["http", "https"].contains(scheme),
          scheme == configured.scheme?.lowercased(),
          saved.host?.lowercased() == configured.host?.lowercased() else { return false }

    let defaultPort = scheme == "https" ? 443 : 80
    return (saved.port ?? defaultPort) == (configured.port ?? defaultPort)
        && (saved.path.isEmpty ? "/" : saved.path) == (configured.path.isEmpty ? "/" : configured.path)
        && saved.query == configured.query
}

final class BrowserTabModel: ObservableObject, Identifiable, Hashable {
    let id: String
    let initialURL: URL?
    let isPrivate: Bool
    let profile: String
    let profileIcon: String
    let restoredState: TabSessionState?
    let browserState: BrowserState
    let splitState: BrowserState
    @Published var hasLoaded = false

    init(
        id: String = UUID().uuidString,
        initialURL: URL? = nil,
        isPrivate: Bool = false,
        profile: String = "",
        profileIcon: String = "person.fill",
        restoredState: TabSessionState? = nil,
        browserState: BrowserState? = nil,
        spaceIndex: Int
    ) {
        self.id = id
        self.initialURL = initialURL
        self.isPrivate = restoredState?.isPrivate ?? isPrivate
        self.profile = restoredState?.profile ?? profile
        self.profileIcon = profileIcon
        self.restoredState = restoredState
        let restoredURL = restoredState?.url.flatMap(URL.init(string:)).flatMap {
            isBuiltInHomepageMarker($0) ? nil : $0
        }
        let startingURL = restoredURL ?? initialURL.flatMap { isBuiltInHomepageMarker($0) ? nil : $0 }
        self.browserState = browserState ?? BrowserState(initialURL: startingURL)
        if let currentURL = self.browserState.url, isBuiltInHomepageMarker(currentURL) {
            self.browserState.url = nil
        }
        if let restoredState {
            self.browserState.hidesHomepageURL = restoredState.hidesHomepageURL
                ?? (restoredURL.map(matchesConfiguredHomepage) ?? false)
        }
        self.splitState = BrowserState(initialURL: restoredState?.splitURL.flatMap(URL.init(string:)))
        self.splitState.tabID = id + "_split"
        self.splitState.isPrivateBrowsing = self.isPrivate
        self.browserState.tabID = id
        self.browserState.isPrivateBrowsing = self.isPrivate
        self.browserState.spaceIndex = spaceIndex
        if let restoredState {
            self.browserState.restoredScrollX = restoredState.scrollX
            self.browserState.restoredScrollY = restoredState.scrollY
            TabRegistry.shared.states[id] = restoredState
        }
    }

    static func == (lhs: BrowserTabModel, rhs: BrowserTabModel) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

final class BrowserWindowModel: ObservableObject, Identifiable {
    var id: String
    @Published var tabs: [BrowserTabModel]
    @Published var activeTabID: String {
        didSet {
            if oldValue != activeTabID {
                MemoryStorage.shared.showTabOverview = false
            }
        }
    }
    var frameString: String?

    init(id: String = UUID().uuidString, tabs: [BrowserTabModel], activeTabID: String? = nil, frameString: String? = nil) {
        self.id = id
        self.tabs = tabs
        self.activeTabID = activeTabID ?? tabs.first?.id ?? UUID().uuidString
        self.frameString = frameString
    }

    var activeTab: BrowserTabModel? {
        tabs.first { $0.id == activeTabID } ?? tabs.first
    }
}

@MainActor
final class WindowManager: ObservableObject {
    static let shared = WindowManager()

    @Published var browserWindows: [BrowserWindowModel] = []
    @Published var activeWindowID: String? {
        didSet {
            if oldValue != activeWindowID {
                MemoryStorage.shared.showTabOverview = false
            }
        }
    }

    // Flat compatibility view; browserWindows remains the single source of truth.
    var windows: [BrowserState] {
        browserWindows.flatMap { $0.tabs.map(\.browserState) }
    }

    @Published var currentSpaceIndex: Int = 0
    @Published var spaceNames: [String] = ["Space 1"]

    var openWindow: ((String) -> Void)?
    private var queuedWindowIDs: [String] = []
    private var didRestoreSavedSession = false
    private var pendingTabCleanup: [String: BrowserTabModel] = [:]
    private let initialSceneID = UUID().uuidString
    #if canImport(AppKit)
    private final class WeakWindow {
        weak var value: NSWindow?
        init(_ value: NSWindow) { self.value = value }
    }
    private var nativeWindows: [String: WeakWindow] = [:]
    private var commandDispatchers: [String: (BrowserCommand) -> Void] = [:]

    func registerWindow(_ window: NSWindow, for id: String) {
        nativeWindows[id] = WeakWindow(window)
        refreshMenuCommands()
    }

    func registerCommandDispatcher(_ dispatch: @escaping (BrowserCommand) -> Void, for tabID: String) {
        commandDispatchers[tabID] = dispatch
        refreshMenuCommands()
    }

    func unregisterCommandDispatcher(for tabID: String) {
        commandDispatchers.removeValue(forKey: tabID)
        refreshMenuCommands()
    }

    private func refreshMenuCommands() {
        DispatchQueue.main.async { [weak self] in
            self?.objectWillChange.send()
        }
    }

    var topBrowserWindowID: String? {
        for nativeWindow in NSApp.orderedWindows where nativeWindow.isVisible {
            if let id = nativeWindows.first(where: { $0.value.value === nativeWindow })?.key,
               browserWindows.contains(where: { $0.id == id }) {
                return id
            }
        }
        return nil
    }

    func dispatchToTopWindow(_ command: BrowserCommand) {
        guard let id = topBrowserWindowID,
              let tabID = window(for: id)?.activeTab?.id else { return }
        commandDispatchers[tabID]?(command)
    }

    var hasTopWindowCommandDispatcher: Bool {
        guard let id = topBrowserWindowID,
              let tabID = window(for: id)?.activeTab?.id else { return false }
        return commandDispatchers[tabID] != nil
    }
    #else
    var hasTopWindowCommandDispatcher: Bool { false }
    #endif

    var initialWindowID: String {
         browserWindows.first?.id ?? SessionManager.shared.getSessionState()?.windows.first?.windowID ?? initialSceneID
    }

    func registerOpenWindow(_ action: @escaping (String) -> Void) {
        openWindow = action
        let ids = queuedWindowIDs
        queuedWindowIDs.removeAll()
        for id in ids {
            action(id)
        }
    }

    func restoreSavedSessionIfNeeded() {
        guard !didRestoreSavedSession, let session = SessionManager.shared.getSessionState() else { return }
        restoreSession(session, openAdditionalWindows: true)
    }

    @discardableResult
    func restoreSession(_ session: SessionState, openAdditionalWindows shouldOpenAdditionalWindows: Bool) -> [String] {
        didRestoreSavedSession = true
        SessionManager.shared.isRestoring = true
        SessionManager.shared.restoredIDs = []
        
        if let names = session.spaceNames, !names.isEmpty {
            self.spaceNames = names
            self.currentSpaceIndex = min(max(session.currentSpaceIndex ?? 0, 0), names.count - 1)
        }

        let restoredWindows = session.windows.enumerated().compactMap { windowIndex, windowState -> BrowserWindowModel? in
            let tabs = windowState.tabs.enumerated().map { index, tabState in
                let tabID = tabState.tabID ?? UUID().uuidString
                SessionManager.shared.restoredIDs.append(tabID)
                return BrowserTabModel(
                    id: tabID,
                    initialURL: tabState.url.flatMap(URL.init(string:)),
                    isPrivate: tabState.isPrivate,
                    profile: tabState.profile,
                    restoredState: tabState,
                    spaceIndex: min(max(tabState.spaceIndex ?? currentSpaceIndex, 0), spaceNames.count - 1)
                )
            }
            guard !tabs.isEmpty else { return nil }
            let activeIndex = min(max(windowState.activeTabIndex, 0), tabs.count - 1)
            return BrowserWindowModel(
                id: windowState.windowID ?? (windowIndex == 0 ? initialSceneID : UUID().uuidString),
                tabs: tabs,
                activeTabID: tabs[activeIndex].id,
                frameString: windowState.frameString
            )
        }

        if !restoredWindows.isEmpty {
            browserWindows = restoredWindows
            activeWindowID = restoredWindows.first?.id
            if shouldOpenAdditionalWindows {
                for window in restoredWindows.dropFirst() {
                    openBrowserWindow(window.id)
                }
            }
        }

        SessionManager.shared.isRestoring = false
        return SessionManager.shared.restoredIDs
    }

    @discardableResult
    func createWindow(initialURL: URL? = nil, isPrivate: Bool = false, profile: String = "", profileIcon: String = "person.fill") -> String {
        let tab = BrowserTabModel(
            initialURL: initialURL,
            isPrivate: isPrivate,
            profile: profile,
            profileIcon: profileIcon,
            spaceIndex: currentSpaceIndex
        )
        let window = BrowserWindowModel(tabs: [tab])
        browserWindows.append(window)
        activeWindowID = window.id
        openBrowserWindow(window.id)
        return window.id
    }

    @discardableResult
    func createTab(initialURL: URL? = nil, inBackground: Bool = false, providedState: BrowserState? = nil) -> String {
        guard let windowID = activeWindowID,
              let window = browserWindows.first(where: { $0.id == windowID }) else {
            let state = providedState ?? BrowserState()
            let tab = BrowserTabModel(
                initialURL: initialURL,
                browserState: state,
                spaceIndex: currentSpaceIndex
            )
            let window = BrowserWindowModel(tabs: [tab])
            browserWindows.append(window)
            activeWindowID = window.id
            openBrowserWindow(window.id)
            return tab.id
        }

        let sourceTab = window.activeTab
        let openInBackground = inBackground && (Config.sharedDefaults?.bool(forKey: "openLinksInBackground") ?? false)
        let tab = BrowserTabModel(
            initialURL: initialURL,
            isPrivate: sourceTab?.isPrivate ?? false,
            profile: sourceTab?.profile ?? "",
            profileIcon: sourceTab?.profileIcon ?? "person.fill",
            browserState: providedState,
            spaceIndex: currentSpaceIndex,
        )
        tab.browserState.shouldAnimateTabInsertion = true

        if !openInBackground {
            PlatformApplication.dismissKeyboard()
        }
        window.tabs.append(tab)
        if !openInBackground {
            window.activeTabID = tab.id
        }
        objectWillChange.send()
        return tab.id
    }

    func selectTab(_ tabID: String) {
        guard let window = browserWindows.first(where: { $0.tabs.contains(where: { $0.id == tabID }) }) else { return }
        guard window.activeTabID != tabID || activeWindowID != window.id else { return }
        PlatformApplication.dismissKeyboard()
        window.activeTabID = tabID
        let wasNotActive = activeWindowID != window.id
        activeWindowID = window.id
        window.activeTab?.browserState.isSleeping = false
        syncExtensionActiveTab()
        if wasNotActive {
            openBrowserWindow(window.id)
        }
        objectWillChange.send()
    }

    func closeTab(_ tabID: String) {
        guard let windowIndex = browserWindows.firstIndex(where: { $0.tabs.contains(where: { $0.id == tabID }) }) else { return }
        let window = browserWindows[windowIndex]
        guard let tabIndex = window.tabs.firstIndex(where: { $0.id == tabID }) else { return }

        if window.activeTabID == tabID {
            PlatformApplication.dismissKeyboard()
        }

        if window.activeTabID == tabID && window.tabs.count > 1 {
            let nextActiveIndex = (tabIndex == window.tabs.count - 1) ? tabIndex - 1 : tabIndex + 1
            window.activeTabID = window.tabs[nextActiveIndex].id
        }

        let tab = window.tabs.remove(at: tabIndex)

        if !tab.isPrivate, let state = TabRegistry.shared.states[tabID] {
            SessionManager.shared.lastClosedURL = state.url
        }
        if tab.isPrivate || Config.sharedDefaults?.bool(forKey: "preserveOnClose") != true {
            Config.sharedDefaults?.removeObject(forKey: "note_\(tabID)")
        }

        scheduleCleanup(for: tab)

        if window.tabs.isEmpty {
            closeWindow(window.id)
            return
        }
        if activeWindowID == window.id {
            syncExtensionActiveTab()
        }
        objectWillChange.send()
    }

    func closeOtherTabs(except tabID: String) {
        guard let windowIndex = browserWindows.firstIndex(where: { $0.tabs.contains(where: { $0.id == tabID }) }) else { return }
        let window = browserWindows[windowIndex]
        let otherTabIDs = window.tabs.map(\.id).filter { $0 != tabID }
        for otherTabID in otherTabIDs {
            closeTab(otherTabID)
        }
    }
    
    func moveTab(_ fromTabID: String, toTabID targetTabID: String) {
        guard fromTabID != targetTabID else { return }
        guard let windowIndex = browserWindows.firstIndex(where: { $0.tabs.contains(where: { $0.id == fromTabID }) }) else { return }
        let window = browserWindows[windowIndex]
        
        guard let from = window.tabs.firstIndex(where: { $0.id == fromTabID }),
              let to = window.tabs.firstIndex(where: { $0.id == targetTabID }) else { return }
        
        withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.86)) {
            // BrowserWindow owns the tabs array, so publish before mutating it.
            // Publishing afterward loses the animation transaction and makes
            // reordered tabs jump directly to their new positions.
            objectWillChange.send()
            window.tabs.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func closeWindow(_ windowID: String) {
        guard let index = browserWindows.firstIndex(where: { $0.id == windowID }) else { return }
        let wasActiveWindow = activeWindowID == windowID
        #if canImport(AppKit)
        let shouldPromoteWindow = wasActiveWindow || nativeWindows[windowID]?.value?.isKeyWindow == true
        let nextWindowID = NSApp.orderedWindows
            .filter { $0.isVisible && $0 !== nativeWindows[windowID]?.value }
            .compactMap { candidate in
                nativeWindows.first(where: { $0.value.value === candidate })?.key
            }
            .first { id in browserWindows.contains(where: { $0.id == id && id != windowID }) }
        nativeWindows.removeValue(forKey: windowID)
        #else
        let shouldPromoteWindow = wasActiveWindow
        #endif
        PlatformApplication.dismissKeyboard()
        let window = browserWindows.remove(at: index)
        for tab in window.tabs {
            if !tab.isPrivate, let state = TabRegistry.shared.states[tab.id] {
                SessionManager.shared.lastClosedURL = state.url
            }
            if tab.isPrivate || Config.sharedDefaults?.bool(forKey: "preserveOnClose") != true {
                Config.sharedDefaults?.removeObject(forKey: "note_\(tab.id)")
            }
            scheduleCleanup(for: tab)
        }

        if browserWindows.isEmpty {
            // We do not recreate a window here automatically because this prevents the app
            // from quitting when the last window closes.
            activeWindowID = nil
        } else if shouldPromoteWindow {
            #if canImport(AppKit)
            activeWindowID = nextWindowID ?? browserWindows.first?.id
            #else
            activeWindowID = browserWindows.first?.id
            #endif
        }
        syncExtensionActiveTab()

        #if canImport(AppKit)
        // SwiftUI can leave the closing scene as the focused scene until after
        // `willClose` returns. Its focused values then disappear, disabling the
        // menu commands, while new tabs continue targeting that stale scene.
        // Promote the surviving browser window after AppKit finishes closing.
        if shouldPromoteWindow, let survivingWindowID = activeWindowID {
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.activeWindowID == survivingWindowID,
                      let survivingWindow = self.browserWindows.first(where: { $0.id == survivingWindowID })
                else { return }

                (self.nativeWindows[survivingWindow.id]?.value ?? self.tabWindow(for: survivingWindow))?.makeKeyAndOrderFront(nil)
            }
        }
        #endif
    }

    func renameSpace(at index: Int, to proposedName: String) {
        guard spaceNames.indices.contains(index) else { return }
        spaceNames[index] = proposedName.isEmpty ? "Space \(index + 1)" : proposedName
    }

    func removeSpace(at index: Int) {
        guard spaceNames.count > 1, spaceNames.indices.contains(index) else { return }

        let closingIDs = windows.filter { $0.spaceIndex == index }.map(\.tabID)
        for tabID in closingIDs {
            closeTab(tabID)
        }
        for tab in windows where tab.spaceIndex > index {
            tab.spaceIndex -= 1
        }

        spaceNames.remove(at: index)
        currentSpaceIndex = min(currentSpaceIndex, spaceNames.count - 1)
    }

    func tabs(inSameWindowAs tabID: String) -> [BrowserState] {
        guard let window = browserWindows.first(where: { $0.tabs.contains(where: { $0.id == tabID }) }) else {
            return windows.filter { $0.tabID == tabID }
        }
        return window.tabs.map(\.browserState)
    }

    func isActiveTab(_ tabID: String) -> Bool {
        guard let activeWindowID,
              let activeWindow = browserWindows.first(where: { $0.id == activeWindowID }) else {
            return false
        }
        return activeWindow.activeTabID == tabID
    }

    func window(for id: String) -> BrowserWindowModel? {
        if let win = browserWindows.first(where: { $0.id == id }) {
            return win
        }
        

        
        return nil
    }

    func bindOrCreateWindow(for id: String) {
        if browserWindows.isEmpty {
            restoreSavedSessionIfNeeded()
        }
        
        if let _ = browserWindows.first(where: { $0.id == id }) {
            // Window model already exists — just nudge observers so the
            // ProgressView placeholder re-evaluates and transitions to content.
            objectWillChange.send()
            return
        }
        

        
        let tab = BrowserTabModel(spaceIndex: currentSpaceIndex)
        let window = BrowserWindowModel(id: id, tabs: [tab])
        browserWindows.append(window)
        if activeWindowID == nil {
            activeWindowID = window.id
        }
    }

    private func openBrowserWindow(_ id: String) {
        if let openWindow {
            openWindow(id)
        } else if !queuedWindowIDs.contains(id) {
            queuedWindowIDs.append(id)
        }
    }

    private func syncExtensionActiveTab() {
        guard let activeWindowID,
              let window = browserWindows.first(where: { $0.id == activeWindowID }) else {
            WebExtensionManager.shared.activeTab = nil
            return
        }
        let activeState = window.activeTab?.browserState
        WebExtensionManager.shared.activeTab = activeState?.isPrivateBrowsing == true ? nil : activeState
    }

    #if canImport(AppKit)
    private func tabWindow(for window: BrowserWindowModel) -> NSWindow? {
        for tab in window.tabs {
            if let nsWindow = tab.browserState.webView?.window {
                return nsWindow
            }
        }
        return nil
    }
    #endif

    private func scheduleCleanup(for tab: BrowserTabModel) {
        #if canImport(AppKit)
        commandDispatchers.removeValue(forKey: tab.id)
        #endif
        pendingTabCleanup[tab.id] = tab

        // onDisappear normally drives teardown. Keep a fallback for tabs whose
        // window is destroyed before SwiftUI can deliver the lifecycle callback.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.finishCleanup(tabID: tab.id)
        }
    }

    func finishCleanup(tabID: String) {
        guard let tab = pendingTabCleanup.removeValue(forKey: tabID) else { return }
        let closingIDs = [tabID, tabID + "_split"]

        tab.browserState.cleanup()
        tab.splitState.cleanup()
        let lingeringStates = WebExtensionManager.shared.allTabs.filter {
            closingIDs.contains($0.tabID)
        }
        for state in lingeringStates {
            state.cleanup()
        }
        TabRegistry.shared.states.removeValue(forKey: tabID)
    }
}

struct BrowserWindowHost: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var windowManager: WindowManager
    let windowID: String
    
    @AppStorage("bgColor") var bgColor: String = "systemBackground"
    @AppStorage("accentColor") var accentColor: String = "systemAccent"

    var body: some View {
        ZStack {
            
            if bgColor != "systemBackground" {
                Color(hex: bgColor)
                    .ignoresSafeArea()
            }
            
            Group {
                if let window = windowManager.window(for: windowID) {
                    BrowserWindowContent(window: window)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onAppear {
                            windowManager.bindOrCreateWindow(for: windowID)
                        }
                }
            }
            .swiftUIPresentationHost(windowID: windowID)
            .background(
                WindowCloseObserver(windowID: windowID, windowManager: windowManager)
            )
            .tint(Color(hex: accentColor) ?? .platformAccent)
            .onAppear {
                windowManager.registerOpenWindow { id in
                    openWindow(value: id)
                }
                if windowManager.activeWindowID == nil {
                    windowManager.activeWindowID = windowID
                }
            }
            .onChange(of: windowManager.browserWindows.contains(where: { $0.id == windowID })) { _, exists in
                if !exists {
                    dismiss()
                }
            }
        }
    }
}


#if canImport(AppKit)
private struct WindowCloseObserver: NSViewRepresentable {
    let windowID: String
    let windowManager: WindowManager

    func makeCoordinator() -> Coordinator {
        Coordinator(windowID: windowID, windowManager: windowManager)
    }

    func makeNSView(context: Context) -> NSView {
        let view = ObservingView(frame: .zero)
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.attach(to: nsView.window)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    final class ObservingView: NSView {
        var onWindowChange: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindowChange?(window)
        }
    }

    final class Coordinator {
        let windowID: String
        let windowManager: WindowManager
        private weak var observedWindow: NSWindow?
        private var closeObserver: NSObjectProtocol?
        private var keyObserver: NSObjectProtocol?

        init(windowID: String, windowManager: WindowManager) {
            self.windowID = windowID
            self.windowManager = windowManager
        }

        func attach(to window: NSWindow?) {
            guard let window, window !== observedWindow else { return }
            stopObserving()
            observedWindow = window
            windowManager.registerWindow(window, for: windowID)
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                MainActor.assumeIsolated {
                    self.windowManager.closeWindow(self.windowID)
                }
            }
            keyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                DispatchQueue.main.async { [weak self, weak window = window] in
                    guard let self, let window, window.isKeyWindow,
                          self.windowManager.window(for: self.windowID) != nil else { return }
                    self.windowManager.activeWindowID = self.windowID
                }
            }
        }

        func stopObserving() {
            if let closeObserver {
                NotificationCenter.default.removeObserver(closeObserver)
            }
            if let keyObserver {
                NotificationCenter.default.removeObserver(keyObserver)
            }
            closeObserver = nil
            keyObserver = nil
            observedWindow = nil
        }

        deinit {
            stopObserving()
        }
    }
}
#else
private struct WindowCloseObserver: View {
    let windowID: String
    let windowManager: WindowManager
    var body: some View { Color.clear }
}
#endif

private struct BrowserWindowContent: View {
    @ObservedObject var window: BrowserWindowModel

    var body: some View {
        let stackedTabs = window.tabs.sorted { lhs, rhs in
            lhs.id != window.activeTabID && rhs.id == window.activeTabID
        }

        ZStack {
            ForEach(stackedTabs) { tab in
                BrowserWindowTabContainer(tab: tab, activeTabID: window.activeTabID)
            }
            if let activeTab = window.activeTab {
                ActiveTabTitleObserver(state: activeTab.browserState)
            }
        }
#if canImport(AppKit)
        .frame(minWidth: 640, minHeight: 480)
#endif
    }
}

private struct ActiveTabTitleObserver: View {
    @ObservedObject var state: BrowserState
    
    var body: some View {
        Color.clear
            .navigationTitle(state.title)
    }
}

private struct BrowserWindowTabContainer: View {
    @ObservedObject var tab: BrowserTabModel
    let activeTabID: String
    @EnvironmentObject private var windowManager: WindowManager

    init(tab: BrowserTabModel, activeTabID: String) {
        self.tab = tab
        self.activeTabID = activeTabID
    }

    var body: some View {
        let isActive = activeTabID == tab.id
        let state = tab.browserState

        Group {
            if tab.hasLoaded && !state.isSleeping {
                ContentView(
                    initialURL: tab.initialURL,
                    pvt: tab.isPrivate,
                    profile: tab.profile,
                    profileIcon: tab.profileIcon,
                    tabID: tab.id,
                    isActiveTab: isActive,
                    restoredState: tab.restoredState,
                    providedState: tab.browserState,
                    providedSplitState: tab.splitState
                )
                .environmentObject(windowManager)
                .opacity(isActive ? 1 : 0)
                .allowsHitTesting(isActive)
                .disabled(!isActive)
                .accessibilityHidden(!isActive)
            } else {
                // Lightweight placeholder — no focusable elements.
                Color.clear
            }
        }
        .task(id: isActive) {
            guard isActive, !tab.hasLoaded else { return }
            await Task.yield()
            guard !Task.isCancelled, activeTabID == tab.id else { return }
            tab.hasLoaded = true
        }
        .onDisappear {
            windowManager.finishCleanup(tabID: tab.id)
        }
    }

}
