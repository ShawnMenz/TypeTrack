import Foundation

@main struct Checks {
    static func main() async throws {
        let args = CommandLine.arguments
        let fs = FileManager.default
        let root = URL(fileURLWithPath: args[2]).appendingPathComponent(UUID().uuidString)
        let store = Notebook(root: root)
        let catalog = try Catalog(URL(fileURLWithPath: args[1]))
        let day = "2026-12-30"
        var count = 0
        func verify(_ ok: @autoclosure () throws -> Bool, _ name: String) throws {
            if try !ok() { fatalError(name) }
            count += 1
        }
        func rejects(_ name: String, _ body: () throws -> Void) {
            do { try body(); fatalError(name) } catch { count += 1 }
        }
        defer { try? fs.removeItem(at: root) }
        try verify(catalog.entries.count == 174, "catalog size")
        try verify(Set(catalog.entries.map(\.id)).count == 174 && Set(catalog.entries.map(\.slug)).count == 174, "catalog unique")
        for p in catalog.entries {
            try verify(try Problem.key(p.url + "description/?source=foo") == p.slug, "valid problem URL")
        }
        try verify(try Problem.key(" #0283 ") == "283", "normalize id")
        try verify(try Problem.key("3Sum") == "3sum", "case")
        try verify(try Problem.key("Move Zeroes") == "move-zeroes", "title")
        try verify(Problem.inputs("283, 42 1\nmove-zeroes；3sum，\n").count == 5, "batch")
        rejects("invalid id") { _ = try Problem.key("0") }
        rejects("off-site") { _ = try Problem.key("https://leetcode.com.example.net/problems/abc/") }
        rejects("path") { _ = try Problem.key("../notes") }
        try verify(Route(URL(string:"typetrack://review/283")!) == .review(283), "route")
        try verify(Route(URL(string:"typetrack://review/283?score=green")!) == nil, "no automatic ratings")
        try verify(Route(URL(string:"typetrack://hub")!) == .hub, "hub")
        try verify(Route(URL(string:"typetrack://add")!) == .add, "add")
        let json = #"{"questionFrontendId":"1011","title":"Capacity To Ship Packages Within D Days","titleSlug":"capacity-to-ship-packages-within-d-days","difficulty":"Medium","topicTags":[{"slug":"array"},{"slug":"binary-search"}]}"#
        let hit = Data("{\"data\":{\"question\":\(json)}}".utf8)
        let hits = Data("{\"data\":{\"questionList\":{\"data\":[\(json)]}}}".utf8)
        try verify(try LeetCode.decode(hit, key: "capacity-to-ship-packages-within-d-days").topic == 13, "tag mapping")
        try verify(try LeetCode.decode(hits, key:"1011").id == 1011, "id match")
        rejects("substring mismatch") { _ = try LeetCode.decode(hits, key: "101") }
        try verify(try LeetCode.request("1").httpMethod == "POST", "api request")
        try verify(Day.shift("2028-02-28", 1) == "2028-02-29", "leap day")
        try verify(Day.shift("2026-03-08", 1) == "2026-03-09", "DST start")
        try verify(Day.shift("2026-11-01", 1) == "2026-11-02", "DST end")
        try verify(try store.refresh(today: day).notes.isEmpty, "empty")
        let p = catalog.lookup("283")!
        for key in ["283", "1", "253", "1101", "121", "777"] {
            try store.create(catalog.lookup(key)!, today: day)
        }
        let note = store.location(p)
        var original = try String(contentsOf: note, encoding: .utf8)
        try verify(original.contains("def moveZeroes") && original.contains("typetrack://review/283"), "python and links")
        original += "\n保留我的题解 💡\r\n"
        try original.write(to: note, atomically: true, encoding: .utf8)
        rejects("no overwrite") { try store.create(p, today: day) }
        var book = try store.refresh(today: day)
        try verify(book.notes.count == 6 && book.fresh.count == 6 && book.due.isEmpty, "fresh ≠ practiced")
        book = try store.record(283, .yellow, today: day)
        try verify(book.latest[283]?.next == "2027-01-02", "yellow")
        book = try store.record(283, .yellow, today: day)
        try verify(book.history.count == 1, "duplicate click")
        book = try store.record(283, .red, today: day)
        try verify(book.latest[283]?.next == "2026-12-31" && book.fresh.count == 5, "same-day change")
        book = try store.record(253, .green, today: day)
        try verify(book.latest[253]?.next == "2027-01-06", "green")
        book = try store.refresh(today: "2027-01-06")
        try verify(book.due.map(\.id) == [283,253], "oldest first and inclusive")
        try verify(book.dashboard().contains("02%20-%20Two%20Pointers/0283-move-zeroes.md"), "relative links")
        try verify(try String(contentsOf: note, encoding: .utf8) == original, "never rewrite notes")
        try verify(book.streak == 0, "no day credit for imports")
        book = try store.record(283, .green, today: "2027-01-06")
        book = try store.record(283, .green, today: "2027-01-07")
        try verify(book.streak == 2 && book.due.count == 1, "daily streak")
        rejects("untracked id") { _ = try store.record(12, .green, today: day) }
        try "My original hub".write(to: store.hub, atomically: true, encoding: .utf8)
        rejects("hub collision") { _ = try store.refresh() }
        try verify(try String(contentsOf: store.hub, encoding: .utf8) == "My original hub", "hub preserved")
        try "broken".write(to: store.log, atomically: true, encoding: .utf8)
        rejects("bad log") { _ = try store.read() }
        let alias = root.appendingPathComponent(Topic.folder(9))
        try fs.createSymbolicLink(at: alias, withDestinationURL: root)
        rejects("symlink") { try store.create(catalog.lookup("101")!) }
        try fs.removeItem(at: alias)
        try fs.removeItem(at: store.log)
        try fs.removeItem(at: store.hub)
        for row in catalog.entries where !fs.fileExists(atPath: store.location(row).path) {
            try store.create(row, today: day)
        }
        let all = try store.refresh(today: day)
        try verify(all.notes == catalog.entries.sorted { $0.id < $1.id }, "full round trip")
        let small = Notebook(root: root.appendingPathComponent("Batch"))
        var result = try await small.runBatch("283 1, move-zeroes\nhttps://leetcode.com/problems/two-sum/description/\n99998\n../file",
                                             catalog: catalog, online: false)
        try verify(result.created == 2 && result.reused == 2 && result.errors.count == 2, "mixed import")
        try verify(try small.read().notes.count == 2, "preserve partial batch")
        result = try await small.runBatch("1011", catalog: catalog, online: true, fetch: { key in
            try LeetCode.decode(hits, key:key)
        })
        try verify(result.created == 1 && result.selected?.topic == 13, "network stub")
        result = try await small.runBatch("1011", catalog: catalog, online: false)
        try verify(result.reused == 1 && result.errors.isEmpty, "reopen remote note offline")
        result = try await small.runBatch("8010,8011,42", catalog: catalog, online: true, fetch: { _ in
            throw URLError(.notConnectedToInternet)
        })
        try verify(result.errors.count == 2 && result.created == 1, "offline fallback")
        let suite = "test.typetrack.\(UUID().uuidString)"
        let prefsStore = UserDefaults(suiteName: suite)!
        defer { prefsStore.removePersistentDomain(forName: suite) }
        prefsStore.set(false, forKey: "online")
        try verify(!Preferences.load(prefsStore).online, "v1 offline setting")
        var prefs = Preferences(language: .en)
        try verify(!prefs.includeStatement, "no requests for statements by default")
        try verify(prefs.template(.en).contains("## Key idea") && prefs.template(.zh).contains("## 解题思路"), "two defaults")
        prefs.noteLanguage = .zh
        let zh = try p.markdown(day, settings: prefs)
        try verify(zh.contains("记录练习") && zh.contains("简单") && !zh.contains("题目描述"), "independent note language")
        try verify(all.dashboard(.en).contains("Due today") && all.dashboard(.zh).contains("今日复习"), "two dashboards")
        try verify(!all.dashboard(.en).contains("未练"), "no Chinese labels on English dashboard")
        try verify(prefs.language.topic(2) == "Two Pointers" && Language.zh.topic(2) == "双指针", "localized topic")
        prefs.intervals = Intervals(red: 2, yellow: 5, green: 14)
        prefs.setTemplate("# {{title}}\n我的思路\n{{python}}\n{{date}}", for: .zh)
        try prefs.save(prefsStore)
        try verify(Preferences.load(prefsStore) == prefs, "settings persist")
        try verify(prefs.template(.en) == NoteTemplate.standard(.en), "independent custom templates")
        for bad in [-1, 0, 3651] {
            var invalid = prefs
            invalid.intervals.yellow = bad
            rejects("interval bounds") { try invalid.save(prefsStore) }
        }
        rejects("empty template") { try NoteTemplate.validate("  \n ") }
        rejects("unknown variable") { try NoteTemplate.validate("{{mistake}}") }
        try verify(Preferences.load(prefsStore) == prefs, "invalid changes are not saved")
        let oldFolder = root.appendingPathComponent("Upgrade")
        let oldStore = Notebook(root: oldFolder)
        try oldStore.create(p, today: day)
        let userNote = try Data(contentsOf: oldStore.location(p))
        _ = try oldStore.record(p.id, .green, today: day)
        try ProgressBook.legacyMarker.write(to: oldStore.hub, atomically: true, encoding: .utf8)
        let newStore = Notebook(root: oldFolder, settings: prefs)
        let imported = try newStore.refresh(today: day)
        try verify(imported.latest[p.id]?.next == "2027-01-06", "retain previous due dates")
        for (rating, date) in [(Level.red,"2027-01-02"),(.yellow,"2027-01-05"),(.green,"2027-01-14")] {
            let graded = try newStore.record(p.id, rating, today: "2026-12-31")
            try verify(graded.latest[p.id]?.next == date, "custom interval \(rating)")
        }
        try verify(try Data(contentsOf: oldStore.location(p)) == userNote, "preserve previous notes")
        let enReq = try Statement.request(p, language: .en)
        let cnReq = try Statement.request(p, language: .zh)
        try verify(enReq.url?.host == "leetcode.com" && cnReq.url?.host == "leetcode.cn", "statement hosts")
        try verify(String(decoding: cnReq.httpBody!, as: UTF8.self).contains("translatedContent"), "Chinese field")
        let inputHTML = """
        <p onclick="bad()">Example <code>2 &lt; 3</code></p><pre>A
        B</pre><img src="https://assets.leetcode.com/test.png" onerror="x">
        <script>alert(1)</script><img src="file:///private/key"><a href="javascript:bad()">next</a>
        """
        let clean = Statement.sanitize(inputHTML)!
        try verify(clean.contains("<pre>A&#10;B</pre>") && clean.contains("2 &lt; 3"), "code and layout")
        try verify(clean.contains("assets.leetcode.com") && !clean.contains("onerror"), "image allow list")
        try verify(!clean.contains("script") && !clean.contains("file:") && !clean.contains("onclick"), "strip unsafe tags")
        let fixture = Data(#"{"data":{"question":{"titleSlug":"move-zeroes","translatedContent":"<p>样例</p>"}}}"#.utf8)
        try verify(try Statement.decode(fixture, slug:p.slug, language:.zh)?.contains("样例") == true, "translated statement")
        try verify(try Statement.decode(fixture, slug:"missing", language:.zh) == nil, "reject wrong slug")
        prefs.includeStatement = true
        let textStore = Notebook(root: root.appendingPathComponent("Text"), settings: prefs)
        var requests = 0
        result = try await textStore.runBatch("283, move-zeroes, 1", catalog: catalog, online: true, getText: { item, language in
            requests += 1
            guard language == .zh && item.id == 283 else { throw URLError(.timedOut) }
            return "<div>样例 {{id}}</div>"
        })
        try verify(requests == 2 && result.reused == 1 && result.created == 2 && result.missingText == [1], "network opt-in, dedup and fallback")
        let content = try String(contentsOf: textStore.location(p), encoding: .utf8)
        try verify(content.contains("样例 {{id}}") && content.contains("# Move Zeroes") && content.contains("我的思路"), "template, auto statement and single-pass interpolation")
        try verify(content.contains(p.action) && content.contains("返回总览"), "preserve action links")
        let fallback = try String(contentsOf: textStore.location(catalog.lookup("1")!), encoding: .utf8)
        try verify(fallback.contains("查看原题") && fallback.contains("two-sum"), "statement error keeps link")
        prefs.online = false
        let off = Notebook(root: root.appendingPathComponent("NoNetwork"), settings: prefs)
        _ = try await off.runBatch("283", catalog: catalog, online: false, getText: { _, _ in fatalError("Unexpected network") })
        try verify(try !String(contentsOf: off.location(p), encoding: .utf8).contains("题目描述"), "offline hides statement")
        prefs.setTemplate(NoteTemplate.standard(.zh), for: .zh)
        try verify(prefs.chinese == nil, "restore built-in template")
        print("PASS · \(count) checks · \(all.notes.count) notes")
        if args.count > 3 {
            let preview = Notebook(root: URL(fileURLWithPath: args[3]))
            let now = Day.today
            for key in ["283","253","1101","121","777","153"] {
                try preview.create(catalog.lookup(key)!, today: Day.shift(now, -4))
            }
            _ = try preview.record(777, .yellow, today: Day.shift(now, -4))
            _ = try preview.record(121, .green, today: Day.shift(now, -2))
            _ = try preview.record(253, .red, today: Day.shift(now, -1))
            _ = try preview.record(1101, .yellow, today: now)
            try preview.refresh(today: now)
            print("Preview in \(preview.root.path)")
        }
    }
}
