import Foundation

enum Language: String, Codable, CaseIterable, Identifiable {
    case en, zh
    var id: String { rawValue }
    var name: String { self == .en ? "English" : "简体中文" }
    static var system: Language {
        Locale.preferredLanguages.first?.hasPrefix("zh") == true ? .zh : .en
    }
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
    var language: Language = .system
    var noteLanguage: Language? = nil
    var notes: Language { noteLanguage ?? language }
    var intervals = Intervals()
    var online = true
    var includeStatement = false
    var english: String?
    var chinese: String?
    static let key = "TypeTrackSettings.v2"
    static func load(_ store: UserDefaults = .standard) -> Preferences {
        if let data = store.data(forKey: key), let saved = try? JSONDecoder().decode(Self.self, from: data),
           saved.intervals.valid { return saved }
        var initial = Self()
        initial.online = store.object(forKey: "online") as? Bool ?? true
        return initial
    }
    func save(_ store: UserDefaults = .standard) throws {
        guard intervals.valid else { throw ProblemError("Enter 1–3650 days for each rating.", "每档请填写 1 至 3650 天。") }
        for lang in Language.allCases { try NoteTemplate.validate(template(lang)) }
        store.set(try JSONEncoder().encode(self), forKey: Self.key)
    }
    func template(_ lang: Language) -> String {
        (lang == .zh ? chinese : english) ?? NoteTemplate.standard(lang)
    }
    mutating func setTemplate(_ text: String, for lang: Language) {
        let value = text == NoteTemplate.standard(lang) ? nil : text
        if lang == .zh { chinese = value } else { english = value }
    }
}

enum NoteTemplate {
    static let fields = ["id","title","slug","difficulty","topic","tags","date","url","review_url","hub_url","statement","python"]
    static func standard(_ lang: Language) -> String {
        let t = lang.pick
        return """
        # {{id}}. {{title}}

        **{{difficulty}}**  ·  [LeetCode]({{url}})  ·  [\(t("Log practice", "记录练习"))]({{review_url}})  ·  [\(t("Dashboard", "返回总览"))]({{hub_url}})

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
            guard fields.contains(name) else {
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
            let fallback = t("Statement unavailable. [Open on LeetCode](\(p.url))",
                             "暂时无法获取题面。[查看原题](\(p.url))")
            section = "## " + t("Problem", "题目描述") + "\n\n" + (statement ?? fallback) + "\n\n"
        }
        let hub = "../00%20-%20LeetCode%20Hub.md"
        let values = ["id": String(p.id), "title": p.safeTitle, "slug": p.slug,
                      "difficulty": lang.difficulty(p.difficulty), "topic": lang.topic(p.topic),
                      "tags": p.tags.map { "`\($0)`" }.joined(separator: "  "), "date": date, "url": p.url,
                      "review_url": p.action, "hub_url": hub, "statement": section, "python": code]
        // Substitute only tokens in the template, never tokens inside inserted content.
        let body = NSMutableString(string: text)
        for m in token.matches(in: text, range: NSRange(location: 0, length: body.length)).reversed() {
            let name = (text as NSString).substring(with: m.range(at: 1))
            body.replaceCharacters(in: m.range, with: values[name] ?? "")
        }
        var result = body as String
        if !text.contains("{{statement}}"), !section.isEmpty { result += "\n\n" + section }
        var links = [String]()
        if !text.contains("{{review_url}}") { links.append("[\(t("Log practice", "记录练习"))](\(p.action))") }
        if !text.contains("{{hub_url}}") { links.append("[\(t("Dashboard", "返回总览"))](\(hub))") }
        if !links.isEmpty { result += "\n\n" + links.joined(separator: " · ") }
        return result.trimmingCharacters(in: .newlines) + "\n"
    }
}
