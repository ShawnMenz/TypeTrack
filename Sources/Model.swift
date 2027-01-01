import SwiftUI
import AppKit

@MainActor final class Model: ObservableObject {
    weak var desk: Desk?
    @Published var sharedPane = false
    @Published var noteIdentified = false
    @Published var pageManaged = false
    @Published var notePlaced = false
    @Published var active: Problem?
    @Published var readOnly = false
    @Published var showErrors = false
    @Published var overviewTab = 0
    @Published var historyQuery = ""
    @Published var issues: [String] = []
    @Published var shortcutConflicts: Set<String> = []
    @Published var shortcutsWarning = ""
    @Published var settingsTab = 0
    @Published var hasKey = false
    let updater = UpdateController()
    @Published var folder: URL?
    @Published var book = ProgressBook(notes: [], history: [], today: Day.today)
    @Published var current: Problem?
    enum Filter: Int, CaseIterable { case all, due, fresh }
    @Published var filter: Filter = .all
    @Published var highlighted: Int?
    @Published var missed: [Int] = []
    @Published var saving = false
    @Published var hubFailed = false
    @Published var undoReview: Review?
    @Published var query = "" {
        didSet { highlighted = nil; if !query.isEmpty { filter = .all } }
    }
    private static var defaultPath: String { AppVersion.development ? "~/Documents/TypeTrack Dev" : "~/Documents/TypeTrack_Notes" }
    @Published var path = Model.defaultPath
    @Published var status = ""
    @Published var warning = ""
    @Published var running = false
    @Published var settings = Preferences.load()
    @Published var editing = false
    @Published var showingDashboard = false
    var lang: Language { settings.language }
    func t(_ en: String, _ zh: String) -> String { lang.pick(en, zh) }
    func selectModel(_ id: String, defaults: UserDefaults = .standard) throws {
        var updated = settings
        var live = settings.live
        guard live.ai.menuModels.contains(id), TutorSettings.validModel(id) else {
            throw ProblemError("Choose a model from Settings.", "请先在设置中勾选该模型。")
        }
        guard id != live.ai.model else { return }
        live.ai.model = id
        updated.companion = live
        try updated.save(defaults)
        settings = updated
    }

