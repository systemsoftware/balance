import SwiftUI
import WebKit
internal import Combine
import ZIPFoundation
import CoreLocation
import AuthenticationServices
import UserNotifications
internal import UniformTypeIdentifiers

private func storedProfile(withID id: UUID) -> Profile? {
    guard let profilesJSON = Config.sharedDefaults?.string(forKey: "profiles"),
          let data = profilesJSON.data(using: .utf8),
          let profiles = try? JSONDecoder().decode([Profile].self, from: data) else {
        return nil
    }
    return profiles.first { $0.id == id }
}

private enum DownloadFilenameResolver {
    private static let extensionsByMIMEType: [String: String] = [
        "application/zip": "zip",
        "application/x-zip-compressed": "zip",
        "application/x-apple-diskimage": "dmg",
        "application/x-7z-compressed": "7z",
        "application/vnd.rar": "rar",
        "application/x-rar-compressed": "rar",
        "application/x-tar": "tar",
        "application/gzip": "gz",
        "application/x-gzip": "gz",
        "application/x-bzip2": "bz2"
    ]

    static func filename(
        linkFilename: String?,
        suggestedFilename: String,
        response: URLResponse
    ) -> String {
        let linkFilename = linkFilename?.trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestedFilename = suggestedFilename.trimmingCharacters(in: .whitespacesAndNewlines)

        var filename: String
        if let linkFilename, !linkFilename.isEmpty {
            filename = linkFilename
        } else if !suggestedFilename.isEmpty, suggestedFilename != "download" {
            filename = suggestedFilename
        } else if let lastComponent = response.url?.lastPathComponent, !lastComponent.isEmpty {
            filename = lastComponent
        } else {
            filename = "download"
        }

        // A site's `download` attribute or Content-Disposition header can label a ZIP
        // as an .app. Finder then tries to launch the ZIP bytes as an application.
        // For archive formats, the response MIME type is the reliable extension.
        if let mimeType = response.mimeType?.lowercased(),
           let expectedExtension = extensionsByMIMEType[mimeType],
           (filename as NSString).pathExtension.lowercased() != expectedExtension {
            filename = (filename as NSString).deletingPathExtension + "." + expectedExtension
        }

        return (filename as NSString).lastPathComponent
    }
}


final class BrowserState: NSObject, ObservableObject, WKWebExtensionTab {
    @Published var tabID: String = ""
    @Published var webView: WKWebView?
    @Published var webViewIdentity = UUID()
    weak var underlyingWebView: WKWebView?

    @Published var mimeType: String? = nil
    
    @Published var url: URL?
    @Published var hidesHomepageURL = false
    var hasFinishedHiddenHomepageNavigation = false
    @Published private(set) var navigationRevision: UInt = 0
    @Published var title: String = ""
    @Published var customTitle: String? = nil
    @Published var isLoading: Bool = false
    @Published var progress: Double = 0.0
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var favicon: UniversalImage?
    @Published var resolvedFavicon: (pageURL: URL, iconURL: URL)?
    var preloadedWebView: WKWebView?
    var pendingWebViewRequest: URLRequest?
    @Published var isFindBarVisible: Bool = false
    @Published var findQuery: String = ""
    @Published var findMatchCount: Int = 0
    @Published var findCurrentMatch: Int = 0
    @Published var isCountingFindMatches: Bool = false
    @Published var isAudioMuted: Bool = false
    @Published var isSleeping: Bool = false
    var isPrivateBrowsing: Bool = false
    var shouldAnimateTabInsertion: Bool = false

    @Published var scrollX: Int = 0
    @Published var scrollY: Int = 0
    @Published var spaceIndex: Int = 0
    var restoredScrollX: Int?
    var restoredScrollY: Int?
    @Published var serverTrust: SecTrust?
    @Published var failedToLoad = false
    private var pendingFindRequest: (query: String, forward: Bool)?
    private var isFindRequestInFlight = false
    private var findRequestGeneration: UInt = 0
    private var findHighlightGeneration: UInt = 0
    private var activeFindQuery = ""
    
    @Published var referrers: [URL: URL] = [:]

    init(initialURL: URL? = nil) {
        self.url = initialURL
        super.init()
    }

    func exportWebViewToPDF() {
        guard let webView else { return }
        let pageSizeScript = """
            (() => {
                const root = document.documentElement;
                const body = document.body;
                return {
                    width: Math.max(root.scrollWidth, root.offsetWidth, root.clientWidth,
                                    body?.scrollWidth || 0, body?.offsetWidth || 0,
                                    window.innerWidth),
                    height: Math.max(root.scrollHeight, root.offsetHeight, root.clientHeight,
                                     body?.scrollHeight || 0, body?.offsetHeight || 0,
                                     window.innerHeight)
                };
            })()
            """

        webView.evaluateJavaScript(pageSizeScript) { [weak self, weak webView] result, error in
            guard let self, let webView else { return }
            if let error {
                print("Failed to measure page for PDF: \(error.localizedDescription)")
                return
            }
            guard let dimensions = result as? [String: NSNumber],
                  let width = dimensions["width"]?.doubleValue,
                  let height = dimensions["height"]?.doubleValue,
                  width.isFinite, height.isFinite, width > 0, height > 0 else {
                print("Failed to measure page for PDF")
                return
            }

            let configuration = WKPDFConfiguration()
            configuration.rect = CGRect(x: 0, y: 0, width: width, height: height)
            webView.createPDF(configuration: configuration) { result in
                switch result {
                case .success(let data):
                    self.savePDFDataToDisk(data: data, from: webView)
                case .failure(let error):
                    print("Failed to generate PDF: \(error.localizedDescription)")
                }
            }
        }
    }

    private func savePDFDataToDisk(data: Data, from webView: WKWebView) {
        let pageName = (title.isEmpty ? webView.url?.host ?? "Page" : title)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
#if canImport(AppKit)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = pageName + ".pdf"
        panel.canCreateDirectories = true
        let save: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let destination = panel.url else { return }
            do {
                try data.write(to: destination, options: .atomic)
            } catch {
                print("Failed to save PDF: \(error.localizedDescription)")
            }
        }
        // Tab search is itself a sheet. Attaching another sheet to its window
        // leaves the save panel hidden, so present this panel independently.
        panel.begin(completionHandler: save)
#else
        guard pendingPDFExportURL == nil else { return }
        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent(pageName + ".pdf")
        do {
            guard let rootController = webView.window?.rootViewController else { return }
            try FileManager.default.createDirectory(at: temporaryURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: temporaryURL, options: .atomic)
            var presenter = rootController
            while let presented = presenter.presentedViewController {
                presenter = presented
            }
            let picker = UIDocumentPickerViewController(forExporting: [temporaryURL])
            picker.delegate = self
            pendingPDFExportURL = temporaryURL
            presenter.present(picker, animated: true)
        } catch {
            print("Failed to prepare PDF export: \(error.localizedDescription)")
        }
#endif
    }

#if !canImport(AppKit)
    private var pendingPDFExportURL: URL?

    private func finishPDFExport() {
        guard let pendingPDFExportURL else { return }
        try? FileManager.default.removeItem(at: pendingPDFExportURL.deletingLastPathComponent())
        self.pendingPDFExportURL = nil
    }
#endif

    // MARK: - WKWebExtensionTab
    
    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        WebExtensionManager.shared.window
    }
    
    func webView(for context: WKWebExtensionContext) -> WKWebView? {
        self.webView ?? self.underlyingWebView
    }
    
    func title(for context: WKWebExtensionContext) -> String? {
        self.title
    }
    
    func url(for context: WKWebExtensionContext) -> URL? {
        self.url ?? self.underlyingWebView?.url
    }
    
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool {
        !self.isLoading
    }
    
    func isPinned(for context: WKWebExtensionContext) -> Bool { false }
    func isReaderModeAvailable(for context: WKWebExtensionContext) -> Bool { false }
    func isReaderModeActive(for context: WKWebExtensionContext) -> Bool { false }
    func isPlayingAudio(for context: WKWebExtensionContext) -> Bool { false }
    func isMuted(for context: WKWebExtensionContext) -> Bool { self.isAudioMuted }
    func size(for context: WKWebExtensionContext) -> CGSize {
        (webView ?? underlyingWebView)?.frame.size ?? .zero
    }
    func zoomFactor(for context: WKWebExtensionContext) -> Double { Double(zoomLevel) }
    
    func toggleMute() {
        isAudioMuted.toggle()
        let js = "document.querySelectorAll('video, audio').forEach(function(element) { element.muted = \(isAudioMuted ? "true" : "false"); });"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }
    
    @Published var zoomLevel: CGFloat = 1.0
    
    
    func applyZoom() {
        let zoom = min(2.0, max(0.5, zoomLevel))
        zoomLevel = zoom

        // Use WebKit's native zoom so the whole page (including fixed elements)
        // is scaled. The old body.style.zoom implementation was immediately
        // overwritten by BrowserWebView's per-site zoom synchronization.
        (webView ?? underlyingWebView)?.pageZoom = zoom

        if let host = (webView ?? underlyingWebView)?.url?.host ?? url?.host {
            SitePermissionStore.shared.setZoomLevel(
                for: host,
                value: Int((zoom * 100).rounded())
            )
        }
    }

    struct TranslationTextSnapshot {
        let webView: WKWebView
        let id: String
        let texts: [String]
        let languageCode: String?
    }

    @MainActor
    func extractTextForTranslation() async throws -> TranslationTextSnapshot? {
        guard let webView = webView ?? underlyingWebView else { return nil }
        let id = UUID().uuidString
        let script = """
        (() => {
            const id = "\(id)";
            const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
                acceptNode(node) {
                    const parent = node.parentElement;
                    if (!parent || !node.textContent.trim() ||
                        parent.closest('script, style, noscript, textarea, [contenteditable], [translate="no"]')) {
                        return NodeFilter.FILTER_REJECT;
                    }
                    return NodeFilter.FILTER_ACCEPT;
                }
            });
            const nodes = [];
            while (walker.nextNode()) nodes.push(walker.currentNode);
            window.__balanceTranslationSnapshots = { [id]: nodes };
            return { texts: nodes.map(node => node.textContent), languageCode: document.documentElement.lang || null };
        })()
        """
        guard let result = try await webView.evaluateJavaScript(script) as? [String: Any],
              let texts = result["texts"] as? [String] else { return nil }
        return TranslationTextSnapshot(
            webView: webView, id: id, texts: texts, languageCode: result["languageCode"] as? String
        )
    }

    @MainActor
    func applyTranslation(_ translation: String, at index: Int, to snapshot: TranslationTextSnapshot) async throws -> Bool {
        guard (webView ?? underlyingWebView) === snapshot.webView,
              snapshot.texts.indices.contains(index) else { return false }
        let values = [snapshot.texts[index], translation]
        let data = try JSONSerialization.data(withJSONObject: values)
        guard let json = String(data: data, encoding: .utf8) else { return false }
        let script = """
        (() => {
            const node = window.__balanceTranslationSnapshots?.["\(snapshot.id)"]?.[\(index)];
            const [original, translated] = \(json);
            if (!node || !node.isConnected || node.textContent !== original) return false;
            node.textContent = translated;
            return true;
        })()
        """
        return (try await snapshot.webView.evaluateJavaScript(script) as? Bool) == true
    }

    @MainActor
    func getBackground() async -> UniversalColor {
        do {
            let result = try await webView?.evaluateJavaScript("""
                (() => {
                    const parse = element => {
                        if (!element) return null;
                        const value = getComputedStyle(element).backgroundColor;
                        const match = value.match(/^rgba?\\(\\s*(\\d+(?:\\.\\d+)?)[,\\s]+(\\d+(?:\\.\\d+)?)[,\\s]+(\\d+(?:\\.\\d+)?)(?:[,\\s/]+([\\d.]+))?\\s*\\)$/);
                        return match ? [Number(match[1]), Number(match[2]), Number(match[3]), match[4] === undefined ? 1 : Number(match[4])] : null;
                    };
                    const x = window.innerWidth / 2;
                    const y = window.innerHeight / 2;
                    const layers = [];
                    for (let element = document.elementFromPoint(x, y); element; element = element.parentElement) {
                        layers.push(parse(element));
                    }
                    let color = [255, 255, 255];
                    for (const layer of layers.reverse()) {
                        if (layer) color = color.map((channel, i) => Math.round(layer[i] * layer[3] + channel * (1 - layer[3])));
                    }
                    return `rgb(${color.join(', ')})`;
                })()
                """)
            guard let rgbString = result as? String,
                  let nsColor = UniversalColor.from(rgbString: rgbString) else {
                return .gray
            }
            return nsColor.isTransparent ? .white : nsColor
        } catch {
            return .gray
        }
    }
    
    public func zoomIn() {
        zoomLevel = min(2.0, (zoomLevel * 10).rounded() / 10 + 0.1)
        applyZoom()
    }

    public func zoomOut() {
        zoomLevel = max(0.5, (zoomLevel * 10).rounded() / 10 - 0.1)
        applyZoom()
    }

    public func resetZoom() {
        zoomLevel = 1.0
        applyZoom()
    }
    
    var hasCleanedUp: Bool = false
    
    deinit { print("🗑️ BrowserState deinit: \(tabID)") }
    
    func cleanup() {
        guard !hasCleanedUp else { return }
        hasCleanedUp = true
        
        let manager = WebExtensionManager.shared
        manager.allTabs.remove(self)
        
        let webView = self.webView ?? self.preloadedWebView ?? self.underlyingWebView
        
        if let webView {
            if let coordinator = webView.navigationDelegate as? BrowserWebView.Coordinator {
                coordinator.observers.removeAll()
                for name in BrowserWebView.scriptMessageHandlerNames {
                    webView.configuration.userContentController.removeScriptMessageHandler(forName: name)
                }
                webView.configuration.userContentController.removeAllScriptMessageHandlers()
                webView.configuration.userContentController.removeAllUserScripts()
                
                coordinator.locationManager?.stopUpdatingLocation()
                coordinator.locationManager?.delegate = nil
                coordinator.locationManager = nil
            }
            
            if let controller = webView.configuration.webExtensionController {
                controller.didCloseTab(self)
                 }
            
            webView.evaluateJavaScript("document.write(''); document.close();") { _, _ in }
            
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.removeFromSuperview()
            
            if let customWebView = webView as? BrowserWKWebView {
                customWebView.state = nil
                customWebView.downloadStore = nil
            }
        }
        
        self.webView = nil
        self.preloadedWebView = nil
        self.underlyingWebView = nil
    }
}

#if !canImport(AppKit)
extension BrowserState: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finishPDFExport()
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finishPDFExport()
    }
}
#endif

// MARK: - Browser Window

final class BrowserWindow: NSObject, WKWebExtensionWindow {
#if canImport(UIKit)
    private var activeWindow: UIWindow? {
        let windowScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }

        return windowScenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
            ?? windowScenes
                .first(where: { $0.activationState == .foregroundActive })?
                .windows.first
    }
