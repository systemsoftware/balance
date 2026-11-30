import SwiftUI
import WebKit
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Category Definitions
struct CategoryDef: Equatable {
    let id: String
    let name: String
    let icon: String
    let color: Color
    var description: String
}

let catBrowsing = CategoryDef(
    id: "browsing",
    name: "Browsing",
    icon: "globe",
    color: .blue,
    description: "Manage core browsing behavior like search, homepage, and page handling."
)

let catSidebar = CategoryDef(
    id: "sidebar",
    name: "Sidebar",
    icon: "sidebar.left",
    color: .indigo,
    description: "Customize how sidebars behaves, including width and visibility."
)

let catAI = CategoryDef(
    id: "ai",
    name: "AI",
    icon: "sparkles",
    color: .purple,
    description: "Configures local AI behavior for features like page summarization and chat."
)

let catAutofill = CategoryDef(
    id: "autofill",
    name: "Autofill",
    icon: "rectangle.and.pencil.and.ellipsis",
    color: .orange,
    description: "Add and manage autofill data such as names, passwords, and other information."
)


let catPalette = CategoryDef(
    id: "palette",
    name: "Palette",
    icon: "magnifyingglass",
    color: .teal,
    description: "Drag to reorder or turn off sections you don’t need."
)

let catBookmarks = CategoryDef(
    id: "bookmarks",
    name: "Bookmarks",
    icon: "bookmark",
    color: .yellow,
    description: "Manage what sites are bookmarked and how bookmarks are displayed."
)

let catPrivacy = CategoryDef(
    id: "privacy",
    name: "Privacy",
    icon: "lock.shield",
    color: .green,
    description: "Manage data retention, tracking preferences, and local browsing privacy options."
)

let catHistory = CategoryDef(id: "history", name: "History", icon: "clock", color: .gray, description: "Manage your browsing history and related settings.")

let catAdvanced = CategoryDef(
    id: "advanced",
    name: "Advanced",
    icon: "wrench.and.screwdriver",
    color: .red,
    description: "Developer and system-level settings for deeper customization and debugging tools."
)

let catProfiles = CategoryDef(
    id:"profiles",
    name:"Profiles",
    icon:"person",
    color: .pink,
    description: "Manage and switch between different browsing profiles."
)

let catSync = CategoryDef(
    id:"sync",
    name:"iCloud",
    icon:"icloud",
    color: .blue,
    description: "Manage what data is synced across devices via iCloud."
)

let catLearnMore = CategoryDef(
    id:"learnmore",
    name:"Learn More",
    icon:"info.circle",
    color: .white,
    description: "Learn Balance's features and how to get started."
)

let catContetBlocker = CategoryDef(
    id:"ContentBlocker",
    name:"Content Blockers",
    icon:"hand.raised",
    color: .red,
    description: "Add WebKit content blocker rules to block ads, trackers, and other unwanted content."
)

let catExt = CategoryDef(
    id:"ext",
    name:"Extensions",
    icon:"puzzlepiece.extension",
    color: .cyan,
    description: "Extend browser functionality with Chrome-compatible extensions and custom Userscripts. Note: Some extensions may not work as expected due to platform limitations."
)

let catAppearance = CategoryDef(
    id:"appearance",
    name:"Appearance",
    icon:"paintbrush",
    color: .purple,
    description: "Customize how Balance looks."
    )


let categoryDefs: [CategoryDef] = [
    catBrowsing, catAppearance, catSidebar, catAI, catAutofill, catSync, catPalette, catBookmarks, catProfiles, catPrivacy, catHistory, catContetBlocker, catExt, catAdvanced, catLearnMore
]

