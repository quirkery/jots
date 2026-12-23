import Cocoa
import WebKit
import SwiftUI
import Carbon
import UniformTypeIdentifiers

final class NotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class PanelContentView: NSView {
    var pointerChanged: (() -> Void)?
    private var pointerTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTracking { removeTrackingArea(pointerTracking) }
        let tracking = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways, .enabledDuringMouseDrag],
                                      owner: self, userInfo: nil)
        addTrackingArea(tracking)
        pointerTracking = tracking
    }

    override func mouseEntered(with event: NSEvent) { pointerChanged?() }
    override func mouseExited(with event: NSEvent) { pointerChanged?() }
}

final class Preferences: ObservableObject {
    @Published var position: String { didSet { defaults.set(position, forKey: "position"); positionChanged?() } }
    @Published var color: String { didSet { defaults.set(color, forKey: "color"); changed?() } }
    @Published var opacity: Double { didSet { defaults.set(opacity, forKey: "opacity"); changed?() } }
    @Published var shortcut: Int { didSet { defaults.set(shortcut, forKey: "shortcut"); shortcutChanged?() } }
    @Published var fileName = ""
    let defaults = UserDefaults.standard
    var changed: (() -> Void)?
    var positionChanged: (() -> Void)?
    var shortcutChanged: (() -> Void)?
    init() {
        position = UserDefaults.standard.string(forKey: "position") ?? "menu"
        color = UserDefaults.standard.string(forKey: "color") ?? "#F3F1E7"
        opacity = UserDefaults.standard.object(forKey: "opacity") as? Double ?? 0.96
        shortcut = UserDefaults.standard.integer(forKey: "shortcut")
    }
}

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    var choose: () -> Void
    var reveal: () -> Void
    let colors = ["#F3F1E7", "#EAF0E8", "#E7EDF4", "#F5E8E4", "#EDE7F2", "#252A29"]
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("随手记设置").font(.title2.bold())
            VStack(alignment: .leading, spacing: 8) {
                Text("Markdown 文件").font(.headline)
                Text(prefs.fileName.isEmpty ? "未打开文档" : prefs.fileName).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(3)
                HStack { Button("选择文件（可多选）…", action: choose); Button("在 Finder 中查看", action: reveal).disabled(prefs.fileName.isEmpty) }
            }
            Picker("展开位置", selection: $prefs.position) {
                Text("菜单栏图标下方").tag("menu")
                Text("屏幕中央").tag("center")
            }.pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 10) {
                Text("背景颜色").font(.headline)
                HStack(spacing: 12) {
                    ForEach(colors, id: \.self) { hex in
                        Button { prefs.color = hex } label: {
                            Circle().fill(Color(nsColor: nsColor(hex))).frame(width: 30, height: 30)
                                .overlay(Circle().stroke(prefs.color == hex ? Color.accentColor : Color.gray.opacity(0.3), lineWidth: prefs.color == hex ? 3 : 1))
                        }.buttonStyle(.plain)
                    }
                    ColorPicker("自选", selection: Binding(get: { Color(nsColor: nsColor(prefs.color)) }, set: { value in
                        if let rgb = NSColor(value).usingColorSpace(.deviceRGB) {
                            prefs.color = String(format: "#%02X%02X%02X", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255))
                        }
                    }), supportsOpacity: false).labelsHidden()
                }
            }
            HStack { Text("不透明度"); Slider(value: $prefs.opacity, in: 0.35...1); Text("\(Int(prefs.opacity * 100))%").monospacedDigit().frame(width: 42) }
            Picker("全局快捷键", selection: $prefs.shortcut) {
                Text("⌃ ⌥ Space").tag(0)
                Text("⌘ ⇧ Y").tag(1)
                Text("⌃ ⌥ N").tag(2)
            }
            Text("单击选择和复制；双击当前位置编辑，自动保存。Esc 或 ⌘ Enter 完成并渲染。用「＋ 新分组」把便签拆成可折叠的卡片。").font(.caption).foregroundStyle(.secondary)
            Button("退出随手记") { NSApp.terminate(nil) }
        }.padding(28).frame(width: 450)
    }
}