#endif

    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] {
        WebExtensionManager.shared.allTabs.filter {
            !$0.isPrivateBrowsing && ($0.webView ?? $0.underlyingWebView)?
                .configuration.webExtensionController === context.webExtensionController
        }
    }
    
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? {
        guard let tab = WebExtensionManager.shared.activeTab,
              !tab.isPrivateBrowsing,
              (tab.webView ?? tab.underlyingWebView)?.configuration.webExtensionController
                === context.webExtensionController else { return nil }
        return tab
    }
    
    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType { .normal }
    func windowState(for context: WKWebExtensionContext) -> WKWebExtension.WindowState { .normal }
    func setWindowState(_ state: WKWebExtension.WindowState, for context: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) { completionHandler(nil) }
    func isPrivate(for context: WKWebExtensionContext) -> Bool { false }
    
    func screenFrame(for context: WKWebExtensionContext) -> CGRect {
#if canImport(AppKit)
        NSScreen.main?.frame ?? .zero
#else
        activeWindow?.windowScene?.screen.bounds ?? .zero
#endif
    }
    
    func frame(for context: WKWebExtensionContext) -> CGRect {
#if canImport(AppKit)
        NSApp.mainWindow?.frame ?? .zero
#else
        activeWindow?.frame ?? .zero
#endif
    }
    
    func setFrame(_ frame: CGRect, for context: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) { completionHandler(nil) }
    func focus(for context: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) {
#if canImport(AppKit)
        NSApp.mainWindow?.makeKeyAndOrderFront(nil)
#endif
        completionHandler(nil)
    }
    func close(for context: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) { completionHandler(nil) }
    
}

extension BrowserState {
    func attach(_ webView: WKWebView) {
        self.webView = webView
        self.hasCleanedUp = false
    }

    func navigate(to url: URL?) {
        hidesHomepageURL = false
        hasFinishedHiddenHomepageNavigation = false
        self.url = url
        navigationRevision &+= 1
    }

    func navigateToHomepage(_ url: URL) {
        hidesHomepageURL = true
        hasFinishedHiddenHomepageNavigation = false
        self.url = url
        navigationRevision &+= 1
    }

    func rebuildWebView(to url: URL) {
        cleanup()
        pendingWebViewRequest = nil
        if hidesHomepageURL {
            hasFinishedHiddenHomepageNavigation = false
        }
        self.url = url
        navigationRevision &+= 1
        webViewIdentity = UUID()
    }

    func rebuildWebView(for request: URLRequest) {
        guard let url = request.url else { return }
        rebuildWebView(to: url)
        pendingWebViewRequest = request
    }
    
    func find(_ query: String, forward: Bool = true) {
        guard !query.isEmpty else {
            clearFind()
            return
        }
        if query != activeFindQuery {
            activeFindQuery = query
            findCurrentMatch = 0
            findMatchCount = 0
            highlightAll(query)
        }
        pendingFindRequest = (query, forward)
        performNextFindRequestIfNeeded()
    }

    private func performNextFindRequestIfNeeded() {
        guard !isFindRequestInFlight,
              !hasCleanedUp,
              let webView,
              let request = pendingFindRequest else { return }

        pendingFindRequest = nil
        isFindRequestInFlight = true
        let generation = findRequestGeneration
        let config = WKFindConfiguration()
        config.backwards = !request.forward
        config.caseSensitive = false
        config.wraps = true
        webView.find(request.query, configuration: config) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isFindRequestInFlight = false

                // A completion can arrive after the query was edited, cleared, or
                // the tab was closed. Never let that stale result update the UI.
                if generation == self.findRequestGeneration,
                   request.query == self.findQuery,
                   !self.hasCleanedUp {
                    if result.matchFound {
                        if self.findCurrentMatch == 0 {
                            self.findCurrentMatch = 1
                        } else if self.findMatchCount > 0 {
                            let offset = request.forward ? 1 : -1
                            self.findCurrentMatch =
                                (self.findCurrentMatch - 1 + offset + self.findMatchCount)
                                % self.findMatchCount + 1
                        }
                    } else {
                        self.findCurrentMatch = 0
                        self.findMatchCount = 0
                    }
                }
                self.performNextFindRequestIfNeeded()
            }
        }
    }


    func clearFind() {
        findRequestGeneration &+= 1
        findHighlightGeneration &+= 1
        pendingFindRequest = nil
        activeFindQuery = ""
        findMatchCount = 0
        findCurrentMatch = 0
        isCountingFindMatches = false
        clearHighlights()
    }
    
    func getSelectedText(completion: @escaping (String) -> Void) {
        guard let webView else {
            completion("")
            return
        }
        webView.evaluateJavaScript("window.getSelection().toString();") { (result, error) in
            if let error = error {
                print("Error getting selection: \(error.localizedDescription)")
                completion("")
                return
            }
            completion(result as? String ?? "")
        }
    }

    private func highlightAll(_ query: String) {
        guard let webView else { return }

        findHighlightGeneration &+= 1
        let generation = findHighlightGeneration
        isCountingFindMatches = true

        let script = """
        const normalizedQuery = query.toLocaleLowerCase();
        const highlightName = '__find_highlight';
        window.__balanceFindHighlightToken = token;

        if (typeof CSS === 'undefined' || !CSS.highlights || !document.body) {
            return 0;
        }

        CSS.highlights.delete(highlightName);
        let style = document.getElementById('__find_highlight_style');
        if (!style) {
            style = document.createElement('style');
            style.id = '__find_highlight_style';
            style.textContent = `::highlight(__find_highlight) {
                background-color: #FFFFB3;
                color: #000000;
            }`;
            (document.head || document.documentElement).appendChild(style);
        }

        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        const ranges = [];
        const maxMatches = 5000;
        const batchSize = 250;
        let visited = 0;
        let node;

        while ((node = walker.nextNode())) {
            if (window.__balanceFindHighlightToken !== token) return -1;

            const tag = node.parentElement?.tagName;
            if (tag !== 'SCRIPT' && tag !== 'STYLE' && tag !== 'NOSCRIPT') {
                const text = node.nodeValue || '';
                const lower = text.toLocaleLowerCase();
                let index = 0;
                while ((index = lower.indexOf(normalizedQuery, index)) !== -1) {
                    const range = document.createRange();
                    range.setStart(node, index);
                    range.setEnd(node, index + normalizedQuery.length);
                    ranges.push(range);
                    if (ranges.length >= maxMatches) break;
                    index += normalizedQuery.length;
                }
            }

            if (ranges.length >= maxMatches) break;
            if (++visited % batchSize === 0) {
                await new Promise(resolve => setTimeout(resolve, 0));
            }
        }

        if (window.__balanceFindHighlightToken !== token) return -1;
        CSS.highlights.set(highlightName, new Highlight(...ranges));
        return ranges.length;
        """

        Task { @MainActor [weak self, weak webView] in
            guard let webView else { return }
            let value = try? await webView.callAsyncJavaScript(
                script,
                arguments: ["query": query, "token": generation],
                in: nil,
                contentWorld: .page
            )
            guard let self,
                  generation == self.findHighlightGeneration,
                  query == self.findQuery,
                  !self.hasCleanedUp else { return }

            self.isCountingFindMatches = false
            let count = (value as? NSNumber)?.intValue ?? value as? Int
            if let count, count >= 0 {
                self.findMatchCount = count
                if count == 0 {
                    self.findCurrentMatch = 0
                }
            }
        }
    }

    func clearHighlights() {
        let cancellationToken = findHighlightGeneration
        let js = """
        (function() {
            window.__balanceFindHighlightToken = \(cancellationToken);
            if (typeof CSS !== 'undefined' && CSS.highlights) {
                CSS.highlights.delete('__find_highlight');
            }
            const styleEl = document.getElementById('__find_highlight_style');
            if (styleEl) {
                styleEl.remove();
            }
            window.getSelection()?.removeAllRanges();
        })()
        """
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }
    
    func refreshFavicon(for pageURL: URL) async {
        let iconURL = await tryGetFavicon()
        guard !Task.isCancelled, url == pageURL else { return }
        if resolvedFavicon?.pageURL != pageURL || resolvedFavicon?.iconURL != iconURL {
            resolvedFavicon = (pageURL, iconURL)
        }
    }

    func tryGetFavicon() async -> URL {
        guard let pageURL = self.url else {
            return URL(string: "https://example.com")!
        }

        if let webView {
            do {
                let result = try await webView.evaluateJavaScript("""
                    (() => {
                        const selectors = [
                            'link[rel="icon"]',
                            'link[rel="shortcut icon"]',
                            'link[rel="apple-touch-icon"]',
                            'link[rel="apple-touch-icon-precomposed"]'
                        ];
                        for (const selector of selectors) {
                            const icons = document.querySelectorAll(selector);
                            for (let i = icons.length - 1; i >= 0; i--) {
                                if (icons[i].href) return icons[i].href;
                            }
                        }
                        return null;
                    })();
                """)

                if let faviconString = result as? String,
                   !faviconString.isEmpty,
                   let faviconURL = URL(string: faviconString, relativeTo: pageURL)?.absoluteURL {

          //          print("Got favicon from site: \(faviconURL)")
                    return faviconURL
                }
            } catch {
                print("Failed to read favicon from page: \(error)")
            }
        }

        if let host = pageURL.host,
           let fallbackURL = Favicon.full(host) {
            return fallbackURL
        }

        print("No favicon available")
        return URL(string: "https://example.com/favicon.ico")!
    }
    
}

final class BrowserWKWebView: WKWebView {
    
    var downloadStore: DownloadStore?
    var state: BrowserState?

    func startTrackedDownload(from url: URL, suggestedFilename: String? = nil) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let download = await startDownload(using: URLRequest(url: url))
            guard let coordinator = navigationDelegate as? BrowserWebView.Coordinator else { return }
            coordinator.downloads.insert(download)
            DockProgressManager.shared.add(download: download)
            if let suggestedFilename, !suggestedFilename.isEmpty {
                coordinator.downloadTitles[download] = suggestedFilename
            }
            download.delegate = coordinator
        }
    }
    
    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        if let state = state, result {
            let manager = WebExtensionManager.shared
            manager.activeTab = state.isPrivateBrowsing ? nil : state
            if !state.isPrivateBrowsing,
               let extController = self.configuration.webExtensionController {
                extController.didActivateTab(state)
            }
        }
        return result
    }
    
    deinit { print("🗑️ BrowserWKWebView deinit") }

    #if canImport(AppKit)
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
            print("custom menu is finally firing!")
        
            menu.addItem(.separator())
            
            let point = convert(event.locationInWindow, from: nil)
            let pointValue = NSValue(point: point)

            var isDownloadable = false
        
     //        var isLink = false
        
            var downloadType = ""
        
            for item in menu.items {
                let id = item.identifier?.rawValue ?? ""
                let actionStr = item.action.map { String(describing: $0) } ?? ""
                
                print(id)
                
                if id == "WKMenuItemIdentifierDownloadImage" ||
                   id == "WKMenuItemIdentifierDownloadLinkedFile" ||
                   actionStr.lowercased().contains("downloadimage") ||
                   actionStr.lowercased().contains("downloadlinkedfile") {
                    
                    item.isHidden = true
                    isDownloadable = true
                    downloadType = id
                }
                if id.contains("WKMenuItemIdentifierOpenLinkInNewWindow") {
                    item.title = "Open in New Tab"
                    item.target = self
                    item.action = #selector(openInNewTab(_:))
                    item.representedObject = pointValue
          //          isLink = true
                }
                
                if id.contains("WKMenuItemIdentifierOpenImageInNewWindow") {
                    item.title = "Open Image in New Tab"
                    item.target = self
                    item.action = #selector(openInNewTab(_:))
                    item.representedObject = pointValue
                }
            }

        menu.addItem(.separator())

            // 2. Add custom Download button if applicable
            if isDownloadable {
                let item = NSMenuItem(title: "Download \(downloadType == "WKMenuItemIdentifierDownloadImage" ? "Image" : "Linked File")", action: #selector(manualDownload(_:)), keyEquivalent: "", )
                item.target = self
                
                item.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: "Download")
                
                // Store the click point instead of blocking the main thread with hitTestURL!
                item.representedObject = pointValue
                
                menu.addItem(item)
            } else {
                print("Not a downloadable link or image")
            }
        }
    

    
    @objc func openInNewTab(_ sender: NSMenuItem) {
        guard let pointValue = sender.representedObject as? NSValue else { return }
        let point = pointValue.pointValue

        evaluateJavaScript("""
        (function() {
            let el = document.elementFromPoint(\(point.x), \(point.y));
            if (!el) return null;
            if (el.tagName === 'IMG' && el.src) return el.src;
            let a = el.closest('a');
            return a ? a.href : null;
        })()
        """) { value, _ in
            guard let urlString = value as? String, let url = URL(string: urlString) else { return }
            DispatchQueue.main.async {
                createNewTab(with: url, inBackground: true)
            }
        }
    }

 
    @objc func manualDownload(_ sender: NSMenuItem) {
        guard let pointValue = sender.representedObject as? NSValue else { return }
        let point = pointValue.pointValue

        evaluateJavaScript("""
        (function() {
            let el = document.elementFromPoint(\(point.x), \(point.y));
            if (!el) return null;
            if (el.tagName === 'IMG' && el.src) return { url: el.src, name: el.getAttribute('download') || '' };
            let a = el.closest('a');
            return a ? { url: a.href, name: a.getAttribute('download') || '' } : null;
        })()
        """) { value, _ in
            guard let dict = value as? [String: String], let urlString = dict["url"], let url = URL(string: urlString) else { return }
            let name = dict["name"] ?? ""
            self.startTrackedDownload(from: url, suggestedFilename: name)
        }
    }
    #endif
        
    @objc func goBackAction() { goBack() }
    @objc func goForwardAction() { goForward() }
    @objc func reloadAction() { reload() }

    @objc func inspectElement() {
        evaluateJavaScript("inspect(document.activeElement)")
    }
}

// MARK: - Error Pages

enum BrowserErrorKind {
    case offline
    case cannotFindHost
    case cannotConnect
    case timedOut
    case sslError
    case generic(String)
}


struct BrowserWebView: PlatformViewRepresentable {
    private static let errorPageRequestHeader = "X-Balance-Error-Page"
    private static func dataProfileID(for url: URL?, windowProfile: String, isPrivate: Bool) -> UUID? {
        guard !isPrivate else { return nil }
        if let url, let overrideID = SiteProfileStore().profileID(for: url),
           storedProfile(withID: overrideID) != nil {
            return overrideID
        }
        return UUID(uuidString: windowProfile)
    }
    private static let userScriptMarker = "// balance-userscript:"
    private static let smartDarkScriptMarker = "// balance-smart-dark-mode\n"
    private static let smartDarkScriptSource: String? = {
        guard let url = Bundle.main.url(forResource: "smartdark", withExtension: "js") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }()
    static let internalContentWorld = WKContentWorld.world(name: "BalanceInternal")
    private static var cachedUserScripts: (revision: UInt, scripts: [WKUserScript])?