let Settings: [Setting] = {
    var s: [Setting] = [
        Setting(
            name: "Browsing History",
            icon: "clock",
            category: catHistory,
            type: "toggle",
            appStorageKey: "recordHistory",
            defaultValueBool: true
        ),
      
        Setting(
            name: "Download History",
            icon: "arrow.down.circle",
            category: catHistory,
            type: "toggle",
            appStorageKey: "recordDownloadHistory",
            defaultValueBool: true
        ),
        
        Setting(
            name: "Handoff",
            icon: "hand.point.up.left.and.text.fill",
            category: catSync,
            type: "toggle",
            appStorageKey: "enableHandoff",
            defaultValueBool: true
        ),
        Setting(
            name: "History (Restart Required)",
            icon: "icloud",
            category: catSync,
            type: "toggle",
            appStorageKey: "syncHistory",
            defaultValueBool: false
        ),
        Setting(name: "Bookmarks", icon: "bookmark", category: catSync, type: "toggle", appStorageKey: SyncOptions.bookmarks, defaultValueBool: true),
        Setting(name: "Pins", icon: "pin", category: catSync, type: "toggle", appStorageKey: SyncOptions.pins, defaultValueBool: true),
        Setting(name: "Chats", icon: "bubble.left.and.bubble.right", category: catSync, type: "toggle", appStorageKey: SyncOptions.chats, defaultValueBool: true),
        Setting(name: "Notes", icon: "note.text", category: catSync, type: "toggle", appStorageKey: SyncOptions.notes, defaultValueBool: true),
        Setting(name: "RSS Feeds", icon: "antenna.radiowaves.left.and.right", category: catSync, type: "toggle", appStorageKey: SyncOptions.rssFeeds, defaultValueBool: true),
        Setting(name: "Sidebar", icon: "sidebar.left", category: catSync, type: "toggle", appStorageKey: SyncOptions.sidebar, defaultValueBool: true),
        Setting(name: "Toolbar", icon: "square.topthird.inset.filled", category: catSync, type: "toggle", appStorageKey: SyncOptions.toolbar, defaultValueBool: true),
        Setting(name: "Profiles", icon: "person.crop.circle", category: catSync, type: "toggle", appStorageKey: SyncOptions.profiles, defaultValueBool: true),
        Setting(name: "Settings and Preferences", icon: "gearshape", category: catSync, type: "toggle", appStorageKey: SyncOptions.settings, defaultValueBool: true),
        Setting(name: "Inventory", icon: "shippingbox", category: catSync, type: "toggle", appStorageKey: SyncOptions.inventory, defaultValueBool: true),
        Setting(name: "Autofill (Restart Required)", icon: "rectangle.and.pencil.and.ellipsis", category: catSync, type: "toggle", appStorageKey: SyncOptions.autofill, defaultValueBool: true),
        Setting(name: "Search Engines (Restart Required)", icon: "magnifyingglass", category: catSync, type: "toggle", appStorageKey: SyncOptions.engines, defaultValueBool: true),
        Setting(name: "Forget-on-Close Rules (Restart Required)", icon: "hand.raised", category: catSync, type: "toggle", appStorageKey: SyncOptions.forgetOnClose, defaultValueBool: true),
        Setting(name: "Previously Synced Downloads Metadata", icon: "arrow.down.circle", category: catSync, type: "legacyDownloadDelete", appStorageKey: "deleteLegacyDownloads"),
        Setting(
            name: "Search Engine",
            icon: "magnifyingglass",
            category: catBrowsing,
            type: "dropdownString",
            appStorageKey: "searchURL",
            defaultValueString: "https://google.com/search?q=",
            dropdownOptions: .staticTaggedOptions([
                "https://google.com/search?q=": "Google",
                "https://www.bing.com/search?q=": "Bing",
                "https://duckduckgo.com/?q=": "DuckDuckGo",
                "https://www.perplexity.ai/search/new?q=": "Perplexity",
                "https://en.wikipedia.org/wiki/": "Wikipedia",
                "https://search.yahoo.com/search?p=": "Yahoo",
                "https://chatgpt.com/?q=":"ChatGPT"
            ])
        ),
        Setting(
            name: "Autocomplete Engine",
            icon: "text.cursor",
            category: catAdvanced,
            type: "text",
            appStorageKey: "autofillEngine",
            defaultValueString: "",
        ),
        Setting(
            name: "Show Autocomplete When Typing",
            icon: "text.cursor",
            category: catBrowsing,
            type: "toggle",
            appStorageKey: "showAddressBarAutofill",
            defaultValueBool: true
        ),
        Setting(
            name: "Homepage",
            icon: "house",
            category: catBrowsing,
            type: "text",
            appStorageKey: "homepage",
            defaultValueString: "balance://home"
        ),
        
        Setting(
            name: "Expose Bookmarks to Homepage",
            icon: "house.and.flag",
            category: catBrowsing,
            type: "toggle",
            appStorageKey: "exposeBookmarksToHomepage",
            defaultValueBool: false
        ),
        Setting(
            name: "Tabs",
            icon: "square.on.square",
            category: catAppearance,
            type: "dropdown",
            appStorageKey: "tabMode",
            defaultValueInt: 0,
            dropdownOptions: .staticOptions([0: "Top", 1: "Slide Over", 2: "Vertical", 3:"Hidden", 4: "Bottom", 5: "Compact", 6:"Compact Vertical"])
        ),
        Setting(
            name: "Toolbar Position",
            icon: "rectangle.grid.1x2.fill",
            category: catAppearance,
            type: "dropdown",
            appStorageKey: "toolbarLocation",
            syncGroup: SyncOptions.toolbar,
            defaultValueInt: 0,
            dropdownOptions: .staticOptions([0: "Top", 1: "Bottom"])
        ),
        Setting(
            name: "Spaces",
            icon: "rectangle.on.rectangle.angled",
            category: catBrowsing,
            type: "toggle",
            appStorageKey: "showSpaces",
            defaultValueBool: true,
        ),
        Setting(
            name: "Vertical Tabs Width",
            icon: "arrow.left.and.right",
            category: catSidebar,
            type: "slider",
            appStorageKey: "leftSidebarWidth",
            syncGroup: SyncOptions.sidebar,
            sliderMax: 600,
            sliderMin: 100,
            defaultValueInt: 200
        ),
        Setting(
            name: "Apps Sidebar Background",
            icon: "sidebar.right",
            category: catAppearance,
            type: "dropdown",
            appStorageKey: "sidebarBackgroundType",
            syncGroup: SyncOptions.sidebar,
            defaultValueInt: 1,
            dropdownOptions: .staticOptions([0: "None", 1:"Unified", 2: "Individual"])
        ),
        Setting(
            name: "Background Shape",
            icon: "square.on.circle",
            category: catAppearance,
            type: "dropdown",
            appStorageKey: "backgroundShape",
            defaultValueInt: 1,
            dropdownOptions: .staticOptions([0: "Capsule", 1:"Rounded Rect"])
        ),
        Setting(
            name: "Tabs Background",
            icon: "rectangle.grid.1x2",
            category: catAppearance,
            type: "toggle",
            appStorageKey: "tabBackground",
            defaultValueBool: true,
        ),
        Setting(
            name: "Toolbar Background",
            icon: "hammer.circle",
            category: catAppearance,
            type: "toggle",
            appStorageKey: "toolbarBackgrounds",
            syncGroup: SyncOptions.toolbar,
            defaultValueBool: true,
        ),
        Setting(
            name: "Show New Tab Button",
            icon: "plus.rectangle.on.rectangle",
            category: catAppearance,
            type: "toggle",
            appStorageKey: "showNewTabButton",
            defaultValueBool: true,
        ),
        Setting(
            name: "Right Sidebar Width",
            icon: "arrow.left.and.right",
            category: catSidebar,
            type: "slider",
            appStorageKey: "sidebarWidth",
            syncGroup: SyncOptions.sidebar,
            sliderMax: 600,
            sliderMin: 100,
            defaultValueInt: 345
        ),
        Setting(
            name: "Temperature",
            icon: "thermometer",
            category: catAI,
            type: "doubleSlider",
            appStorageKey: "temp",
            sliderMax: 1,
            sliderMin: 0,
            defaultValueDouble: 0.7
        ),
        Setting(
            name: "Max Tokens",
            icon: "number",
            category: catAI,
            type: "slider",
            appStorageKey: "maxTokens",
            sliderMax: 1000,
            sliderMin: 10,
            defaultValueInt: 1000
        ),
        Setting(
            name: "Page Character Cutoff",
            icon: "scissors",
            category: catAI,
            type: "slider",
            appStorageKey: "pageCutoff",
            sliderMax: 15000,
            sliderMin: 0,
            defaultValueInt: 12000
        ),
        Setting(
            name: "Instructions",
            icon: "text.quote",
            category: catAI,
            type: "text",
            appStorageKey: "instructions"
        ),
        Setting(
            name: "Bookmark Bar",
            icon: "inset.filled.topthird.rectangle",
            category: catBookmarks,
            type: "dropdown",
            appStorageKey: "bookmarkBar",
            defaultValueInt: 0,
            dropdownOptions: .staticOptions(Dictionary(uniqueKeysWithValues: BookmarkBarMode.allCases.map { ($0.rawValue, $0.name) }))
        ),
        Setting(
            name: "Bookmark Bar Location",
            icon: "inset.filled.tophalf.bottomhalf.rectangle",
            category: catBookmarks,
            type: "dropdown",
            appStorageKey: "bookmarkbarLocation",
            defaultValueInt: 0,
            dropdownOptions: .staticOptions([0:"Top", 1:"Bottom"])
        ),
        Setting(
            name: "Clear Browsing History On Close",
            icon: "clock.badge.xmark",
            category: catHistory,
            type: "toggle",
            appStorageKey: "clearHistoryOnClose",
            defaultValueBool: false
        ),
        Setting(
            name: "Clear Download History On Close",
            icon: "arrow.down.circle.badge.xmark",
            category: catHistory,
            type: "toggle",
            appStorageKey: "clearDownloadHistoryOnClose",
            defaultValueBool: true
        ),
        Setting(
            name: "Clear Cache On Close",
            icon: "trash.circle",
            category: catPrivacy,
            type: "toggle",
            appStorageKey: "clearCacheOnClose",
            defaultValueBool: false
        ),
        Setting(
            name: "Clear Cookies On Close",
            icon: "xmark.bin",
            category: catPrivacy,
            type: "toggle",
            appStorageKey: "clearCookiesOnClose",
            defaultValueBool: false
        ),
        Setting(
            name: "User Agent",
            icon: "person.crop.rectangle",
            category: catAdvanced,
            type: "text",
            appStorageKey: "userAgent"
        ),
        Setting(
            name: "Preserve On Close",
            icon: "archivebox",
            category: catBrowsing,
            type: "toggle",
            appStorageKey: "preserveOnClose",
            defaultValueBool: true
        ),
        Setting(
            name: "Use PDFKit",
            icon: "doc.text",
            category: catAdvanced,
            type: "toggle",
            appStorageKey: "usePDFKit",
            defaultValueBool: true
        ),
        
        Setting(
            name: "Render Markdown",
            icon: "richtext.page",
            category: catAdvanced,
            type: "toggle",
            appStorageKey: "renderMd",
            defaultValueBool: true
        ),
        Setting(
            name: "Render JSON",
            icon: "ellipsis.curlybraces",
            category: catAdvanced,
            type: "toggle",
            appStorageKey: "renderJSON",
            defaultValueBool: true
        ),
        Setting(
            name: "Default Page Zoom (%)",
            icon: "magnifyingglass.circle",
            category: catBrowsing,
            type: "slider",
            appStorageKey: "defaultPageZoom",
            sliderMax: 200,
            sliderMin: 50,
            defaultValueInt: 100
        ),
        Setting(
            name: "HTTPS Only",
            icon: "lock",
            category: catPrivacy,
            type: "toggle",
            appStorageKey: "httpsOnly",
            defaultValueBool: false
        ),
        Setting(
            name: "Global Privacy Control",
            icon: "hand.raised",
            category: catPrivacy,
            type: "toggle",
            appStorageKey: "globalPrivacyControl",
            defaultValueBool: false
        ),
        Setting(
            name: "Open Links in Background",
            icon: "arrow.up.right.square",
            category: catBrowsing,
            type: "toggle",
            appStorageKey: "openLinksInBackground",
            defaultValueBool: false
        ),
        
        
        Setting(name: "Show Download Button", icon: "arrow.down.circle", category: catBrowsing, type: "toggle", appStorageKey: "showDownloadButton", defaultValueBool: true),
        
        
        Setting(
            name:"Manage Permissions",
            icon:"lock.shield",
            category: catPrivacy,
            type:"button",
            appStorageKey:"",
            buttonText: "Open",
            action: {
                createNewTab(with: URL(string:"balance://permissions"))
            }
        ),
        Setting(
            name:"Manage Web Data",
            icon:"internaldrive",
            category: catPrivacy,
            type:"button",
            appStorageKey:"",
            buttonText: "Open",
            action: {
                createNewTab(with: URL(string:"balance://data"))
            }
        ),
        Setting(
            name: "App Store",
            icon: "app.badge",
            category: catLearnMore,
            type: "button",
            appStorageKey: "",
            buttonText: "Open",
            action: {
                createNewTab(with:URL(string:"https://apps.apple.com/us/app/balance-browser/id6789459733"))
            }
        ),
        Setting(
            name: "Feature Guide",
            icon: "text.page",
            category: catLearnMore,
            type: "button",
            appStorageKey: "",
            buttonText: "Open",
            action: {
                createNewTab(with:URL(string:"https://github.com/systemsoftware/balance/blob/main/FEATURES.md"))
            }
        ),
        Setting(
            name: "LICENSE",
            icon: "lock.document",
            category: catLearnMore,
            type: "button",
            appStorageKey: "",
            buttonText: "Open",
            action: {
                if let fileURL = Bundle.main.url(forResource: "LICENSE", withExtension: "") {
                        createNewTab(with:fileURL)
                } else {
                    print("File not found in bundle.")
                }
            }
        ),
        Setting(
            name: "Credits",
            icon: "doc.text.fill",
            category: catLearnMore,
            type: "button",
            appStorageKey: "",
            buttonText: "Open",
            action: {
                if let fileURL = Bundle.main.url(forResource: "CREDITS", withExtension: "md") {
                        createNewTab(with:fileURL)
                } else {
                    print("File not found in bundle.")
                }
            }
        ),
        Setting(
            name: "GitHub",
            icon: "curlybraces",
            category: catLearnMore,
            type: "button",
            appStorageKey: "",
            buttonText: "Open",
            action: {
                createNewTab(with:URL(string:"https://github.com/systemsoftware/balance"))
            }
        ),
        Setting(
            name: "Use Favicons",
            icon: "network",
            category: catAdvanced,
            type: "toggle",
            appStorageKey: "loadImages",
            defaultValueBool: true
        ),
        Setting(
            name: "Developer Mode",
            icon: "chevron.left.forwardslash.chevron.right",
            category: catAdvanced,
            type: "toggle",
            appStorageKey: "developerMode",
            defaultValueBool: false
        ),
    ]

    #if os(macOS)
    s.append(
        Setting(
            name: "Apps Sidebar",
            icon: "sidebar.right",
            category: catSidebar,
            type: "toggle",
            appStorageKey: "showSidebar",
            syncGroup: SyncOptions.sidebar,
            defaultValueBool: true
        ))
    s.append(
        Setting(
            name: "Theme",
            icon: "paintbrush.pointed",
            category: catAppearance,
            type: "dropdownString",
            appStorageKey: "themePreference",
            defaultValueString: "system",
            dropdownOptions: .staticTaggedOptions([
                "system": "System",
                "light": "Light",
                "match": "Page",
                "dark": "Dark"
            ])
        ),
    )
    s.append(Setting(
        name: "Open App Data",
        icon: "folder",
        category: catAdvanced,
        type: "button",
        appStorageKey: "",
        buttonText: "Open",
        action: {
            if let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
                PlatformApplication.open(url)
            }
        }
    ))
    #endif

    
    s.append(Setting(
        name:"Manage",
        category: catBookmarks,
        type:"header",
        appStorageKey:"",
    ))
    
    s.append(Setting(
        name:"Manage",
        category: catProfiles,
        type:"header",
        appStorageKey:"",
    ))
    
    s.append(Setting(
        name:"Engine Shortcuts",
        category: catBrowsing,
        type:"header",
        appStorageKey:"",
    ))
    
    return s
}()

