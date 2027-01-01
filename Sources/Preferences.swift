import Foundation

enum Language: String, Codable, CaseIterable, Identifiable {
    case en, zh
    var id: String { rawValue }
    var name: String { self == .en ? "English" : "简体中文" }
    func pick(_ english: String, _ chinese: String) -> String { self == .zh ? chinese : english }
    func difficulty(_ s: String) -> String {
        pick(s, ["Easy":"简单", "Medium":"中等", "Hard":"困难"][s] ?? s)
    }
    func topic(_ index: Int) -> String {
        let chinese = ["其他","数组与字符串","双指针","滑动窗口","矩阵","哈希表","链表","栈","区间",
                       "二叉树","图","字典树与搜索","回溯","二分查找","堆","动态规划","数学与位运算","并查集","前缀和"]
        return pick(Topic.names[index], chinese[index])
    }
    func label(_ level: Level) -> String {
        switch level {
        case .red: return pick("Retry", "重练")
        case .yellow: return pick("Practice", "巩固")
        case .green: return pick("Fluent", "熟练")
        }
    }
    func message(_ error: Error) -> String {
        if let e = error as? ModelAccessError { return e.message(self) }
        if let e = error as? ProblemError { return pick(e.message, e.chinese) }
        return error.localizedDescription
    }
}

struct Intervals: Codable, Equatable {
    var red = 1
    var yellow = 3
    var green = 7
    static let range = 1...3650
    var valid: Bool { [red,yellow,green].allSatisfy(Self.range.contains) }
    subscript(_ level: Level) -> Int {
        switch level { case .red: return red; case .yellow: return yellow; case .green: return green }
    }
}

struct Preferences: Codable, Equatable {
    var language: Language = .en
    var noteLanguage: Language? = nil
    var notes: Language { noteLanguage ?? language }
    var intervals = Intervals()
    var online = true
    var includeStatement = false
    var chinaSite: Bool?
    var companion: Companion?
    var live: Companion { companion ?? Companion() }
    var english: String?
    var chinese: String?
    static let key = "TypeTrackSettings.v2"
    static func load(_ store: UserDefaults = .standard) -> Preferences {
        if let raw = store.object(forKey:key) {
            if let data = raw as? Data, var saved = try? JSONDecoder().decode(Self.self,from:data),
               saved.intervals.valid {
                saved.companion?.ai.migrateModels()
                if (try? saved.live.validate()) != nil,
                   ["⌥","⌃⌥","⇧⌥"].contains(saved.live.modifier),
                   saved.live.shortcuts.allSatisfy({ $0.isEmpty || HotKeys.choices.contains($0) }) {
                    return saved
                }
            }
            // Invalid preferences are not a first launch. Preserve the original before future saves.
            if store.object(forKey:key+".backup") == nil { store.set(raw,forKey:key+".backup") }
            store.set(true,forKey:key+".recovery")
            var safe = Self()
            var live = Companion()
            live.ai.keepHistory = false
            live.ai.includeNote = false
            safe.companion = live
            safe.online = false
            return safe
        }
        var initial = Self()
        initial.online = store.object(forKey: "online") as? Bool ?? true
        return initial
    }
    func save(_ store: UserDefaults = .standard) throws {
        guard intervals.valid else { throw ProblemError("Enter 1–3650 days for each rating.", "每档请填写 1 至 3650 天。") }
        for lang in Language.allCases { try NoteTemplate.validate(template(lang)) }
        store.set(try JSONEncoder().encode(self), forKey: Self.key)
        store.removeObject(forKey:Self.key+".recovery")
    }
    func template(_ lang: Language) -> String {
        NoteTemplate.removingTemplateLinks((lang == .zh ? chinese : english) ?? NoteTemplate.standard(lang))
    }
    mutating func setTemplate(_ text: String, for lang: Language) {
        let value = text == NoteTemplate.standard(lang) ? nil : text
        if lang == .zh { chinese = value } else { english = value }
    }
}

enum NoteTemplate {
    static let fields = ["id","title","slug","difficulty","topic","tags","date","statement","python"]
    // Older templates remain editable. Retire generated actions without touching
    // arbitrary Markdown links or interpreting tokens in the learner's code.
    private static let legacyFields = ["url","review_url","ask_url","end_url","hub_url"]
    static func removingTemplateLinks(_ text: String) -> String {
        let placeholders = #"\{\{(?:url|review_url|ask_url|end_url|hub_url)\}\}"#
        return text.replacingOccurrences(of: #"(?:[ \t]*·[ \t]*)?\[[^\]\n]*\]\("# + placeholders + #"\)"#,
                                         with:"",options:.regularExpression)
            .replacingOccurrences(of:placeholders,with:"",options:.regularExpression)
    }
    static func standard(_ lang: Language) -> String {
        let t = lang.pick
        return """
        # {{id}}. {{title}}

        **{{difficulty}}**

        {{tags}}

        {{statement}}
        ## \(t("Key idea","解题思路"))

        ## Python

        ```python
        {{python}}
        ```

        ## \(t("Complexity", "复杂度分析"))

        - \(t("Time", "时间复杂度"))
        - \(t("Space", "空间复杂度"))

        ## \(t("Edge cases and mistakes", "边界情况与易错点"))

        ## \(t("Follow-up", "追问与变式"))
        """
    }
    private static let token = try! NSRegularExpression(pattern: #"\{\{([A-Za-z0-9_-]+)\}\}"#)
    static func validate(_ text: String) throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= 65536 else {
            throw ProblemError("Each template needs 1–65,536 bytes of Markdown.", "模板不能为空，也不能超过 64 KB。")
        }
        let source = text as NSString
        for match in token.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let name = source.substring(with: match.range(at: 1))
            guard fields.contains(name) || legacyFields.contains(name) else {
                throw ProblemError("Unknown template field {{\(name)}}.", "未知模板变量 {{\(name)}}。")
            }
        }
    }
    static func render(_ p: Problem, date: String, settings: Preferences, statement: String?) throws -> String {
        let lang = settings.notes
        let t = lang.pick
        let text = settings.template(lang)
        try validate(text)
        let code = Problem.functions[p.id].map { "class Solution:\n    def \($0):\n        pass" }
            ?? t("# Write your Python solution here.", "# 在这里写 Python 题解")
        var section = ""
        if settings.includeStatement && settings.online {
            let fallback = t("Problem statement unavailable.", "暂时无法获取题面。")
            section = "## " + t("Problem", "题目描述") + "\n\n" + (statement ?? fallback) + "\n\n"
        }
        let values = ["id": String(p.id), "title": p.safeTitle, "slug": p.slug,
                      "difficulty": lang.difficulty(p.difficulty), "topic": lang.topic(p.topic),
                      "tags": p.tags.map { "`\($0)`" }.joined(separator: "  "), "date": date,
                      "statement": section, "python": code]
        // Substitute only tokens in the template, never tokens inside inserted content.
        let body = NSMutableString(string: text)
        for m in token.matches(in: text, range: NSRange(location: 0, length: body.length)).reversed() {
            let name = (text as NSString).substring(with: m.range(at: 1))
            body.replaceCharacters(in: m.range, with: values[name] ?? "")
        }
        var result = body as String
        if !text.contains("{{statement}}"), !section.isEmpty { result += "\n\n" + section }
        return result.trimmingCharacters(in: .newlines) + "\n"
    }
}
