import Foundation
import CryptoKit

enum Level: String, CaseIterable {
    case red, yellow, green
    var dot: String {
        switch self { case .red: return "🔴"; case .yellow: return "🟡"; case .green: return "🟢" }
    }
}
enum Day {
    static let format: DateFormatter = {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.calendar = Calendar(identifier: .gregorian)
        d.timeZone = .autoupdatingCurrent
        d.dateFormat = "yyyy-MM-dd"
        return d
    }()
    // Log scans validate calendar dates directly, without constructing two formatters per row.
    static func valid(_ value:String) -> Bool {
        let a = Array(value.utf8)
        guard a.count == 10, a[4] == 45, a[7] == 45 else { return false }
        var y = 0, m = 0, d = 0
        for i in a.indices where i != 4 && i != 7 {
            guard a[i] >= 48 && a[i] <= 57 else { return false }
            let n = Int(a[i])-48
            if i < 4 { y = y*10+n } else if i < 7 { m = m*10+n } else { d = d*10+n }
        }
        guard y > 0, (1...12).contains(m) else { return false }
        let leap = y%4 == 0 && (y%100 != 0 || y%400 == 0)
        return (1...[31,leap ? 29:28,31,30,31,30,31,31,30,31,30,31][m-1]).contains(d)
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
              n > 0, Day.valid(parts[0]), Day.valid(parts[3])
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
    var askURL: String { "typetrack://ask/\(id)" }
    var endURL: String { "typetrack://end/\(id)" }
    var action: String { "typetrack://review/\(id)" }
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

struct GradeResult {
    let book: ProgressBook
    let undo: Review?
    let hubWarning: String?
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
    func check(_ url: URL) throws {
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
        var issues = [String]()
        return try scan(today:today, partial:false, issues:&issues)
    }
    func browse(issues: inout [String]) throws -> ProgressBook {
        try scan(today:Day.today, partial:true, issues:&issues)
    }
    private func scan(today:String,partial:Bool,issues:inout [String]) throws -> ProgressBook {
        try check(root)
        var notes = [Problem]()
        var ids = Set<Int>()
        var ambiguous = Set<Int>()
        for i in Topic.names.indices {
            let folder = root.appendingPathComponent(Topic.folder(i), isDirectory:true)
            try check(folder)
            guard fs.fileExists(atPath:folder.path) else { continue }
            for file in try fs.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.isRegularFileKey]) {
                guard file.pathExtension == "md", file.lastPathComponent.first?.isNumber == true else { continue }
                do {
                    try check(file)
                    guard try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true,
                          let p = try Problem.read(file, topic:i) else { continue }
                    guard ids.insert(p.id).inserted else {
                        ambiguous.insert(p.id)
                        throw ProblemError("Duplicate problem #\(p.id).","第 \(p.id) 题存在重复文件。")
                    }
                    notes.append(p)
                } catch {
                    guard partial else { throw error }
                    issues.append(file.lastPathComponent + " · " + settings.language.message(error))
                }
            }
        }
        if !ambiguous.isEmpty { notes.removeAll { ambiguous.contains($0.id) } }
        var history = [Review]()
        do {
            let text = try logText()
            let rows = text.dropFirst(Self.logHeader.count).split(separator:"\n",omittingEmptySubsequences:false)
            let offset = Self.logHeader.filter(\.isNewline).count + 1
            for (i,row) in rows.enumerated() where !row.isEmpty {
                do { history.append(try Review(line:String(row))) }
                catch {
                    let detail = ProblemError("Review log · invalid row \(i+offset)", "复习记录第 \(i+offset) 行无效")
                    guard partial else { throw detail }
                    issues.append(settings.language.message(detail))
                }
            }
        } catch {
            guard partial else { throw error }
            issues.append(settings.language.message(error))
        }
        return ProgressBook(notes:notes,history:history,today:today)
    }
    func location(_ p: Problem) -> URL { root.appendingPathComponent(p.relative) }
    /// Match only the specific action row emitted by older TypeTrack releases,
    /// directly after the title. Preserve everything else byte for byte.
    static func upgradedHeader(_ text: String, problem p: Problem) -> String {
        let eol = text.hasPrefix("---\r\n") ? "\r\n" : "\n"
        guard text.hasPrefix("---" + eol), let yaml = text.range(of:eol + "---" + eol),
              let line = text.range(of:"**", range:yaml.upperBound..<text.endIndex),
              text[yaml.upperBound..<line.lowerBound].trimmingCharacters(in:.whitespacesAndNewlines) == "# \(p.label)" ||
              text[yaml.upperBound..<line.lowerBound].trimmingCharacters(in:.whitespacesAndNewlines) == "# \(p.id). \(p.safeTitle)" else { return text }
        let end = text[line.lowerBound...].firstIndex(where:\.isNewline) ?? text.endIndex
        let components = text[line.lowerBound..<end].components(separatedBy:"·").map { $0.trimmingCharacters(in:.whitespaces) }
        guard components.count >= 4,
              Language.allCases.contains(where: { components[0] == "**\($0.difficulty(p.difficulty))**" }),
              components[1] == "[LeetCode](\(p.url))" else { return text }
        let allowed = ["[Ask AI](\(p.askURL))","[问 AI](\(p.askURL))","[End session](\(p.endURL))","[结束练习](\(p.endURL))",
                       "[Log practice](\(p.action))","[记录练习](\(p.action))","[Dashboard](../00%20-%20LeetCode%20Hub.md)",
                       "[返回总览](../00%20-%20LeetCode%20Hub.md)"]
        guard components.dropFirst(2).allSatisfy(allowed.contains) else { return text }
        return text.replacingCharacters(in:line.lowerBound..<end,with:components[0])
    }

