import SwiftUI
import WebKit

enum ToolbarItemType: String, Codable, CaseIterable, Identifiable {
    case clock
    case navigation
    case home
    case share
    case reload
    case addressBar
    case search
    case autocomplete
    case autofill
    case extensions
    case saveTo
    case splitView
    case commandPalette
    case findInPage
    case spacer
    case ai
    case restyle
    case more
    case reader
    case mute
    case duplicate
    case zoom
    case rename
    case path
    case newTab
    case closeTab
    case wordCount
    case translate
    case tabs
    case divider
    
    var name: String {
        
        switch self {
        case .clock:
            "Clock"
        case .navigation:
            "Navigation"
        case .home:
            "Home"
        case .share:
            "Share"
        case .reload:
            "Reload"
        case .addressBar:
            "Address Bar"
        case .search:
            "Go"
        case .autocomplete:
            "Autocomplete"
        case .autofill:
            "Autofill"
        case .extensions:
            "Extensions"
        case .saveTo:
            "Save To"
        case .splitView:
            "Split View"
        case .commandPalette:
            "Command Palette"
        case .findInPage:
            "Find in Page"
        case .more:
            "More Menu"
        case .ai:
            "AI Tools"
        case .restyle:
            "Restyle Page"
        case .newTab:
            "New Tab"
        case .closeTab:
            "Close Tab"
        case .wordCount:
            "Word Count"
        default:
            self.rawValue.capitalized
        }
        
    }

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .clock: "clock"
        case .navigation: "chevron.left.chevron.right"
        case .home: "house"
        case .share: "square.and.arrow.up"
        case .reload: "arrow.clockwise"
        case .addressBar: "link"
        case .search: "arrow.turn.down.right"
        case .autocomplete: "character.cursor.ibeam"
        case .autofill: "rectangle.and.pencil.and.ellipsis"
        case .extensions: "puzzlepiece.extension"
        case .saveTo: "star"
        case .splitView: "rectangle.split.2x1"
        case .commandPalette: "text.and.command.macwindow"
        case .findInPage: "doc.text.magnifyingglass"
        case .spacer: "space"
        case .ai: "sparkles"
        case .restyle: "paintpalette"
        case .more: "ellipsis"
        case .reader: "eyeglasses"
        case .mute: "speaker"
        case .duplicate: "plus.square.on.square"
        case .zoom: "plus.magnifyingglass"
        case .rename: "pencil"
        case .path: "point.topleft.down.to.point.bottomright.curvepath"
        case .newTab: "plus.square.on.square"
        case .closeTab: "rectangle.badge.xmark"
        case .wordCount: "text.quote"
        case .translate: "translate"
        case .tabs: "square.on.square"
        case .divider: "square.and.line.vertical.and.square"
        }
    }
}

enum ToolbarSheet: String, Identifiable {
    case commands
    case tabSearch
    case events
    case goTo
    case restyle
    case splitURL
    case rename
    case summary
    case wordCount
    case tabs

    var id: String { rawValue }
}

struct ToolbarItemLabel: View {
    let expanded: Bool
    let title: String
    let systemImage: String

    var body: some View {
        if expanded {
            Label(title, systemImage: systemImage)
        } else {
            Image(systemName: systemImage)
                .font(.title2)
                .frame(width: Layout.toolbarButtonSize, height: Layout.toolbarButtonSize)
        }
    }
}

