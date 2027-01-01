import AppKit
import SwiftUI

@MainActor private struct PracticeBar: View {
    @ObservedObject var model: Model
    let problem: Problem
    let stage: StageManagerState
    let hasAccess: Bool
    private func t(_ en:String,_ zh:String) -> String { model.t(en,zh) }
    var body: some View {
        HStack(spacing:6) {
            Text("#\(problem.id)").font(.system(size:13,weight:.semibold,design:.rounded))
                .monospacedDigit().help(problem.label).fixedSize()
            Button { model.desk?.ask() } label: {
                Label(t("Ask AI","问 AI"), systemImage:"sparkles")
            }.buttonStyle(.borderedProminent).tint(.teal)
            Menu {
                Text(t("Rate #\(problem.id)","为 #\(problem.id) 评分"))
                ForEach(Level.allCases,id:\.self) { level in
                    let days = model.settings.intervals[level]
                    let delay = t(days == 1 ? "Tomorrow" : "In \(days) days", "\(days) 天后")
                    Button(level.dot + " " + model.lang.label(level) + "  ·  " + delay) {
                        model.grade(level,problem:problem)
                    }
                }
                if let last = model.undoReview, last.id == problem.id {
                    Divider()
                    Button(t("Undo last rating","撤销上次评分")) { model.undoLast() }
                }
            } label: {
                if let last = model.book.latest[problem.id], last.date == model.book.today {
                    Text("✓ " + model.lang.label(last.level) + " · " + String(last.next.suffix(5)))
                } else { Text(t("Rate","评分")) }
            }.fixedSize().disabled(model.readOnly || model.saving || model.current != nil)
                .accessibilityLabel(t("Rate #\(problem.id)","为 #\(problem.id) 评分")).help(t("Record mastery and schedule a review","记录掌握程度并安排复习"))
            Spacer(minLength:0)
            Button(t("End problem","结束本题")) { model.desk?.finishPractice() }
            Menu {
                Text(model.noteIdentified ? (model.notePlaced ? t("Typora connected","Typora 已连接") : t("Typora · arrange manually","Typora · 需手动排列")) : t("Typora · unconfirmed window","Typora · 未确认窗口"))
                Text(model.pageManaged ? t("Browser connected","浏览器已连接") : t("Browser · check tab manually","浏览器 · 请手动检查标签页"))
                Divider()
                Button(t("Show or reopen problem","显示或重新打开原题")) { model.desk?.reopenProblem() }
                Button(t("Arrange windows","重新排列窗口")) { model.desk?.arrangePractice() }
                if !hasAccess {
                    Button(t("Enable Typora control…","授权控制 Typora…")) { NoteAccess.request() }
                }
                if stage.enabled {
                    Divider()
                    Text(t("Stage Manager","台前调度"))
                    Text(t("Drag Typora from the strip onto the browser to group them.",
                           "从侧边栏拖动 Typora 到浏览器所在的桌面即可成组。"))
                }
                Divider()
                Button(t("Hide controls until resume","收起面板，继续练习时恢复")) { model.desk?.hideControls() }
                Button(t("Problem list","题目列表")) { model.desk?.showMain() }
                Button(t("Settings…","设置…")) { model.preferences() }
            } label: {
                Image(systemName:"rectangle.split.2x1").font(.system(size:16))
                    .overlay(alignment:.topTrailing) {
                        if !hasAccess || !model.pageManaged || !model.noteIdentified || !model.notePlaced { Circle().fill(.orange).frame(width:7,height:7).offset(x:3,y:-2) }
                    }
            }.menuStyle(.borderlessButton).fixedSize()
                .accessibilityLabel(t("Window layout","窗口布局"))
                .help(hasAccess ? t("Window layout","窗口布局") :
                    t("Enable Accessibility to arrange and close Typora","授权辅助功能后可自动排列和关闭 Typora"))
        }.font(.system(size:14,weight:.medium)).lineLimit(1).controlSize(.regular)
            .disabled(model.editing || model.running || model.showingDashboard)
            .padding(.horizontal,10).frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:17))
            .overlay(RoundedRectangle(cornerRadius:17).strokeBorder(.secondary.opacity(0.25)))
    }
}

@MainActor final class PracticeWorkspace {
    private let model: Model
    private let problem: Problem
    private let bar: NSPanel
    private let content: NSHostingView<PracticeBar>
    private(set) var stage = StageManagerState.current
    private var hasAccess = NoteAccess.allowed
    private let browser = ProblemBrowser()
    private var screenID: NSNumber?
    private let file: URL
    private let pid: pid_t
    private var editorWindow: AXUIElement?
    private var noteFrame: CGRect?
    private var missing = 0
    private var browserFrame: CGRect?
    private var screen: NSScreen? {
        NSScreen.screens.first { $0.deviceDescription[.init("NSScreenNumber")] as? NSNumber == screenID } ?? NSScreen.main
    }

