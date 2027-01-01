import AppKit
import SwiftUI

#if !TYPETRACK_TESTS
@main
#endif
@MainActor final class Desk: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    static let shared = Desk()
    static func main() {
        let app = NSApplication.shared
        app.delegate = shared
        app.setActivationPolicy(.regular)
        app.run()
    }

    let model = Model()
    let chat = Chat()
    private let assistant = Chat(general: true)
    private var displayed: Chat?
    private var main: NSWindow!
    private var panel: TutorPanel?
    private var status: NSStatusItem?
    private let hotKeys = HotKeys()
    private var pending: Route?
    private var editor: EditorSession?
    private var workspace: PracticeWorkspace?
    private var freeChatFrame: NSRect?
    private var returnToPractice = false
    private var observation: Task<Void, Never>?
    private var resumeChat = false
    private var terminating = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.desk = self
        model.hasKey = APIKey.exists()
        let view = MainView(model: model, dismissed: { self.settingsClosed() })
        let controller = NSHostingController(rootView: view)
        main = LauncherWindow(contentViewController: controller)
        main.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        main.titlebarAppearsTransparent = true
        main.titleVisibility = .hidden
        main.title = "TypeTrack"
        main.isReleasedWhenClosed = false
        main.isRestorable = false
        main.delegate = self
        main.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        main.setContentSize(controller.view.fittingSize)
        if !AppVersion.development { NSApp.servicesProvider = self }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appQuit(_:)),
            name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        model.start()
        cleanOldCopies()
        model.updater.configure(enabled: model.settings.live.automaticallyUpdates)
        main.center()
        configure()
        if let route = pending {
            pending = nil
            model.receive(route)
        } else { showMain() }
    }
    private func cleanOldCopies() {
        let current = Bundle.main.bundleURL
        guard current.lastPathComponent == Installation.filename else { return }
        let active = Set(NSRunningApplication.runningApplications(withBundleIdentifier:Installation.identifier)
            .compactMap { $0.bundleURL?.standardizedFileURL.path })
        Task.detached(priority:.utility) {
            guard let old = try? Installation.olderCopies(beside:current) else { return }
            for copy in old where !active.contains(copy.standardizedFileURL.path) {
                try? FileManager.default.trashItem(at:copy,resultingItemURL:nil)
            }
        }
    }
    func application(_ sender: NSApplication, open urls: [URL]) {
        guard let url = urls.first, let route = Route(url) else { return }
        guard main != nil else { pending = route; return }
        if model.editing || model.running || model.saving || model.showingDashboard { showMain(); return }
        model.receive(route)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMain()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
    func applicationWillTerminate(_ notification: Notification) {
        terminating = true
        observation?.cancel()
        APIKey.clearCache()
        hotKeys.unregister()
        chat.reset()
        assistant.reset()
        model.stop()
        model.updater.finishOnQuit()
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if terminating { return true }
        if sender === main {
            if model.editing || model.showingDashboard { return false }
            model.current = nil
        }
        sender.orderOut(nil)
        if sender === panel {
            if workspace == nil { sender.saveFrame(usingName:"TypeTrackTutor") }
            workspace?.arrange(chat:nil)
        }
        if sender === main { workspace?.showControls() }
        return false
    }
    func windowDidMiniaturize(_ notification: Notification) {
        if notification.object as? NSWindow === panel { workspace?.arrange(chat:nil) }
    }
    func windowDidDeminiaturize(_ notification: Notification) {
        if notification.object as? NSWindow === panel { workspace?.arrange(chat:panel) }
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) { arrangePractice() }
    func reopenProblem() { workspace?.reopen() }
    func hideControls() { workspace?.hideControls() }
    func arrangePractice() {
        let visible = panel?.isVisible == true && panel?.isMiniaturized != true
        workspace?.arrange(chat:visible ? panel : nil,force:true)
    }

    func configure(previous: Preferences? = nil) {
        let options = model.settings.live
        let hide = options.hideDock
        if options.showStatusItem {
            if status == nil {
                status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                status?.button?.image = NSImage(systemSymbolName: "checkmark.rectangle.stack.fill", accessibilityDescription: "TypeTrack")
                status?.button?.toolTip = "TypeTrack"
                let menu = NSMenu()
                menu.delegate = self
                status?.menu = menu
            }
        } else if let item = status { NSStatusBar.system.removeStatusItem(item); status = nil }
        if NSApp.activationPolicy() != (hide ? .accessory : .regular) {
            NSApp.setActivationPolicy(hide ? .accessory : .regular)
        }
        model.shortcutConflicts = Set(hotKeys.install(options))
        let conflicts = model.shortcutConflicts.sorted().joined(separator:", ")
        model.shortcutsWarning = conflicts.isEmpty ? "" : model.t("Shortcut unavailable · \(conflicts) · Change…","快捷键冲突 · \(conflicts) · 修改…")
        if let previous {
            chat.reconfigure(old: previous.live.ai, model: model)
        }
        setupMenus()
    }

    func showMain(review: Bool = false) {
        guard main != nil else { return }
        if !review && !model.editing { model.current = nil }
        if !model.running, !model.saving, model.book.today != Day.today, let store = model.store {
            model.reload(store)
        }
        if main.isMiniaturized { main.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        main.makeKeyAndOrderFront(nil)
    }
    func finishAction() {
        if !model.editing && !model.showingDashboard {
            main.orderOut(nil)
            workspace?.showControls()
        }
    }

    func resumeProblem(showTutor: Bool) -> Bool {
        guard let editor, workspace != nil else { return false }
        finishAction()
        // Reopen just this document if Typora hid it, without creating another tab in the browser.
        if let target = NSRunningApplication(processIdentifier:editor.pid)?.bundleURL {
            NSWorkspace.shared.open([editor.file],withApplicationAt:target,configuration:.init(),completionHandler:nil)
        }
        arrangePractice()
        workspace?.restorePageIfLost()
        if showTutor { ask() }
        return true
    }

    func openedTypora(_ app: NSRunningApplication, url: URL, problem: Problem,
                      previous: Set<CGWindowID>, showTutor: Bool) {
        let screen = main.screen ?? NSScreen.main
        // Switching via a recommendation or shortcut must not discard edits in the prior note.
        if workspace != nil { endSession(showHome:false,switching:true) }
        model.active = problem
        chat.bind(model)
        freeChatFrame = panel?.frame
        panel?.orderOut(nil)
        main.orderOut(nil)
        workspace = PracticeWorkspace(model:model,problem:problem,app:app,file:url,screen:screen)
        observe(app,file:url,previous:previous)
        if showTutor { ask() }
    }

    func finishPractice() {
        guard let workspace, !model.editing, !model.running, !model.saving else { return }
        // Wait for Typora's normal close, including a possible Save / Cancel sheet.
        // Cancelling a save leaves the whole workspace in place.
        if workspace.requestClose() { return }
        let t = model.t
        let alert = NSAlert()
        alert.messageText = t("Close the note in Typora", "请在 Typora 中关闭本题笔记")
        let allowed = NoteAccess.allowed
        alert.informativeText = allowed
            ? t("TypeTrack couldn't identify a unique window for this file. Use ⌘W in Typora to finish, or leave the note open.",
                "无法唯一确认本题窗口。在 Typora 按 ⌘W 可结束练习，也可以保留笔记并返回。")
            : t("Allow Accessibility to arrange and close the current note. You can also press ⌘W in Typora to finish without permission.",
                "允许辅助功能权限后，可以自动排列和关闭本题笔记。也可以直接在 Typora 按 ⌘W 结束练习。")
        if !allowed { alert.addButton(withTitle:t("Enable Access…","去授权…")) }
        alert.addButton(withTitle:t("Keep note open and finish","保留笔记并结束"))
        alert.addButton(withTitle:t("Cancel","取消")).keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps:true)
        let choice = alert.runModal()
        guard workspace === self.workspace else { return }
        if !allowed && choice == .alertFirstButtonReturn { NoteAccess.request() }
        else if choice == (allowed ? .alertFirstButtonReturn : .alertSecondButtonReturn) { endSession() }
    }

    private func observe(_ app: NSRunningApplication, file: URL, previous: Set<CGWindowID>) {
        observation?.cancel()
        let pid = app.processIdentifier
        editor = EditorSession(pid: pid, file: file, previous: previous)
        observation = Task { [weak self] in
            while !Task.isCancelled, let self, editor != nil {
                if workspace?.preferencesChanged() == true { arrangePractice() }
                let stage = workspace?.stage.enabled == true
                let documentClosed = workspace?.didCloseNote()
                let closed = documentClosed ?? editor?.closed(in:EditorWindow.snapshot(pid:pid), hidden:app.isHidden, stageManager:stage, front: {
                    EditorWindow.snapshot(pid: pid, onScreenOnly: true)?.first(where: { $0.documentSize })?.id
                }) ?? false
                if app.isTerminated || closed {
                    editorClosed()
                    return
                }
                let delay: UInt64 = documentClosed == nil && editor?.target == nil ? 250_000_000 : 750_000_000
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }

    @objc private func appQuit(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              editor?.matchesQuit(app.bundleIdentifier, pid: app.processIdentifier) == true else { return }
        editorClosed()
    }

    private func editorClosed() {
        endSession(showHome: !model.editing && !model.running,
                   keepReview: model.current != nil)
    }

    func endSession(showHome: Bool = true, keepReview: Bool = false, switching:Bool = false) {
        observation?.cancel()
        observation = nil
        editor = nil
        let manual = workspace?.finish() == false
        workspace = nil
        returnToPractice = false
        if displayed === chat { resumeChat = false }
        panel?.orderOut(nil)
        if let freeChatFrame { panel?.setFrame(freeChatFrame,display:false) }
        freeChatFrame = nil
        if switching { chat.suspend() } else { chat.reset() }
        model.active = nil
        if !keepReview { model.current = nil }
        if !model.running && !model.saving {
            if manual && showHome {
                model.status = model.t("Check LeetCode. Close the practice tab manually if still open.","请检查浏览器，如原题仍打开请手动关闭。")
            } else if model.undoReview == nil { model.status = "" }
        }
        if showHome { showMain(review: keepReview) }
    }
    func resetFolder() {
        endSession(showHome: false)
        assistant.reset()
        panel?.orderOut(nil)
        resumeChat = false
    }
    func prepareSettings() {
        returnToPractice = workspace != nil && !main.isVisible
        workspace?.hideControls()
        resumeChat = panel?.isVisible == true && panel?.isMiniaturized != true
        if resumeChat { panel?.orderOut(nil) }
        showMain(review: model.current != nil)
    }
    private func settingsClosed() {
        model.editing = false
        if returnToPractice { finishAction() }
        returnToPractice = false
        workspace?.showControls()
        if resumeChat {
            resumeChat = false
            if displayed === assistant { showAssistant() } else { ask() }
        }
    }
    func ask(_ chosen: Problem? = nil, selection: String? = nil) {
        guard !model.editing, !model.running, !model.showingDashboard else { showMain(); return }
        if let chosen, chosen != model.active {
            model.show(chosen, showTutor: true)
            return
        }
        guard let p = model.active else { showAssistant(selection: selection); return }
        chat.refreshNote(model)
        present(chat, title: "TypeTrack AI · \(p.label)", selection: selection)
    }
    func showAssistant(selection: String? = nil) {
        guard !model.editing, !model.running, !model.showingDashboard else { showMain(); return }
        present(assistant, title: model.t("TypeTrack · AI Assistant", "TypeTrack · AI 助手"), selection: selection)
    }
    private func present(_ conversation: Chat, title: String, selection: String?) {
        if panel == nil {
            let window = TutorPanel(contentRect: NSRect(x: 0, y: 0, width: 476, height: 635),
                                    styleMask: [.titled, .closable, .miniaturizable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.hidesOnDeactivate = false
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.delegate = self
            window.contentMinSize = NSSize(width: 432, height: 488)
            if !window.setFrameUsingName("TypeTrackTutor") {
                let area = main.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
                window.setFrameTopLeftPoint(NSPoint(x: area.maxX - 500, y: area.midY + 330))
            }
            freeChatFrame = window.frame
            panel = window
        }
        if displayed !== conversation {
            displayed = conversation
            let hosting = NSHostingView(rootView: TutorView(model: model, chat: conversation))
            hosting.sizingOptions = []
            panel?.contentView = hosting
        }
        if let selection { conversation.draft += (conversation.draft.isEmpty ? "" : "\n") + selection }
        if panel?.isMiniaturized == true { panel?.deminiaturize(nil) }
        panel?.collectionBehavior = workspace == nil
            ? [.moveToActiveSpace,.fullScreenAuxiliary]
            : [.canJoinAllApplications,.moveToActiveSpace,.fullScreenAuxiliary]
        panel?.contentMinSize = NSSize(width:400,height:workspace == nil ? 440 : 252)
        workspace?.arrange(chat:panel)
        panel?.title = title
        setPin()
        // Activating TypeTrack here would switch away from the browser/Typora set.
        if workspace == nil { NSApp.activate(ignoringOtherApps: true) }
        panel?.makeKeyAndOrderFront(nil)
        conversation.focus += 1
    }
    func setPin() { panel?.level = displayed?.pinned == true ? .floating : .normal }
    func hideChat() { panel?.performClose(nil) }

    @objc func askSelection(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let string = pasteboard.string(forType: .string), !string.isEmpty else {
            error.pointee = model.t("Select some text first.", "请先选中文字。") as NSString
            showMain()
            return
        }
        ask(selection: String(string.prefix(16000)))
    }
    func consumeShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, !model.editing, !model.running, !model.showingDashboard,
              let id = HotKeys.localAction(keyCode: event.keyCode, flags: event.modifierFlags,
                                           options: model.settings.live) else { return false }
        if !event.isARepeat { action(id) }
        return true
    }
    func action(_ id: Int) {
        if model.editing || model.running || model.saving || model.showingDashboard { showMain(); return }
        switch id {
        case 0: showMain()
        case 1: ask()
        case 2:
            if let p = model.active { model.review(p) }
            else { model.status = model.t("Choose a problem to log practice.", "请先选择要记录的题目。"); showMain() }
        case 3: model.next()
        case 4: if let p = model.active { model.show(p) }
        case 6: model.preferences()
        case 7: showMain(); model.choose()
        case 8: model.receive(.hub)
        default: break
        }
    }
    @objc private func runAction(_ item: NSMenuItem) { action(item.tag) }
    private func add(_ menu: NSMenu, _ title: String, _ id: Int, _ key: String = "", enabled: Bool = true) {
        let item = menu.addItem(withTitle: title, action: #selector(runAction(_:)), keyEquivalent: key)
        item.target = self
        item.tag = id
        item.isEnabled = enabled
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        let t = model.t
        menu.removeAllItems()
        menu.autoenablesItems = false
        let shortcuts = model.settings.live.shortcuts
        func hint(_ i: Int) -> String {
            guard i < shortcuts.count, !shortcuts[i].isEmpty, !model.shortcutConflicts.contains(model.settings.live.modifier + shortcuts[i]) else { return "" }
            return "     " + model.settings.live.modifier + shortcuts[i]
        }
        add(menu, t("Open TypeTrack", "打开 TypeTrack") + hint(0), 0)
        if let p = model.active { add(menu, String(p.label.prefix(45)), 4) }
        add(menu, (model.active == nil ? t("AI Assistant", "AI 助手") : t("Ask AI", "问 AI")) + hint(1), 1)
        add(menu, t("Log practice", "记录练习") + hint(2), 2, enabled: model.active != nil)
        add(menu, t("Next problem", "下一题") + hint(3), 3, enabled: model.folder != nil)
        menu.addItem(.separator())
        add(menu, t("Settings…", "设置…"), 6, ",")
        menu.addItem(withTitle: t("Quit TypeTrack", "退出 TypeTrack"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
    @objc private func showAbout(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationVersion: AppVersion.current,
            .version: AppVersion.development ? AppVersion.build : ""
        ])
    }
    private func setupMenus() {
        let t = model.t
        let bar = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = bar.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            item.submenu = menu
            return menu
        }
        let app = submenu("TypeTrack")
        app.addItem(withTitle: t("About TypeTrack", "关于 TypeTrack"), action: #selector(showAbout(_:)), keyEquivalent: "").target = self
        add(app, t("Settings…", "设置…"), 6, ",")
        app.addItem(.separator())
        app.addItem(withTitle: t("Hide TypeTrack", "隐藏 TypeTrack"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: t("Quit TypeTrack", "退出 TypeTrack"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = submenu(t("File", "文件"))
        // Native key equivalents also work for keyboard events routed directly
        // to the frontmost app, outside the system global shortcut dispatcher.
        let options = model.settings.live
        for (index, title) in [t("Open TypeTrack", "打开 TypeTrack"), t("Ask AI", "问 AI"),
                               t("Log practice", "记录练习"), t("Next problem", "下一题")].enumerated() {
            add(file, title, index, HotKeys.equivalent(options, index))
            file.items.last?.keyEquivalentModifierMask = HotKeys.flags(options.modifier)
        }
        file.addItem(.separator())
        add(file, t("Choose folder…", "选择目录…"), 7, "o")
        add(file, t("Overview", "总览"), 8, "d")
        file.addItem(withTitle: t("Close", "关闭"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = submenu(t("Edit", "编辑"))
        for (title, action, key) in [(t("Undo","撤销"), "undo:", "z"),(t("Redo","重做"), "redo:", "Z"),
                                      (t("Cut","剪切"), "cut:", "x"),(t("Copy","复制"), "copy:", "c"),
                                      (t("Paste","粘贴"), "paste:", "v"),(t("Select All","全选"), "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        NSApp.mainMenu = bar
    }
}

final class LauncherWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        let m = Desk.shared.model
        if event.type == .keyDown, event.modifierFlags.intersection([.command,.shift,.option,.control]).isEmpty,
           m.folder != nil, m.current == nil, !m.editing, !m.showingDashboard, !m.running, !m.saving,
           let field = firstResponder as? NSTextView, !field.hasMarkedText() {
            if event.keyCode == 125 || event.keyCode == 126 { m.move(event.keyCode == 125 ? 1 : -1); return }
            if event.keyCode == 36 || event.keyCode == 76 {
                m.submit(); return
            }
        }
        if !Desk.shared.consumeShortcut(event) { super.sendEvent(event) }
    }
}

final class TutorPanel: NSPanel {
    override func sendEvent(_ event: NSEvent) {
        if !Desk.shared.consumeShortcut(event) { super.sendEvent(event) }
    }
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { performClose(nil) }
}

@MainActor private struct MainView: View {
    @ObservedObject var model: Model
    let dismissed: () -> Void
    var body: some View {
        Palette(m: model).frame(minWidth:604,idealWidth:626,maxWidth:.infinity)
            .sheet(isPresented: $model.showingDashboard) { Overview(model:model) }
            .sheet(isPresented: $model.editing, onDismiss: dismissed) { PreferencesView(model: model) }
    }
}
