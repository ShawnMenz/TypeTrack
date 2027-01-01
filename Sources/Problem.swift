import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct ProblemError: LocalizedError {
    let message: String
    let chinese: String
    init(_ message: String, _ chinese: String) { self.message = message; self.chinese = chinese }
    var errorDescription: String? { message }
}

enum Topic {
    static let names = ["Other", "Array & String", "Two Pointers", "Sliding Window", "Matrix",
        "Hash Table", "Linked List", "Stack", "Intervals", "Binary Tree", "Graph",
        "Trie & Search", "Backtracking", "Binary Search", "Heap", "Dynamic Programming",
        "Math & Bit", "Union Find", "Prefix Sum"]
    static func folder(_ index: Int) -> String { String(format: "%02d - ", index) + names[index] }
    static func resolve(_ tags: [String]) -> Int {
        let order: [(Int, [String])] = [
            (17, ["union-find"]), (3, ["sliding-window"]), (6, ["linked-list"]),
            (11, ["trie"]), (12, ["backtracking"]), (7, ["stack", "monotonic-stack"]),
            (9, ["tree", "binary-tree", "binary-search-tree"]), (10, ["graph", "topological-sort"]),
            (15, ["dynamic-programming"]), (13, ["binary-search"]), (14, ["heap-priority-queue", "heap"]),
            (2, ["two-pointers"]), (18, ["prefix-sum"]), (8, ["interval"]), (4, ["matrix"]),
            (5, ["hash-table"]), (10, ["breadth-first-search", "depth-first-search"]),
            (16, ["math", "bit-manipulation"]), (1, ["array", "string"])]
        return order.first { $0.1.contains(where: tags.contains) }?.0 ?? 0
    }
}

struct Problem: Equatable, Identifiable {
    let id: Int
    let slug: String
    let title: String
    let difficulty: String
    let topic: Int
    let tags: [String]
    var file: String { String(format: "%04d-", id) + slug + ".md" }
    var relative: String { Topic.folder(topic) + "/" + file }
    var url: String { "https://leetcode.com/problems/\(slug)/" }
    var label: String { "\(id). \(title)" }
    var valid: Bool {
        id > 0 && id < 10_000_000 && Topic.names.indices.contains(topic)
            && ["Easy", "Medium", "Hard"].contains(difficulty)
            && !title.isEmpty && title.count <= 240 && !title.contains(where: \.isNewline)
            && Self.isSlug(slug) && tags.allSatisfy(Self.isSlug)
    }
    static func isSlug(_ s: String) -> Bool {
        s.count <= 200 && s.range(of: #"^[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) != nil
    }
    static func key(_ input: String) throws -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.contains("://") {
            guard let u = URL(string: s), let host = u.host,
                  ["leetcode.com", "www.leetcode.com", "leetcode.cn", "www.leetcode.cn"].contains(host),
                  ["http","https"].contains(u.scheme ?? ""), u.pathComponents.count >= 3,
                  u.pathComponents[1] == "problems" else { throw ProblemError("Enter a valid LeetCode problem URL.", "请输入有效的 LeetCode 题目链接。") }
            s = u.pathComponents[2]
        }
        if s.hasPrefix("#") { s.removeFirst() }
        if let n = Int(s), n > 0 && n < 10_000_000 { return String(n) }
        s = s.split(whereSeparator: \.isWhitespace).joined(separator: "-")
        guard isSlug(s), s.contains(where: \.isLetter) else { throw ProblemError("Check the problem ID or slug.", "请检查题号或题目短名。") }
        return s
    }
    static func inputs(_ text: String) -> [String] {
        // A comma in ?tags=array,1 belongs to the URL, not to the list.
        var normalized = ""
        var token = ""
        for c in text {
            if c.isWhitespace || "，；;".contains(c) || (c == "," && !token.contains("?") && !token.contains("#/")) {
                token = ""
            } else {
                if c == "," && token.contains("://") { normalized += "%2C"; continue }
                token.append(c)
            }
            normalized.append(c)
        }
        return normalized.components(separatedBy: CharacterSet(charactersIn: ",，;；\n\r\t"))
            .flatMap { part -> [String] in
                let tokens = part.split(whereSeparator: \.isWhitespace).map(String.init)
                if tokens.allSatisfy({ Int($0) != nil || $0.hasPrefix("https://") || $0.hasPrefix("http://") }) { return tokens }
                return [part.trimmingCharacters(in:.whitespaces)]
            }.filter { !$0.isEmpty }
    }
    func includes(_ term:String,normalized:String? = nil) -> Bool {
        let key = term.lowercased()
        let slugKey = normalized ?? (try? Self.key(key)) ?? key
        if matches(slugKey) || label.lowercased().contains(key) || slug.contains(slugKey)
            || Language.zh.topic(topic).contains(key) || Topic.names[topic].lowercased().contains(key) { return true }
        let aliases = ["双指针":"two-pointers","前缀和":"prefix-sum","哈希表":"hash-table","哈希":"hash-table",
                       "优先队列":"heap-priority-queue","堆":"heap-priority-queue","滑动窗口":"sliding-window",
                       "单调栈":"monotonic-stack","递归":"recursion","排序":"sorting","并查集":"union-find",
                       "数组":"array","字符串":"string","贪心":"greedy","二分":"binary-search","链表":"linked-list"]
        return tags.contains { $0.contains(aliases[key] ?? slugKey) }
    }
    func address(china:Bool) -> String { china ? "https://leetcode.cn/problems/\(slug)/" : url }
    func matches(_ key: String) -> Bool { key == slug || key == String(id) }
}