    private static func synchronizeUserScripts(on controller: WKUserContentController) {
        let savedScripts: [(script: UserScript, source: String)]
        do {
            savedScripts = try UserScriptStore.enabledScripts()
        } catch {
            print("Unable to load userscripts: \(error)")
            return
        }

        let desired: [WKUserScript]
        if let cachedUserScripts, cachedUserScripts.revision == UserScriptStore.revision {
            desired = cachedUserScripts.scripts
        } else {
            desired = savedScripts.compactMap { entry -> WKUserScript? in
                guard let type = ScriptExecType(rawValue: entry.script.executionType) else { return nil }

                let input = entry.script.domain.trimmingCharacters(in: .whitespacesAndNewlines)
                let host = URLComponents(string: input.contains("://") ? input : "https://\(input)")?
                    .host?.lowercased().replacingOccurrences(of: "*.", with: "") ?? ""
                let domain = input.isEmpty ? "" : host
                guard input.isEmpty || !domain.isEmpty else { return nil }

                guard let domainData = try? JSONEncoder().encode(domain),
                      let domainLiteral = String(data: domainData, encoding: .utf8) else { return nil }

                let runSource = "(() => {\n\(entry.source)\n})()"
                let execution: String
                if type == .documentIdle {
                    execution = """
                    const run = () => { \(runSource); };
                    if (typeof requestIdleCallback === 'function') {
                        requestIdleCallback(run);
                    } else {
                        setTimeout(run, 0);
                    }
                    """
                } else {
                    execution = "\(runSource);"
                }

                let wrappedSource = """
                \(userScriptMarker)\(entry.script.id.uuidString)
                (() => {
                    if (location.protocol !== 'http:' && location.protocol !== 'https:') return;
                    const domain = \(domainLiteral);
                    const host = location.hostname.toLowerCase();
                    if (domain && host !== domain && !host.endsWith('.' + domain)) return;
                    \(execution)
                })();
                """
                return WKUserScript(
                    source: wrappedSource,
                    injectionTime: type == .documentStart ? .atDocumentStart : .atDocumentEnd,
                    forMainFrameOnly: true,
                    in: WKContentWorld.world(name: "BalanceUserScript.\(entry.script.id.uuidString)")
                )
            }
            cachedUserScripts = (UserScriptStore.revision, desired)
        }

        let current = controller.userScripts.filter { $0.source.hasPrefix(userScriptMarker) }
        guard current.map(\.source) != desired.map(\.source) else { return }

        let otherScripts = controller.userScripts.filter { !$0.source.hasPrefix(userScriptMarker) }
        controller.removeAllUserScripts()
        for script in otherScripts { controller.addUserScript(script) }
        for script in desired { controller.addUserScript(script) }
    }

    private static var smartDarkSource: String? {
        let enabledHosts = SmartDarkModePreferences.enabledHosts
        guard !enabledHosts.isEmpty, let smartDarkScriptSource,
              let hosts = try? JSONEncoder().encode(enabledHosts),
              let hostLiteral = String(data: hosts, encoding: .utf8) else { return nil }
        return """
        \(smartDarkScriptMarker)if ((location.protocol === 'http:' || location.protocol === 'https:') && \(hostLiteral).includes(location.hostname.toLowerCase())) {
        \(smartDarkScriptSource)
        window.__balanceSmartDarkMode.setEnabled(true);
        }
        """
    }

    @discardableResult
    private static func synchronizeSmartDarkMode(on controller: WKUserContentController) -> Bool {
        let source = smartDarkSource
        let current = controller.userScripts.filter { $0.source.hasPrefix(smartDarkScriptMarker) }
        let desiredSources = source.map { [$0] } ?? []
        guard current.map(\.source) != desiredSources else { return false }
        let otherScripts = controller.userScripts.filter { !$0.source.hasPrefix(smartDarkScriptMarker) }
        controller.removeAllUserScripts()
        for script in otherScripts { controller.addUserScript(script) }
        if let source {
            controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        }
        return true
    }

    static func updateSmartDarkMode(on webView: WKWebView, for url: URL?) {
        guard synchronizeSmartDarkMode(on: webView.configuration.userContentController) else { return }
        if SmartDarkModePreferences.isEnabled(for: url), let source = smartDarkSource {
            webView.evaluateJavaScript(source, completionHandler: nil)
        } else {
            webView.evaluateJavaScript("window.__balanceSmartDarkMode?.setEnabled(false)", completionHandler: nil)
        }
    }
    static let pageScriptMessageHandlerNames = [
        "notificationRequestPermission", "notificationShow", "balanceLocation",
        "printPage", "webShare", "balancePermissionsQuery"
    ]
    static let internalScriptMessageHandlerNames = [
        "installExtension", "scrollObserver", "autofillRequest"
    ]
    static var usesLegacyGlobalPrivacyControl: Bool {
        if #available(macOS 27.0, iOS 27.0, *) {
            return false
        }
        return true
    }

    static func privacyRequest(_ request: URLRequest) -> URLRequest {
        guard usesLegacyGlobalPrivacyControl,
              Config.sharedDefaults?.bool(forKey: "globalPrivacyControl") == true else {
            return request
        }
        var request = request
        request.setValue("1", forHTTPHeaderField: "Sec-GPC")
        return request
    }

    let request: URLRequest
    @ObservedObject var state: BrowserState
    let navigationRevision: UInt
    @ObservedObject var permissions = SitePermissionStore.shared
    
    var priv: Bool = false
    var profile = ""
    var userAgent: String = ""

    init(
        request: URLRequest,
        state: BrowserState,
        navigationRevision: UInt? = nil,
        priv: Bool = false,
        profile: String = "",
        userAgent: String = ""
    ) {
        self.request = request
        self.state = state
        self.navigationRevision = navigationRevision ?? state.navigationRevision
        self.priv = priv
        self.profile = profile
        self.userAgent = userAgent
    }

    func makeCoordinator() -> Coordinator {
             if let coordinator = state.webView?.navigationDelegate as? Coordinator {
            return coordinator
        }
        return Coordinator(state: state, profile: profile, isPrivate: priv)
    }

    private func makeWebView(context: Context) -> WKWebView {
        if let webView = state.webView,
           webView.navigationDelegate === context.coordinator {
            return webView
        }
        let loadRequest = state.pendingWebViewRequest ?? request
        let dataProfileID = Self.dataProfileID(for: loadRequest.url, windowProfile: profile, isPrivate: priv)
        let requestedHost = loadRequest.url?.host ?? "default"
        let requestedAutoplaySetting = SitePermissionStore.shared.setting(
            for: requestedHost,
            type: "autoplay",
            defaultState: .allow
        )
        let requestedMediaTypes: WKAudiovisualMediaTypes = requestedAutoplaySetting == .allow ? [] : .all

        if let preloaded = (state.webView as? BrowserWKWebView)
            ?? (state.preloadedWebView as? BrowserWKWebView),
           dataProfileID == (priv ? nil : UUID(uuidString: profile)),
           preloaded.configuration.mediaTypesRequiringUserActionForPlayback == requestedMediaTypes {
            let host = requestedHost
            context.coordinator.autoplaySetting = requestedAutoplaySetting
            preloaded.downloadStore = DownloadStore(profile: profile)
            if !userAgent.isEmpty {
                preloaded.customUserAgent = userAgent
            } else {
                preloaded.customUserAgent = DEFAULT_USER_AGENT
            }
            let defaultZoom = SitePermissionStore.shared.zoomLevel(for: host)
            preloaded.pageZoom = CGFloat(defaultZoom) / 100.0
            preloaded.state = state
            preloaded.navigationDelegate = context.coordinator
            preloaded.uiDelegate = context.coordinator

            let userContentController = preloaded.configuration.userContentController
            for name in Self.pageScriptMessageHandlerNames {
                userContentController.removeScriptMessageHandler(forName: name)
                userContentController.add(context.coordinator, name: name)
            }
            userContentController.removeScriptMessageHandler(forName: "bookmarks", contentWorld: .page)
            userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "bookmarks")
            for name in Self.internalScriptMessageHandlerNames {
                userContentController.removeScriptMessageHandler(forName: name, contentWorld: Self.internalContentWorld)
                userContentController.add(context.coordinator, contentWorld: Self.internalContentWorld, name: name)
            }
            Self.synchronizeUserScripts(on: userContentController)
            Self.updateSmartDarkMode(on: preloaded, for: preloaded.url ?? request.url)
            
            DispatchQueue.main.async { [weak state, weak preloaded, weak coordinator = context.coordinator] in
                guard let state, let preloaded, let coordinator,
                      preloaded.navigationDelegate === coordinator else { return }
                state.attach(preloaded)
            }
            
            context.coordinator.observers = [
                preloaded.observe(\.estimatedProgress, options: .new) { [weak state] webView, _ in
                    DispatchQueue.main.async {
                        state?.progress = webView.estimatedProgress
                        state?.isLoading = webView.isLoading
                    }
                },
                preloaded.observe(\.title, options: .new) { [weak state] webView, _ in
                    DispatchQueue.main.async {
                        if state?.customTitle == nil { state?.title = webView.title ?? "Page" }
                    }
                },
                preloaded.observe(\.url, options: .new) { [weak state] webView, _ in
                    DispatchQueue.main.async {
                        state?.url = webView.url
                        if let extController = webView.configuration.webExtensionController, let state = state {
                            extController.didChangeTabProperties([.URL], for: state)
                        }
                    }
                },
                preloaded.observe(\.canGoBack, options: .new) { [weak state] webView, _ in
                    DispatchQueue.main.async { state?.canGoBack = webView.canGoBack }
                },
                preloaded.observe(\.canGoForward, options: .new) { [weak state] webView, _ in
                    DispatchQueue.main.async { state?.canGoForward = webView.canGoForward }
                },
                preloaded.observe(\.serverTrust, options: [.initial, .new]) { [weak state] webView, _ in
                    DispatchQueue.main.async { state?.serverTrust = webView.serverTrust }
                }
            ]
            
            if !state.isPrivateBrowsing {
                let manager = WebExtensionManager.shared
                let wasNewTab = manager.allTabs.insert(state).inserted
                if let extController = preloaded.configuration.webExtensionController {
                    manager.openWindowIfNeeded(for: extController)
                    if wasNewTab {
                        extController.didOpenTab(state)
                    }
                    extController.didActivateTab(state)
                }
            }
            
            context.coordinator.handledNavigationRevision = navigationRevision
            context.coordinator.dataProfileID = dataProfileID
            state.preloadedWebView = nil
            return preloaded
        }

        if let stalePreloaded = state.preloadedWebView {
            stalePreloaded.stopLoading()
            stalePreloaded.navigationDelegate = nil
            stalePreloaded.uiDelegate = nil
            stalePreloaded.removeFromSuperview()
            state.preloadedWebView = nil
        }

        let manager = WebExtensionManager.shared
        manager.loadAllFromDisk()
        let extensionControllerKey = profile
        let extensionController = priv ? nil : manager.controller(for: extensionControllerKey)
        let extensionContext = loadRequest.url.flatMap { extensionController?.extensionContext(for: $0) }
        let config = extensionContext?.webViewConfiguration ?? WKWebViewConfiguration()
        
        config.allowsAirPlayForMediaPlayback = true

        if #available(macOS 27.0, iOS 27.0, *) {
            config.defaultWebpagePreferences.globalPrivacyControlEnabled = Config.sharedDefaults?.bool(forKey: "globalPrivacyControl") ?? false
        }

#if os(iOS)
        config.allowsPictureInPictureMediaPlayback = true