struct Setting: Identifiable {
    var id: String { appStorageKey.isEmpty ? "header-\(name)" : appStorageKey }
    var name: String
    var icon: String = "gearshape"
    var category: CategoryDef
    var type: String // "slider", "toggle", "text"
    var appStorageKey: String
    var syncGroup: String = SyncOptions.settings
    var sliderMax: Int?
    var sliderMin: Int?
    var defaultValueInt: Int?
    var defaultValueString: String?
    var defaultValueBool: Bool?
    var defaultValueDouble: Double?
    var dropdownOptions: DropdownOptionsSource?
    var buttonText: String?
    var action: (() -> Void)?
    var advanced: Bool = false
    var hidden: Bool = false
}

enum DropdownOptionsSource {
    case staticOptions([Int: String])
    case staticTaggedOptions([String: String])
}


// MARK: - Header (legacy, kept for any external usage)
struct Header: View {
    var text = ""
    var body: some View {
        Text(text)
            .font(.title2)
            .padding(0)
    }
}

// MARK: - Slider Component (Int)
struct SliderIntRow: View {
    let setting: Setting
    @AppStorage var value: Int

    init(setting: Setting) {
        self.setting = setting
        self._value = AppStorage(wrappedValue: setting.defaultValueInt ?? 0, setting.appStorageKey, store: Config.sharedDefaults)
    }

