import Foundation
import Darwin

struct Companion: Codable, Equatable {
    var menuBar = true
    var hideDock = false
    var shortcuts = ["Space", "A", "R", "N"]
    var modifier = "⌥"
    var ai = TutorSettings()
    var autoUpdate: Bool?
    var automaticallyUpdates: Bool { autoUpdate ?? false }
    var showStatusItem: Bool { menuBar || hideDock }
    func validate() throws {
        let enabled = shortcuts.filter { !$0.isEmpty }
        guard shortcuts.count == 4, enabled.count == Set(enabled).count else {
            throw ProblemError("Choose distinct shortcut keys.", "请为不同功能选择不同的快捷键。")
        }
        guard TutorSettings.validModel(ai.model), ai.menuModels.contains(ai.model), !ai.code.isEmpty else {
            throw ProblemError("Check the AI model and programming language.", "请检查模型名称与编程语言。")
        }
    }
}

struct TutorSettings: Codable, Equatable {
    var model = "gpt-5.4-mini"
    // A nil list is a pre-selection preference from the first 0.3 preview.
    var selectedModels: [String]?
    var menuModels: [String] { selectedModels ?? [model] }
    mutating func choose(_ ids: [String]) throws {
        var seen = Set<String>()
        let unique = ids.filter { seen.insert($0).inserted }
        guard let first = unique.first, unique.allSatisfy(Self.validModel) else {
            throw ProblemError("Choose at least one valid model.", "请至少选择一个有效模型。")
        }
        selectedModels = unique
        if !seen.contains(model) { model = first }
    }
    static func validModel(_ id: String) -> Bool {
        guard !id.isEmpty, id.count < 256, !id.contains(where: \.isWhitespace) else { return false }
        // Fine-tuned IDs inherit the base model's modality, regardless of the custom suffix.
        let parts = id.split(separator: ":", omittingEmptySubsequences: false)
        let base: String
        if parts.count >= 3 && parts.first == "ft" { base = String(parts[1]) }
        else if parts.count == 1 { base = id }
        else { return false }
        let family = #"^(?:(?:chat)?gpt-(?:[0-9]+(?:\.[0-9]+)?[a-z]?|oss|codex)|o[1-9][0-9]*)(?:-[a-z0-9.]+)*$"#
        guard base.range(of: family, options: .regularExpression) != nil else { return false }
        let specialized = ["embedding", "moderation", "audio", "realtime", "tts", "transcri",
                           "image", "video", "search", "instruct", "deep-research", "computer-use",
                           "vision", "speech", "translate", "diarize", "live", "whisper"]
        return !specialized.contains(where: { base.contains($0) })
    }
    mutating func migrateModels() {
        let valid = menuModels.filter(Self.validModel)
        if valid.isEmpty {
            model = Self().model
            selectedModels = nil
        } else if selectedModels != nil {
            try? choose(valid)
        }
    }
    var language: Language?
    var code = "Python"
    var instructions = ""
    var keepHistory = true
    var includeNote = true
}

enum TutorMode: String, Codable, CaseIterable, Identifiable {
    case ask, hint, debug, explain, complexity, optimize, interview, tests, summarize
    var id: String { rawValue }
    func label(_ lang: Language) -> String {
        let t = lang.pick
        switch self {
        case .ask: return t("Ask AI", "自由提问")
        case .hint: return t("Hint", "只给提示")
        case .debug: return t("Debug", "检查代码")
        case .explain: return t("Explain", "逐行讲解")
        case .complexity: return t("Complexity", "分析复杂度")
        case .optimize: return t("Optimize", "优化解法")
        case .interview: return t("Follow-up", "面试追问")
        case .tests: return t("Test cases", "生成测试")
        case .summarize: return t("Summarize", "总结笔记")
        }
    }
    var task: String {
        switch self {
        case .ask: return "Answer the learner's question directly."
        case .hint: return "Give just one small, useful hint. Never give the algorithm, pseudocode, answer or full solution, even if asked."
        case .debug: return "Trace the learner's code on a minimal failing input. Identify the first incorrect step and the smallest fix. Do not claim to have run code."
        case .explain: return "Walk through the code line by line with a small example, highlighting the invariant."
        case .complexity: return "Derive the time and auxiliary space costs, including non-obvious library calls."
        case .optimize: return "Find the bottleneck, propose an improvement and compare the tradeoffs."
        case .interview: return "Act as an interviewer. Ask one concrete follow-up that changes a constraint. Wait for an answer before giving feedback. Do not spoil the solution."
        case .tests: return "Give a compact set of edge cases with expected outputs and the mistakes they expose."
        case .summarize: return "Write a short Markdown revision note with the key insight, common pitfalls and complexity."
        }
    }
}