#endif

        if UserDefaults.standard.bool(forKey: "developerMode") {
            config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        }
        config.preferences.setValue(true, forKey: "fullScreenEnabled")
        if #available(macOS 12.3, iOS 15.0, *) {
            config.preferences.isElementFullscreenEnabled = true
        }
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        
        // Media configurations useful for DRM / FairPlay streams
        let host = requestedHost
        
        let autoplaySetting = SitePermissionStore.shared.setting(for: host, type: "autoplay", defaultState: .allow)
        if autoplaySetting == .allow {
            config.mediaTypesRequiringUserActionForPlayback = []
        } else {
            config.mediaTypesRequiringUserActionForPlayback = .all
        }
        context.coordinator.autoplaySetting = autoplaySetting
        
        config.allowsAirPlayForMediaPlayback = true
        
        // Register script message handlers
        for name in Self.pageScriptMessageHandlerNames {
            config.userContentController.add(context.coordinator, name: name)
        }
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "bookmarks")
        for name in Self.internalScriptMessageHandlerNames {
            config.userContentController.add(context.coordinator, contentWorld: Self.internalContentWorld, name: name)
        }
        
        if !BrowserScripts.preload.isEmpty {
            let preloadScript = WKUserScript(source: BrowserScripts.preload, injectionTime: .atDocumentStart, forMainFrameOnly: false)
            config.userContentController.addUserScript(preloadScript)
        }
        
        Self.synchronizeSmartDarkMode(on: config.userContentController)

        let notificationsSetting = SitePermissionStore.shared.mediaPermission(for: host, type: "notifications")
        let notifSettingStr = notificationsSetting == .allow ? "granted" : (notificationsSetting == .deny ? "denied" : "default")
        if notifSettingStr != "default" {
            let notifInitScript = WKUserScript(
                source: "window.__balanceSetNotificationPermission && window.__balanceSetNotificationPermission('\(notifSettingStr)');",
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
            config.userContentController.addUserScript(notifInitScript)
        }
        
        // WebKit provides both GPC signals on macOS and iOS 27 and later.
        let gpcEnabled = Config.sharedDefaults?.bool(forKey: "globalPrivacyControl") ?? false
        if Self.usesLegacyGlobalPrivacyControl && gpcEnabled {
            let gpcScript = WKUserScript(
                source: "Object.defineProperty(Navigator.prototype, 'globalPrivacyControl', { get: function() { return true; }, configurable: true });",
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
            config.userContentController.addUserScript(gpcScript)
        }
        
        if !priv,
           Config.defaults.bool(forKey: "exposeBookmarksToHomepage"),
           let homepageString = Config.defaults.string(forKey: "homepage"),
           Config.defaults.string(forKey: "approvedBookmarkHomepage") == homepageString,
           let homepageURL = URL(string: homepageString),
           let scheme = homepageURL.scheme?.lowercased(), scheme == "https",
           let host = homepageURL.host?.lowercased(),
           let scriptPath = Bundle.main.url(forResource: "bookmarks", withExtension: "js"),
           let script = try? String(contentsOf: scriptPath, encoding: .utf8),
           let originData = try? JSONSerialization.data(withJSONObject: [scheme, host, homepageURL.port ?? (scheme == "https" ? 443 : 80)]),
           let origin = String(data: originData, encoding: .utf8) {
            let source = """
            (() => {
                const [scheme, host, port] = \(origin);
                if (location.protocol !== scheme + ':' || location.hostname.toLowerCase() !== host ||
                    Number(location.port || (scheme === 'https' ? 443 : 80)) !== port) return;
                \(script)
            })();
            """
            config.userContentController.addUserScript(WKUserScript(
                source: source,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            ))
        }

        // Chrome Web Store integration: Pass installed extension IDs
        let installedIDs = WebExtensionManager.shared.contexts.compactMap { context -> String? in
            for component in context.baseURL.pathComponents.reversed() {
                if component.count == 32 && component.allSatisfy({ $0.isLowercase && $0.isLetter }) {
                    return component
                }
            }
            return context.baseURL.lastPathComponent
        }
        let idsStr = installedIDs.map { "\"\($0)\"" }.joined(separator: ",")
        let cwsExtScript = WKUserScript(
            source: "window.balanceInstalledExtensions = [\(idsStr)];",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
            in: Self.internalContentWorld
        )
        config.userContentController.addUserScript(cwsExtScript)
        
        // 2. Inject document-end scripts (Scroll observer, Autofill, Chrome Web Store UI)
        if !BrowserScripts.documentEnd.isEmpty {
            let documentEndScript = WKUserScript(source: BrowserScripts.documentEnd, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.internalContentWorld)
            config.userContentController.addUserScript(documentEndScript)
        }
        Self.synchronizeUserScripts(on: config.userContentController)
        
        if !priv {
            manager.activeTab = state
        }
        
        if priv {
            config.websiteDataStore = .nonPersistent()
        } else if let dataProfileID {
            config.websiteDataStore = storedProfile(withID: dataProfileID)?.isEphemeral == true
                ? .nonPersistent()
                : WKWebsiteDataStore(forIdentifier: dataProfileID)
        } else {
            config.websiteDataStore = .default()
        }
        context.coordinator.dataProfileID = dataProfileID
        
        if !priv, extensionContext == nil {
            config.webExtensionController = extensionController
        }
        config.webExtensionController?.delegate = manager

        let webView = BrowserWKWebView(frame: .zero, configuration: config)
        webView.downloadStore = DownloadStore(profile: profile)
        webView.isInspectable = Config.defaults.bool(forKey: "developerMode")
        if !userAgent.isEmpty {
            webView.customUserAgent = userAgent
        } else {
            webView.customUserAgent = DEFAULT_USER_AGENT
        }
        
        let defaultZoom = SitePermissionStore.shared.zoomLevel(for: host)
        webView.pageZoom = CGFloat(defaultZoom) / 100.0
        webView.state = state
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator

        state.underlyingWebView = webView

        DispatchQueue.main.async { [weak state, weak webView, weak coordinator = context.coordinator] in
            guard let state, let webView, let coordinator,
                  state.underlyingWebView === webView,
                  webView.navigationDelegate === coordinator else { return }
            state.attach(webView)
        }
        
        if !priv {
            let manager = WebExtensionManager.shared
            let extController = manager.controller(for: extensionControllerKey)
            manager.openWindowIfNeeded(for: extController)
            manager.allTabs.insert(state)
            extController.didOpenTab(state)
            extController.didActivateTab(state)
            manager.activeTab = state
        }

        context.coordinator.observers = [
            webView.observe(\.estimatedProgress, options: .new) { [weak state] webView, _ in
                DispatchQueue.main.async {
                    state?.progress = webView.estimatedProgress
                    state?.isLoading = webView.isLoading
                }
            },
            webView.observe(\.title, options: .new) { [weak state] webView, _ in
                DispatchQueue.main.async {
                    if state?.customTitle == nil { state?.title = webView.title ?? "Page" }
                }
            },
            webView.observe(\.url, options: .new) { [weak state] webView, _ in
                DispatchQueue.main.async {
                    state?.url = webView.url
                    if let extController = webView.configuration.webExtensionController, let state = state {
                        extController.didChangeTabProperties([.URL], for: state)
                    }
                }
            },
            webView.observe(\.canGoBack, options: .new) { [weak state] webView, _ in
                DispatchQueue.main.async { state?.canGoBack = webView.canGoBack }
            },
            webView.observe(\.canGoForward, options: .new) { [weak state] webView, _ in
                DispatchQueue.main.async { state?.canGoForward = webView.canGoForward }
            },
            webView.observe(\.serverTrust, options: [.initial, .new]) { [weak state] webView, _ in
                DispatchQueue.main.async { state?.serverTrust = webView.serverTrust }
            }
        ]
        
        webView.allowsBackForwardNavigationGestures = true
        
            let base = try? FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )

            let dir = base?.appendingPathComponent("ContentBlockers", isDirectory: true)
        
            let blockersEnabled = SitePermissionStore.shared.toggleState(for: host, type: "contentblockers", defaultState: .enabled) == .enabled
            context.coordinator.contentBlockersEnabled = blockersEnabled
            Self.configureContentBlockers(on: webView, enabled: blockersEnabled, directory: dir, reloadWhenReady: false, coordinator: context.coordinator)
        
        context.coordinator.handledNavigationRevision = navigationRevision
        if let url = loadRequest.url, url.isFileURL {
            let manager = LocalFileAccessManager.shared
            if let accessURL = manager.grantedAccessURL(for: url) {
                // Already have a cached bookmark or powerbox grant — load immediately.
                webView.loadFileURL(url, allowingReadAccessTo: accessURL)
            } else {
                // No existing grant: show NSOpenPanel so the user can pick the project
                // root. This is required for MAS sandbox compliance.
                let suggested = url.deletingLastPathComponent()
                Task { @MainActor in
                    manager.requestDirectoryAccess(suggestedDirectory: suggested) { accessURL in
                        guard let accessURL else { return }
                        webView.loadFileURL(url, allowingReadAccessTo: accessURL)
                    }
                }
            }
        } else {
            webView.load(Self.privacyRequest(loadRequest))
        }
        state.pendingWebViewRequest = nil
        return webView
    }

    private func updateWebView(_ webView: WKWebView, context: Context) {
        let nsView = webView
        Self.updateSmartDarkMode(on: nsView, for: nsView.url ?? request.url)
        let host = nsView.url?.host ?? request.url?.host ?? "default"
        
        let siteZoom = SitePermissionStore.shared.zoomLevel(for: host)
        let targetZoom = CGFloat(siteZoom) / 100.0
        if nsView.pageZoom != targetZoom {
            nsView.pageZoom = targetZoom
        }
        if context.coordinator.state.zoomLevel != targetZoom {
            DispatchQueue.main.async {
                context.coordinator.state.zoomLevel = targetZoom
            }
        }
        
        let autoplaySetting = SitePermissionStore.shared.setting(for: host, type: "autoplay", defaultState: .allow)
        let requestedMediaTypes: WKAudiovisualMediaTypes = autoplaySetting == .allow ? [] : .all
        if nsView.configuration.mediaTypesRequiringUserActionForPlayback != requestedMediaTypes,
           !context.coordinator.isRebuildingForAutoplay {
            context.coordinator.isRebuildingForAutoplay = true
            if autoplaySetting == .block {
                nsView.evaluateJavaScript("document.querySelectorAll('video, audio').forEach(function(v) { if (!v.paused) v.pause(); });", completionHandler: nil)
            }
            let targetURL = nsView.url ?? context.coordinator.state.url ?? request.url
            DispatchQueue.main.async { [weak state = context.coordinator.state] in
                guard let state, let targetURL else { return }
                state.rebuildWebView(to: targetURL)
            }
        }

        context.coordinator.syncNotificationPermission(in: nsView)

        let blockersEnabled = SitePermissionStore.shared.toggleState(for: host, type: "contentblockers", defaultState: .enabled) == .enabled
        if context.coordinator.contentBlockersEnabled != blockersEnabled {
            context.coordinator.contentBlockersEnabled = blockersEnabled
            let base = try? FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let directory = base?.appendingPathComponent("ContentBlockers", isDirectory: true)
            Self.configureContentBlockers(on: nsView, enabled: blockersEnabled, directory: directory, reloadWhenReady: true, coordinator: context.coordinator)
        }

        if context.coordinator.handledNavigationRevision != navigationRevision {
            context.coordinator.handledNavigationRevision = navigationRevision
            if let url = request.url,
               Self.dataProfileID(for: url, windowProfile: profile, isPrivate: priv) != context.coordinator.dataProfileID {
                DispatchQueue.main.async { [weak state = context.coordinator.state] in
                    guard let state, state.navigationRevision == navigationRevision else { return }
                    state.rebuildWebView(for: request)
                }
                return
            }
            if let url = request.url, url.isFileURL {
                let manager = LocalFileAccessManager.shared
                if let accessURL = manager.grantedAccessURL(for: url) {
                    // Already have a cached bookmark or powerbox grant — load immediately.
                    nsView.loadFileURL(url, allowingReadAccessTo: accessURL)
                } else {
                    // No existing grant: show NSOpenPanel so the user can pick the project
                    // root. This is required for MAS sandbox compliance.
                    let suggested = url.deletingLastPathComponent()
                    Task { @MainActor in
                        manager.requestDirectoryAccess(suggestedDirectory: suggested) { accessURL in
                            guard let accessURL else { return }
                            nsView.loadFileURL(url, allowingReadAccessTo: accessURL)
                        }
                    }
                }
            } else {
                nsView.load(Self.privacyRequest(request))
            }
        }
    }

    private static func dismantleWebView(_ nsView: WKWebView, coordinator: Coordinator) {
        let state = coordinator.state
        guard !state.hasCleanedUp else { return }

        nsView.removeFromSuperview()
        if state.webView == nil && state.underlyingWebView === nsView {
            state.webView = nsView
        }
    }

    #if canImport(AppKit)
    func makeNSView(context: Context) -> WKWebView { makeWebView(context: context) }
    func updateNSView(_ webView: WKWebView, context: Context) { updateWebView(webView, context: context) }
    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        dismantleWebView(webView, coordinator: coordinator)
    }
    #else
    func makeUIView(context: Context) -> WKWebView { makeWebView(context: context) }
    func updateUIView(_ webView: WKWebView, context: Context) { updateWebView(webView, context: context) }
    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        dismantleWebView(webView, coordinator: coordinator)
    }
    #endif

    static let scriptMessageHandlerNames = pageScriptMessageHandlerNames + internalScriptMessageHandlerNames + ["bookmarks"]

    private static func configureContentBlockers(
        on webView: WKWebView,
        enabled: Bool,
        directory: URL?,
        reloadWhenReady: Bool,
        coordinator: Coordinator
    ) {
        let controller = webView.configuration.userContentController
        controller.removeAllContentRuleLists()

        guard enabled, let directory else {
            if reloadWhenReady { webView.reload() }
            return
        }

        // Reading every blocklist file and handing it to WebKit can mean multiple
        // megabytes of disk I/O and JSON parsing (blocklists can have tens of
        // thousands of rules). Do all of that off the main thread so opening a
        // tab, or the page load that's about to start, is never stalled on it.
        // WKContentRuleListStore.compileContentRuleList already validates the
        // JSON itself, so there's no need to parse it twice with
        // JSONSerialization first.
        DispatchQueue.global(qos: .userInitiated).async {
            let items: [URL]
            do {
                items = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                    .filter { $0.pathExtension.lowercased() == "json" }
            } catch {
                print("Error reading content blocker directory: \(error.localizedDescription)")
                if reloadWhenReady {
                    DispatchQueue.main.async { [weak webView = webView] in webView?.reload() }
                }
                return
            }

            let group = DispatchGroup()
            var compiledLists: [WKContentRuleList] = []
            let lock = NSLock()

            for item in items {
                guard let json = try? String(contentsOf: item, encoding: .utf8) else {
                    print("Could not read content blocker file: \(item.lastPathComponent)")
                    continue
                }

                group.enter()
                let identifier = ContentBlockerRuleStore.identifier(for: item)
                WKContentRuleListStore.default().compileContentRuleList(
                    forIdentifier: identifier,
                    encodedContentRuleList: json
                ) { ruleList, error in
                    defer { group.leave() }
                    if let ruleList {
                        lock.lock()
                        compiledLists.append(ruleList)
                        lock.unlock()
                    } else if let error {
                        print("Failed to compile \(item.lastPathComponent): \(error.localizedDescription)")
                    }
                }
            }

            group.notify(queue: .main) { [weak webView = webView, weak coordinator = coordinator] in
                guard let webView, coordinator?.contentBlockersEnabled == enabled else { return }
                for ruleList in compiledLists {
                    webView.configuration.userContentController.add(ruleList)
                }
                if reloadWhenReady {
                    webView.reload()
                }
            }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler, WKScriptMessageHandlerWithReply, CLLocationManagerDelegate {
        
        var observers: [NSKeyValueObservation] = []
        let downloadStore: DownloadStore
        var locationManager: CLLocationManager?
        

        let state: BrowserState
        let isPrivate: Bool
        var downloads: Set<WKDownload> = []
        var handledNavigationRevision: UInt?
        var lastFailedURL: URL?
        var contentBlockersEnabled: Bool?
        var autoplaySetting: SettingState?
        var isRebuildingForAutoplay = false
        var dataProfileID: UUID?
        let profile: String
        #if canImport(AppKit)
        var activeShareDelegates: [NSSharingServicePicker: WebShareDelegate] = [:]
        #endif

        func syncNotificationPermission(in webView: WKWebView) {
            guard let host = webView.url?.host else { return }
            let state = SitePermissionStore.shared.mediaPermission(for: host, type: "notifications")
            let value = state == .allow ? "granted" : (state == .deny ? "denied" : "default")
            webView.evaluateJavaScript("window.__balanceSetNotificationPermission?.('\(value)')", completionHandler: nil)
        }

        init(state: BrowserState, profile: String, isPrivate: Bool) {
            self.state = state
            self.profile = profile
            self.isPrivate = isPrivate
            self.downloadStore = DownloadStore(profile: profile)
            super.init()
        }
        
        var activeLocationRequests: [(id: Int, isWatch: Bool)] = []
        
        
        func sendLocationToJS(id: Int, location: CLLocation) {
            let lat = location.coordinate.latitude
            let lng = location.coordinate.longitude
            let acc = location.horizontalAccuracy
            state.webView?.evaluateJavaScript("if (window.__balanceLocationCallback) window.__balanceLocationCallback(\(id), 0, \(lat), \(lng), \(acc));", completionHandler: nil)
        }
        
        func sendLocationErrorToJS(id: Int, errorCode: Int) {
            state.webView?.evaluateJavaScript("if (window.__balanceLocationCallback) window.__balanceLocationCallback(\(id), \(errorCode), 0, 0, 0);", completionHandler: nil)
        }

        func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            guard let loc = locations.last else { return }
            for req in activeLocationRequests {
                sendLocationToJS(id: req.id, location: loc)
            }
            activeLocationRequests.removeAll { !$0.isWatch }
            if activeLocationRequests.isEmpty {
                manager.stopUpdatingLocation()
            }
        }
        
        func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
            for req in activeLocationRequests {
                sendLocationErrorToJS(id: req.id, errorCode: 2)
            }
            activeLocationRequests.removeAll()
            manager.stopUpdatingLocation()
        }
        

        
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "installExtension", let extId = message.body as? String {
                guard message.frameInfo.isMainFrame,
                      message.frameInfo.securityOrigin.host == "chromewebstore.google.com",
                      extId.range(of: #"^[a-p]{32}$"#, options: .regularExpression) != nil else {
                    return
                }
                #if arch(arm64)
                let arch = "arm64"
                #else
                let arch = "x86-64"
                #endif
                let urlStr = "https://clients2.google.com/service/update2/crx?response=redirect&os=mac&arch=\(arch)&os_arch=\(arch)&nacl_arch=arm&prod=chromecrx&prodchannel=&prodversion=133.0.0.0&lang=en-US&acceptformat=crx2,crx3&x=id=\(extId)%26installsource=ondemand%26uc"
                
                if let url = URL(string: urlStr) {
                    CRXInstaller.install(fromRemote: url)
                }
            } else if message.name == "autofillRequest", let dict = message.body as? [String: Any] {
                guard AutofillPreferences.isEnabled else {
                    AutofillPopoverManager.shared.hide()
                    return
                }

                guard let x = dict["x"] as? Double,
                      let y = dict["y"] as? Double,
                      let width = dict["width"] as? Double,
                      let height = dict["height"] as? Double else { return }
                
                let inputType = (dict["type"] as? String) ?? "text"
                let inputLabel = (dict["label"] as? String) ?? ""
                let currentValue = (dict["value"] as? String) ?? ""
                let hasPassword = (dict["hasPassword"] as? Bool) ?? (inputType == "password")
                let isPasswordField = inputType == "password"
                
                DispatchQueue.main.async {
                    guard let webView = self.state.webView ?? (message.webView as? BrowserWKWebView) ?? message.webView else { return }
                    let frameHost = message.frameInfo.securityOrigin.host.lowercased()
                    let host = frameHost.isEmpty ? (webView.url?.host?.lowercased() ?? "") : frameHost
                    
                    let zoom = webView.pageZoom
                    let rect = CGRect(x: x * zoom, y: y * zoom, width: width * zoom, height: height * zoom)
                    let credentials = (!frameHost.isEmpty && (hasPassword || isPasswordField))
                        ? PasswordManager.shared.credentials(for: frameHost) : []
                    let autofillItems = AutoFillStore.getMatching(type: inputType, label: inputLabel.isEmpty ? nil : inputLabel)
                    
                    guard hasPassword || isPasswordField || !credentials.isEmpty || !autofillItems.isEmpty else {
                        return
                    }
                    
                    let frameInfo = message.frameInfo
                    let pageURL = webView.url
                    
                    AutofillPopoverManager.shared.show(
                        relativeTo: rect,
                        in: webView,
                        domain: host,
                        inputType: inputType,
                        inputLabel: inputLabel,
                        currentValue: currentValue,
                        credentials: credentials,
                        autofillItems: autofillItems,
                        onSelectCredential: { [weak self = self] cred in
                            guard let currentWebView = self?.state.webView,
                                  currentWebView === webView,
                                  currentWebView.url == pageURL,
                                  !frameHost.isEmpty else { return }
                            let pass = PasswordManager.shared.fetchPasswordData(for: cred.username, domain: host) ?? ""
                            guard !pass.isEmpty else { return }
                            let credentialsArray = [cred.username, pass]
                            if let data = try? JSONSerialization.data(withJSONObject: credentialsArray),
                               let jsonStr = String(data: data, encoding: .utf8) {
                                let js = "window.__balanceAutofill(\(jsonStr)[0], \(jsonStr)[1]);"
                                currentWebView.evaluateJavaScript(js, in: frameInfo, in: BrowserWebView.internalContentWorld, completionHandler: { _ in })
                            }
                        },
                        onSelectAutofillData: { [weak self = self] autofillValue in
                            if let data = try? JSONSerialization.data(withJSONObject: [autofillValue]),
                                  let jsonStr = String(data: data, encoding: .utf8) {
                                let js = "window.__balancePopulateActiveField(\(jsonStr)[0]);"
                                self?.state.webView?.evaluateJavaScript(js, in: frameInfo, in: BrowserWebView.internalContentWorld, completionHandler: { _ in })
                            }
                        },
                        onSavePassword: { [weak self = self] in
                            self?.state.webView?.evaluateJavaScript("window.__balanceGetFormValues()", in: frameInfo, in: BrowserWebView.internalContentWorld) { result in
                                switch result {
                                case .success(let res):
                                    if let dict = res as? [String: String], let u = dict["username"], let p = dict["password"] {
                                        PasswordManager.shared.savePassword(username: u, passwordString: p, domain: host)
                                    }
                                case .failure(let error):
                                    print("evaluateJavaScript error: \(error)")
                                }
                            }
                        },
                        onSaveAutofill: { data, type, label in
                            AutoFillStore.add(data: data, type: type, label: label.isEmpty ? nil : label)
                        }
                    )
                }
            } else if message.name == "scrollObserver", let dict = message.body as? [String: Any] {
                guard message.frameInfo.isMainFrame else { return }
                if let x = dict["x"] as? NSNumber, let y = dict["y"] as? NSNumber {
                    DispatchQueue.main.async {
                        self.state.scrollX = x.intValue
                        self.state.scrollY = y.intValue
                    }
                }
            } else if message.name == "balanceLocation", let dict = message.body as? [String: Any] {
                guard message.frameInfo.isMainFrame else { return }
                guard let type = dict["type"] as? String, let id = dict["id"] as? Int else { return }
                
                DispatchQueue.main.async {
                    if type == "clear" {
                        self.activeLocationRequests.removeAll { $0.id == id }
                        if self.activeLocationRequests.isEmpty {
                            self.locationManager?.stopUpdatingLocation()
                        }
                        return
                    }
                    
                    self.activeLocationRequests.append((id: id, isWatch: type == "watch"))
                    
                    if self.locationManager == nil {
                        self.locationManager = CLLocationManager()
                        self.locationManager?.delegate = self
                    }
                    self.locationManager?.requestWhenInUseAuthorization()
                    self.locationManager?.startUpdatingLocation()
                    
                    if let loc = self.locationManager?.location {
                        self.sendLocationToJS(id: id, location: loc)
                    }
                }
            } else if message.name == "notificationRequestPermission", let dict = message.body as? [String: Any], let id = dict["id"] as? String {
                guard message.frameInfo.isMainFrame else { return }
                DispatchQueue.main.async {
                    if let webView = self.state.webView, let host = webView.url?.host {
                        let handleResult: (PermissionState) -> Void = { newState in
                            SitePermissionStore.shared.setMediaPermission(for: host, type: "notifications", state: newState)
                            let resultStr = newState == .allow ? "granted" : (newState == .deny ? "denied" : "default")
                            webView.evaluateJavaScript("if (window['__balanceNotificationCallback_\(id)']) { window['__balanceNotificationCallback_\(id)']('\(resultStr)'); }", completionHandler: nil)
                        }
                        
                        let currentState = SitePermissionStore.shared.mediaPermission(for: host, type: "notifications")
                        if currentState == .ask {
                            SwiftUIPresentationCenter.shared.permission("Allow \"\(host)\" to show notifications?", tabID: self.state.tabID) {
                                handleResult($0 ? .allow : .deny)
                            }
                        } else {
                            handleResult(currentState)
                        }
                    }
                }
            } else if message.name == "notificationShow", let dict = message.body as? [String: Any], let title = dict["title"] as? String {
                guard message.frameInfo.isMainFrame else { return }
                DispatchQueue.main.async {
                    if let webView = self.state.webView, let host = webView.url?.host {
                        let currentState = SitePermissionStore.shared.mediaPermission(for: host, type: "notifications")
                        if currentState == .allow {
                            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
                                if granted {
                                    let content = UNMutableNotificationContent()
                                    content.title = title
                                    if let body = dict["body"] as? String {
                                        content.body = body
                                    }
                                    if let urlStr = webView.url?.absoluteString {
                                        content.userInfo = ["url": urlStr]
                                    }
                                    let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
                                    UNUserNotificationCenter.current().add(request)
                                }
                            }
                        }
                    }
                }
            } else if message.name == "printPage" {
                #if canImport(AppKit)
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    guard let webView = self.state.webView ?? (message.webView as? BrowserWKWebView) ?? message.webView else { return }
                    
                    let printInfo = NSPrintInfo()
                    let operation = webView.printOperation(with: printInfo)
                    
                    operation.view?.frame = webView.bounds
                    operation.view?.layoutSubtreeIfNeeded()
                    
                    operation.showsPrintPanel = true
                    operation.showsProgressPanel = true
                    
                    if let window = webView.window {
                        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
                    } else {
                        operation.run()
                    }
                }
                #else
                state.webView?.evaluateJavaScript("window.print()")
                #endif
            } else if message.name == "webShare", let dict = message.body as? [String: Any], let id = dict["id"] as? String {
                #if canImport(AppKit)
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    guard let webView = self.state.webView ?? (message.webView as? BrowserWKWebView) ?? message.webView else { return }
                    
                    var items: [Any] = []
                    if let urlStr = dict["url"] as? String, !urlStr.isEmpty, let url = URL(string: urlStr) {
                        items.append(url)
                    }
                    if let text = dict["text"] as? String, !text.isEmpty {
                        items.append(text)
                    } else if let title = dict["title"] as? String, !title.isEmpty, items.isEmpty {
                        items.append(title)
                    }
                    
                    guard !items.isEmpty else {
                        webView.evaluateJavaScript("if (window['__balanceShareCallback_\(id)']) { window['__balanceShareCallback_\(id)'](false, 'No items to share'); }", completionHandler: nil)
                        return
                    }
                    
                    let picker = NSSharingServicePicker(items: items)
                    let delegate = WebShareDelegate { [weak self, weak picker] success in
                        webView.evaluateJavaScript("if (window['__balanceShareCallback_\(id)']) { window['__balanceShareCallback_\(id)'](\(success), \(success ? "null" : "'Share canceled'")); }", completionHandler: nil)
                        if let picker = picker {
                            self?.activeShareDelegates.removeValue(forKey: picker)
                        }
                    }
                    picker.delegate = delegate
                    self.activeShareDelegates[picker] = delegate
                    
                    let bounds = webView.bounds
                    let targetRect = NSRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
                    picker.show(relativeTo: targetRect, of: webView, preferredEdge: .minY)
                }
                #else
                state.webView?.evaluateJavaScript("if (window['__balanceShareCallback_\(id)']) { window['__balanceShareCallback_\(id)'](false, 'Use the Share menu'); }")
                #endif
            } else if message.name == "balancePermissionsQuery", let dict = message.body as? [String: Any], let id = dict["id"] as? String, let name = dict["name"] as? String {
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    guard let webView = self.state.webView ?? (message.webView as? BrowserWKWebView) ?? message.webView else { return }
                    let host = webView.url?.host ?? ""
                    
                    let permState: PermissionState
                    switch name {
                    case "geolocation":
                        permState = SitePermissionStore.shared.mediaPermission(for: host, type: "location")
                    case "notifications":
                        permState = SitePermissionStore.shared.mediaPermission(for: host, type: "notifications")
                    case "camera":
                        permState = SitePermissionStore.shared.mediaPermission(for: host, type: "camera")
                    case "microphone":
                        permState = SitePermissionStore.shared.mediaPermission(for: host, type: "microphone")
                    default:
                        permState = .ask
                    }
                    
                    let stateStr: String
                    switch permState {
                    case .allow:
                        stateStr = "granted"
                    case .deny:
                        stateStr = "denied"
                    case .ask:
                        stateStr = "prompt"
                    }
                    
                    webView.evaluateJavaScript("if (window['__balancePermCallback_\(id)']) { window['__balancePermCallback_\(id)']('\(stateStr)'); }", completionHandler: nil)
                }
            }
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage,
                                   replyHandler: @escaping (Any?, String?) -> Void) {
            guard message.name == "bookmarks" else {
                replyHandler(["error": "Unknown message handler"], nil)
                return
            }
            guard !isPrivate,
                  Config.defaults.bool(forKey: "exposeBookmarksToHomepage"),
                  message.frameInfo.isMainFrame,
                  let homepageString = Config.defaults.string(forKey: "homepage"),
                  Config.defaults.string(forKey: "approvedBookmarkHomepage") == homepageString,
                  let homepageURL = URL(string: homepageString),
                  let scheme = homepageURL.scheme?.lowercased(), scheme == "https",
                  let host = homepageURL.host?.lowercased(),
                  message.frameInfo.securityOrigin.protocol.lowercased() == scheme,
                  message.frameInfo.securityOrigin.host.lowercased() == host,
                  (message.frameInfo.securityOrigin.port == (homepageURL.port ?? 0) ||
                   (homepageURL.port == nil && message.frameInfo.securityOrigin.port == (scheme == "https" ? 443 : 80))) else {
                replyHandler(["error": "Bookmarks are unavailable on this page"], nil)
                return
            }
            guard let body = message.body as? [String: Any],
                  let action = body["action"] as? String else {
                replyHandler(["error": "Invalid bookmark request"], nil)
                return
            }

            let store = BookmarkStore(profile: profile)
            switch action {
            case "get":
                let bookmarks = store.items.map { bookmark in
                    ["id": bookmark.id.uuidString, "name": bookmark.title, "url": bookmark.url]
                }
                replyHandler(["bookmarks": bookmarks], nil)
            case "open":
                guard let idString = body["id"] as? String,
                      let id = UUID(uuidString: idString),
                      let bookmark = store.items.first(where: { $0.id == id }),
                      let url = URL(string: bookmark.url),
                      let scheme = url.scheme?.lowercased(), ["http", "https", "file"].contains(scheme) else {
                    replyHandler(["error": "Bookmark not found or URL is invalid"], nil)
                    return
                }
                replyHandler(["success": true], nil)
                DispatchQueue.main.async { [weak self] in
                    self?.state.navigate(to: url)
                }
            default:
                replyHandler(["error": "Unknown bookmark action"], nil)
            }
        }





        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            state.isLoading = true
            state.serverTrust = webView.serverTrust
            state.failedToLoad = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            print("didFailProvisionalNavigation:", error)
            state.isLoading = false
            state.failedToLoad = showErrorPageIfNeeded(webView, error: error as NSError)
        }
        
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            print("didFail:", error)
            state.isLoading = false
            state.failedToLoad = showErrorPageIfNeeded(webView, error: error as NSError)
        }

        private func showErrorPageIfNeeded(_ webView: WKWebView, error: NSError) -> Bool {
            guard let kind = ErrorPageBuilder.classify(error) else { return false }

            let failedURL = (error.userInfo[NSURLErrorFailingURLErrorKey] as? URL)
                ?? webView.url
                ?? state.url
            lastFailedURL = failedURL

            let html = ErrorPageBuilder.html(for: kind, url: failedURL)


            let responseURL = failedURL ?? URL(string: "about:blank")!
            var request = URLRequest(url: responseURL)
            request.setValue("1", forHTTPHeaderField: BrowserWebView.errorPageRequestHeader)
            webView.loadSimulatedRequest(request, responseHTML: html)
            return true
        }
        
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            state.isLoading = false
            state.url = webView.url
            if state.hidesHomepageURL {
                state.hasFinishedHiddenHomepageNavigation = true
            }
            state.serverTrust = webView.serverTrust
            syncNotificationPermission(in: webView)
            if state.customTitle == nil {
                state.title = webView.title ?? "Page"
            }
            if let x = state.restoredScrollX, let y = state.restoredScrollY {
                webView.evaluateJavaScript("window.scrollTo(\(x), \(y));", completionHandler: nil)
                state.restoredScrollX = nil
                state.restoredScrollY = nil
            }
            
            let host = webView.url?.host ?? "default"
            let p = profile.isEmpty ? "default" : profile
            
            let siteZoom = SitePermissionStore.shared.zoomLevel(for: host)
            let targetZoom = CGFloat(siteZoom) / 100.0
            if webView.pageZoom != targetZoom {
                webView.pageZoom = targetZoom
            }
            if state.zoomLevel != targetZoom {
                state.zoomLevel = targetZoom
            }
            let settingsKey = "boost_\(p)_\(host)"
            
            let hexColor = Config.sharedDefaults?.string(forKey: "\(settingsKey)_color")
            let fontName = Config.sharedDefaults?.string(forKey: "\(settingsKey)_font")
            let customCSS = Config.sharedDefaults?.string(forKey: "\(settingsKey)_css")
            
            if hexColor != nil || fontName != nil || customCSS != nil {
                var css = ""
                if let hexColor = hexColor {
                    css += "body { background-color: \(hexColor) !important; }\n"
                }
                if let fontName = fontName {
                    css += "* { font-family: \"\(fontName)\", -apple-system, sans-serif !important; }\n"
                }
                if let customCSS = customCSS {
                    css += customCSS + "\n"
                }
                
                guard let cssEncodedData = try? JSONEncoder().encode(css),
                      let jsCSSString = String(data: cssEncodedData, encoding: .utf8) else { return }
                
                let jsCode = """
                (function() {
                    var styleId = 'app-boost-style-override';
                    var styleElement = document.getElementById(styleId);
                    
                    if (!styleElement) {
                        styleElement = document.createElement('style');
                        styleElement.id = styleId;
                        document.head.appendChild(styleElement);
                    }
                    
                    styleElement.textContent = \(jsCSSString);
                })();
                """
                webView.evaluateJavaScript(jsCode, completionHandler: nil)
            }
        }


        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            state.url = webView.url
            state.serverTrust = webView.serverTrust
            syncNotificationPermission(in: webView)
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     preferences: WKWebpagePreferences,
                     decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {

            if #available(macOS 27.0, iOS 27.0, *) {
                preferences.globalPrivacyControlEnabled = Config.sharedDefaults?.bool(forKey: "globalPrivacyControl") ?? false
            }

            if navigationAction.navigationType == .linkActivated,
                navigationAction.targetFrame?.isMainFrame == true,
                let destination = navigationAction.request.url,
                let source = navigationAction.sourceFrame.request.url {

                 state.referrers[destination] = source
             }
            
            if navigationAction.request.value(forHTTPHeaderField: BrowserWebView.errorPageRequestHeader) == "1" {
                decisionHandler(.allow, preferences)
                return
            }

            if navigationAction.targetFrame?.isMainFrame == true,
               let url = navigationAction.request.url,
               BrowserWebView.dataProfileID(for: url, windowProfile: profile, isPrivate: isPrivate) != dataProfileID {
                decisionHandler(.cancel, preferences)
                DispatchQueue.main.async { [weak state = self.state, weak webView] in
                    guard let state, let webView,
                          state.webView === webView || state.underlyingWebView === webView else { return }
                    state.rebuildWebView(for: navigationAction.request)
                }
                return
            }
            
            if let url = navigationAction.request.url {
        //        print("decidePolicyFor:", url.absoluteString)

                if url.scheme == ErrorPageBuilder.retryScheme {
                    decisionHandler(.cancel, preferences)
                    if let retryURL = lastFailedURL {
                        webView.load(URLRequest(url: retryURL))
                    }
                    return
                }

                #if os(iOS)
                if  url.scheme == "marketplace-kit" {
                         UIApplication.shared.open(url, options: [:], completionHandler: nil)
                         
                    decisionHandler(.cancel, preferences)
                         return
                     }
                #endif

                
                if url.scheme?.lowercased() == "extension" {
                    decisionHandler(.cancel, preferences)
                    if let extensionContext = webView.configuration.webExtensionController?.extensionContexts.first,
                       let secureOptionsURL = extensionContext.optionsPageURL {
                        DispatchQueue.main.async {
                            self.state.rebuildWebView(to: secureOptionsURL)
                        }
                    }
                    return
                }
                
                if let scheme = url.scheme?.lowercased(),
                   !["http", "https", "file", "about", "data", "blob", "webkit-extension", "chrome-extension"].contains(scheme) {

#if canImport(AppKit)
                    if let appURL = NSWorkspace.shared.urlForApplication(toOpen: url) {
                        let appName = appURL.deletingPathExtension().lastPathComponent

                        print("Handler app:", appName)
                        print("Path:", appURL.path)
                        decisionHandler(.cancel, preferences)
                        SwiftUIPresentationCenter.shared.confirm("Open URL in \(appName)?", message: url.absoluteString, primaryTitle: "Open") { allowed in
                            if allowed { PlatformApplication.open(url) }
                        }
                        return
                    }
#else
                    decisionHandler(.cancel, preferences)
                    SwiftUIPresentationCenter.shared.confirm("Open this URL in another app?", message: url.absoluteString, primaryTitle: "Open") { allowed in
                        if allowed { PlatformApplication.open(url) }
                    }
                    return
#endif
                }
            }
            
            if let url = navigationAction.request.url {
                // A nil target frame represents a new browsing context (for example,
                // target="_blank" or window.open). Rewriting that request by loading it
                // in `webView` would replace the opener instead of creating a new tab.
                if BrowserWebView.usesLegacyGlobalPrivacyControl,
                   navigationAction.targetFrame?.isMainFrame == true,
                   ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                   Config.sharedDefaults?.bool(forKey: "globalPrivacyControl") == true,
                   navigationAction.request.value(forHTTPHeaderField: "Sec-GPC") != "1" {
                    decisionHandler(.cancel, preferences)
                    webView.load(BrowserWebView.privacyRequest(navigationAction.request))
                    return
                }

                let httpsOnly = Config.sharedDefaults?.bool(forKey: "httpsOnly") ?? false
                if navigationAction.targetFrame?.isMainFrame == true,
                   httpsOnly && url.scheme == "http" {
                    let host = url.host ?? ""
                    if host != "localhost" && host != "127.0.0.1" {
                        if let httpsUrl = URL(string: url.absoluteString.replacingOccurrences(of: "http://", with: "https://")) {
                            decisionHandler(.cancel, preferences)
                            webView.load(URLRequest(url: httpsUrl))
                            return
                        }
                    }
                }
            }
            
            let isExtensionScheme = navigationAction.request.url?.scheme?.hasSuffix("extension") == true
            
            if !isExtensionScheme {
                if let host = navigationAction.request.url?.host {
                    let jsSetting = SitePermissionStore.shared.setting(for: host, type: "javascript", defaultState: .allow)
                    preferences.allowsContentJavaScript = (jsSetting == .allow)
                }
                
                if navigationAction.shouldPerformDownload {
                    decisionHandler(.download, preferences)
                    return
                }
            }
            if navigationAction.targetFrame?.isMainFrame == true,
               let scheme = navigationAction.request.url?.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                BrowserWebView.synchronizeUserScripts(on: webView.configuration.userContentController)
                BrowserWebView.synchronizeSmartDarkMode(on: webView.configuration.userContentController)
            }
            if state.hidesHomepageURL,
               state.hasFinishedHiddenHomepageNavigation,
               navigationAction.targetFrame?.isMainFrame == true,
               navigationAction.navigationType != .reload {
                state.hidesHomepageURL = false
                state.hasFinishedHiddenHomepageNavigation = false
            }
            decisionHandler(.allow, preferences)
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
                     
            if let scheme = navigationResponse.response.url?.scheme, scheme.hasSuffix("extension") {
                decisionHandler(.allow)
                return
            }

            let isAttachment = (navigationResponse.response as? HTTPURLResponse)?
                .value(forHTTPHeaderField: "Content-Disposition")?
                .split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
                .first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() == "attachment"

            if isAttachment || !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
                return
            }
            
            state.mimeType = navigationResponse.response.mimeType
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView,
                     navigationAction: WKNavigationAction,
                     didBecome download: WKDownload) {

            downloads.insert(download)
            DockProgressManager.shared.add(download: download)
            download.delegate = self
        }

        func webView(_ webView: WKWebView,
                     navigationResponse: WKNavigationResponse,
                     didBecome download: WKDownload) {

            downloads.insert(download)
            DockProgressManager.shared.add(download: download)
            download.delegate = self
        }
        
        var downloadTitles: [WKDownload: String] = [:]
        var downloadFrom: [WKDownload: String] = [:]
        var downloadTo: [WKDownload: String] = [:]
        var downloadTemporaryURLs: [WKDownload: URL] = [:]
        var resumedRecords: [WKDownload: Download] = [:]
        var inheritedTemporaryPaths: [WKDownload: [String]] = [:]

        func resumeFailedDownload(_ item: Download, resumeData: Data, in webView: WKWebView) {
            webView.resumeDownload(fromResumeData: resumeData) { [weak self] resumed in
                guard let self else { return }
                self.downloads.insert(resumed)
                self.downloadTitles[resumed] = item.title
                self.downloadFrom[resumed] = item.from
                self.resumedRecords[resumed] = item
                self.inheritedTemporaryPaths[resumed] = item.temporaryPaths ?? []
                DockProgressManager.shared.add(download: resumed)
                resumed.delegate = self
            }
        }

        func download(_ download: WKDownload,
                      decideDestinationUsing response: URLResponse,
                      suggestedFilename: String,
                      completionHandler: @escaping (URL?) -> Void) {

            let filename = DownloadFilenameResolver.filename(
                linkFilename: downloadTitles[download],
                suggestedFilename: suggestedFilename,
                response: response
            )
            
            downloadTitles[download] = filename
            downloadFrom[download] = response.url?.absoluteString

#if canImport(AppKit)
            let panel = NSSavePanel()
            panel.nameFieldStringValue = filename
            if let previousPath = resumedRecords[download]?.to, !previousPath.isEmpty {
                panel.directoryURL = URL(fileURLWithPath: previousPath).deletingLastPathComponent()
            }

            panel.begin { [weak self] result in
                if result == .OK, let url = panel.url {
                    self?.downloadTo[download] = url.path
                    if let previous = self?.resumedRecords.removeValue(forKey: download) {
                        self?.downloadStore.remove(id: previous.id)
                    }

                    // WKDownload writes directly to its destination. Using the user's
                    // final path here exposes a partial ZIP/DMG to Finder, where it can
                    // be opened and reported as corrupt before the download finishes.
                    let temporaryName = UUID().uuidString + "." + url.pathExtension
                    let temporaryURL = FileManager.default.temporaryDirectory
                        .appendingPathComponent(temporaryName)
                    self?.downloadTemporaryURLs[download] = temporaryURL
                    completionHandler(temporaryURL)
                } else {
                    // Clean up tracking dictionaries for cancelled downloads to prevent leaks.
                    self?.downloadTitles.removeValue(forKey: download)
                    self?.downloadFrom.removeValue(forKey: download)
                    completionHandler(nil)
                }
            }
#else
            let temporaryURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            downloadTo[download] = temporaryURL.path
            if let previous = resumedRecords.removeValue(forKey: download) {
                downloadStore.remove(id: previous.id)
            }
            downloadTemporaryURLs[download] = temporaryURL
            completionHandler(temporaryURL)
#endif
        }

                func downloadDidFinish(_ download: WKDownload) {
                    print("Download completed successfully!")
                    
                    let title = downloadTitles[download] ?? "Unknown File"
                    let url = downloadFrom[download] ?? "Unknown Location"
                    let to = downloadTo[download] ?? "Unknown path"

                    guard let temporaryURL = downloadTemporaryURLs[download],
                          let destinationURL = downloadTo[download].map(URL.init(fileURLWithPath:)) else {
                        finishTracking(download)
                        return
                    }

                    do {
                        if FileManager.default.fileExists(atPath: destinationURL.path) {
                            _ = try FileManager.default.replaceItemAt(
                                destinationURL,
                                withItemAt: temporaryURL
                            )
                        } else {
                            try FileManager.default.moveItem(at: temporaryURL, to: destinationURL)
                        }
                    } catch {
                        print("Failed to finalize download: \(error.localizedDescription)")
                        try? FileManager.default.removeItem(at: temporaryURL)
                        finishTracking(download)
                        return
                    }
                    
                    if !isPrivate {
                        downloadStore.add(Download(
                            title: title,
                            from:url,
                            to:to,
                            time:Date()
                        ))
                    }
                    for path in inheritedTemporaryPaths[download] ?? [] {
                        try? FileManager.default.removeItem(atPath: path)
                    }
                    finishTracking(download)
                }

                func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
                    print("Download failed with error: \(error.localizedDescription)")
                    let temporaryPaths = (inheritedTemporaryPaths[download] ?? [])
                        + (downloadTemporaryURLs[download].map { [$0.path] } ?? [])
                    if !isPrivate, resumedRecords[download] == nil,
                       downloadTo[download] != nil {
                        downloadStore.add(Download(
                            title: downloadTitles[download] ?? "Download",
                            from: downloadFrom[download] ?? download.originalRequest?.url?.absoluteString ?? "",
                            to: downloadTo[download] ?? "",
                            time: Date(),
                            failureDescription: error.localizedDescription,
                            resumeData: resumeData,
                            temporaryPaths: resumeData == nil ? nil : temporaryPaths
                        ))
                    }
                    if (resumeData == nil || isPrivate) && resumedRecords[download] == nil {
                        for path in temporaryPaths {
                            try? FileManager.default.removeItem(atPath: path)
                        }
                    }
                    finishTracking(download)
                }

                private func finishTracking(_ download: WKDownload) {
                    downloads.remove(download)
                    DockProgressManager.shared.remove(download: download)
                    downloadTitles.removeValue(forKey: download)
                    downloadFrom.removeValue(forKey: download)
                    downloadTo.removeValue(forKey: download)
                    downloadTemporaryURLs.removeValue(forKey: download)
                    resumedRecords.removeValue(forKey: download)
                    inheritedTemporaryPaths.removeValue(forKey: download)
                }

        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {

            let isLinkActivated = navigationAction.navigationType == .linkActivated
            
            if !isLinkActivated {
                if let host = webView.url?.host {
                    let popupSetting = SitePermissionStore.shared.setting(for: host, type: "popups", defaultState: .allow)
                    if popupSetting == .block {
                        if let url = navigationAction.request.url {
                            print("Blocked popup to \(url)")
                        }
                        return nil
                    }
                }
            }
            
            BrowserWebView.synchronizeUserScripts(on: configuration.userContentController)
            let newWebView = BrowserWKWebView(frame: .zero, configuration: configuration)
            // WebKit can receive an attachment before SwiftUI creates the tab and
            // installs its coordinator. Keep download callbacks alive in that gap.
            newWebView.navigationDelegate = self
            newWebView.uiDelegate = self
            let newState = BrowserState(initialURL: navigationAction.request.url)
            newState.preloadedWebView = newWebView
            
            DispatchQueue.main.async {
                createNewTab(with: navigationAction.request.url, inBackground: false, browserState: newState)
            }
            return newWebView
        }

        func webViewDidClose(_ webView: WKWebView) {
            DispatchQueue.main.async {
                WindowManager.shared.closeTab(self.state.tabID)
            }
        }

        @available(macOS 12.0, *)
        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            let host = origin.host
            
            var cameraState: PermissionState = .allow
            var micState: PermissionState = .allow
            
            if type == .camera || type == .cameraAndMicrophone {
                cameraState = SitePermissionStore.shared.mediaPermission(for: host, type: "camera")
            }
            if type == .microphone || type == .cameraAndMicrophone {
                micState = SitePermissionStore.shared.mediaPermission(for: host, type: "microphone")
            }
            
            if cameraState == .deny || micState == .deny {
                decisionHandler(.deny)
                return
            }
            
            if (type == .camera && cameraState == .allow) ||
               (type == .microphone && micState == .allow) ||
               (type == .cameraAndMicrophone && cameraState == .allow && micState == .allow) {
                decisionHandler(.grant)
                return
            }
            
            let accessName = type == .camera ? "camera" : (type == .microphone ? "microphone" : "camera and microphone")
            SwiftUIPresentationCenter.shared.permission(
                "Allow \"\(host)\" to access your \(accessName)?",
                message: "You can change this later in site settings.",
                tabID: state.tabID
            ) { allowed in
                let state: PermissionState = allowed ? .allow : .deny
                if type == .camera || type == .cameraAndMicrophone {
                    SitePermissionStore.shared.setMediaPermission(for: host, type: "camera", state: state)
                }
                if type == .microphone || type == .cameraAndMicrophone {
                    SitePermissionStore.shared.setMediaPermission(for: host, type: "microphone", state: state)
                }
                decisionHandler(allowed ? .grant : .deny)
            }
        }

        func webView(_ webView: WKWebView,
                     runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping () -> Void) {

#if canImport(AppKit)
            let alert = NSAlert()
            alert.messageText = message
            alert.runModal()
#else
            SwiftUIPresentationCenter.shared.message(message)
#endif
            completionHandler()
        }

        func webView(_ webView: WKWebView,
                     runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (Bool) -> Void) {

            SwiftUIPresentationCenter.shared.confirm(message, primaryTitle: "OK", completion: completionHandler)
        }

        func webView(_ webView: WKWebView,
                     runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?,
                     initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (String?) -> Void) {

            if prompt == "BALANCE_INTERNAL_LOCATION_CHECK" {
                if let host = webView.url?.host {
                    let state = SitePermissionStore.shared.mediaPermission(for: host, type: "location")
                    
                    let handleAllow = {
                        if self.locationManager == nil {
                            self.locationManager = CLLocationManager()
                            self.locationManager?.delegate = self
                        }
                        self.locationManager?.requestWhenInUseAuthorization()
                        // On macOS, sometimes the prompt doesn't appear until you actually request the location.
                        self.locationManager?.startUpdatingLocation()
                    }
                    
                    if state == .ask {
                        SwiftUIPresentationCenter.shared.permission(
                            "Allow \"\(host)\" to use your location?",
                            message: "You can change this later in site settings.",
                            tabID: self.state.tabID
                        ) { allowed in
                            let newState: PermissionState = allowed ? .allow : .deny
                            SitePermissionStore.shared.setMediaPermission(for: host, type: "location", state: newState)
                            if allowed { handleAllow() }
                            completionHandler(newState.rawValue)
                        }
                    } else {
                        if state == .allow {
                            handleAllow()
                        }
                        completionHandler(state.rawValue)
                    }
                } else {
                    completionHandler("Ask")
                }
                return
            }

            SwiftUIPresentationCenter.shared.prompt(prompt, placeholder: prompt, initialText: defaultText ?? "", completion: completionHandler)
        }
        
        func webView(_ webView: WKWebView,
                     runOpenPanelWith parameters: WKOpenPanelParameters,
                     initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping ([URL]?) -> Void) {
            
#if canImport(AppKit)
            let openPanel = NSOpenPanel()
            openPanel.canChooseFiles = true
            openPanel.canChooseDirectories = parameters.allowsDirectories
            openPanel.allowsMultipleSelection = parameters.allowsMultipleSelection
            
            openPanel.begin { result in
                if result == .OK {
                    completionHandler(openPanel.urls)
                } else {
                    completionHandler(nil)
                }
            }
#else
            completionHandler(nil)
#endif
        }

    }
}