    var body: some View {
        HStack {
            Slider(value: Binding(
                get: { Double(value) },
                set: { value = Int($0) }
            ), in: Double(setting.sliderMin ?? 0)...Double(setting.sliderMax ?? 100))
            Text("\(value)").monospacedDigit().frame(width: 40)
        }
    }
}

// MARK: - Dropdown Component (Enum/Int)
struct DropdownRow: View {
    let setting: Setting
    @AppStorage var selectedValue: Int

    init(setting: Setting) {
        self.setting = setting
        let defaultVal = setting.defaultValueInt ?? 0
        self._selectedValue = AppStorage(
            wrappedValue: defaultVal,
            setting.appStorageKey,
            store: Config.sharedDefaults
        )
    }

    var options: [String: String] {
        switch setting.dropdownOptions {
        case .staticOptions(let options):
            return Dictionary(uniqueKeysWithValues: options.map { (String($0.key), $0.value) })
        case .none:
            return [:]
        case .staticTaggedOptions(let options):
            return options
        }
    }

    var body: some View {
        Picker(setting.name, selection: $selectedValue) {
            ForEach(options.keys.sorted(), id: \.self) { key in
                if let keyInt = Int(key) {
                    Text(options[key]!).tag(keyInt)
                } else {
                    Text(options[key]!).tag(key)
                }
            }
        }
        .pickerStyle(.menu)
        .tint(.primary)
        .labelsHidden()
        .buttonStyle(.bordered)
    }
}

// MARK: - Dropdown Component (String)
struct DropdownStringRow: View {
    let setting: Setting
    @AppStorage var selectedValue: String

    init(setting: Setting) {
        self.setting = setting
        let defaultVal = setting.defaultValueString ?? ""
        self._selectedValue = AppStorage(
            wrappedValue: defaultVal,
            setting.appStorageKey,
            store: Config.sharedDefaults
        )
    }

    var options: [String: String] {
        switch setting.dropdownOptions {
        case .staticTaggedOptions(let options):
            return options
        default:
            return [:]
        }
    }

    var body: some View {
        Picker(setting.name, selection: $selectedValue) {
            ForEach(options.keys.sorted(), id: \.self) { key in
                Text(options[key]!).tag(key)
            }
        }
        .pickerStyle(.menu)
        .tint(.primary)
        .labelsHidden()
        .buttonStyle(.bordered)
    }
}

// MARK: - Slider Component (Double)
struct SliderDoubleRow: View {
    let setting: Setting
    @AppStorage var value: Double

    init(setting: Setting) {
        self.setting = setting
        self._value = AppStorage(
            wrappedValue: setting.defaultValueDouble ?? 0.0,
            setting.appStorageKey,
            store: Config.sharedDefaults
        )
    }

    var body: some View {
        HStack {
            Slider(value: $value, in: Double(setting.sliderMin ?? 0)...Double(setting.sliderMax ?? 1))
            Text(String(format: "%.2f", value))
                .monospacedDigit()
                .frame(width: 45)
        }
    }
}

// MARK: - Toggle Component (Bool)
struct ToggleRow: View {
    let setting: Setting
    @AppStorage var isEnabled: Bool
    @AppStorage("accentColor") private var accentHex = "systemAccent"

    init(setting: Setting) {
        self.setting = setting
        self._isEnabled = AppStorage(
            wrappedValue: setting.defaultValueBool ?? false,
            setting.appStorageKey,
            store: Config.sharedDefaults
        )
    }

    var body: some View {
        Toggle(setting.name, isOn: $isEnabled)
            .toggleStyle(.switch)
            .tint(Color(hex: accentHex) ?? .accentColor)
            .labelsHidden()
            .onChange(of: isEnabled) { _, enabled in
                guard setting.appStorageKey == "exposeBookmarksToHomepage" else { return }
                guard enabled else {
                    Config.defaults.removeObject(forKey: "approvedBookmarkHomepage")
                    return
                }
                guard let homepage = Config.defaults.string(forKey: "homepage"),
                      let url = URL(string: homepage),
                      url.scheme?.lowercased() == "https", url.host != nil else {
                    isEnabled = false
                    return
                }
                Config.defaults.set(homepage, forKey: "approvedBookmarkHomepage")
            }
            .onAppear {
                guard setting.appStorageKey == "exposeBookmarksToHomepage", isEnabled else { return }
                if Config.defaults.string(forKey: "approvedBookmarkHomepage") != Config.defaults.string(forKey: "homepage") {
                    isEnabled = false
                }
            }
            .help(setting.appStorageKey == "exposeBookmarksToHomepage"
                  ? "Allow the configured HTTPS homepage to read bookmarks in non-private tabs. Changing the homepage turns this off."
                  : setting.appStorageKey == "syncHistory"
                  ? "Takes effect after restarting Balance. To remove previously synced history, use Clear All in History."
                  : setting.name.contains("Restart Required")
                    ? "Takes effect after restarting Balance. Existing iCloud data is kept when sync is turned off."
                    : "Existing iCloud data is kept when sync is turned off.")
    }
}

