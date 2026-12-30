import Foundation

enum Level: String, CaseIterable {
    case red, yellow, green
    var dot: String {
        switch self { case .red: return "🔴"; case .yellow: return "🟡"; case .green: return "🟢" }
    }
}
enum Day {
    static var format: DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.calendar = Calendar(identifier: .gregorian)
        d.timeZone = .current
        d.dateFormat = "yyyy-MM-dd"
        return d
    }
    static var today: String { format.string(from: Date()) }
    static func shift(_ date: String, _ days: Int) -> String {
        let f = format
        guard let start = f.date(from: date),
              let end = f.calendar.date(byAdding: .day, value: days, to: start) else { return "" }
        return f.string(from: end)
    }
}

struct Review: Equatable {
    let date: String
    let id: Int
    let level: Level
    let next: String
    var line: String { "| \(date) | \(id) | \(level.rawValue) | \(next) |" }
    init(_ id: Int, _ level: Level, on date: String, intervals: Intervals = Intervals()) {
        self.id = id
        self.level = level
        self.date = date
        next = Day.shift(date, intervals[level])
    }
    init(line: String) throws {
        let parts = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 4, let n = Int(parts[1]), let l = Level(rawValue: parts[2]),
              Day.shift(parts[0], 0) == parts[0], Day.shift(parts[3], 0) == parts[3]
            else { throw ProblemError("Cannot parse this review. The original file is intact.\n\(line)", "复习记录中有一行无法读取，已保留原文件。\n\(line)") }
        id = n; level = l; date = parts[0]; next = parts[3]
    }
}

struct ProgressBook {
    let notes: [Problem]
    let history: [Review]
    let latest: [Int:Review]
    let today: String
    init(notes: [Problem], history: [Review], today: String) {
        self.notes = notes.sorted { $0.id < $1.id }
        self.history = history
        self.today = today
        latest = Dictionary(history.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
    }
    var fresh: [Problem] { notes.filter { latest[$0.id] == nil } }
    var due: [Problem] {
        notes.filter { (latest[$0.id]?.next ?? "9999") <= today }.sorted {
            (latest[$0.id]!.next, $0.id) < (latest[$1.id]!.next, $1.id)
        }
    }
    var streak: Int {
        let dates = Set(history.map(\.date))
        var d = dates.contains(today) ? today : Day.shift(today, -1)
        var n = 0
        while !d.isEmpty && dates.contains(d) { n += 1; d = Day.shift(d, -1) }
        return n
    }
}

extension Problem {
    static let functions = [
        1: "twoSum(self, nums: list[int], target: int) -> list[int]",
        3: "lengthOfLongestSubstring(self, s: str) -> int",
        9: "isPalindrome(self, x: int) -> bool",
        15: "threeSum(self, nums: list[int]) -> list[list[int]]",
        20: "isValid(self, s: str) -> bool",
        26: "removeDuplicates(self, nums: list[int]) -> int",
        27: "removeElement(self, nums: list[int], val: int) -> int",
        42: "trap(self, height: int) -> int",
        53: "maxSubArray(self, nums: list[int]) -> int",
        56: "merge(self, intervals: list[list[int]]) -> list[list[int]]",
        88: "merge(self, nums1: list[int], m: int, nums2: list[int], n: int) -> None",
        121: "maxProfit(self, prices: list[int]) -> int",
        125: "isPalindrome(self, s: str) -> bool",
        153: "findMin(self, nums: list[int]) -> int",
        252: "canAttendMeetings(self, intervals: list[list[int]]) -> bool",
        253: "minMeetingRooms(self, intervals: list[list[int]]) -> int",
        283: "moveZeroes(self, nums: list[int]) -> None",
        523: "checkSubarraySum(self, nums: list[int], k: int) -> bool",
        560: "subarraySum(self, nums: list[int], k: int) -> int",
        704: "search(self, nums: list[int], target: int) -> int",
        777: "canTransform(self, start: str, end: str) -> bool",
        1101: "earliestAcq(self, logs: list[list[int]], n: int) -> int"
    ]
    var safeTitle: String {
        title.map { "\\`*_[]<>&|~$".contains($0) ? "\\" + String($0) : String($0) }.joined()
    }
    var action: String { "typetrack://review/\(id)" }
    var link: String {
        let path = relative.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "/-.")))!
        return "[\(id). \(safeTitle)](\(path))"
    }
    func markdown(_ date: String, settings: Preferences = Preferences(), statement: String? = nil) throws -> String {
        let name = String(decoding: try JSONEncoder().encode(title), as: UTF8.self)
        return """
        ---
        typetrack-id: \(id)
        slug: \(slug)
        title: \(name)
        difficulty: \(difficulty)
        tags: [\(tags.joined(separator: ", "))]
        created-date: \(date)
        ---

        \(try NoteTemplate.render(self, date: date, settings: settings, statement: statement))
        """
    }
    static func read(_ file: URL, topic: Int) throws -> Problem? {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let header = String(decoding: try handle.read(upToCount: 8192) ?? Data(), as: UTF8.self)
            .replacingOccurrences(of: "\r\n", with: "\n")
        guard header.hasPrefix("---\n"), let end = header.range(of: "\n---\n") else { return nil }
        var fields = [String:String]()
        for line in header[..<end.lowerBound].split(separator: "\n") {
            let pair = line.split(separator: ":", maxSplits: 1)
            if pair.count == 2 { fields[String(pair[0])] = pair[1].trimmingCharacters(in: .whitespaces) }
        }
        guard let token = fields["typetrack-id"] else { return nil }
        let error = ProblemError("Check the metadata and filename of \(file.lastPathComponent).", "请检查 \(file.lastPathComponent) 的开头信息和文件名。")
        guard let id = Int(token), let slug = fields["slug"], let title = fields["title"],
              let difficulty = fields["difficulty"] else { throw error }
        let tags = (fields["tags"] ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let name = (try? JSONDecoder().decode(String.self, from: Data(title.utf8))) ?? title
        let p = Problem(id: id, slug: slug, title: name, difficulty: difficulty, topic: topic, tags: tags)
        guard p.valid, p.file == file.lastPathComponent else { throw error }
        return p
    }
}