#if canImport(AppKit)
final class WebShareDelegate: NSObject, NSSharingServicePickerDelegate {
    let onComplete: (Bool) -> Void
    init(onComplete: @escaping (Bool) -> Void) {
        self.onComplete = onComplete
    }
    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        onComplete(service != nil)
    }
}
#endif

// MARK: - Manager

final class WebExtensionManager: NSObject, ObservableObject, WKWebExtensionControllerDelegate {
    static let shared = WebExtensionManager()
    
    private var controllers: [String: WKWebExtensionController] = [:]
    
    @Published var contexts: [WKWebExtensionContext] = []
    private var contextURLs: [WKWebExtensionContext: URL] = [:]
    #if os(macOS)
    private var chromeNativeMessagingIDs: [WKWebExtensionContext: String] = [:]
    private let nativeMessaging = NativeMessagingManager()
    #endif
    
    @Published var popupWebView: WKWebView?
    @Published var popupContext: WKWebExtensionContext?
    @Published var showPopup: Bool = false
    
    var activeTab: BrowserState?
    var allTabs: Set<BrowserState> = []
    let window = BrowserWindow()
    
    private var openedControllers: Set<ObjectIdentifier> = []
    private var hasLoaded = false
    
    private override init() {
        super.init()
    }

    func openWindowIfNeeded(for controller: WKWebExtensionController) {
        let controllerID = ObjectIdentifier(controller)
        guard openedControllers.insert(controllerID).inserted else { return }
        controller.didOpenWindow(window)
    }
    