// MARK: - TextField Component (String)
struct TextFieldRow: View {
    let setting: Setting
    @AppStorage var textValue: String

    init(setting: Setting) {
        self.setting = setting
        self._textValue = AppStorage(wrappedValue: setting.defaultValueString ?? "", setting.appStorageKey, store: Config.sharedDefaults)
    }

    var body: some View {
        TextField("Enter \(setting.name)", text: $textValue)
            .textFieldStyle(.roundedBorder)
            .onChange(of: textValue) { _, _ in
                guard setting.appStorageKey == "homepage" else { return }
                Config.defaults.set(false, forKey: "exposeBookmarksToHomepage")
                Config.defaults.removeObject(forKey: "approvedBookmarkHomepage")
            }
    }
}

// MARK: - Button Component
struct ButtonRow: View {
    let setting: Setting

    init(setting: Setting) {
        self.setting = setting
    }

    var body: some View {
        Button {
            setting.action?()
        } label: {
            Text(setting.buttonText ?? setting.name)
        }
        .buttonStyle(.bordered)
    }
}


// MARK: - Inline Setting Control (right-aligned)
struct InlineSettingControl: View {
    let setting: Setting

    var body: some View {
        switch setting.type {
        case "toggle":
            ToggleRow(setting: setting)
        case "dropdown":
            DropdownRow(setting: setting)
        case "dropdownString":
            DropdownStringRow(setting: setting)
        case "button":
            ButtonRow(setting: setting)
        case "legacyDownloadDelete":
            LegacyDownloadsDeleteButton()
        default:
            EmptyView()
        }
    }
}

// MARK: - Block Setting Control (full-width beneath label)
struct BlockSettingControl: View {
    let setting: Setting

    var body: some View {
        switch setting.type {
        case "slider":
            SliderIntRow(setting: setting)
        case "doubleSlider":
            SliderDoubleRow(setting: setting)
        case "text":
            TextFieldRow(setting: setting)
        default:
            EmptyView()
        }
    }
}

private func isInlineSetting(_ type: String) -> Bool {
    ["toggle", "dropdown", "dropdownString", "button", "legacyDownloadDelete"].contains(type)
}

// MARK: - Settings Card Row
struct SettingsCardRow: View {
    let setting: Setting
    let icon: String
    let accentColor: Color
    

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                // Icon badge
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(accentColor.opacity(0.15))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accentColor)
                }

                Text(setting.name)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.primary)

                Spacer()

                if isInlineSetting(setting.type) {
                    InlineSettingControl(setting: setting)
                        .controlSize(.small)
                    if setting.category.id == catSync.id && setting.type == "toggle"
                        && setting.appStorageKey != "enableHandoff" {
                        SyncDeleteButton(setting: setting)
                    }
                }
            }

            if !isInlineSetting(setting.type) {
                BlockSettingControl(setting: setting)
                    .padding(.leading, 38)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isHovered
                      ? Color.platformControlBackground.opacity(0.8)
                      : Color.platformControlBackground.opacity(0))
        )
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.15), value: isHovered)
    }
}

private struct LegacyDownloadsDeleteButton: View {
    @State private var showingConfirmation = false
    @State private var deletionRequested = false

    var body: some View {
        Button("Delete from iCloud") { showingConfirmation = true }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
            .confirmationDialog("Delete old downloads metadata from iCloud?", isPresented: $showingConfirmation) {
                Button("Delete from iCloud", role: .destructive) {
                    CloudPreferences.shared.deleteLegacyDownloadsCloudData()
                    deletionRequested = true
                }
            } message: {
                Text("The local downloads list stays on this device. Downloads metadata will no longer sync.")
            }
            .help(deletionRequested ? "Deletion requested" : "Remove downloads metadata uploaded by older versions")
    }
}

private struct SyncDeleteButton: View {
    let setting: Setting
    @State private var showingConfirmation = false
    @State private var status: String?
    @State private var deleting = false

    var body: some View {
        Button { showingConfirmation = true }
            label: {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
            .disabled(deleting)
            .help("Delete this type's iCloud data; keep local data")
            .confirmationDialog(
                "Delete \(setting.name.replacingOccurrences(of: " (Restart Required)", with: "")) from iCloud?",
                isPresented: $showingConfirmation
            ) {
                Button("Delete from iCloud", role: .destructive) { deleteCloudData() }
            } message: {
                Text("Local data will stay on this device. Sync for this type will turn off. Other devices still syncing it may upload their copies again.")
            }
            .overlay(alignment: .bottomTrailing) {
                if let status {
                    Text(status)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .offset(y: 18)
                }
            }
    }

    private func deleteCloudData() {
        let key = setting.appStorageKey
        Config.defaults.set(false, forKey: key)
        if SyncOptions.preferenceKeys.contains(key) {
            CloudPreferences.shared.deleteCloudData(group: key)
            status = "Deletion requested"
        } else if key == SyncOptions.inventory {
            CloudSyncDeletion.enqueue(key)
            deleting = true
            Task {
                let succeeded = await CloudSyncDeletion.retryPending(only: key)
                let pending = (Config.defaults.stringArray(forKey: SyncOptions.pendingDeletionKey) ?? []).contains(key)
                status = succeeded && !pending ? "Deleted from iCloud" : "Pending; will retry"
                deleting = false
            }
        } else {
            CloudSyncDeletion.enqueue(key)
            if SyncOptions.attachedAtLaunch.contains(key) {
                status = "Restart to delete"
            } else {
                deleting = true
                Task {
                    let succeeded = await CloudSyncDeletion.retryPending(only: key)
                    let pending = (Config.defaults.stringArray(forKey: SyncOptions.pendingDeletionKey) ?? []).contains(key)
                    status = succeeded && !pending ? "Deleted from iCloud" : "Pending; will retry"
                    deleting = false
                }
            }
        }
    }
}

// MARK: - Settings Custom Card Row
struct SettingsCustomCardRow<TrailingContent: View>: View {
    let title: String
    let icon: String
    let accentColor: Color
    @ViewBuilder let trailing: () -> TrailingContent

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(accentColor.opacity(0.15))
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accentColor)
            }

            Text(title)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.primary)

            Spacer()

            trailing()
        }
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isHovered
                      ? Color.platformControlBackground.opacity(0.8)
                      : Color.platformControlBackground.opacity(0))
        )
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.15), value: isHovered)
    }
}