    func prepareForPractice(_ p: Problem) throws {
        let file = location(p)
        let original = try savedNote(p)
        let cleaned = Self.upgradedHeader(original, problem:p)
        guard cleaned != original else { return }
        guard try Data(contentsOf:file) == Data(original.utf8) else {
            throw ProblemError("Note changed. Try opening it again.", "笔记刚刚有修改，请重新打开。")
        }
        try Data(cleaned.utf8).write(to:file, options:.atomic)
    }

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
        try grade(id,level,today:today).book
    }
    func grade(_ id:Int,_ level:Level,today:String = Day.today, undo:Review? = nil) throws -> GradeResult {
        let old = try logText()
        let book = try read(today:today)
        guard book.notes.contains(where: { $0.id == id }) else { throw ProblemError("Note \(id) was not found.", "找不到第 \(id) 题笔记。") }
        guard settings.intervals.valid, Day.valid(today) else { throw ProblemError("Invalid date or interval.", "复习日期或间隔无效。") }
        let entry = Review(id,level,on:today,intervals:settings.intervals)
        let changed = ProblemError("Review log changed. Reload and try again.", "复习日志已变化，请重新载入。")
        var history = book.history
        var text = old
        var reversible: Review?
        if let undo {
            let suffix = undo.line + "\n"
            guard undo.id == id, history.last == undo, old.hasSuffix(suffix) else { throw changed }
            text.removeLast(suffix.count)
            history.removeLast()
        } else if book.latest[id] != entry {
            text += (old.hasSuffix("\n") ? "" : "\n") + entry.line + "\n"
            history.append(entry)
            reversible = entry
        }
        guard try logText() == old else { throw changed }
        if text != old { try text.write(to:log,atomically:true,encoding:.utf8) }
        let result = ProgressBook(notes:book.notes,history:history,today:today)
        do { try writeHub(result) }
        catch { return GradeResult(book:result,undo:reversible,hubWarning:settings.language.message(error)) }
        return GradeResult(book:result,undo:reversible,hubWarning:nil)
    }
    @discardableResult func refresh(today: String = Day.today) throws -> ProgressBook {
        let book = try read(today:today)
        try writeHub(book)
        return book
    }
    private func writeHub(_ book:ProgressBook) throws {
        try check(hub)
        let rendered = book.dashboard(settings.language)
        let stamp = "\n<!-- TypeTrack content "
        func digest(_ value: String) -> String {
            SHA256.hash(data:Data(value.utf8)).map { String(format:"%02x",$0) }.joined()
        }
        let markdown = rendered + stamp + digest(rendered) + " -->\n"
        if fs.fileExists(atPath: hub.path) {
            let old = try String(contentsOf: hub, encoding: .utf8)
            guard old.hasPrefix(ProgressBook.marker) || old.hasPrefix(ProgressBook.legacyMarker) else { throw ProblemError("Another file uses the dashboard name. Choose a dedicated folder.", "总览文件重名，未覆盖。请选择一个独立的笔记文件夹。") }
            if old == markdown { return }
            let changed: Bool
            if let border = old.range(of:stamp,options:.backwards) {
                changed = String(old[border.upperBound...]) != digest(String(old[..<border.lowerBound])) + " -->\n"
            } else {
                // Keep one pre-upgrade copy in case someone edited a v1/v2 generated document.
                changed = true
            }
            if changed {
                let dir = root.appendingPathComponent(".typetrack")
                try check(dir)
                let copies = dir.appendingPathComponent("recovery")
                try check(copies)
                try fs.createDirectory(at:copies,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                let file = copies.appendingPathComponent("Hub-\(UUID().uuidString).md")
                try Data(old.utf8).write(to:file,options:.withoutOverwriting)
            }
            guard try String(contentsOf:hub,encoding:.utf8) == old else {
                throw ProblemError("Overview changed during refresh.", "刷新时总览已被修改。")
            }
        }
        try fs.createDirectory(at: root, withIntermediateDirectories: true)
        try markdown.write(to: hub, atomically: true, encoding: .utf8)
    }
}