    // MARK: - WKWebExtensionControllerDelegate
    
    func webExtensionController(_ controller: WKWebExtensionController, openWindowsFor extensionContext: WKWebExtensionContext) -> [any WKWebExtensionWindow] {
        [WebExtensionManager.shared.window]
    }
    
    func webExtensionController(_ controller: WKWebExtensionController, focusedWindowFor extensionContext: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        WebExtensionManager.shared.window
    }
    
    func webExtensionController(_ controller: WKWebExtensionController, presentActionPopup action: WKWebExtension.Action, for extensionContext: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) {
        DispatchQueue.main.async {
            WebExtensionManager.shared.popupWebView = action.popupWebView
            WebExtensionManager.shared.popupContext = extensionContext
            WebExtensionManager.shared.showPopup = true
            completionHandler(nil)
        }
    }
    
    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissions permissions: Set<WKWebExtension.Permission>, in tab: (any WKWebExtensionTab)?, for extensionContext: WKWebExtensionContext, completionHandler: @escaping (Set<WKWebExtension.Permission>, Date?) -> Void) {
        confirmPermissionRequest(
            permissions.map { String(describing: $0) },
            for: extensionContext
        ) { granted in
            completionHandler(granted ? permissions : [], nil)
        }
    }
    
    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissionMatchPatterns matchPatterns: Set<WKWebExtension.MatchPattern>, in tab: (any WKWebExtensionTab)?, for extensionContext: WKWebExtensionContext, completionHandler: @escaping (Set<WKWebExtension.MatchPattern>, Date?) -> Void) {
        confirmPermissionRequest(
            matchPatterns.map { String(describing: $0) },
            for: extensionContext
        ) { granted in
            completionHandler(granted ? matchPatterns : [], nil)
        }
    }
    
    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissionToAccess urls: Set<URL>, in tab: (any WKWebExtensionTab)?, for extensionContext: WKWebExtensionContext, completionHandler: @escaping (Set<URL>, Date?) -> Void) {
        confirmPermissionRequest(
            urls.map(\.absoluteString),
            for: extensionContext
        ) { granted in
            completionHandler(granted ? urls : [], nil)
        }
    }

    private func confirmPermissionRequest(
        _ requestedItems: [String],
        for extensionContext: WKWebExtensionContext,
        completion: @escaping (Bool) -> Void
    ) {
        guard !requestedItems.isEmpty else { completion(true); return }

        let extensionName = extensionContext.webExtension.manifest["name"] as? String
            ?? "This extension"
        let visibleItems = Array(requestedItems.sorted().prefix(8))
        let remainingCount = requestedItems.count - visibleItems.count
        let items = visibleItems + (remainingCount > 0 ? ["…and \(remainingCount) more"] : [])

        SwiftUIPresentationCenter.shared.permission(
            "Allow \"\(extensionName)\" additional access?",
            message: "This extension is requesting access to:",
            items: items
        ) { allowed in
            completion(allowed)
        }
    }
    
    func webExtensionController(_ controller: WKWebExtensionController, openOptionsPageFor extensionContext: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) {
        if let optionsURL = extensionContext.optionsPageURL {
            DispatchQueue.main.async {
                createNewTab(with: optionsURL)
            }
        }
        completionHandler(nil)
    }
    
    func webExtensionController(_ controller: WKWebExtensionController, openNewTabUsing configuration: WKWebExtension.TabConfiguration, for extensionContext: WKWebExtensionContext, completionHandler: @escaping ((any WKWebExtensionTab)?, Error?) -> Void) {
        let newState = BrowserState(initialURL: configuration.url)
        if let url = configuration.url {
            DispatchQueue.main.async {
                createNewTab(with: url, browserState: newState)
            }
        }
        completionHandler(newState, nil)
    }
    
    #if os(macOS)
    func webExtensionController(_ controller: WKWebExtensionController, sendMessage message: Any,
                                toApplicationWithIdentifier identifier: String?, for extensionContext: WKWebExtensionContext,
                                replyHandler: @escaping (Any?, Error?) -> Void) {
        nativeMessaging.send(message, to: identifier, from: extensionContext,
                             chromeID: chromeNativeMessagingIDs[extensionContext], reply: replyHandler)
    }

    func webExtensionController(_ controller: WKWebExtensionController, connectUsing port: WKWebExtension.MessagePort,
                                for extensionContext: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) {
        nativeMessaging.connect(port, from: extensionContext,
                                chromeID: chromeNativeMessagingIDs[extensionContext], completion: completionHandler)
    }
    #endif

    func controller(for profile: String) -> WKWebExtensionController {
        let key = profile.isEmpty ? "default" : profile
        if let existing = controllers[key] { return existing }
        let extConfig: WKWebExtensionController.Configuration
        if !profile.isEmpty, let profileUUID = UUID(uuidString: profile) {
            let isEphemeral = storedProfile(withID: profileUUID)?.isEphemeral == true
            extConfig = isEphemeral ? .nonPersistent() : .init(identifier: profileUUID)
            extConfig.defaultWebsiteDataStore = isEphemeral
                ? .nonPersistent()
                : WKWebsiteDataStore(forIdentifier: profileUUID)
        } else {
            extConfig = .default()
            extConfig.defaultWebsiteDataStore = .default()
        }
        let newController = WKWebExtensionController(configuration: extConfig)
        newController.delegate = self
        controllers[key] = newController
        
        // A context can belong to only one controller. Each profile needs its
        // own runtime, even though all profiles use the same installed files.
        for context in contexts {
            guard let url = contextURLs[context] else { continue }
            do {
                let profileContext = makeContext(for: context.webExtension, at: url)
                try newController.load(profileContext)
                grantManifestPermissions(to: profileContext)
                registerInstallation(profileContext, at: url)
            } catch {
                print("Failed to load context into new controller '\(key)': \(error)")
            }
        }
        
        return newController
    }

    private func makeContext(for ext: WKWebExtension, at url: URL) -> WKWebExtensionContext {
        let context = WKWebExtensionContext(for: ext)
        let uuidKey = "ext_uuid_\(url.lastPathComponent)"
        let identifier = Config.defaults.string(forKey: uuidKey) ?? context.uniqueIdentifier
        // WebKit only persists extension storage when the identifier is explicitly
        // assigned. Saving its generated default without setting it leaves the
        // first installation's settings in memory, even on a persistent controller.
        context.uniqueIdentifier = identifier
        Config.defaults.set(identifier, forKey: uuidKey)

        // Keep extension pages and their origin storage reachable after relaunch.
        let baseURLKey = "ext_base_url_\(url.lastPathComponent)"
        if let saved = Config.defaults.string(forKey: baseURLKey), let baseURL = URL(string: saved) {
            context.baseURL = baseURL
        } else {
            Config.defaults.set(context.baseURL.absoluteString, forKey: baseURLKey)
        }
        return context
    }

    private func registerInstallation(_ context: WKWebExtensionContext, at url: URL) {
        contextURLs[context] = url
        #if os(macOS)
        chromeNativeMessagingIDs[context] = ExtensionStorage.chromeStoreIdentity(at: url)
        #endif
    }

    private func grantManifestPermissions(to context: WKWebExtensionContext) {
        // Loading restores saved WebKit state, so apply manifest grants afterward.
        for permission in context.webExtension.requestedPermissions {
            context.setPermissionStatus(.grantedExplicitly, for: permission, expirationDate: nil)
        }
        for pattern in context.webExtension.requestedPermissionMatchPatterns {
            context.setPermissionStatus(.grantedExplicitly, for: pattern, expirationDate: nil)
        }
    }

    func contextForActiveTab(_ context: WKWebExtensionContext) -> WKWebExtensionContext? {
        guard let tab = activeTab else { return context }
        guard !tab.isPrivateBrowsing,
              let controller = (tab.webView ?? tab.underlyingWebView)?.configuration.webExtensionController,
              let url = contextURLs[context] else { return nil }
        return controller.extensionContexts.first { contextURLs[$0] == url }
    }
    
    /// Loads all extensions from disk. Only runs once; subsequent calls are no-ops.
    func loadAllFromDisk() {
        guard !hasLoaded else { return }
        hasLoaded = true
        // Initialize default controller
        _ = controller(for: "default")
        ExtensionStorage.loadInstalledExtensions()
    }
    
    func reloadInstalledExtension(at url: URL) {
        if let existing = contexts.first(where: { contextURLs[$0]?.path == url.path }) {
            unloadExtension(existing)
        }
        loadExtension(from: url)
    }

    func loadExtension(from url: URL) {
        Task { @MainActor in
            do {
                guard !contextURLs.values.contains(where: { $0.path == url.path }) else { return }
                #if os(macOS)
                try ExtensionStorage.prepareChromeStoreCompatibility(at: url)
                #endif
                let ext = try await WKWebExtension(resourceBaseURL: url)
                guard !contextURLs.values.contains(where: { $0.path == url.path }) else { return }
                var representativeContext: WKWebExtensionContext?
                var loadedControllers: [WKWebExtensionController] = []
                for (key, controller) in controllers {
                    do {
                        let context = makeContext(for: ext, at: url)
                        try controller.load(context)
                        grantManifestPermissions(to: context)
                        registerInstallation(context, at: url)
                        representativeContext = representativeContext ?? context
                        loadedControllers.append(controller)
                    } catch {
                        print("Failed to load extension into controller '\(key)': \(error)")
                    }
                }
                guard let context = representativeContext else {
                    print("Extension was parsed but could not be activated: \(url)")
                    return
                }
                contexts.append(context)

                // WebKit only injects manifest content scripts when a navigation starts.
                // Disk loading is asynchronous, so the first page may already be open.
                for tab in allTabs {
                    guard let webView = tab.webView ?? tab.underlyingWebView,
                          let controller = webView.configuration.webExtensionController,
                          loadedControllers.contains(where: { $0 === controller }),
                          webView.url != nil else { continue }
                    webView.reload()
                }
            } catch {
                print("Failed to load extension from \(url):", error)
            }
        }
    }
    
    func unloadExtension(_ context: WKWebExtensionContext) {
        guard let url = contextURLs[context] else { return }
        let profileContexts = contextURLs.filter { $0.value == url }.map(\.key)
        for profileContext in profileContexts {
            #if os(macOS)
            chromeNativeMessagingIDs.removeValue(forKey: profileContext)
            nativeMessaging.disconnect(context: profileContext)
            #endif
            try? profileContext.webExtensionController?.unload(profileContext)
            contextURLs.removeValue(forKey: profileContext)
        }
        contexts.removeAll { profileContexts.contains($0) }
    }

    func installationURL(for context: WKWebExtensionContext) -> URL? {
        contextURLs[context]
    }
    
    func unloadAll() {
        for context in Array(contexts) {
            unloadExtension(context)
        }
        contexts.removeAll()
        contextURLs.removeAll()
    }
    
    /// Removes an extension's files from disk and unloads it.
    func removeExtensionFromDisk(_ context: WKWebExtensionContext) {
        let fileURL = contextURLs[context]
        unloadExtension(context)
        
        guard let fileURL = fileURL else {
            print("No file URL found for extension context")
            return
        }
        
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch {
            print("Failed to remove extension files at \(fileURL):", error)
        }
    }
}