struct Catalog {
    let entries: [Problem]
    init(_ file: URL) throws {
        entries = try String(contentsOf: file, encoding: .utf8).split(whereSeparator: \.isNewline).map { row in
            let fields = row.components(separatedBy: "\t")
            guard fields.count == 6, let id = Int(fields[0]), let topic = Int(fields[4])
                else { throw ProblemError("Invalid problem catalog.", "题目索引格式异常。") }
            let p = Problem(id: id, slug: fields[1], title: fields[2], difficulty: fields[3], topic: topic,
                            tags: fields[5].components(separatedBy: ","))
            guard p.valid else { throw ProblemError("Check the catalog entry for problem \(id).", "请检查第 \(id) 题的索引。") }
            return p
        }
    }
    func lookup(_ key: String) -> Problem? { entries.first { $0.matches(key) } }
}

enum LeetCode {
    private static let selection = "questionFrontendId title titleSlug difficulty topicTags { slug }"
    static func request(_ key: String) throws -> URLRequest {
        var req = URLRequest(url: URL(string: "https://leetcode.com/graphql/")!, timeoutInterval: 12)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://leetcode.com/", forHTTPHeaderField: "Referer")
        req.setValue("https://leetcode.com", forHTTPHeaderField: "Origin")
        let query = Int(key) == nil
            ? "query bySlug($key: String!) { question(titleSlug: $key) { \(selection) } }"
            : "query byId($key: String!) { questionList(categorySlug: \"\", limit: 20, skip: 0, filters: {searchKeywords: $key}) { data { \(selection) } } }"
        req.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": ["key": key]])
        return req
    }
    static func decode(_ bytes: Data, key: String) throws -> Problem {
        typealias Object = [String:Any]
        let json = try JSONSerialization.jsonObject(with: bytes) as? Object
        let data = json?["data"] as? Object
        let list = data?["questionList"] as? Object
        let items = (list?["data"] as? [Object]) ?? [data?["question"] as? Object].compactMap { $0 }
        for row in items {
            guard let id = Int(row["questionFrontendId"] as? String ?? ""),
                  let title = row["title"] as? String, let slug = row["titleSlug"] as? String,
                  let level = row["difficulty"] as? String else { continue }
            let tags = (row["topicTags"] as? [Object] ?? []).compactMap { $0["slug"] as? String }
            let p = Problem(id: id, slug: slug, title: title, difficulty: level, topic: Topic.resolve(tags), tags: tags)
            if p.valid && p.matches(key) { return p }
        }
        throw ProblemError("No exact match. Try the problem URL.", "未找到完全匹配的题目，请尝试原题链接。")
    }
    static func fetch(_ key: String) async throws -> Problem {
        return try decode(await send(request(key)), key: key)
    }
    static func send(_ req: URLRequest) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 18
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        for attempt in 0...2 {
            let (bytes, response) = try await session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { return bytes }
            if (status == 429 || status >= 500) && attempt < 2 {
                try await Task.sleep(nanoseconds: UInt64(1 << attempt) * 1_000_000_000)
                continue
            }
            throw ProblemError("LeetCode is unavailable (HTTP \(status)).", "LeetCode 暂时无法访问（HTTP \(status)）。")
        }
        throw ProblemError("Try again later.", "请稍后重试。")
    }
}