struct BrowserToolbar: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    
    @ObservedObject var browserState: BrowserState
    @ObservedObject var sidebarStore: SidebarStore
    @ObservedObject var bookmarkStore: BookmarkStore
    @StateObject var toolbarStore = ToolbarStore()
    @Binding var location: URL?
    @Binding var urlInput: String
    @Binding var showTrustInfo: Bool
    @Binding var activeSheet: ToolbarSheet?
    @Binding var summarizing: Bool
    @Binding var splitURL: String
    @ObservedObject var splitState: BrowserState
    let focusAddressOnAppear: Bool
    let isPrivate: Bool
    let profileIcon: String?
    let profileName: String?
    let submitURL: () -> Void
    let scanEvents: () async -> Void
    @Binding var showReader: Bool
    
    @State private var showAddRemoveMenu = false
    
    @State var showEdit = false
    @State var editSection = 0

    @AppStorage("showToolbarDragHandle") private var showDrag = false
    @AppStorage("toolbarLocation") private var toolbarLocation = 0
    @AppStorage("tabMode", store: Config.sharedDefaults) private var tabMode = 0
    
    @EnvironmentObject var windowManager: WindowManager

    private var hasCompactHeight: Bool { verticalSizeClass == .compact }
    
    @Namespace var toolbarNamespace
    @State private var toolbarItemFrames: [UUID: CGRect] = [:]
    @GestureState private var toolbarDrag: DragGesture.Value?

    private var dropTargetID: UUID? {
        guard let toolbarDrag else { return nil }
        return item(at: toolbarDrag.location)
    }

    private func item(at point: CGPoint) -> UUID? {
        toolbarStore.items.first { toolbarItemFrames[$0.id]?.contains(point) == true }?.id
    }

    private func dragSource(at point: CGPoint) -> UUID? {
        guard let id = item(at: point) else { return nil }
        if showDrag, toolbarStore.items.first(where: { $0.id == id })?.item == .addressBar,
           let frame = toolbarItemFrames[id], point.x < frame.maxX - 22 {
            return nil
        }
        return id
    }

    private var automaticDividers: some View {
        let items = toolbarStore.items
        return ZStack(alignment: .topLeading) {
            ForEach(Array(items.indices.dropLast()), id: \.self) { index in
                let leading = items[index]
                let trailing = items[index + 1]
                if leading.item != .spacer, leading.item != .divider,
                   trailing.item != .spacer, trailing.item != .divider,
                   let first = toolbarItemFrames[leading.id],
                   let second = toolbarItemFrames[trailing.id] {
                    Capsule()
                        .fill(Color.primary.opacity(0.22))
                        .frame(width: 1, height: 16)
                        .position(
                            x: (min(first.maxX, second.maxX) + max(first.minX, second.minX)) / 2,
                            y: (first.midY + second.midY) / 2
                        )
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var reorderGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(toolbarNamespace))
            .updating($toolbarDrag) { value, state, _ in
                guard dragSource(at: value.startLocation) != nil else { return }
                state = value
            }
            .onEnded { value in
                guard let sourceID = dragSource(at: value.startLocation),
                      let targetID = item(at: value.location),
                      sourceID != targetID else { return }
                withAnimation {
                    _ = toolbarStore.move(sourceID, toPositionOf: targetID)
                }
            }
    }
    
    // 0 = unified, 1 = individual, 2 = none
    @AppStorage("toolbarBgType") var bg = 0
    @AppStorage("toolbarAutoDividers") var autoDividers = false
    
    var body: some View {
        
        HStack {
#if os(macOS)
            if tabMode == 5 && toolbarLocation == 0 {
                Color.clear
                    .frame(width: 76, height: 1)
                    .accessibilityHidden(true)
            }
#endif
            if !toolbarStore.items.isEmpty {
                GlassEffectContainer {
                    HStack {
                        ForEach(toolbarStore.items) { entry in
                            
                            BrowserToolbarItem(
                                item: entry.item,
                                inactiveItems: inactiveToolbarItems,
                                browserState: browserState,
                                sidebarStore: sidebarStore,
                                bookmarkStore: bookmarkStore,
                                location: $location,
                                urlInput: $urlInput,
                                showTrustInfo: $showTrustInfo,
                                activeSheet: $activeSheet,
                                summarizing: $summarizing,
                                splitURL: $splitURL,
                                splitState: splitState,
                                focusAddressOnAppear: focusAddressOnAppear,
                                isPrivate: isPrivate,
                                profileIcon: profileIcon,
                                profileName: profileName,
                                showReader: $showReader,
                                submitURL: submitURL,
                                scanEvents: scanEvents
                            )
                            .glassEffect(bg == 2 ? .identity : .regular, in: BackgroundShape())
                            .glassEffectUnion(id: bg == 0 ? "toolbar-item" : "toolbar-item-\(entry.item)", namespace: toolbarNamespace)
                            .padding(Layout.controlPadding)
                            .padding(.trailing, entry.item == .addressBar && showDrag ? 22 : 0)
                            .overlay(alignment: .trailing) {
                                if entry.item == .addressBar && showDrag {
                                    Image(systemName: "line.3.horizontal")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .padding(4)
                                        .help("Drag to move the address bar")
                                }
                            }
                            .onGeometryChange(for: CGRect.self) { proxy in
                                proxy.frame(in: .named(toolbarNamespace))
                            } action: { frame in
                                toolbarItemFrames[entry.id] = frame
                            }
                            .onDisappear {
                                toolbarItemFrames.removeValue(forKey: entry.id)
                            }
                            .overlay {
                                if dropTargetID == entry.id {
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(Color.accentColor, lineWidth: 2)
                                        .allowsHitTesting(false)
                                }
                            }
                            .contextMenu {
                                
                                Button("Reload") {
                                    browserState.webView?.reload()
                                }
                                
                                Divider()
                                
                                Button("Copy URL") {
                                    if let url = browserState.webView?.url {
                                        PlatformApplication.copy(url.absoluteString)
                                    }
                                }
                                
                                Divider()
                                
                                Button("Close Other Tabs") {
                                    windowManager.closeOtherTabs(except: browserState.tabID)
                                }
                                
                                Divider()
                                
                                Button {
                                    showEdit = true
                                } label: {
                                    Text("Customize Toolbar...")
                                }
                            }
                            
                        }
                    }
                    .coordinateSpace(name: toolbarNamespace)
                    .contentShape(Rectangle())
                    .simultaneousGesture(reorderGesture)
                }
                .overlay {
                    if autoDividers {
                        automaticDividers
                    }
                }
            } else {
                
                EmptyView()
                    .contextMenu {
                        
                    }
            }

            if browserState.isFindBarVisible && !toolbarStore.contains(.findInPage) {
                FindBarView(state: browserState)
                    .padding(Layout.controlPadding)
            }
        }
        .padding(.top, tabMode == 5 && toolbarLocation == 0 ? 0 : 5)
        
   /*     .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.clear)
                .glassEffect(.regular, in: .rect(cornerRadius: 10))
                .allowsHitTesting(false)
                .padding(.horizontal, 5)
        }
    */
        .popover(
            isPresented: $showEdit,
            attachmentAnchor: .rect(.bounds),
            arrowEdge: toolbarLocation == 0 ? .top : .bottom
        ) {
            customizationPopover
        }
    }

    private var customizationPopover: some View {
        let height: CGFloat = hasCompactHeight ? 320 : 520

        return CustomizationPopover(
            title: "Customize Toolbar",
            footer: editSection == 1 && !toolbarStore.items.isEmpty
                ? "Drag items in the toolbar to reorder them."
                : nil
        ) {
            Picker("Toolbar customization", selection: $editSection) {
                Text("Add").tag(0)
                Text("Remove").tag(1)
                Text("Options").tag(2)
            }
            .labelsHidden()
        } content: {
            switch editSection {
            case 0:
                CustomizationItemList {
                    ForEach(ToolbarItemType.allCases) { item in
                        if item == .spacer || item == .divider || !toolbarStore.contains(item) {
                            CustomizationItemButton(title: item.name, icon: item.systemImage) {
                                withAnimation(.bouncy) {
                                    toolbarStore.add(item)
                                }
                            }
                        }
                    }
                }
            case 1:
                if toolbarStore.items.isEmpty {
                    CustomizationEmptyState(title: "No items to remove", icon: "minus.circle")
                } else {
                    CustomizationItemList {
                        ForEach(toolbarStore.items) { entry in
                            CustomizationItemButton(
                                title: entry.item.name,
                                icon: entry.item.systemImage,
                                removesItem: true
                            ) {
                                withAnimation(.bouncy) {
                                    toolbarStore.remove(id: entry.id)
                                }
                            }
                        }
                    }
                }
            default:
                toolbarCustomizationOptions
            }
        }
        .fittedMenuPopover(minHeight: height, idealHeight: height, maxHeight: height)
    }

    @AppStorage("showNewTabButton") var showNewTabButton: Bool = true
    
    private var toolbarCustomizationOptions: some View {
        ScrollView {
            VStack(spacing: 0) {
                ToolbarSetting(title:"Address Bar Drag Handle") {
                    Toggle("", isOn: $showDrag)
                        .toggleStyle(.switch)
                        .padding(10)
                }
                
                
                ToolbarSetting(title:"Show New Tab Button") {
                    Toggle("", isOn: $showNewTabButton)
                        .toggleStyle(.switch)
                        .padding(10)
                }
                
                ToolbarSetting(title: "Automatic Dividers") {
                    Toggle("", isOn: $autoDividers)
                        .toggleStyle(.switch)
                        .padding(10)
                }
                
                ToolbarSetting(title:"Position") {
                    Picker("", selection: $toolbarLocation) {
                        Text("Top").tag(0)
                        Text("Bottom").tag(1)
                    }
                    .pickerStyle(.menu)
                    .padding(10)
                    .tint(.primary)
                }
                

                ToolbarSetting(title: "Background") {
                    Picker("", selection: $bg) {
                        Text("Unified").tag(0)
                        Text("Individual").tag(1)
                        Text("None").tag(2)
                    }
                    .pickerStyle(.menu)
                    .padding(10)
                    .tint(.primary)
                }
            }
            .padding(16)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var inactiveToolbarItems: [ToolbarItemType] {
        let activeItems = Set(toolbarStore.items.map(\.item))
        return ToolbarItemType.allCases.filter {
            $0 != .clock && !activeItems.contains($0)
        }
    }
    
    struct BrowserToolbarItem: View {
        
        var item: ToolbarItemType
        var inactiveItems: [ToolbarItemType]
        var expandedLabel = false
        
        @ObservedObject var browserState: BrowserState
        @ObservedObject var sidebarStore: SidebarStore
        @ObservedObject var bookmarkStore: BookmarkStore
        
        @Binding var location: URL?
        @Binding var urlInput: String
        @Binding var showTrustInfo: Bool
        @Binding var activeSheet: ToolbarSheet?
        @Binding var summarizing: Bool
        @Binding var splitURL: String
        @ObservedObject var splitState: BrowserState
        let focusAddressOnAppear: Bool
        let isPrivate: Bool
        let profileIcon: String?
        let profileName: String?
        @Binding var showReader: Bool
        
        let submitURL: () -> Void
        let scanEvents: () async -> Void
        
        @State var t = ""
                
        @State var showSuggestions = false
        @AppStorage("toolbarLocation") private var toolbarLocation = 0
        @AppStorage("tabMode", store: Config.sharedDefaults) private var tabMode = 0
        @AppStorage(AutofillPreferences.enabledKey, store: Config.sharedDefaults)
        private var autofillEnabled = true
        
        
        @ViewBuilder private var toolbarContent: some View {
            HStack {
                switch item {
                case .clock:
                    ClockView(timeOnly: true, fontSize: 14)
                        .frame(height: 40)
                        .padding(.horizontal, 7)
                    
                case .navigation:
                    NavigationButtons(location: $location, browserState: browserState, expandedLabel: expandedLabel)
                    
                case .home:
                    HomeToolbarButton(location: $location, urlInput: $urlInput, expandedLabel: expandedLabel)
                    
                case .share:
                    ShareToolbarButton(location: $location, expandedLabel: expandedLabel)
                    
                case .reload:
                    ReloadToolbarButton(browserState: browserState, expandedLabel: expandedLabel)
                    
                case .addressBar:
                    let addressBar = AddressBar(
                        browserState: browserState,
                        location: $location,
                        urlInput: $urlInput,
                        showTrustInfo: $showTrustInfo,
                        focusOnAppear: focusAddressOnAppear,
                        isPrivate: isPrivate,
                        profileIcon: profileIcon,
                        profileName: profileName,
                        submitURL: submitURL
                    )
                    if tabMode == 5 {
                        Tabs(browserState: browserState, compactAddressBar: AnyView(addressBar))
                    } else {
                        addressBar
                    }
                    
                case .search:
                    SearchToolbarButton(location: $location, expandedLabel: expandedLabel, submitURL: submitURL)
                    
                case .autocomplete:
                    Button {
                        guard !urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            showSuggestions = false
                            return
                        }
                        showSuggestions.toggle()
                    } label: {
                        Image(systemName: "character.cursor.ibeam")
                            .font(.title2)
                            .frame(width: Layout.toolbarButtonSize, height: Layout.toolbarButtonSize)
                    }
                    .frame(width: 40, height: 40)
                    .buttonStyle(.plain)
                    .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .onChange(of: urlInput) { _, newValue in
                        if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            showSuggestions = false
                        }
                    }
                    .popover(
                        isPresented: $showSuggestions,
                        attachmentAnchor: .rect(.bounds),
                        arrowEdge: toolbarLocation == 0 ? .top : .bottom
                    ) {
                        AutoFillPopover(searchTerm: $urlInput)
                            .roomyToolbarPopover()
                    }
                    
                case .autofill:
                    Button {
                        autofillEnabled.toggle()
                        if !autofillEnabled {
                            AutofillPopoverManager.shared.hide()
                        }
                    } label: {
                            ToolbarItemLabel(expanded: expandedLabel, title: item.name, systemImage: item.systemImage)
                            .foregroundStyle(autofillEnabled ? Color.primary : Color.secondary)
                    }
                    .frame(width: 40, height: 40)
                    .buttonStyle(.plain)
                    .background(AutofillToolbarPopoverAnchor())
                    .help(autofillEnabled ? "Turn Off Autofill" : "Turn On Autofill")
                    .accessibilityLabel("Autofill")
                    .accessibilityValue(autofillEnabled ? "On" : "Off")
                    .disabled(location == nil)
                    
                case .extensions:
                    ExtensionsToolbarButton(browserState: browserState, location: $location)
                    
                case .saveTo:
                    SaveToToolbarButton(location: $location, sidebarStore: sidebarStore, bookmarkStore: bookmarkStore, browserState: browserState, expandedLabel: expandedLabel)
                    
                case .splitView:
                    SplitViewToolbarButton(
                        splitURL: $splitURL,
                        splitState: splitState,
                        browserState: browserState,
                        expandedLabel: expandedLabel,
                        presentURLSheet: { activeSheet = .splitURL }
                    )
                        .disabled(location == nil)
                    
                case .reader:
                    Button {
                        showReader.toggle()
                    } label: {
                        ToolbarItemLabel(expanded: expandedLabel, title: item.name, systemImage: item.systemImage)
                            .padding()
                    }
                    .buttonStyle(.plain)
                    .disabled(location == nil)
                    .frame(width: 40, height: 40)
                    
                case .spacer:
                    Color.clear
                        .frame(
                            minWidth: Layout.toolbarButtonSize,
                            maxWidth: Layout.toolbarButtonSize * 2
                        )
                        .frame(height: Layout.toolbarButtonSize)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Toolbar Spacer")
                    
                case .more:
                    MoreMenuToolbar(items: inactiveItems) { inactiveItem in
                        AnyView(
                            BrowserToolbarItem(
                                item: inactiveItem,
                                inactiveItems: [],
                                expandedLabel: true,
                                browserState: browserState,
                                sidebarStore: sidebarStore,
                                bookmarkStore: bookmarkStore,
                                location: $location,
                                urlInput: $urlInput,
                                showTrustInfo: $showTrustInfo,
                                activeSheet: $activeSheet,
                                summarizing: $summarizing,
                                splitURL: $splitURL,
                                splitState: splitState,
                                focusAddressOnAppear: focusAddressOnAppear,
                                isPrivate: isPrivate,
                                profileIcon: profileIcon,
                                profileName: profileName,
                                showReader: $showReader,
                                submitURL: submitURL,
                                scanEvents: scanEvents
                            )
                        )
                    }
                case .commandPalette:
                    CommandPaletteToolbarButton(expandedLabel: expandedLabel) { activeSheet = .commands }
                    
                case .findInPage:
                    FindInPageToolbarButton(browserState: browserState, expandedLabel: expandedLabel)
                    
                case .ai:
                    AIMenuToolbar(browserState: browserState, location: $location, expandedLabel: expandedLabel, summarizing: $summarizing, presentSummarySheet: { activeSheet = .summary }, scanEvents: scanEvents
                    )
                case .restyle:
                    RestyleToolbarButton(expandedLabel: expandedLabel) { activeSheet = .restyle }
                        .disabled(location == nil)
                case .mute:
                    MuteToolbar(location: $location, browserState: browserState, expandedLabel: expandedLabel)
                case .duplicate:
                    DuplicateToolbarButton(location: $location, expandedLabel: expandedLabel)
                case .rename:
                    RenameToolbar(location: $location, presentRenameSheet:  { activeSheet = .rename }, expandedLabel:expandedLabel)
                case .zoom:
                    ZoomToolbar(location: $location, browserState: browserState, expandedLabel: expandedLabel)
                case .path:
                    TrailToolbarButton(browserState: browserState, expandedLabel: expandedLabel)
                case .newTab:
                    NewTabToolbarButton(expandedLabel: expandedLabel)
                case .closeTab:
                    CloseToolbarButton(browserState: browserState, expandedLabel:expandedLabel)
                case .wordCount:
                    WordCountToolbarButton(expandedLabel: expandedLabel, present: {
                        activeSheet = .wordCount
                    })
                    .disabled(location == nil)
                case .translate:
                    TranslateToolbar(browserState: browserState)
                        .disabled(location == nil)
                case .tabs:
                    TabsToolbarButton(expandedLabel: expandedLabel)
                case .divider:
                    ToolbarDivider()
                }
            }
        }

        var body: some View {
            if expandedLabel {
                toolbarContent
            } else {
                toolbarContent
           //     .glassEffect(toolbarBackgrounds && item != .spacer ? .regular.interactive() : .identity)
            }
        }
        
        
    }
}


struct ToolbarSetting<TrailingContent: View>: View {
    
    var title: String
    @ViewBuilder let trailing: () -> TrailingContent

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            trailing()
        }
    }
    
}