// MARK: - Storage

enum ExtensionStorage {
    private static let storeIdentityAttribute = "com.systemsoftware.balance.chrome-store-id"

    static func isChromeStoreID(_ value: String) -> Bool {
        value.utf8.count == 32 && value.utf8.allSatisfy { (97...112).contains($0) }
    }

    static func chromeStoreIdentity(at url: URL) -> String? {
        var bytes = [UInt8](repeating: 0, count: 32)
        let count = getxattr(url.path, storeIdentityAttribute, &bytes, bytes.count, 0, XATTR_NOFOLLOW)
        guard count == bytes.count, let id = String(bytes: bytes, encoding: .utf8),
              isChromeStoreID(id) else { return nil }
        return id
    }

    static func writeChromeStoreIdentity(_ id: String, at url: URL) throws {
        // Finder and ZIPFoundation treat ZIP entries as files. Keep provenance on
        // the installed directory itself so a package cannot supply it as a file.
        let result = id.utf8CString.withUnsafeBytes { bytes in
            setxattr(url.path, storeIdentityAttribute, bytes.baseAddress, bytes.count - 1, 0, XATTR_NOFOLLOW)
        }
        guard result == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    }

    #if os(macOS)
    static func prepareChromeStoreCompatibility(at url: URL) throws {
        guard chromeStoreIdentity(at: url) == "pejdijmoenmkgeppbflobdenhhabjlaj" else { return }

        // iCloud Passwords assumes these Chrome APIs exist during initialization.
        // Guard the missing APIs so the worker can reach its native connection.
        for filename in ["background.js", "page_popup.js", "settings.js", "completion_list.js", "content_script.js"] {
            let script = url.appendingPathComponent(filename)
            let values = try? script.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink == false else { continue }
            let original = try String(contentsOf: script, encoding: .utf8)
            let compatible = original
                .replacingOccurrences(of: "chrome.privacy.services.", with: "chrome.privacy?.services?.")
                .replacingOccurrences(of: "chrome.webNavigation.onHistoryStateUpdated.addListener",
                                      with: "chrome.webNavigation.onHistoryStateUpdated?.addListener")
                .replacingOccurrences(of: "chrome.webNavigation.onTabReplaced.addListener",
                                      with: "chrome.webNavigation.onTabReplaced?.addListener")
            if compatible != original {
                try Data(compatible.utf8).write(to: script, options: .atomic)
            }
        }
    }
    #endif