// MARK: - Category Chip (sidebar compact mode)
struct CategoryChip: View {
    let def: CategoryDef
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: def.icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(def.name)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular, design: .rounded))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isSelected ? def.color.opacity(0.2) : Color.platformControlBackground.opacity(0.5))
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? def.color.opacity(0.5) : Color.clear, lineWidth: 1)
            )
            .foregroundStyle(isSelected ? def.color : .secondary)
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isSelected)
    }
}

// MARK: - Sidebar Navigation Item (standalone)
struct SidebarNavItem: View {
    let def: CategoryDef
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected ? def.color.opacity(0.2) : Color.clear)
                        .frame(width: 30, height: 30)
                    Image(systemName: def.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? def.color : .secondary)
                }
                Text(def.name)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular, design: .rounded))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? def.color.opacity(0.08) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isSelected)
    }
}

// MARK: - Settings Section Content
struct SettingsSectionContent: View {
    let def: CategoryDef
    let profiles: [Profile]
    @Binding var defaultProfile: String
    var activeProfile: String?
    @ObservedObject private var forgetManager = ForgetManager.shared

    private var settingsForCategory: [Setting] {
        Settings.filter { $0.category.id == def.id }
    }

    @State var st = ""
    
    var isStandalone = false
        
    @State var emptyStringBinding = ""
    @State var falseBinding = false
    @State var newProfile = false
    
    @State var showNewBookmark = false
    
    @State var learnMoreState = "https://systemsoftware.github.io/balance"
    
    @State private var lmpage = WebPage()
    
    @State var autofillType = 0
    @State var extType = 0
    
    @State var showNewPassword = false
    
    @State var showNewEntrySheet = false
    
    @State var showingNewEngine = false
    
    @State private var isAdvancedPressed = false
    
    @State private var showNewScript = false
    
    @Environment(\.colorScheme) var colorScheme
    
    @State private var selectedBgColor: Color = .white
    @AppStorage("bgColor") var storedBgHexColor: String = "systemBackground"
    @State private var selectedAccentColor: Color = .white
    @AppStorage("accentColor") var storedAccentHex: String = "systemAccent"
    
    private func loadInitialURL() {
        if !learnMoreState.isEmpty, let url = URL(string: learnMoreState) {
            lmpage.load(URLRequest(url: url))
        }
    }

