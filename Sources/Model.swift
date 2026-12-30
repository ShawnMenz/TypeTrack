import SwiftUI
import AppKit

@MainActor final class Model: ObservableObject {
    @Published var folder: URL?
    @Published var book = ProgressBook(notes: [], history: [], today: Day.today)
    @Published var current: Problem?
    @Published var query = ""
    @Published var path = "~/Documents/TypeTrack"
    @Published var status = ""
    @Published var warning = ""
    @Published var running = false
    @Published var settings = Preferences.load()
    @Published var editing = false
    var lang: Language { settings.language }
    func t(_ en: String, _ zh: String) -> String { lang.pick(en, zh) }
    func apply(_ new: Preferences) throws {
        try new.save()
        settings = new
        if let store { book = try store.refresh() }
    }
    private var job: Task<Void, Never>?
    private let pathKey = "notesPath"
    private var pending: Route?
    var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/TypeTrack", isDirectory: true)
    }
    var store: Notebook? { folder.map { Notebook(root: $0, settings: settings) } }
    var visible: [Problem] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !key.isEmpty {
            let term = (try? Problem.key(key)) ?? key
            return book.notes.filter {
                $0.matches(term) || $0.label.lowercased().contains(key) || $0.slug.contains(term)
                    || lang.topic($0.topic).lowercased().contains(key)
                    || Topic.names[$0.topic].lowercased().contains(key)
            }.sorted { a, b in
                if a.matches(term) != b.matches(term) { return a.matches(term) }
                return a.id < b.id
            }
        }
        let first = book.due + book.fresh
        let ids = Set(first.map(\.id))
        return first + book.notes.filter { !ids.contains($0.id) }
    }
    func start() {
        if folder == nil, let path = UserDefaults.standard.string(forKey: pathKey) {
            guard FileManager.default.fileExists(atPath: path) else {
                warning = t("The previous folder is unavailable. Choose another folder.", "原笔记目录不可用，请重新选择。")
                return
            }
            use(URL(fileURLWithPath: path, isDirectory: true))
        }
    }
    func use(_ root: URL) {
        do {
            let found = try Notebook(root: root, settings: settings).refresh()
            folder = root
            UserDefaults.standard.set(root.path, forKey: pathKey)
            book = found
            query = ""; status = ""; warning = ""; current = nil
            if let route = pending { pending = nil; receive(route) }
        } catch { warning = lang.message(error) }
    }
    func usePath() {
        let expanded = (path.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/"), expanded != "/" else {
            warning = t("Enter a path starting with ~/ or /.", "请输入以 ~/ 或 / 开头的笔记目录路径。"); return
        }
        use(URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL)
    }
    func switchFolder() {
        path = folder?.path ?? "~/Documents/TypeTrack"
        UserDefaults.standard.removeObject(forKey: pathKey)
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
        guard !running && !editing else { warning = t("Finish editing settings or wait for the import.", "请先保存设置或等待导入完成。"); return }
        guard let store else { pending = route; return }
        do {
            book = try store.refresh()
            status = ""; warning = ""; current = nil; query = ""
            switch route {
            case .hub: open(store.hub)
            case .add: break
            case .review(let id):
                current = book.notes.first { $0.id == id }
                if current == nil { warning = t("Problem \(id) is missing. Check your notes folder.", "当前目录没有第 \(id) 题，请检查笔记目录。") }
            }
        } catch { warning = lang.message(error) }
    }
    func importInput() {
        guard let store, !running, !Problem.inputs(query).isEmpty else { return }
        guard let file = Bundle.main.url(forResource: "Problems", withExtension: "tsv") else {
            warning = t("Missing catalog. Rebuild TypeTrack.", "缺少离线题库。请重新构建 TypeTrack。"); return
        }
        let raw = query
        running = true; warning = ""
        job = Task {
            defer { running = false; job = nil }
            do {
                let index = try Catalog(file)
                let result = try await store.runBatch(raw, catalog: index, online: settings.online, report: { self.status = $0 })
                book = try store.read()
                status = (Task.isCancelled ? t("Stopped. ", "已停止。") : "") + result.summary(lang)
                if Task.isCancelled { return }
                if !result.errors.isEmpty {
                    warning = result.errors.joined(separator: "\n")
                    query = result.failed.joined(separator: ", ")
                } else {
                    query = ""
                    if Problem.inputs(raw).count == 1, let selected = result.selected {
                        open(store.location(selected))
                    } else { open(store.hub) }
                }
            } catch { status = ""; warning = lang.message(error) }
        }
    }
    func stop() { job?.cancel() }
    func grade(_ level: Level) {
        guard let store, let current else { return }
        do {
            book = try store.record(current.id, level)
            self.current = nil
            NSApp.terminate(nil)
        } catch { warning = lang.message(error) }
    }
    func show(_ p: Problem) { if let store { open(store.location(p)) } }
    private func open(_ url: URL) {
        let workspace = NSWorkspace.shared
        let installed = URL(fileURLWithPath: "/Applications/Typora.app", isDirectory: true)
        let target = FileManager.default.fileExists(atPath: installed.path) ? installed :
            workspace.urlForApplication(withBundleIdentifier: "abnerworks.Typora")
        guard let target else { fallback(url, t("Typora was not found.", "没有找到 Typora。")); return }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        workspace.open([url], withApplicationAt: target, configuration: options) { _, error in
            Task { @MainActor in
                if let error { self.fallback(url, self.lang.message(error)) }
                else { NSApp.terminate(nil) }
            }
        }
    }
    private func fallback(_ url: URL, _ error: String) {
        warning = t("Saved \(url.lastPathComponent). Open it from Finder because Typora could not start.\n\(error)", "已保存 \(url.lastPathComponent)。无法打开 Typora，请从 Finder 打开。\n\(error)")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
