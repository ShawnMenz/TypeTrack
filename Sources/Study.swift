import Foundation

enum StudyPrompt: String, Codable, CaseIterable, Identifiable {
    case ask, today, concept, practice
    var id: Self { self }
    var symbol: String {
        switch self {
        case .ask: return "bubble.left"
        case .today: return "calendar"
        case .concept: return "lightbulb"
        case .practice: return "chart.bar"
        }
    }
    func label(_ lang: Language) -> String {
        switch self {
        case .ask: return lang.pick("Ask anything", "自由提问")
        case .today: return lang.pick("Today's review", "今日复习")
        case .concept: return lang.pick("Learn a concept", "知识点讲解")
        case .practice: return lang.pick("Practice by level", "递进练习")
        }
    }
    func title(_ lang: Language) -> String {
        switch self {
        case .ask: return label(lang)
        case .today: return lang.pick("What should I review today?", "今天应该复习什么？")
        case .concept: return lang.pick("Explain a concept with an example", "用例子讲解一个知识点")
        case .practice: return lang.pick("Find problems from easy to hard", "按难度递进推荐 LeetCode 题")
        }
    }
    func placeholder(_ lang: Language) -> String {
        switch self {
        case .ask: return lang.pick("Ask a question or follow up…", "提问或继续追问…")
        case .today: return lang.pick("Optional goal, e.g. I have 30 minutes", "可选补充，例如今天有 30 分钟")
        case .concept: return lang.pick("What would you like to learn? E.g. prefix sums", "想了解什么？例如前缀和")
        case .practice: return lang.pick("Topic or goal, e.g. practice two pointers", "输入知识点或目标，例如练习双指针")
        }
    }
    var task: String {
        switch self {
        case .ask: return "Answer the question directly. When teaching an algorithm, explain the core idea with an example and suggest progressively harder relevant exercises unless the user asks otherwise."
        case .today: return "Build a realistic plan for today using the review summary. Prioritize overdue and low mastery items. For each, give a reason and a concrete recall task. Respect the time budget. Distinguish new problems from due ones. If nothing is due, say so. Never invent practice records or claim to change the schedule."
        case .concept: return "Teach the requested concept from first principles. Include a small worked example, how to recognize it, the key invariant, complexity and a common mistake. Finish with relevant practice in increasing difficulty."
        case .practice: return "Suggest a short, progressive LeetCode practice sequence on the requested topic. Explain what to learn at each step, how it builds on the previous one and how to tell when to advance. Do not give full solutions."
        }
    }
}

/// Only the explicitly chosen daily plan receives personal review metadata.
/// All other suggestions use the bundled public index, never a Markdown note.
struct StudyContext {
    let prompt: StudyPrompt
    let summary: String
    let candidates: [Problem]
    static let bundled: [Problem] = {
        guard let url = Bundle.main.url(forResource: "Problems", withExtension: "tsv") else { return [] }
        return (try? Catalog(url).entries) ?? []
    }()
    static let levels = ["Easy", "Medium", "Hard"]
    init(prompt: StudyPrompt, question: String, book: ProgressBook, catalog: [Problem] = bundled) {
        self.prompt = prompt
        if prompt == .today {
            let due = book.due, fresh = book.fresh
            candidates = Array(due.prefix(15)) + Array(fresh.prefix(5))
            let rows = candidates.map { p in
                let state = book.latest[p.id].map { "\(Language.en.label($0.level)), due \($0.next)" } ?? "new"
                return "LC #\(p.label) | \(p.difficulty) | \(Topic.names[p.topic]) | \(state)"
            }
            summary = (["Today \(book.today). Total due: \(due.count). New: \(fresh.count). Shortlist follows."] + rows).joined(separator:"\n")
        } else {
            candidates = Self.match(question, in: catalog)
            summary = candidates.map { "LC #\($0.label) | \($0.difficulty)" }.joined(separator: "\n")
        }
    }
    var task: String {
        let rule = candidates.isEmpty
            ? "If suggesting problems, use only real problems whose numbers and titles you know. Ask for clarification when needed."
            : "Use only relevant problems from the supplied list, respecting their exact IDs, titles and difficulty. Skip unavailable levels."
        return "\(prompt.task) \(rule) Write IDs as LC #123 followed by the title and difficulty. Recommend at most four problems, ordered by increasing difficulty unless planning today's review. Give a short reason for each."
    }