    private func updateURL(_ urlString: String) {
        guard !urlString.isEmpty, let url = URL(string: urlString) else { return }
        lmpage.load(URLRequest(url: url))
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if def.id == "profiles" {
                
                
                SettingsCardRow(
                    setting: Setting(
                        name:"New Profile",
                        category: catProfiles,
                        type:"button",
                        appStorageKey:"",
                        buttonText: "New",
                        action: {
                            newProfile.toggle()
                        }
                    ),
                    icon: "plus",
                    accentColor: def.color
                )
                
                if  !profiles.isEmpty {
                    profilePickerRow
                }
            }
            
            
            if def.id == "ext" {
                Picker("", selection: $extType.animation()) {
                    Text("Extensions").tag(0)
                    Text("Userscripts").tag(1)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(maxWidth: .infinity)
            }
            
            if def.id == "bookmarks" {
                SettingsCardRow(
                    setting: Setting(
                        name:"New Bookmark",
                        category: catBookmarks,
                        type:"button",
                        appStorageKey:"",
                        buttonText:"New",
                        action: {
                            showNewBookmark = true
                        }
                    ),
                    icon: "plus",
                    accentColor: def.color
                )
            }
            
            if def.id == "advanced" {
                SettingsCustomCardRow(
                    title: "Clear Cache",
                    icon: "xmark.bin",
                    accentColor: catAdvanced.color
                ) {
                   CleanupButtonView()
                        .controlSize(.small)
                        .fixedSize()
                }
                .padding(.bottom, 8)
            }
            
            if def.id == "ext" {
                if extType == 0 {
                    ExtensionsView(isSettings:true)
                        .frame(maxWidth: .infinity)
                } else {
                    SettingsCardRow(
                        setting: Setting(
                            name:"New Userscript",
                            category: catExt,
                            type:"button",
                            appStorageKey:"",
                            buttonText:"New",
                            action: {
                                showNewScript = true
                            }
                        ),
                        icon: "plus",
                        accentColor: def.color
                    )
                    .padding(.top, -7)
                    .sheet(isPresented: $showNewScript) {
                        NewScriptView()
                    }
                    ScriptsView()
                        .frame(maxWidth: .infinity)
                }
            }
            
        
            ForEach(settingsForCategory) { setting in
                
                if setting.appStorageKey == "exposeBookmarksToHomepage" {
                    if Config.defaults.string(forKey: "homepage")?.starts(with: "https://") == true {
                        SettingsCardRow(
                            setting: setting,
                            icon: setting.icon,
                            accentColor: def.color
                        )
                    }
                } else {
                if !setting.hidden && !(setting.advanced && !isAdvancedPressed) {
                        SettingsCardRow(
                            setting: setting,
                            icon: setting.icon,
                            accentColor: def.color
                        )
                    }
            }
            }
            
            
            if def.id == "browsing" {
                EngineManagerView(showingNewEngine: $showingNewEngine)
                    .frame(maxWidth: .infinity)
                
                
                SettingsCardRow(setting: Setting(name: "Add Engine", category: catBrowsing, type: "button", appStorageKey: "", buttonText: "Add", action: {
                    showingNewEngine = true
                }), icon: "plus", accentColor: def.color)
                .padding(.top, -5)
            }
            
            
            if def.id == "bookmarks" {
                BookmarksView(showAddBookmark:$showNewBookmark,isSettings:true)
                    .padding(.top, -5)
                    .padding(.leading)
            }
            
            if def.id == "ContentBlocker" {
                ContentBlockerView(isSettings:true)
                    .frame(maxWidth: .infinity)
            }
            
            if def.id == "profiles" {
                ProfileView(isSettings:true, searchText: $emptyStringBinding, hideProfileList: $falseBinding, showNewProfile: $newProfile, showHeader:false)
                    .padding(.horizontal)
                    .padding(.leading)

            }
            
            if def.id == "palette" {
                CommandsView(searchText: $st, showData: false, searchQuery: $st)
                    .padding(.vertical, -15)
               //     .padding(.leading, isStandalone ? 16 : 0)
            }
            
            if def.id == "autofill" {
                Picker("", selection: $autofillType.animation()) {
                    Text("Form").tag(0)
                    Text("Passwords").tag(1)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(maxWidth: .infinity)
                
                
                switch autofillType {
                    
                case 1:
                    
                    SettingsCardRow(setting: Setting(
name: "New Password", category: catAutofill, type: "button", appStorageKey: "", buttonText: "New", action: {
                        showNewPassword = true
                    }), icon: "plus", accentColor: def.color
                    )
                    .sheet(isPresented: $showNewPassword) {
                        NewPasswordView(showNewPassword: $showNewPassword)
                    }
                    
                    SettingsCardRow(
                        setting:Setting(
                            name:"Manage",
                            category: catAutofill,
                            type:"header",
                            appStorageKey:"",
                        ),
                        icon:"gearshape",
                        accentColor:def.color
                    )
                    
                    PasswordsView(hideHeader:true)
                        .padding(.top, -5)
                        .frame(maxWidth: .infinity)
                default:
                    
                    
                    SettingsCardRow(
                        setting: Setting(
                            name: "New Autofill Entry", category: catAutofill, type: "button", appStorageKey: "",
                            buttonText: "New",
                            action: {
                                showNewEntrySheet = true
                            }
                        ),
                        icon: "plus",
                        accentColor: catAutofill.color
                    )
                    
                    SettingsCardRow(
                        setting:Setting(
                            name:"Manage",
                            category: catAutofill,
                            type:"header",
                            appStorageKey:"",
                        ),
                        icon:"gearshape",
                        accentColor:def.color
                    )
                    .padding(.top, -5)

                    
                    AutoFillSettingsView(showNewEntrySheet: $showNewEntrySheet)
                        .padding(.top, -13)

                    
                }
                
            }
            
            if def.id == "appearance" {
                SettingsCustomCardRow(title: "Background Color", icon: "paint.bucket.classic", accentColor: def.color) {
                    HStack {
                        ColorPicker("", selection: $selectedBgColor)
                            .cornerRadius(12)
                            .onAppear {
                                selectedBgColor = Color(hex: storedBgHexColor) ?? .accentColor
                            }
                            .onChange(of: selectedBgColor) { _, newColor in
                                if selectedBgColor == .accentColor {
                                    return
                                }
                                storedBgHexColor = newColor.toHex() ?? "systemBackground"
                            }
                        Button() {
                            storedBgHexColor = "systemBackground"
                            
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .foregroundStyle(.primary)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 8)

                SettingsCustomCardRow(title: "Accent Color", icon: "paintbrush", accentColor: def.color) {
                    HStack {
                        ColorPicker("", selection: $selectedAccentColor)
                            .cornerRadius(12)
                            .onAppear {
                                selectedAccentColor = Color(hex: storedAccentHex) ?? .accentColor
                            }
                            .onChange(of: selectedAccentColor) { _, newColor in
                                if storedAccentHex == "systemAccent" && newColor == .accentColor {
                                    return
                                }
                                storedAccentHex = newColor.toHex() ?? "systemAccent"
                            }
                        Button() {
                            storedAccentHex = "systemAccent"
                            selectedAccentColor = .accentColor
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .foregroundStyle(.primary)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)

            }
            
            if def.id == "privacy" {
                SettingsCardRow(
                    setting: Setting(
                        name:"Forget on Close",
                        category: catPrivacy,
                        type:"header",
                        appStorageKey:"",
                    ),
                    icon: "externaldrive.badge.minus",
                    accentColor: def.color
                )
                .padding(0)
                .zIndex(5)
                forgetView
            }

            if def.id == "advanced" && !defaultProfile.isEmpty {
                clearProfileCacheButton
            }
        }
#if os(macOS)
        .onModifierKeysChanged(mask: .control) { _, new in
              isAdvancedPressed = new.contains(.control)
          }
          #endif
        
    }


    private var forgetView: some View {

        VStack {
            if !forgetManager.list.isEmpty {
            ForEach(forgetManager.list) { site in
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.appAccent.opacity(0.1))
                                .frame(width: 32, height: 32)
                            Favicon(site.site)
                              }

                        Text(site.site)
                            .font(.system(.subheadline, design: .rounded))
                            .fontWeight(.medium)
                            .lineLimit(1)
                        Spacer()

                        Button {
                            _ = forgetManager.remove(site: site.site, profile: site.profile)
                        } label: {
                            Text("Stop Forgetting")
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .controlSize(.small)
                        .fixedSize()
                    }
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.platformControlBackground.opacity(0.5)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.primary.opacity(0.05), lineWidth: 1)
                    )
                }
                
            }
            else {
                Text("No sites are currently set to be forgotten on close.")
                    .foregroundStyle(.secondary)
            }
        }.onAppear {
            forgetManager.load()
        }
        .padding(.leading)
    }

    private var profilePickerRow: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(def.color.opacity(0.15))
                    .frame(width: 28, height: 28)
                Image(systemName: "person.circle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(def.color)
            }
            Text("Default Profile")
                .font(.system(size: 13, weight: .medium, design: .rounded))
            Spacer()
            Picker("", selection: $defaultProfile) {
                Text("None").tag("")
                ForEach(profiles) { profile in
                    Text(profile.name).tag(profile.id.uuidString)
                }
            }
            .buttonStyle(.bordered)
            .pickerStyle(.menu)
            .tint(.primary)
            .labelsHidden()
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.platformControlBackground.opacity(0.4))
        )
    }

    private var clearProfileCacheButton: some View {
        Button {
            let targetProfile = (activeProfile?.isEmpty == false) ? activeProfile! : defaultProfile
            guard let uuid = UUID(uuidString: targetProfile) else { return }
            let store = WKWebsiteDataStore(forIdentifier: uuid)
            store.removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                modifiedSince: Date(timeIntervalSince1970: 0),
                completionHandler: {
                    windowAlert(message: "Removed data for active profile")
                }
            )
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.red.opacity(0.15))
                        .frame(width: 28, height: 28)
                    Image(systemName: "person.crop.circle.badge.xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.red)
                }
                Text("Clear Profile Cache")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.platformControlBackground.opacity(0.4))
            )
        }
        .buttonStyle(.plain)
    }

}

// MARK: - Main SettingsView
struct SettingsView: View {
    var isStandalone: Bool = false
    var activeProfile: String? = nil

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @AppStorage("sidebarWidth", store: Config.sharedDefaults)
    var sidebarWidth: Int = 345

    @AppStorage("defaultProfile", store: Config.sharedDefaults)
    var defaultProfile = ""
    
    var isSetup = false

    @AppStorage("profiles", store: Config.sharedDefaults)
    private var profilesJSON = "[]"

    @State private var selectedCategoryID: String = categoryDefs[0].id
    @State private var searchText: String = ""
    