func nsColor(_ hex: String) -> NSColor {
    let n = UInt32(hex.dropFirst(), radix: 16) ?? 0xF3F1E7
    return NSColor(srgbRed: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
}

final class NoteFile {
    let url: URL
    let imageHost = UUID().uuidString.lowercased()
    let scoped: Bool
    var content: String
    var lastDiskContent: String
    var saveFailed = false
    var id: String { url.standardizedFileURL.path }

    init(_ url: URL) throws {
        self.url = url
        scoped = url.startAccessingSecurityScopedResource()
        do {
            content = try String(contentsOf: url, encoding: .utf8)
            lastDiskContent = content
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    deinit { if scoped { url.stopAccessingSecurityScopedResource() } }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, WKURLSchemeHandler, NSWindowDelegate {
    let prefs = Preferences()
    var statusItem: NSStatusItem!
    var panel: NotePanel!
    var web: WKWebView!
    var roundedContent: NSView!
    var settings: NSWindow?
    var hotKey: EventHotKeyRef?
    var handler: EventHandlerRef?
    var notes: [NoteFile] = []
    var saveFailed: Bool { notes.contains(where: \.saveFailed) }
    var ready = false
    var documentRevision = 0
    var timer: Timer?
    var isEditing = false
    var hotKeyError: String?
    var isPinned = false
    var fullscreenTransition = false
    var closeAfterFullscreen = false
    var isFullscreen: Bool { panel.styleMask.contains(.fullScreen) }
    var fullscreenInProgress: Bool { fullscreenTransition || isFullscreen }
    var applyingPanelFrame = false
    var mouseDownEvent: NSEvent?
    var mouseMonitor: Any?
    var privacyPointerTimer: Timer?
    var lastPrivacyState: (enabled: Bool, pointerInside: Bool)?
    var privacyEnabled: Bool { prefs.defaults.bool(forKey: "privacyEnabled") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        do { try openInitialFile() } catch { alert("无法打开便签文件", error.localizedDescription); NSApp.terminate(nil); return }
        setupMenu()
        setupPanel()
        prefs.changed = { [weak self] in self?.applyTheme() }
        prefs.positionChanged = { [weak self] in
            guard let self else { return }
            self.prefs.defaults.removeObject(forKey: "lastPanelFrame")
            if self.panel.isVisible, !self.fullscreenInProgress { self.show() }
        }
        prefs.shortcutChanged = { [weak self] in self?.registerShortcut() }
        registerShortcut()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.checkExternalChanges() }
        show()
    }

    func openInitialFile() throws {
        let saved = prefs.defaults.array(forKey: "fileBookmarks") as? [Data]
        let bookmarks = saved ?? prefs.defaults.data(forKey: "fileBookmark").map { [$0] } ?? []
        var errors: [String] = []
        var refresh = false
        for bookmark in bookmarks {
            do {
                var stale = false
                let url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale)
                notes.append(try NoteFile(url))
                refresh = refresh || stale
            } catch { errors.append(error.localizedDescription) }
        }
        if !errors.isEmpty {
            alert("部分文件无法读取", errors.joined(separator: "\n"))
        } else if refresh { remember() }
        if notes.isEmpty && saved?.isEmpty != true {
            let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Suishouji", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let fileURL = folder.appendingPathComponent("便签.md")
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                let welcome = "# 随手记\n\n把零散的想法，放在随时能找到的地方。\n\n- 双击文字原位编辑，自动保存\n- 按 **Esc** 或 **⌘ Enter** 完成编辑\n- 按 **⌃ ⌥ Space** 展开或隐藏\n\n<!-- jots:card -->\n\n## 今日待办\n\n- [ ] 记录一件重要的事\n- [ ] 留一点时间给自己\n\n<!-- jots:card -->\n\n## 常用信息\n\n| 项目 | 内容 |\n| --- | --- |\n| 灵感 | 从这里开始 |\n"
                try welcome.write(to: fileURL, atomically: true, encoding: .utf8)
            }
            notes = [try NoteFile(fileURL)]
        }
        updateFileNames()
    }

    func updateFileNames() {
        prefs.fileName = notes.map { $0.url.path }.joined(separator: "\n")
    }

    func remember() {
        do {
            let bookmarks = try notes.map { try $0.url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) }
            prefs.defaults.set(bookmarks, forKey: "fileBookmarks")
            prefs.defaults.removeObject(forKey: "fileBookmark")
        } catch { alert("无法记住所选文件", error.localizedDescription) }
    }

    func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "随手记")
            button.target = self; button.action = #selector(statusClicked)
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
            button.toolTip = "随手记 · 点击展开，右键菜单"
        }
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let menu = NSMenu(); appItem.submenu = menu
        menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "退出随手记", action: #selector(quit), keyEquivalent: "q").target = self
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "编辑"); editItem.submenu = edit
        for (title, selector, key) in [("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            let item = edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
            if key == "x" { item.action = #selector(cutText); item.target = self }
            if key == "z" { item.action = #selector(undoText); item.target = self }
        }
        let redo = edit.addItem(withTitle: "重做", action: #selector(redoText), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]; redo.target = self
        NSApp.mainMenu = main
    }

    @objc func cutText(_ sender: Any?) {
        if isEditing, NSApp.keyWindow === panel { js("cutText") }
        else { NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: sender) }
    }
    @objc func undoText(_ sender: Any?) {
        if isEditing, NSApp.keyWindow === panel { js("performUndo", [false]) }
        else { NSApp.sendAction(Selector(("undo:")), to: nil, from: sender) }
    }
    @objc func redoText(_ sender: Any?) {
        if isEditing, NSApp.keyWindow === panel { js("performUndo", [true]) }
        else { NSApp.sendAction(Selector(("redo:")), to: nil, from: sender) }
    }

    @objc func statusClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "展开 / 隐藏", action: #selector(toggle), keyEquivalent: "").target = self
            menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出随手记", action: #selector(quit), keyEquivalent: "").target = self
            statusItem.menu = menu; statusItem.button?.performClick(nil); statusItem.menu = nil
        } else { toggle() }
    }
    @objc func quit() { NSApp.terminate(nil) }

    func setupPanel() {
        panel = NotePanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        panel.title = "随手记"; panel.titleVisibility = .hidden; panel.titlebarAppearsTransparent = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = true; panel.isMovableByWindowBackground = false
        panel.titlebarSeparatorStyle = .none
        applyPinState()
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.minSize = NSSize(width: 420, height: 320); panel.delegate = self
        // Enter fullscreen explicitly so a pinned panel can first leave the auxiliary window role.
        let fullscreenButton = panel.standardWindowButton(.zoomButton)
        fullscreenButton?.target = self
        fullscreenButton?.action = #selector(toggleFullscreen)
        let config = WKWebViewConfiguration(); config.userContentController.add(self, name: "app")
        config.setURLSchemeHandler(self, forURLScheme: "jots-image")
        // Seed the first document before its script runs: no empty first paint or bridge round trip.
        let color = nsColor(prefs.color).usingColorSpace(.deviceRGB)!
        panel.backgroundColor = .clear
        let initial: [String: Any] = ["notes": editorNotes, "revision": documentRevision,
            "color": prefs.color, "opacity": prefs.opacity,
            "dark": color.redComponent * 0.299 + color.greenComponent * 0.587 + color.blueComponent * 0.114 < 0.5,
            "fontSize": prefs.defaults.object(forKey: "fontSize") as? Int ?? 15,
            "privacyEnabled": privacyEnabled]
        if let data = try? JSONSerialization.data(withJSONObject: initial), let json = String(data: data, encoding: .utf8) {
            config.userContentController.addUserScript(WKUserScript(source: "window.initialNote = \(json);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let contentView = PanelContentView(frame: NSRect(origin: .zero, size: panel.contentLayoutRect.size))
        contentView.pointerChanged = { [weak self] in self?.updatePrivacy() }
        roundedContent = contentView
        roundedContent.wantsLayer = true
        roundedContent.layer?.cornerRadius = 14
        roundedContent.layer?.cornerCurve = .continuous
        roundedContent.layer?.masksToBounds = true
        roundedContent.layer?.backgroundColor = color.withAlphaComponent(prefs.opacity).cgColor
        web = WKWebView(frame: roundedContent.bounds, configuration: config); web.navigationDelegate = self
        web.translatesAutoresizingMaskIntoConstraints = false
        web.setValue(false, forKey: "drawsBackground")
        roundedContent.addSubview(web)
        panel.contentView = roundedContent
        let contentGuide = panel.contentLayoutGuide as? NSLayoutGuide
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: contentGuide?.topAnchor ?? roundedContent.topAnchor),
            web.leadingAnchor.constraint(equalTo: roundedContent.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: roundedContent.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: roundedContent.bottomAnchor)
        ])
        panel.invalidateShadow()
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            if event.type == .leftMouseDown, event.window === self?.panel { self?.mouseDownEvent = event }
            else if event.type == .leftMouseUp { self?.mouseDownEvent = nil }
            return event
        }
        guard let url = Bundle.main.url(forResource: "editor", withExtension: "html") else { fatalError("缺少 editor.html") }
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    func js(_ function: String, _ args: [Any] = []) {
        guard ready, let data = try? JSONSerialization.data(withJSONObject: args), let array = String(data: data, encoding: .utf8) else { return }
        web.evaluateJavaScript("\(function)(...\(array))", completionHandler: nil)
    }
    var editorNotes: [[String: Any]] {
        notes.map { note in
            ["text": note.content, "name": note.url.lastPathComponent, "noteID": note.id, "imageHost": note.imageHost,
             "foldedCards": prefs.defaults.dictionary(forKey: "foldedCards")?[note.id] as? [Int] ?? [],
             "cardHeights": prefs.defaults.dictionary(forKey: "cardHeights")?[note.id] as? [String: Int] ?? [:]]
        }
    }
    func loadNote() {
        documentRevision += 1
        sendNoteToEditor()
    }

    func sendNoteToEditor() {
        js("loadNotes", [editorNotes, documentRevision])
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        func fail() { task.didFailWithError(URLError(.fileDoesNotExist)) }
        guard let url = task.request.url, let fileURL = notes.first(where: { $0.imageHost == url.host })?.url
        else { fail(); return }
        let directory = fileURL.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let relative = String(url.path.dropFirst())
        let image = directory.appendingPathComponent(relative).resolvingSymlinksInPath().standardizedFileURL
        let prefix = directory.path.hasSuffix("/") ? directory.path : directory.path + "/"
        guard image.path.hasPrefix(prefix),
              let type = UTType(filenameExtension: image.pathExtension), type.conforms(to: .image),
              let mimeType = type.preferredMIMEType, let data = try? Data(contentsOf: image)
        else { fail(); return }
        task.didReceive(URLResponse(url: url, mimeType: mimeType, expectedContentLength: data.count, textEncodingName: nil))
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

    func applyTheme() {
        guard panel != nil else { return }
        panel.backgroundColor = .clear
        roundedContent?.layer?.backgroundColor = nsColor(prefs.color).withAlphaComponent(prefs.opacity).cgColor
        panel.invalidateShadow()
        let c = nsColor(prefs.color).usingColorSpace(.deviceRGB)!
        let dark = c.redComponent * 0.299 + c.greenComponent * 0.587 + c.blueComponent * 0.114 < 0.5
        js("theme", [prefs.color, prefs.opacity, dark])
    }

    func hide() {
        if fullscreenInProgress {
            toggleFullscreen()
            return
        }
        panel.orderOut(nil)
        updatePrivacy()
    }
    @objc func toggle() { panel.isVisible && !panel.isMiniaturized ? hide() : show() }
    var preferredScreen: NSScreen {
        statusItem.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens[0]
    }

    func screen(for frame: NSRect) -> NSScreen {
        func overlap(_ screen: NSScreen) -> CGFloat {
            let intersection = frame.intersection(screen.frame)
            return intersection.isNull ? 0 : intersection.width * intersection.height
        }
        return NSScreen.screens.filter { overlap($0) > 0 }.max { overlap($0) < overlap($1) } ?? preferredScreen
    }

    func fittedFrame(_ frame: NSRect, within visible: NSRect) -> NSRect {
        let width = min(max(frame.width, panel.minSize.width), visible.width)
        let height = min(max(frame.height, panel.minSize.height), visible.height)
        return NSRect(x: min(max(frame.minX, visible.minX), visible.maxX - width),
                      y: min(max(frame.minY, visible.minY), visible.maxY - height),
                      width: width, height: height)
    }

    func initialFrame() -> NSRect {
        let visible = preferredScreen.visibleFrame
        var frame = fittedFrame(panel.frame, within: visible.insetBy(dx: 10, dy: 10))
        if prefs.position == "center" {
            frame.origin = NSPoint(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2)
        } else {
            let anchor = statusItem.button?.window?.frame.midX ?? visible.maxX
            frame.origin = NSPoint(x: anchor - frame.width / 2, y: visible.maxY - frame.height - 8)
        }
        return fittedFrame(frame, within: visible)
    }

    func setPanelFrame(_ frame: NSRect) {
        applyingPanelFrame = true
        panel.setFrame(frame, display: true)
        applyingPanelFrame = false
    }

    func rememberPanelFrame() {
        guard panel.isVisible, !panel.isMiniaturized, !fullscreenInProgress, !applyingPanelFrame else { return }
        prefs.defaults.set(NSStringFromRect(panel.frame), forKey: "lastPanelFrame")
    }

    func show() {
        checkExternalChanges()
        let restoring = panel.isMiniaturized
        if !fullscreenInProgress, !restoring {
            if let saved = prefs.defaults.string(forKey: "lastPanelFrame"), !NSRectFromString(saved).isEmpty {
                let frame = NSRectFromString(saved)
                setPanelFrame(fittedFrame(frame, within: screen(for: frame).visibleFrame))
            } else {
                setPanelFrame(initialFrame())
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        if restoring { panel.deminiaturize(nil) }
        panel.makeKeyAndOrderFront(nil)
        updatePrivacy()
        rememberPanelFrame()
        if let error = hotKeyError { js("showError", [error]) }
    }

    @objc func toggleFullscreen() {
        guard !fullscreenTransition else { return }
        if !isFullscreen {
            rememberPanelFrame()
            panel.isFloatingPanel = false
            panel.level = .normal
            panel.collectionBehavior = .fullScreenPrimary
        }
        fullscreenTransition = true
        panel.toggleFullScreen(nil)
    }

    func setFullscreenAppearance(_ fullscreen: Bool) {
        roundedContent.layer?.cornerRadius = fullscreen ? 0 : 14
        panel.invalidateShadow()
        js("setFullscreen", [fullscreen])
    }

    func finishFullscreenTransition() {
        fullscreenTransition = false
        if !isFullscreen {
            applyPinState()
            rememberPanelFrame()
        }
        setFullscreenAppearance(isFullscreen)
        if closeAfterFullscreen, !isFullscreen {
            closeAfterFullscreen = false
            hide()
            return
        }
        updatePrivacy()
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        rememberPanelFrame()
        fullscreenTransition = true
        setFullscreenAppearance(true)
    }
    func windowDidEnterFullScreen(_ notification: Notification) {
        finishFullscreenTransition()
        if closeAfterFullscreen { toggleFullscreen() }
    }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) { finishFullscreenTransition() }

    func windowWillExitFullScreen(_ notification: Notification) {
        fullscreenTransition = true
    }
    func windowDidExitFullScreen(_ notification: Notification) { finishFullscreenTransition() }
    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        closeAfterFullscreen = false
        finishFullscreenTransition()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard notification.object as? NSWindow === panel else { return }
        updatePrivacy()
    }
    func applicationDidResignActive(_ notification: Notification) { updatePrivacy() }
    func windowDidBecomeKey(_ notification: Notification) {
        if notification.object as? NSWindow === panel { updatePrivacy() }
    }
    func windowDidMiniaturize(_ notification: Notification) { updatePrivacy() }
    func windowDidDeminiaturize(_ notification: Notification) { updatePrivacy() }
    func windowDidResize(_ notification: Notification) {
        guard notification.object as? NSWindow === panel else { return }
        panel.invalidateShadow()
        rememberPanelFrame()
        updatePrivacy()
    }
    func windowDidMove(_ notification: Notification) {
        if notification.object as? NSWindow === panel { rememberPanelFrame(); updatePrivacy() }
    }
    func applyPinState() {
        guard !fullscreenInProgress else { return }
        panel.isFloatingPanel = isPinned
        panel.level = isPinned ? .floating : .normal
        panel.collectionBehavior = isPinned ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.moveToActiveSpace, .fullScreenPrimary]
        if isPinned, panel.isVisible, !panel.isMiniaturized { panel.orderFrontRegardless() }
    }

    func togglePin() {
        isPinned.toggle()
        applyPinState()
        js("setPinned", [isPinned])
        updatePrivacy()
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if fullscreenInProgress { closeAfterFullscreen = true }
        hide()
        return false
    }

    func updatePrivacy() {
        guard ready else { return }
        let enabled = privacyEnabled
        let tracking = enabled && panel.isVisible && !panel.isMiniaturized
        // A floating panel can miss tracking-area events while another app has focus.
        if tracking, privacyPointerTimer == nil {
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.updatePrivacy() }
            timer.tolerance = 0.025
            RunLoop.main.add(timer, forMode: .common)
            privacyPointerTimer = timer
        } else if !tracking {
            privacyPointerTimer?.invalidate()
            privacyPointerTimer = nil
        }
        let mouse = NSEvent.mouseLocation
        let inside = tracking && panel.frame.contains(mouse) &&
            NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0) == panel.windowNumber
        guard lastPrivacyState?.enabled != enabled || lastPrivacyState?.pointerInside != inside else { return }
        lastPrivacyState = (enabled, inside)
        js("setPrivacy", [enabled, inside])
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            ready = true
            if documentRevision != 0 { sendNoteToEditor() }
            js("setPinned", [isPinned])
            js("setFullscreen", [fullscreenInProgress])
            lastPrivacyState = nil
            updatePrivacy()
            if let error = hotKeyError { js("showError", [error]) }
        case "save", "migrateCardLayout":
            guard body["revision"] as? Int == documentRevision, let id = body["noteID"] as? String,
                  let note = notes.first(where: { $0.id == id }),
                  let text = body["value"] as? String else { return }
            save(text, to: note, migratingLayout: type == "migrateCardLayout")
        case "fontSize": if let size = body["value"] as? Int { prefs.defaults.set(min(28, max(11, size)), forKey: "fontSize") }
        case "editing": isEditing = body["value"] as? Bool ?? false
        case "hide": hide()
        case "pin": togglePin()
        case "privacy":
            prefs.defaults.set(!privacyEnabled, forKey: "privacyEnabled")
            updatePrivacy()
        case "fullscreen": toggleFullscreen()
        case "dragWindow":
            if !fullscreenInProgress, let event = mouseDownEvent { panel.performDrag(with: event) }
        case "cutClipboard":
            if let value = body["value"] as? [String: Any], let id = value["id"] as? Int, let text = value["text"] as? String {
                let clipboard = NSPasteboard.general
                clipboard.clearContents()
                js("completeCut", [id, clipboard.setString(text, forType: .string)])
            }
        case "copyCode":
            if let value = body["value"] as? [String: Any], let id = value["id"] as? Int, let text = value["text"] as? String {
                let clipboard = NSPasteboard.general
                clipboard.clearContents()
                let copied = clipboard.setString(text, forType: .string)
                js("codeCopied", [id, copied])
            }
        case "appendFiles":
            guard body["revision"] as? Int == documentRevision else { return }
            chooseFile(appending: true)
        case "closeFile":
            guard body["revision"] as? Int == documentRevision, let id = body["noteID"] as? String else { return }
            closeFile(id)
        case "settings": showSettings()
        default: break
        }
    }

    func save(_ text: String, to note: NoteFile, migratingLayout: Bool = false) {
        let fileURL = note.url
        note.content = text
        do {
            let disk = try String(contentsOf: fileURL, encoding: .utf8)
            if disk != note.lastDiskContent {
                // Preserve the unsaved edit beside the original before accepting external changes.
                let backup = fileURL.deletingLastPathComponent().appendingPathComponent("便签-冲突副本-\(UUID().uuidString.prefix(8)).md")
                try note.content.write(to: backup, atomically: true, encoding: .utf8)
                note.content = disk; note.lastDiskContent = disk; note.saveFailed = false; loadNote()
                js("showError", ["文件被其他程序修改。你的编辑已保存在：\(backup.lastPathComponent)，当前显示外部最新内容。"])
                return
            }
            if text != disk { try text.write(to: fileURL, atomically: true, encoding: .utf8) }
            if migratingLayout {
                for key in ["foldedCards", "cardHeights"] {
                    var legacy = prefs.defaults.dictionary(forKey: key) ?? [:]
                    legacy.removeValue(forKey: note.id)
                    prefs.defaults.set(legacy, forKey: key)
                }
            }
            note.lastDiskContent = text; note.saveFailed = false
            if !saveFailed { js("saved") }
        } catch { note.saveFailed = true; js("showError", ["\(fileURL.lastPathComponent) 保存失败，当前编辑仍保留在窗口中：\(error.localizedDescription)"] ) }
    }
    func checkExternalChanges() {
        guard ready, !isEditing else { return }
        var changed = false
        for note in notes where !note.saveFailed {
            do {
                let disk = try String(contentsOf: note.url, encoding: .utf8)
                if disk != note.lastDiskContent {
                    note.content = disk
                    note.lastDiskContent = disk
                    changed = true
                }
            } catch { js("showError", ["\(note.url.lastPathComponent) 暂时无法读取：\(error.localizedDescription)"]) }
        }
        if changed { loadNote() }
    }

    func retryFailedSaves() {
        for note in notes where note.saveFailed { save(note.content, to: note) }
    }

    @objc func showSettings() {
        if settings == nil {
            let view = SettingsView(prefs: prefs, choose: { [weak self] in self?.chooseFile() }, reveal: { [weak self] in
                if let notes = self?.notes { NSWorkspace.shared.activateFileViewerSelecting(notes.map(\.url)) }
            })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "随手记设置"; window.styleMask = [.titled, .closable]; window.isReleasedWhenClosed = false; window.center()
            settings = window
        }
        NSApp.activate(ignoringOtherApps: true); settings?.makeKeyAndOrderFront(nil)
    }
    func chooseFile(appending: Bool = false) {
        let picker = NSOpenPanel(); picker.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText, .plainText]
        picker.canChooseDirectories = false; picker.allowsMultipleSelection = true
        picker.message = appending ? "追加打开 Markdown 文件（UTF-8），已打开的文件会自动跳过" : "选择一个或多个 Markdown 文件（UTF-8），替换当前打开的文件"
        guard picker.runModal() == .OK, !picker.urls.isEmpty else { return }
        do { try openFiles(picker.urls, appending: appending) }
        catch { alert("无法读取文件", error.localizedDescription) }
    }

    func openFiles(_ urls: [URL], appending: Bool) throws {
        if !appending && saveFailed {
            retryFailedSaves()
            guard !saveFailed else { alert("请先保存当前编辑", "修复文件权限或文件位置后，再切换文件。"); return }
        }
        let retained = appending ? notes : []
        var seen = Set(retained.map { $0.url.resolvingSymlinksInPath().standardizedFileURL })
        let additions = try urls.filter { seen.insert($0.resolvingSymlinksInPath().standardizedFileURL).inserted }
            .map(NoteFile.init)
        guard !additions.isEmpty else { return }
        notes = retained + additions
        documentsChanged()
    }

    func closeFile(_ id: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let note = notes[index]
        if note.saveFailed {
            save(note.content, to: note)
            guard !note.saveFailed else { return }
        }
        notes.remove(at: index)
        documentsChanged()
    }

    func documentsChanged() {
        updateFileNames()
        remember()
        loadNote()
    }

    func registerShortcut() {
        if let key = hotKey { UnregisterEventHotKey(key); hotKey = nil }
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                let app = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
                app.toggle(); return noErr
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let choices: [(UInt32, UInt32)] = [(UInt32(kVK_Space), UInt32(controlKey | optionKey)), (UInt32(kVK_ANSI_Y), UInt32(cmdKey | shiftKey)), (UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey))]
        let choice = choices[min(max(prefs.shortcut, 0), choices.count - 1)]
        let result = RegisterEventHotKey(choice.0, choice.1, EventHotKeyID(signature: 0x53534A49, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        hotKeyError = result == noErr ? nil : "快捷键注册失败，可能已被其他应用占用。请在设置中换一个组合。"
        if let error = hotKeyError { js("showError", [error]) }
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.navigationType == .linkActivated {
            if let url = navigationAction.request.url, ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        } else { decisionHandler(navigationAction.request.url?.isFileURL == true ? .allow : .cancel) }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if saveFailed {
            retryFailedSaves()
            if saveFailed {
                let alert = NSAlert(); alert.messageText = "仍有未保存的编辑"; alert.informativeText = "退出会丢失未保存内容。"
                alert.addButton(withTitle: "返回便签"); alert.addButton(withTitle: "仍然退出")
                if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
            }
        }
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        privacyPointerTimer?.invalidate()
        timer?.invalidate(); notes.removeAll()
        if let key = hotKey { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }
    func alert(_ title: String, _ detail: String) { let a = NSAlert(); a.messageText = title; a.informativeText = detail; a.runModal() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