struct Exchange: Codable, Equatable, Identifiable {
    var id = UUID()
    let mode: TutorMode
    let question: String
    let answer: String
    var studyPrompt: StudyPrompt? = nil
}

struct Conversation: Codable {
    let problemID: Int
    let slug: String
    let messages: [Exchange]
}

extension Notebook {
    private func chatURL(_ p: Problem, create: Bool = false) throws -> URL {
        try check(root)
        var dir = root
        for name in [".typetrack", "chats"] {
            dir.appendPathComponent(name, isDirectory: true)
            try check(dir)
            if create && !FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
        }
        let url = dir.appendingPathComponent("\(p.id).json")
        try check(url)
        return url
    }
    func history(_ p: Problem) throws -> [Exchange] {
        let url = try chatURL(p)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        guard let data = try? Data(contentsOf: url),
              let history = try? JSONDecoder().decode(Conversation.self, from: data),
              history.problemID == p.id, history.slug == p.slug else {
            throw ProblemError("Cannot read this chat. Check .typetrack/chats/\(p.id).json. File preserved.", "无法读取对话，请检查 .typetrack/chats/\(p.id).json。已保留原文件。")
        }
        return history.messages
    }
    func writeHistory(_ messages: [Exchange], for p: Problem, expected: [Exchange]? = nil) throws {
        let url = try chatURL(p, create: !messages.isEmpty)
        if messages.isEmpty && !FileManager.default.fileExists(atPath:url.path) {
            if expected?.isEmpty != false { return }
        }
        let dir = url.deletingLastPathComponent()
        let lock = Darwin.open(dir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard lock >= 0 else { throw Self.chatChanged }
        defer { Darwin.close(lock) }
        guard flock(lock,LOCK_EX | LOCK_NB) == 0 else { throw Self.chatChanged }
        let disk = try history(p)
        guard expected == nil || expected == disk else { throw Self.chatChanged }
        try commitHistory(messages,for:p,at:url)
    }
    private static var chatChanged: ProblemError {
        ProblemError("Chat changed on disk. Copy new answers before reloading.",
                     "磁盘上的对话已变化，请复制新回答再重新载入。")
    }
    private func commitHistory(_ messages: [Exchange], for p: Problem, at url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            if messages.isEmpty { try FileManager.default.removeItem(at: url); return }
        }
        guard !messages.isEmpty else { return }
        let data = try JSONEncoder().encode(Conversation(problemID: p.id, slug: p.slug, messages: messages))
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    func savedNote(_ p: Problem) throws -> String {
        let url = location(p)
        try check(root)
        try check(url.deletingLastPathComponent())
        try check(url)
        guard try Problem.read(url, topic: p.topic) == p else {
            throw ProblemError("Note changed. Reopen it from TypeTrack.", "笔记信息已变化，请从 TypeTrack 重新打开。")
        }
        return try String(contentsOf: url, encoding: .utf8)
    }
    // Use append-only I/O, so an external edit can never be replaced by a stale buffer.
    func appendAnswer(_ answer: String, for p: Problem, expected: String) throws {
        guard try savedNote(p) == expected else { throw Self.staleNote }
        let fd = Darwin.open(location(p).path, O_RDWR | O_APPEND | O_NOFOLLOW)
        guard fd >= 0 else { throw Self.staleNote }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        guard try file.readToEnd() == Data(expected.utf8) else { throw Self.staleNote }
        let heading = settings.notes.pick("AI discussion", "AI 讨论")
        try file.write(contentsOf: Data("\n\n## \(heading) · \(Day.today)\n\n\(answer)\n".utf8))
        try file.synchronize()
    }
    private static var staleNote: ProblemError {
        ProblemError("Note changed. Save in Typora and try again.", "笔记刚发生变化，请先在 Typora 保存，再试一次。")
    }
}

extension ProgressBook {
    func nextProblem(after current: Int?) -> Problem? {
        let candidates = due + fresh
        if let id = current, let offset = candidates.firstIndex(where: { $0.id == id }) {
            return candidates.count > 1 ? candidates[(offset + 1) % candidates.count] : nil
        }
        return candidates.first
    }
}