    @AppStorage("leftSidebarMode", store: Config.sharedDefaults)
    var leftSidebarMode: Int = 0

    private var profiles: [Profile] {
        (try? JSONDecoder().decode([Profile].self, from: Data(profilesJSON.utf8))) ?? []
    }

    private var selectedCategory: CategoryDef {
        categoryDefs.first { $0.id == selectedCategoryID } ?? categoryDefs[0]
    }

    private var displayCategories: [CategoryDef] {
        if isStandalone || isSetup {
            return categoryDefs
        } else {
            #if os(macOS)
            return categoryDefs.filter { $0.id != "sidebar" }
            #else
            return categoryDefs
            #endif
        }
    }

    private var searchResults: [Setting] {
        if searchText.isEmpty { return [] }
        return Settings.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        Group {
            if isStandalone {
                standaloneLayout
            } else {
                sidebarLayout
            }
        }
    }

    // MARK: Standalone (two-column)
    private var standaloneLayout: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Settings")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.top, 20)
                    .padding(.bottom, 12)

                ForEach(displayCategories, id: \.id) { def in
                    SidebarNavItem(
                        def: def,
                        isSelected: selectedCategoryID == def.id
                    ) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            selectedCategoryID = def.id
                            searchText = ""
                        }
                    }
                    .padding(.horizontal, 6)
                }

                Spacer()
            }
            .frame(width: 170)
            .background(Color.platformWindowBackground.opacity(0.6))

            Divider()

            // Right content panel
            VStack(spacing: 0) {
                // Search bar
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 13))
                    TextField("Search settings…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, design: .rounded))
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.platformControlBackground.opacity(0.7))
                )
                .padding(.horizontal, 8)
                .padding(.top, 25)
                .padding(.bottom, 8)

                Divider()

                ScrollView {
                    if !searchText.isEmpty {
                        searchResultsPanel(accentColor: .blue)
                    } else {
                        categoryPanel(def: selectedCategory)
                    }
                }
            }
        }
        .frame(minWidth: 580, minHeight: 450)
    }

    // MARK: Sidebar (single-column)
    private var sidebarLayout: some View {
        VStack(spacing: 0) {
            // Header
            
            if !isSetup {
                
                HStack {
                    Text("Quick Settings")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    Spacer()
                }
                .padding()
                
            }

            // Search
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 11))
                TextField("Search…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .rounded))
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(7)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.platformControlBackground.opacity(0.7))
            )
            .padding(.horizontal, 8)
            .padding(.bottom, 8)

            if searchText.isEmpty {
                // Category chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(displayCategories, id: \.id) { def in
                            CategoryChip(
                                def: def,
                                isSelected: selectedCategoryID == def.id
                            ) {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                    selectedCategoryID = def.id
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                }

                Divider()
                    .padding(.bottom, 4)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if !searchText.isEmpty {
                        searchResultsPanel(accentColor: .blue)
                    } else {
                        // Category title
                        HStack(spacing: 6) {
                            Image(systemName: selectedCategory.icon)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(selectedCategory.color)
                            Text(selectedCategory.name)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.top, 4)

                        SettingsSectionContent(
                            def: selectedCategory,
                            profiles: profiles,
                            defaultProfile: $defaultProfile,
                            activeProfile: activeProfile
                        )
                        .padding(.horizontal, 8)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
                .padding(.bottom, 12)
                .animation(.spring(response: 0.3, dampingFraction: 0.85), value: selectedCategoryID)
            }
        }
        .frame(
            maxWidth: isSetup || horizontalSizeClass == .compact
                ? .infinity
                : CGFloat(sidebarWidth)
        )
    }

    // MARK: - Search results
    @ViewBuilder
    private func searchResultsPanel(accentColor: Color) -> some View {
        let results = searchResults
        VStack(alignment: .leading, spacing: 4) {
            if results.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text("No results for \"\(searchText)\"")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
            } else {
                ForEach(results) { setting in
                    SettingsCardRow(
                        setting: setting,
                        icon: setting.icon,
                        accentColor: categoryColor(for: setting)
                    )
                }
            }
        }
        .padding(.horizontal, isStandalone ? 16 : 8)
        .padding(.top, 8)
    }

    // MARK: - Category panel (standalone)
    @ViewBuilder
    private func categoryPanel(def: CategoryDef) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Section header
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(def.color.opacity(0.15))
                        .frame(width: 36, height: 36)
                    Image(systemName: def.icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(def.color)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(def.name)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    // • \(Settings.filter { $0.category.id == def.id }.count) settings
                    Text("\(def.description)")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 6)

            SettingsSectionContent(
                def: def,
                profiles: profiles,
                defaultProfile: $defaultProfile,
                activeProfile: activeProfile,
                isStandalone: isStandalone
            )
            .padding(.horizontal, 16)

            Spacer(minLength: 20)
        }
        .transition(.opacity.combined(with: .move(edge: .trailing)))
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: def.id)
    }

    private func categoryColor(for setting: Setting) -> Color {
        return setting.category.color
    }
}

// MARK: - windowAlert helper
func windowAlert(message: String) {
    #if canImport(AppKit)
    let a = NSAlert()
    a.messageText = message
    a.runModal()
    #else
    SwiftUIPresentationCenter.shared.message(message)
    #endif
}


struct NewPasswordView: View {
    
    @Binding var showNewPassword: Bool
    @State var u = ""
    @State var p = ""
    @State var host = ""
    
    var body: some View {
        VStack(spacing:0) {
        Form {
            Section("Credentials") {
                TextField("Username", text: $u)
                    .textFieldStyle(.plain)
                TextField("Password", text: $p)
                    .textFieldStyle(.plain)
            }
            Section("Website") {
                HStack {
                    Favicon(host.contains(".") ? host : "", debounce: true)
                    TextField("URL", text: $host)
                        .textFieldStyle(.plain)
                }
            }
        }
        .formStyle(.grouped)

            HStack {
                Spacer()
                Button {
                    showNewPassword = false
                } label: {
                    Text("Cancel")
                }
                .tint(.primary)
                
                Button {
                    if !u.isEmpty && !p.isEmpty && !host.isEmpty {
                        PasswordManager.shared.savePassword(username: u, passwordString: p, domain: host)
                        u = ""
                        p = ""
                        host = ""
                        showNewPassword = false
                    }
                } label: {
                    Text("Add Password")
                }
                .buttonStyle(.borderedProminent)
                .disabled(u.isEmpty || p.isEmpty || host.isEmpty)
            }
            .padding(.horizontal)
            .padding(.bottom)
    }
    }
    
}