    static func extensionsDirectory() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        
        let dir = base.appendingPathComponent("Extensions", isDirectory: true) // ext dir
        
        print("ext dir, \(dir)")
        
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        
        return dir
    }
    
    static func removeQuarantine(from url: URL) {
        removexattr(url.path, "com.apple.quarantine", 0)
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                removexattr(fileURL.path, "com.apple.quarantine", 0)
            }
        }
    }
    
    static func loadInstalledExtensions() {
        guard let dir = try? extensionsDirectory() else { return }
        
        removeQuarantine(from: dir)
        
        if let contents = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for folder in contents {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir),
                   isDir.boolValue {
                    let dirURL = URL(fileURLWithPath: folder.path, isDirectory: true)
                    WebExtensionManager.shared.loadExtension(from: dirURL)
                }
            }
        }
    }
}

// MARK: - CRX Installer

enum CRXInstaller {
    struct Download {
        let file: URL
        fileprivate let chromeID: String?
    }


    private static func storeID(for url: URL?) -> String? {
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "https", components.host == "clients2.google.com",
              components.port == nil, components.user == nil, components.password == nil,
              components.path == "/service/update2/crx" else { return nil }
        let requests = (components.queryItems ?? []).filter { $0.name == "x" }
        guard requests.count == 1,
              let firstField = requests[0].value?.split(separator: "&").first,
              firstField.hasPrefix("id=") else { return nil }
        let id = String(firstField.dropFirst(3))
        return ExtensionStorage.isChromeStoreID(id) ? id : nil
    }

    private static func storeDownloadURL(for id: String) -> URL {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86-64"
        #endif
        var components = URLComponents()
        components.scheme = "https"
        components.host = "clients2.google.com"
        components.path = "/service/update2/crx"
        components.queryItems = [
            URLQueryItem(name: "response", value: "redirect"),
            URLQueryItem(name: "os", value: "mac"),
            URLQueryItem(name: "arch", value: arch),
            URLQueryItem(name: "os_arch", value: arch),
            URLQueryItem(name: "nacl_arch", value: "arm"),
            URLQueryItem(name: "prodchannel", value: ""),
            URLQueryItem(name: "lang", value: "en-US"),
            URLQueryItem(name: "prod", value: "chromecrx"),
            URLQueryItem(name: "prodversion", value: "133.0.0.0"),
            URLQueryItem(name: "acceptformat", value: "crx2,crx3"),
            URLQueryItem(name: "x", value: "id=\(id)&installsource=ondemand&uc")
        ]
        return components.url!
    }

    // Download CRX
    static func download(from url: URL) async throws -> Download {
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36"]
        let session = URLSession(configuration: config)
        
        let chromeID = storeID(for: url)
        let requestURL = chromeID.map(storeDownloadURL(for:)) ?? url
        let (data, response) = try await session.data(from: requestURL)
        if chromeID != nil {
            guard let finalURL = response.url, finalURL.scheme == "https",
                  let host = finalURL.host, host == "clients2.google.com"
                    || host.hasSuffix(".googleusercontent.com") || host.hasSuffix(".gvt1.com") else {
                throw URLError(.redirectToNonExistentLocation)
            }
        }
        if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode != 200 {
            let body = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw NSError(domain: "CRXDownload", code: httpResponse.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "Failed to download CRX. URL: \(url.absoluteString). HTTP Status: \(httpResponse.statusCode). Response: \(body)"
            ])
        }
        
        let safeURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".crx")
        if FileManager.default.fileExists(atPath: safeURL.path) {
            try? FileManager.default.removeItem(at: safeURL)
        }
        try data.write(to: safeURL)
        return Download(file: safeURL, chromeID: chromeID)
    }
    
    // Install CRX (download already done)
    static func install(from crxURL: URL) async throws {
        try await install(Download(file: crxURL, chromeID: nil))
    }

    static func install(_ download: Download, replacing existingURL: URL? = nil) async throws {
        let extensionsDir = try ExtensionStorage.extensionsDirectory()
        let chromeID = download.chromeID
        let dest = existingURL ?? extensionsDir.appendingPathComponent(chromeID ?? UUID().uuidString)
        let staging = extensionsDir.appendingPathComponent(".install-\(UUID().uuidString)")
        let backup = extensionsDir.appendingPathComponent(".backup-\(UUID().uuidString)")
        let fileManager = FileManager.default

        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        
        do {
            try extractCRX(at: download.file, to: staging)
            
            let manifestURL = findManifest(in: staging)
            
            guard let manifestURL else {
                throw NSError(domain: "Extension", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "manifest.json not found — the download may not be a valid CRX file"
                ])
            }
            
            let root = manifestURL.deletingLastPathComponent()
            let resolvedStaging = staging.resolvingSymlinksInPath()
            let resolvedRoot = root.resolvingSymlinksInPath()
            let expectedRoot = root.path == staging.path
                ? resolvedStaging
                : resolvedStaging.appendingPathComponent(root.lastPathComponent)
            guard resolvedRoot.path == expectedRoot.path else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            if let chromeID {
                try ExtensionStorage.writeChromeStoreIdentity(chromeID, at: root)
                #if os(macOS)
                try ExtensionStorage.prepareChromeStoreCompatibility(at: root)
                #endif
            }
            // Ask WebKit to parse the staged extension before touching the live copy.
            _ = try await WKWebExtension(resourceBaseURL: root)
            let hadExistingInstall = fileManager.fileExists(atPath: dest.path)

            if hadExistingInstall {
                try fileManager.moveItem(at: dest, to: backup)
            }

            do {
                try fileManager.moveItem(at: root, to: dest)
                if hadExistingInstall {
                    try? fileManager.removeItem(at: backup)
                }
            } catch {
                if hadExistingInstall, !fileManager.fileExists(atPath: dest.path) {
                    try? fileManager.moveItem(at: backup, to: dest)
                }
                throw error
            }

            WebExtensionManager.shared.reloadInstalledExtension(at: dest)

            // When the manifest was nested, its parent staging directory remains.
            if fileManager.fileExists(atPath: staging.path) {
                try? fileManager.removeItem(at: staging)
            }
        } catch {
            // A failed download/extraction never removes the currently installed copy.
            try? fileManager.removeItem(at: staging)
            if fileManager.fileExists(atPath: backup.path),
               !fileManager.fileExists(atPath: dest.path) {
                try? fileManager.moveItem(at: backup, to: dest)
            }
            throw error
        }
    }
    
    // Combined helper
    static func install(fromRemote url: URL) {
        Task {
            do {
                let crx = try await download(from: url)
                defer { try? FileManager.default.removeItem(at: crx.file) }
                try await install(crx)
                
                // Update UI state on main thread
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: Notification.Name("ExtensionsUpdated"), object: nil)
                }
                print("Extension installed")
            } catch {
                print("Install failed:", error)
            }
        }
    }
}

// MARK: - CRX Extraction

func extractCRX(at url: URL, to destination: URL) throws {
    let data = try Data(contentsOf: url)
    
    let isZip = String(data: data.prefix(2), encoding: .ascii) == "PK"
    
    guard isZip || String(data: data.prefix(4), encoding: .ascii) == "Cr24" else {
        let prefixStr = String(data: data.prefix(200), encoding: .utf8) ?? "binary data"
        print("CRX extraction failed. Data size: \(data.count) bytes. First 200 bytes: \(prefixStr)")
        throw NSError(domain: "CRX", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Invalid CRX file"
        ])
    }
    
    let zipData: Data
    
    if isZip {
        zipData = data
    } else {
        func readUInt32(at offset: Int) -> UInt32? {
            guard offset >= 0, data.count >= offset + MemoryLayout<UInt32>.size else {
                return nil
            }
            return UInt32(data[offset])
                | (UInt32(data[offset + 1]) << 8)
                | (UInt32(data[offset + 2]) << 16)
                | (UInt32(data[offset + 3]) << 24)
        }

        guard let version = readUInt32(at: 4) else {
            throw NSError(domain: "CRX", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "Truncated CRX header"
            ])
        }
        let zipStart: Int
        
        if version == 2 {
            guard let pubKeyLen = readUInt32(at: 8),
                  let sigLen = readUInt32(at: 12) else {
                throw NSError(domain: "CRX", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "Truncated CRX2 header"
                ])
            }
            zipStart = 16 + Int(pubKeyLen) + Int(sigLen)
        } else if version == 3 {
            guard let headerLen = readUInt32(at: 8) else {
                throw NSError(domain: "CRX", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "Truncated CRX3 header"
                ])
            }
            zipStart = 12 + Int(headerLen)
        } else {
            throw NSError(domain: "CRX", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Unsupported CRX version"
            ])
        }

        guard zipStart >= 0,
              zipStart <= data.count - 2,
              data[zipStart] == 0x50,
              data[zipStart + 1] == 0x4B else {
            throw NSError(domain: "CRX", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "Invalid or truncated CRX payload"
            ])
        }
        zipData = data.subdata(in: zipStart..<data.count)
    }
    

    
    let zipURL = destination.appendingPathComponent("temp.zip")
    try zipData.write(to: zipURL)
    
    try FileManager.default.unzipItem(at: zipURL, to: destination)
    
    // Remove quarantine attribute so WebKit's network process can read the files
    ExtensionStorage.removeQuarantine(from: destination)
    
    try? FileManager.default.removeItem(at: zipURL)
}

// MARK: - Helpers

func findManifest(in directory: URL) -> URL? {
    let fm = FileManager.default
    
    let rootManifest = directory.appendingPathComponent("manifest.json")
    if fm.fileExists(atPath: rootManifest.path) {
        return rootManifest
    }
    
    if let contents = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
        for item in contents {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: item.path, isDirectory: &isDir), isDir.boolValue {
                let nestedManifest = item.appendingPathComponent("manifest.json")
                if fm.fileExists(atPath: nestedManifest.path) {
                    return nestedManifest
                }
            }
        }
    }
    
    return nil
}