    init(model: Model, problem: Problem, app: NSRunningApplication, file: URL, screen: NSScreen?) {
        self.model = model
        self.problem = problem
        self.file = file
        pid = app.processIdentifier
        screenID = screen?.deviceDescription[.init("NSScreenNumber")] as? NSNumber
        bar = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        content = NSHostingView(rootView:PracticeBar(model:model,problem:problem,stage:stage,hasAccess:hasAccess))
        bar.title = "TypeTrack · \(problem.label)"
        bar.isOpaque = false
        bar.backgroundColor = .clear
        bar.hasShadow = true
        bar.hidesOnDeactivate = false
        bar.isMovableByWindowBackground = true
        bar.level = .floating
        bar.isRestorable = false
        bar.isReleasedWhenClosed = false
        bar.collectionBehavior = [.canJoinAllApplications,.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
        content.sizingOptions = []
        bar.contentView = content
        arrange(chat:nil)
        bar.orderFrontRegardless()
        if let browserFrame {
            browser.open(problem,frame:browserFrame,china:model.settings.chinaSite == true)
            model.pageManaged = !browser.manual
        }
    }
    func restorePageIfLost() {
        guard !browser.manual && !model.pageManaged else { return }
        reopen()
    }
    func reopen() {
        guard let frame = browserFrame else { return }
        if !browser.move(frame,focus:true) {
            browser.open(problem,frame:frame,china:model.settings.chinaSite == true)
        }
        model.pageManaged = !browser.manual
    }
    func showControls() { bar.orderFrontRegardless() }
    func hideControls() { bar.orderOut(nil) }
    func preferencesChanged() -> Bool {
        let next = StageManagerState.current
        let access = NoteAccess.allowed
        guard next != stage || access != hasAccess else { return false }
        stage = next
        hasAccess = access
        let view = content.rootView
        content.rootView = PracticeBar(model:view.model,problem:view.problem,stage:next,hasAccess:access)
        return true
    }
    func arrange(chat: NSWindow?, force: Bool = false) {
        guard let screen, let top = NSScreen.screens.first?.frame.maxY else { return }
        let area = stage.workArea(screen:screen.frame,visible:screen.visibleFrame)
        let layout = PracticeLayout(visibleFrame:area,chatting:chat != nil)
        model.sharedPane = layout.sharesNote
        bar.setFrame(layout.controls,display:true)
        if let box = layout.chat { chat?.setFrame(box,display:true) }
        let right = PracticeLayout.topLeft(layout.browser,primaryTop:top)
        if browserFrame != nil && (browserFrame != right || force) { model.pageManaged = browser.move(right) }
        browserFrame = right
        noteFrame = PracticeLayout.topLeft(layout.note,primaryTop:top)
        if let window = editorWindow, let noteFrame {
            model.notePlaced = NoteAccess.move(window,file:file,frame:noteFrame)
        }
    }
    // AX can identify the document even while it is minimized or on another Space.
    // Until the editor publishes a file URL, let the window-ID watcher take over.
    func didCloseNote() -> Bool? {
        guard let windows = NoteAccess.windows(pid) else {
            if model.noteIdentified { model.noteIdentified = false }
            return nil
        }
        if let window = NoteAccess.window(for:file,in:windows) {
            missing = 0
            if !model.noteIdentified { model.noteIdentified = true }
            if editorWindow.map({ CFEqual($0,window) }) != true {
                if let noteFrame { model.notePlaced = NoteAccess.move(window,file:file,frame:noteFrame) }
                editorWindow = window
            }
            return false
        }
        if model.noteIdentified { model.noteIdentified = false }
        guard let tracked = editorWindow else { return nil }
        if windows.contains(where:{ CFEqual(tracked,$0) }) { missing = 0; return false }
        missing += 1
        return missing >= 2
    }
    func requestClose() -> Bool {
        guard let windows = NoteAccess.windows(pid), let window = NoteAccess.window(for:file,in:windows),
              NoteAccess.close(window,file:file) else { return false }
        editorWindow = window
        return true
    }
    func finish() -> Bool {
        bar.orderOut(nil)
        model.sharedPane = false
        model.noteIdentified = false
        model.pageManaged = false
        model.notePlaced = false
        return browser.close()
    }
}