    func apply(_ new: Preferences) throws {
        try new.save()
        let old = settings
        settings = new
        hasKey = APIKey.exists()
        desk?.configure(previous: old)
        updater.configure(enabled: new.live.automaticallyUpdates)
        if let store { reload(store) }
    }
    private var job: Task<Void, Never>?
    private let pathKey = "notesPath"
    private var pending: Route?
    var defaultRoot: URL {
        URL(fileURLWithPath:(Self.defaultPath as NSString).expandingTildeInPath, isDirectory:true)
    }
    var store: Notebook? { folder.map { Notebook(root: $0, settings: settings) } }
    var visible: [Problem] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !key.isEmpty {
            let term = (try? Problem.key(key)) ?? key
            return book.notes.filter { $0.includes(key,normalized:term) }.sorted { a, b in
                if a.matches(term) != b.matches(term) { return a.matches(term) }
                return a.id < b.id
            }
        }
        if filter == .due { return book.due }
        if filter == .fresh { return book.fresh }
        let first = book.due + book.fresh
        let ids = Set(first.map(\.id))
        return first + book.notes.filter { !ids.contains($0.id) }
    }
    var selected: Problem? {
        guard Problem.inputs(query).count <= 1 else { return nil }
        let rows = visible
        if let highlighted, let match = rows.first(where:{$0.id == highlighted}) { return match }
        let raw = query.trimmingCharacters(in:.whitespacesAndNewlines)
        if raw.isEmpty { return nil }
        let key = try? Problem.key(raw)
        if let key, let p = rows.first(where:{$0.matches(key)}) { return p }
        if key.flatMap(Int.init) != nil || raw.contains("://") { return nil }
        return rows.first
    }
    func move(_ step:Int) {
        let rows = visible
        guard !rows.isEmpty else { return }
        let selectedID = selected?.id
        let position = rows.firstIndex(where: { $0.id == selectedID }) ?? (step > 0 ? -1 : rows.count)
        highlighted = rows[max(0,min(rows.count-1,position+step))].id
    }
    var canSubmit: Bool {
        guard !running, !saving else { return false }
        if selected != nil { return true }
        let items = Problem.inputs(query)
        return !readOnly && (items.count > 1 || (items.first.flatMap { try? Problem.key($0) }) != nil)
    }
    func submit() {
        guard canSubmit else { return }
        if let p = selected { show(p) } else { importInput() }
    }
    func reload(_ store: Notebook) {
        do {
            book = try store.refresh()
            if desk != nil, folder == store.root { UserDefaults.standard.set(store.root.path,forKey:pathKey) }
            issues = []; readOnly = false; warning = ""; hubFailed = false
        } catch {
            var details = [String]()
            do {
                book = try store.browse(issues:&details)
                issues = details.isEmpty ? [lang.message(error)] : details
            } catch {
                book = ProgressBook(notes:[],history:[],today:Day.today)
                issues = [lang.message(error)]
            }
            readOnly = true
            warning = ""
        }
    }
    func retryMissing() {
        guard let store, settings.online, !running, !saving, !readOnly else { return }
        let targets = book.notes.filter { missed.contains($0.id) }
        running = true
        warning = ""
        job = Task {
            defer { running = false; job = nil }
            for p in targets {
                if Task.isCancelled { break }
                status = t("Fetching statement ","正在获取题面 ") + "#\(p.id)"
                if NoteAccess.alreadyOpen(store.location(p)) { continue }
                if (try? await store.fillMissing(p)) == true { missed.removeAll { $0 == p.id } }
            }
            status = missed.isEmpty ? t("Statements added.","题面已补齐。") :
                t("Save and close open notes before retrying. Unavailable statements were skipped.",
                  "请先保存并关闭相关笔记。暂时无法获取的题面已跳过。")
        }
    }
    func start() {
        defer {
            if UserDefaults.standard.bool(forKey:Preferences.key+".recovery") {
                warning = t("Settings could not be read. A backup was kept. Note sharing, chat saving and online lookup are off. Review Settings.",
                            "原设置读取失败，已保留备份。已关闭附带笔记、保存对话和联网查询，请检查设置。")
            }
        }
        if folder == nil, let path = UserDefaults.standard.string(forKey: pathKey) {
            guard FileManager.default.fileExists(atPath: path) else {
                warning = t("The previous folder is unavailable. Choose another folder.", "原笔记目录不可用，请重新选择。")
                return
            }
            use(URL(fileURLWithPath: path, isDirectory: true))
        }
    }
    func use(_ root: URL) {
        guard !saving && !running else { return }
        let next = Notebook(root:root,settings:settings)
        if root != folder {
            hubFailed = false
            historyQuery = ""; overviewTab = 0
            desk?.resetFolder()
            handoff += 1
            missed = []; undoReview = nil; filter = .all
        }
        folder = root
        reload(next)
        query = ""; status = ""; warning = ""; current = nil
        if let route = pending { pending = nil; receive(route) }
    }
    func usePath() {
        let expanded = (path.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/"), expanded != "/" else {
            warning = t("Enter a path starting with ~/ or /.", "请输入以 ~/ 或 / 开头的笔记目录路径。"); return
        }
        use(URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL)
    }
    func switchFolder(defaults: UserDefaults = .standard) {
        guard !running && !saving else { return }
        missed = []; undoReview = nil; filter = .all
        desk?.resetFolder()
        pending = nil
        historyQuery = ""; overviewTab = 0
        handoff += 1
        issues = []
        hubFailed = false
        readOnly = false
        book = ProgressBook(notes:[],history:[],today:Day.today)
        path = folder?.path ?? Self.defaultPath
        defaults.removeObject(forKey: pathKey)
        current = nil; folder = nil; query = ""; status = ""; warning = ""
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = t("Choose", "选择")
        panel.message = t("Choose a dedicated folder for your notes, dashboard and review log.", "请选择专用笔记文件夹。总览和复习记录会保存在这里。")
        panel.directoryURL = folder ?? defaultRoot.deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { use(url) }
    }
    func receive(_ route: Route) {
        guard !running && !saving && !editing else { warning = t("Finish editing settings or wait for the import.", "请先保存设置或等待导入完成。"); return }
        guard let store else { pending = route; desk?.showMain(); return }
        do {
            if !readOnly { book = try store.refresh() }
            status = ""; warning = ""; current = nil; query = ""
            switch route {
            case .hub: dashboard()
            case .add: desk?.showMain()
            case .review(let id), .ask(let id), .end(let id):
                guard let problem = book.notes.first(where: { $0.id == id }) else {
                    throw ProblemError("Problem \(id) is missing. Check your notes folder.", "当前目录没有第 \(id) 题，请检查笔记目录。")
                }
                if route == .review(id) { review(problem) }
                else if route == .ask(id) { desk?.ask(problem) }
                else { desk?.showMain() } // A legacy external URL cannot close windows.
            }
        } catch { warning = lang.message(error); desk?.showMain() }
    }
    func dashboard() {
        guard let store, !editing, !saving else { return }
        reload(store)
        desk?.showMain()
        showingDashboard = true
    }
    func review(_ p: Problem) {
        guard !running, !saving, !editing, !readOnly else { return }
        warning = ""; status = ""; current = p
        desk?.showMain(review: true)
    }
    func preferences(_ tab: Int = 0) {
        guard !running, !saving, !editing, !showingDashboard else { return }
        settingsTab = tab
        desk?.prepareSettings()
        editing = true
    }
    func next() {
        guard !running, !saving, !editing, !readOnly, let store else { return }
        do {
            book = try store.read()
            guard let p = book.nextProblem(after: active?.id) else {
                status = t("No other due or new problems. Choose a problem below.", "没有其他到期或未练题目，可在列表里自行选题。")
                desk?.showMain()
                return
            }
            show(p)
        } catch { warning = lang.message(error); desk?.showMain() }
    }
    func practice(_ problem: Problem) {
        guard !running, !saving, !editing, !readOnly, folder != nil else { return }
        desk?.hideChat()
        if let saved = book.notes.first(where: { $0.id == problem.id }) { show(saved) }
        else {
            desk?.showMain()
            importInput(recommendation: problem.id)
        }
    }
    func importInput(recommendation: Int? = nil) {
        let raw = recommendation.map { String($0) } ?? query
        guard let store, !running, !saving, !readOnly, !Problem.inputs(raw).isEmpty else { return }
        guard let file = Bundle.main.url(forResource: "Problems", withExtension: "tsv") else {
            warning = t("Missing catalog. Rebuild TypeTrack.", "缺少离线题库。请重新构建 TypeTrack。"); return
        }
        running = true; warning = ""
        job = Task {
            defer { running = false; job = nil }
            do {
                let index = try Catalog(file)
                let result = try await store.runBatch(raw, catalog: index, online: settings.online, report: { self.status = $0 })
                book = try store.read()
                missed = Array(Set(missed + result.missingText)).sorted()
                status = (Task.isCancelled ? t("Stopped. ", "已停止。") : "") + result.summary(lang)
                if Task.isCancelled { return }
                if !result.errors.isEmpty {
                    warning = result.errors.joined(separator: "\n")
                    if recommendation == nil { query = result.failed.joined(separator: ", ") }
                } else {
                    if recommendation == nil { query = "" }
                    if Problem.inputs(raw).count == 1, let selected = result.selected {
                        show(selected)
                    } else if missed.isEmpty { dashboard() }
                }
            } catch { status = ""; warning = lang.message(error) }
        }
    }
    func stop() { job?.cancel() }
    func grade(_ level:Level, problem:Problem? = nil, undo:Review? = nil) {
        guard let store, !running, !saving, !readOnly, !editing,
              let target = problem ?? current,
              current == nil || current?.id == target.id else { return }
        saving = true
        warning = ""
        status = t("Saving #","正在保存 #") + String(target.id)
        Task {
            defer { saving = false }
            do {
                let result = try await Task.detached(priority:.userInitiated) {
                    try store.grade(target.id,level,undo:undo)
                }.value
                guard folder == store.root else { return }
                book = result.book
                undoReview = result.undo
                if current?.id == target.id { current = nil }
                status = "#\(target.id) · " + (undo == nil
                    ? lang.label(level) + t(" · Next review "," · 下次复习 ") + (book.latest[target.id]?.next ?? "")
                    : t("Rating undone","已撤销评分"))
                hubFailed = result.hubWarning != nil
                if let issue = result.hubWarning {
                    warning = t("Log saved. Overview refresh failed. ", "日志已保存，总览刷新失败。") + issue
                    desk?.showMain()
                } else if active != nil { desk?.finishAction() }
            } catch {
                status = ""
                warning = lang.message(error)
                desk?.showMain(review:current != nil)
            }
        }
    }
    func undoLast() {
        guard let last = undoReview, let p = book.notes.first(where:{$0.id == last.id}) else { return }
        grade(last.level,problem:p,undo:last)
    }
    private var handoff = 0
    func show(_ p: Problem, showTutor: Bool = false) {
        guard let store, !editing, !saving else { return }
        if !readOnly && settings.includeStatement && settings.online && !missed.contains(p.id),
           let text = try? store.savedNote(p), Notebook.hasMissingStatement(text) {
            missed.append(p.id)
        }
        if p == active, desk?.resumeProblem(showTutor: showTutor) == true { return }
        do {
            if !readOnly && !NoteAccess.alreadyOpen(store.location(p)) { try store.prepareForPractice(p) }
            else { _ = try store.savedNote(p) }
        } catch { warning = lang.message(error); desk?.showMain(); return }
        open(store.location(p), problem:p, showTutor:showTutor)
    }
    private func open(_ url: URL, problem: Problem, showTutor: Bool) {
        handoff += 1
        let request = handoff
        let openedFolder = folder
        let workspace = NSWorkspace.shared
        let installed = URL(fileURLWithPath: "/Applications/Typora.app", isDirectory: true)
        let target = FileManager.default.fileExists(atPath: installed.path) ? installed :
            workspace.urlForApplication(withBundleIdentifier: "abnerworks.Typora")
        guard let target else { fallback(url, t("Typora was not found.", "没有找到 Typora。")); return }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        let previous = EditorWindow.beforeOpen()
        workspace.open([url], withApplicationAt: target, configuration: options) { app, error in
            Task { @MainActor in
                guard self.folder == openedFolder, self.handoff == request else { return }
                if let error { self.fallback(url, self.lang.message(error)) }
                else if let app {
                    self.current = nil
                    self.desk?.openedTypora(app, url: url, problem: problem, previous: previous, showTutor: showTutor)
                } else {
                    self.fallback(url, self.t("Typora could not open the note.", "Typora 无法打开笔记。"))
                }
            }
        }
    }
    private func fallback(_ url: URL, _ error: String) {
        warning = t("Saved \(url.lastPathComponent). Open it from Finder because Typora could not start.\n\(error)", "已保存 \(url.lastPathComponent)。无法打开 Typora，请从 Finder 打开。\n\(error)")
        desk?.showMain()
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