struct Notebook {
    let root: URL
    var settings = Preferences()
    private let fs = FileManager.default
    var hub: URL { root.appendingPathComponent("00 - LeetCode Hub.md") }
    var log: URL { root.appendingPathComponent("01 - Review Log.md") }
    static let logHeader = """
    # Review log

    <!-- TypeTrack v1 -->
    | Practice date | Problem ID | Mastery | Next review |
    | --- | ---: | --- | --- |

    """
    private func check(_ url: URL) throws {
        if (try? fs.destinationOfSymbolicLink(atPath: url.path)) != nil {
            throw ProblemError("Skipped symbolic link \(url.lastPathComponent).", "为保护文件，已跳过符号链接 \(url.lastPathComponent)。")
        }
    }
    private func logText() throws -> String {
        try check(log)
        guard fs.fileExists(atPath: log.path) else { return Self.logHeader }
        let text = try String(contentsOf: log, encoding: .utf8).replacingOccurrences(of: "\r\n", with: "\n")
        guard text.hasPrefix(Self.logHeader) else { throw ProblemError("Another file uses the review log name. No changes made.", "同名复习记录已存在，未覆盖。") }
        return text
    }
    func read(today: String = Day.today) throws -> ProgressBook {
        try check(root)
        var notes = [Problem]()
        var ids = Set<Int>()
        for i in Topic.names.indices {
            let folder = root.appendingPathComponent(Topic.folder(i), isDirectory: true)
            try check(folder)
            guard fs.fileExists(atPath: folder.path) else { continue }
            for file in try fs.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) {
                guard file.pathExtension == "md", file.lastPathComponent.first?.isNumber == true else { continue }
                try check(file)
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
                      let p = try Problem.read(file, topic: i) else { continue }
                guard ids.insert(p.id).inserted else { throw ProblemError("Two notes have problem ID \(p.id). Check for duplicate files.", "存在两份第 \(p.id) 题笔记，请先检查。") }
                notes.append(p)
            }
        }
        let rows = try logText().dropFirst(Self.logHeader.count).split(separator: "\n")
        let reviews = try rows.map { try Review(line: String($0)) }
        return ProgressBook(notes: notes, history: reviews, today: today)
    }
    func location(_ p: Problem) -> URL { root.appendingPathComponent(p.relative) }
    func create(_ p: Problem, today: String = Day.today, statement: String? = nil) throws {
        guard p.valid else { throw ProblemError("Invalid problem data.", "题目数据无效。") }
        let dest = location(p)
        try check(root)
        try check(dest.deletingLastPathComponent())
        try check(dest)
        try fs.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(p.markdown(today, settings: settings, statement: statement).utf8).write(to: dest, options: .withoutOverwriting)
    }
    func record(_ id: Int, _ level: Level, today: String = Day.today) throws -> ProgressBook {
        let book = try read(today: today)
        guard book.notes.contains(where: { $0.id == id }) else { throw ProblemError("Note \(id) was not found.", "找不到第 \(id) 题笔记。") }
        guard settings.intervals.valid else { throw ProblemError("Invalid review interval.", "复习间隔无效。") }
        let entry = Review(id, level, on: today, intervals: settings.intervals)
        if book.latest[id] != entry {
            let old = try logText()
            let text = old + (old.hasSuffix("\n") ? "" : "\n") + entry.line + "\n"
            try text.write(to: log, atomically: true, encoding: .utf8)
        }
        return try refresh(today: today)
    }
    @discardableResult func refresh(today: String = Day.today) throws -> ProgressBook {
        let book = try read(today: today)
        try check(hub)
        let markdown = book.dashboard(settings.language)
        if fs.fileExists(atPath: hub.path) {
            let old = try String(contentsOf: hub, encoding: .utf8)
            guard old.hasPrefix(ProgressBook.marker) || old.hasPrefix(ProgressBook.legacyMarker) else { throw ProblemError("Another file uses the dashboard name. Choose a dedicated folder.", "总览文件重名，未覆盖。请选择一个独立的笔记文件夹。") }
            if old == markdown { return book }
        }
        try fs.createDirectory(at: root, withIntermediateDirectories: true)
        try markdown.write(to: hub, atomically: true, encoding: .utf8)
        return book
    }
}