    private static func match(_ question: String, in catalog: [Problem]) -> [Problem] {
        let q = question.lowercased().replacingOccurrences(of: "-", with: " ")
        if let key = try? Problem.key(question), let exact = catalog.first(where: { $0.matches(key) }) {
            return [exact]
        }
        if let match = q.range(of:#"\b(?:leetcode|lc)\s*#?\s*[0-9]+\b"#,options:.regularExpression),
           let id = Int(q[match].filter(\.isNumber)), let p = catalog.first(where:{$0.id == id}) {
            return [p]
        }
        // Resolve specific concepts before substring matching "tree" or "栈".
        let phrases: [([String],[String])] = [
            (["minimum spanning tree","最小生成树","kruskal","prim's algorithm"],["minimum-spanning-tree"]),
            (["priority queue","优先队列","堆","heap"],["heap-priority-queue","heap"]),
            (["monotonic stack","单调栈"],["monotonic-stack"]),
            (["binary search tree","二叉搜索树"],["binary-search-tree"])
        ]
        for (names,tags) in phrases where names.contains(where:q.contains) {
            let found = catalog.filter { p in p.tags.contains(where:tags.contains) }
            return levels.flatMap { level in Array(found.filter { $0.difficulty == level }.prefix(5)) }
        }
        let aliases: [String: [String]] = [
            "hash-table":["哈希","散列","hash map","hashmap","hash set","hashset"],
            "dynamic-programming":["dp","动规"], "sliding-window":["滑窗"], "two-pointers":["双指针","two pointer"],
            "binary-search":["二分"], "prefix-sum":["前缀和","prefix sums"], "linked-list":["链表"],
            "heap":["优先队列","priority queue"], "union-find":["并查集","disjoint set"],
            "breadth-first-search":["bfs","广度优先"], "depth-first-search":["dfs","深度优先"],
            "recursion":["递归"], "greedy":["贪心"], "monotonic-stack":["单调栈"],
            "bit-manipulation":["位运算"], "array":["数组"], "string":["字符串"], "sorting":["排序"]
        ]
        var tags = Set(catalog.flatMap(\.tags)).filter { tag in
            ([tag.replacingOccurrences(of:"-", with:" ")] + (aliases[tag] ?? [])).contains { q.contains($0) }
        }
        let topics = Topic.names.indices.filter { i in
            let english = Topic.names[i].lowercased()
            let tag = english.replacingOccurrences(of:" ", with:"-")
            return i > 0 && (q.contains(Language.zh.topic(i)) || q.contains(english) || tags.contains(tag))
        }
        for index in topics {
            tags.insert(Topic.names[index].lowercased().replacingOccurrences(of:" ", with:"-"))
        }
        let primary = catalog.filter { topics.contains($0.topic) }
        let related = catalog.filter { !topics.contains($0.topic) && $0.tags.contains(where: tags.contains) }
        let matches = primary + related
        return levels.flatMap { level in Array(matches.filter { $0.difficulty == level }.prefix(5)) }
    }

    /// Never let generated IDs, URLs or titles become app commands. Resolve known IDs locally.
    func suggestions(for answer: String, catalog: [Problem] = bundled) -> [Problem] {
        let pool = prompt == .today ? candidates : catalog
        var mentioned = false
        var result = [Problem]()
        if let expression = try? NSRegularExpression(pattern: #"(?i)\b(?:LC|LeetCode)\s*#?\s*([1-9]\d{0,6})\b"#) {
            for match in expression.matches(in:answer, range:NSRange(answer.startIndex...,in:answer)) {
                mentioned = true
                guard let range = Range(match.range(at:1),in:answer), let id = Int(answer[range]),
                      let problem = pool.first(where:{ $0.id == id }), !result.contains(problem) else { continue }
                result.append(problem)
                if result.count == 4 { break }
            }
        }
        if mentioned && result.isEmpty { return [] }
        if result.isEmpty && (prompt == .practice || prompt == .concept) {
            result = Self.levels.compactMap { level in candidates.first { $0.difficulty == level } }
        }
        if prompt == .today { return result.isEmpty ? Array(candidates.prefix(3)) : result }
        return Self.levels.flatMap { level in result.filter { $0.difficulty == level } }
    }
}
