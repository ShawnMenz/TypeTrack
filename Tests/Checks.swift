import AppKit

@main struct Checks {
    @MainActor static func main() async throws {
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
        try verify(original.contains("def moveZeroes") && original.contains("**Easy**") && original.contains("`two-pointers`") && !original.contains("]("), "python, difficulty and tags only")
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
        try verify(book.dashboard().contains("283. Move Zeroes") && !book.dashboard().contains("]("), "plain dashboard")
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
        try verify(!zh.contains("](") && zh.contains("简单") && !zh.contains("题目描述"), "independent note language")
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
        try verify(!content.contains(p.action) && !content.contains("返回总览"), "no generated links")
        let fallback = try String(contentsOf: textStore.location(catalog.lookup("1")!), encoding: .utf8)
        try verify(fallback.contains("暂时无法获取题面") && !fallback.contains("]("), "statement error without links")
        prefs.online = false
        let off = Notebook(root: root.appendingPathComponent("NoNetwork"), settings: prefs)
        _ = try await off.runBatch("283", catalog: catalog, online: false, getText: { _, _ in fatalError("Unexpected network") })
        try verify(try !String(contentsOf: off.location(p), encoding: .utf8).contains("题目描述"), "offline hides statement")
        prefs.setTemplate(NoteTemplate.standard(.zh), for: .zh)
        try verify(prefs.chinese == nil, "restore built-in template")
        // 0.3 upgrade, routing, shortcuts and session queue.
        let legacySettings = try JSONDecoder().decode(Preferences.self, from:
            Data(##"{"language":"zh","intervals":{"red":2,"yellow":4,"green":9},"online":false,"includeStatement":false,"english":"# My note"}"##.utf8))
        try verify(legacySettings.live.menuBar && legacySettings.live.shortcuts.count == 4, "legacy settings support shortcuts")
        try verify(legacySettings.english == "# My note" && legacySettings.intervals.green == 9, "legacy custom settings survive")
        var options = Companion()
        try options.validate()
        options.shortcuts[0] = "A"
        rejects("duplicate shortcut") { try options.validate() }
        options.shortcuts = ["","","R","N"]
        try options.validate()
        options.ai.language = .zh
        options.ai.keepHistory = false
        prefs.companion = options
        try prefs.save(prefsStore)
        try verify(Preferences.load(prefsStore).live == options, "AI settings persist without credentials")
        try verify(!String(decoding: prefsStore.data(forKey: Preferences.key)!, as: UTF8.self).lowercased().contains("apikey"), "no API key in preferences")
        try verify(Route(URL(string: p.askURL)!) == .ask(283) && Route(URL(string:p.endURL)!) == .end(283), "problem actions")
        for action in ["ask/283?prompt=test","ask/283#execute","ask/283/evil","ask/-1","ask/1/2","end/0","ask/10000000","ask/00283","send/283"] {
            try verify(Route(URL(string:"typetrack://" + action)!) == nil, "reject \(action)")
        }
        try verify(!content.contains(p.askURL) && !content.contains(p.endURL), "custom template does not acquire an end action")
        try verify(!all.dashboard(.en).contains(p.askURL) && !all.dashboard(.zh).contains("问 AI"), "no per-row AI links")
        try verify(!NoteTemplate.standard(.en).contains("end_url") && !NoteTemplate.standard(.zh).contains("end_url"), "no end links in new notes")
        let two = catalog.lookup("1")!
        let queue = ProgressBook(notes: [p, two], history: [Review(283, .red, on:"2026-12-20")], today:day)
        try verify(queue.nextProblem(after:nil) == p, "due first")
        try verify(queue.nextProblem(after:p.id) == two && queue.nextProblem(after:two.id) == p, "cycle study queue")
        try verify(ProgressBook(notes:[p], history:[], today:day).nextProblem(after:p.id) == nil, "never reopen same problem")

        let scratch = Notebook(root:root.appendingPathComponent("Tutor"))
        try scratch.create(p)
        try scratch.create(two)
        let turn = Exchange(mode:.debug, question:"Why?", answer:"A boundary.")
        let other = Exchange(mode:.hint, question:"Hint?", answer:"Use the previous value.")
        try verify(try scratch.history(p).isEmpty, "no prior chat")
        try scratch.writeHistory([turn], for:p)
        try scratch.writeHistory([other], for:two)
        try verify(try scratch.history(p) == [turn] && scratch.history(two) == [other], "persist isolated chats")
        try verify(try textStore.history(p).isEmpty, "separate roots")
        let file = scratch.root.appendingPathComponent(".typetrack/chats/283.json")
        let fileMode = try fs.attributesOfItem(atPath:file.path)[.posixPermissions] as? NSNumber
        try verify(fileMode?.intValue == 0o600, "owner-only permissions")
        try scratch.writeHistory([],for:p)
        try verify(try !fs.fileExists(atPath: file.path) && scratch.history(two) == [other], "clear one chat")
        let invalidChat = Data("unrelated file".utf8)
        try invalidChat.write(to:file)
        rejects("avoid clobbering bad chat") { try scratch.writeHistory([turn], for:p) }
        try verify(try Data(contentsOf:file) == invalidChat, "preserve bad file")
        let saved = try scratch.savedNote(p)
        try scratch.appendAnswer(turn.answer,for:p,expected:saved)
        let updated = try scratch.savedNote(p)
        try verify(updated.hasPrefix(saved) && updated.hasSuffix("A boundary.\n"), "append without rewriting")
        rejects("reject stale note") { try scratch.appendAnswer("lost edit",for:p,expected:saved) }
        try verify(try scratch.savedNote(p) == updated, "no stale write")
        let linkStore = Notebook(root:root.appendingPathComponent("Links"))
        try linkStore.create(p)
        try fs.createSymbolicLink(at:linkStore.root.appendingPathComponent(".typetrack"), withDestinationURL:scratch.root)
        rejects("chat directory link") { try linkStore.writeHistory([turn],for:p) }
        try fs.removeItem(at:linkStore.location(p))
        try fs.createSymbolicLink(at:linkStore.location(p),withDestinationURL:scratch.location(p))
        rejects("note link read") { _ = try linkStore.savedNote(p) }
        rejects("note link write") { try linkStore.appendAnswer("test",for:p,expected:updated) }

        var ai = TutorSettings()
        ai.language = .zh
        ai.instructions = "Explain the invariant."
        let input = TutorRequest(settings:ai,language:.en,problem:p,review:queue.latest[p.id],note:nil,
                                 history:[turn],mode:.hint,question:"Next?")
        let request = try input.makeRequest(key:"fixture-token")
        try verify(request.url?.absoluteString == "https://api.openai.com/v1/responses" && request.httpMethod == "POST","official Responses endpoint")
        try verify(request.value(forHTTPHeaderField:"Authorization") == "Bearer fixture-token","auth header")
        let payload = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
        let body = String(decoding:request.httpBody!,as:UTF8.self)
        try verify(!body.contains("fixture-token") && !body.contains("typetrack-id"), "excluded key & unchecked note")
        try verify(payload["stream"] as? Bool == true && payload["store"] as? Bool == false,"streaming, no stored response")
        let msgs = payload["input"] as! [[String:String]]
        try verify(msgs.map { $0["role"]! } == ["user","assistant","user"] && msgs[1]["content"] == turn.answer,"follow-up history")
        try verify(body.contains("简体中文") && body.contains("invariant") && body.contains("Never give") && body.contains("Python"), "mode and preferences")
        try verify(body.contains(p.title) && body.contains("Retry") && body.contains("Two Pointers"), "problem metadata and mastery")
        let included = TutorRequest(settings:ai,language:.en,problem:p,review:nil,note:updated,
                                    history:Array(repeating:turn,count:9),mode:.ask,question:"Explain.")
        let attached = try included.makeRequest(key:"fixture-token")
        let detail = try JSONSerialization.jsonObject(with:attached.httpBody!) as! [String:Any]
        let inputs = detail["input"] as! [[String:String]]
        try verify(inputs.count == 13 && inputs.last!["content"]!.contains(updated), "six exchanges and latest Markdown")
        let longText = TutorRequest.excerpt("first" + String(repeating:"x",count:50000) + "last")
        try verify(longText.count < 24100 && longText.hasPrefix("first") && longText.hasSuffix("last"), "bounded note")
        try verify(Set(TutorMode.allCases.map(\.task)).count == 9, "nine modes")
        for status in [400,401,403,404,429,500,302] { rejects("status \(status)") { try Responses.validate(status) } }
        for type in ["response.incomplete","response.failed","error"] {
            rejects(type) { _ = try Responses.event("data: {\"type\":\"\(type)\"}") }
        }
        rejects("malformed stream") { _ = try Responses.event("data: invalid") }
        try verify(try Responses.event("data: [DONE]") == .skip, "require completed event")
        try verify(try Responses.event(#"data: {"type":"response.refusal.delta","delta":"no"}"#) == .delta("no"), "refusal stream")
        var parts = [String]()
        let reply = try await Responses.stream(input,key:"fixture-complete",config:StreamFixture.configuration) { parts.append($0) }
        try verify(reply == "你好！" && parts.first == "你", "split UTF-8 and incremental UI")
        do {
            _ = try await Responses.stream(input,key:"fixture-cut",config:StreamFixture.configuration) { _ in }
            fatalError("accepted incomplete stream")
        } catch { try verify(error is ProblemError,"missing completion fails") }
        let cancelled = Task {
            try await Responses.stream(input,key:"fixture-cancel",config:StreamFixture.configuration) { _ in }
        }
        cancelled.cancel()
        do { _ = try await cancelled.value; fatalError("ignored cancellation") }
        catch { try verify(error is CancellationError || (error as? URLError)?.code == .cancelled, "cancel streaming") }
        let modelsRequest = AvailableModels.request(key:"fixture-only")
        try verify(modelsRequest.url?.absoluteString == "https://api.openai.com/v1/models" && modelsRequest.httpMethod == "GET" && modelsRequest.httpBody == nil, "model listing sends no prompt")
        let models = try await AvailableModels.fetch(key:"fixture-only", config:StreamFixture.configuration)
        try verify(models.count == 4 && models.primary.first == "gpt-5.4-mini", "pagination, order, dedup and shutdown handling")
        try verify(models.primary.contains("o4-mini") && models.primary.contains("ft:gpt-4o-mini:abc&+test"), "include reasoning and fine-tuned models")
        try verify(models.versions == ["gpt-5.4-mini-2026-03-17"], "dated models in own section")
        for id in ["gpt-image-1","gpt-4o-audio-preview","gpt-4o-mini-tts","gpt-4o-transcribe","gpt-realtime",
                   "gpt-4o-realtime-preview","whisper-1","text-embedding-3-large","omni-moderation-latest",
                   "dall-e-3","sora-2","ft:gpt-image-1:abc","gpt-5-search-api","o3-deep-research",
                   "gpt-3.5-turbo-instruct","gpt-4-vision-preview","gpt-5.4-video","legacy","gpt-4o mini"] {
            try verify(!TutorSettings.validModel(id), "exclude non-chat ID " + id)
        }
        for id in ["gpt-4o","gpt-4.1-mini","gpt-5.4-mini","o3","o4-mini","chatgpt-4o-latest","ft:gpt-4o-mini:org:audio-test:abc"] {
            try verify(TutorSettings.validModel(id), "include chat ID " + id)
        }
        do {
            _ = try await AvailableModels.fetch(key:"fixture-denied",config:StreamFixture.configuration)
            fatalError("expected restricted key")
        } catch { try verify(Language.zh.message(error).contains("手动"), "manual model fallback") }

        let url = store.location(p)
        var handoff = EditorSession(pid: 10, file: url, previous: [7])
        let otherWindow = EditorWindow(id: 7), target = EditorWindow(id: 12)
        try verify(!handoff.matchesQuit("com.apple.TextEdit",pid:10) && !handoff.matchesQuit(EditorWindow.bundle,pid:11), "ignore unrelated quits")
        try verify(handoff.matchesQuit(EditorWindow.bundle,pid:10), "track specific Typora process")
        try verify(!handoff.closed(in: []) && !handoff.closed(in:[otherWindow]) && handoff.target == nil, "wait for open")
        try verify(!handoff.closed(in:[otherWindow,target]) && handoff.target == 12, "bind new untitled window")
        try verify(!handoff.closed(in:[target]), "closing other window keeps session")
        try verify(!handoff.closed(in:[EditorWindow(id:12,visible:false)]), "minimizing keeps session")
        try verify(!handoff.closed(in:[otherWindow]) && !handoff.closed(in:[target]), "debounce a missing sample")
        try verify(!handoff.closed(in:[]) && !handoff.closed(in:nil), "unavailable window list is not closure")
        try verify(!handoff.closed(in:[otherWindow]) && handoff.closed(in:[otherWindow]), "closing target ends session despite remaining windows")
        var existing = EditorSession(pid:10,file:url,previous:[7,12])
        try verify(!existing.closed(in:[otherWindow,EditorWindow(id:12,title:url.lastPathComponent)]) && existing.target == 12, "match existing document before using order")
        var reused = EditorSession(pid:10,file:url,previous:[7,12])
        for _ in 0..<5 { _ = reused.closed(in:[otherWindow,target],front:{12}) }
        try verify(reused.target == 12, "reuse front window without window titles")
        var retained = EditorSession(pid:10,file:url,previous:[7])
        let strip = EditorWindow(id:20,documentSize:false)
        let offscreen = EditorWindow(id:12,visible:false)
        try verify(!retained.closed(in:[strip,target,otherWindow]) && retained.target == 12, "ignore Typora auxiliary panels")
        for _ in 0..<4 {
            try verify(!retained.closed(in:[strip,offscreen]), "hidden target alone is inconclusive")
            try verify(!retained.closed(in:[offscreen,otherWindow],hidden:true), "whole app hidden")
        }
        try verify(!retained.closed(in:[target,otherWindow]) && !retained.closed(in:[otherWindow,offscreen]), "wait for visibility change to settle")
        try verify(!retained.closed(in:[target,otherWindow]), "briefly offscreen is not closed")
        try verify(!retained.closed(in:[offscreen,otherWindow]) && !retained.closed(in:[offscreen,otherWindow])
                   && !retained.closed(in:[offscreen,otherWindow]) && retained.uncertain, "invisible target with sibling is ambiguous")
        var staged = EditorSession(pid:1,file:url,previous:[otherWindow.id])
        try verify(!staged.closed(in:[target,otherWindow],stageManager:true), "bind document in Stage Manager")
        for _ in 0..<8 {
            try verify(!staged.closed(in:[offscreen,otherWindow],stageManager:true), "switching stages never counts as closing")
        }
        try verify(!staged.closed(in:[otherWindow],stageManager:true) && staged.closed(in:[otherWindow],stageManager:true), "confirmed window removal in another stage")
        var desktop = Companion()
        let oldDesktop = String(decoding:try JSONEncoder().encode(desktop), as:UTF8.self)
        let previousDesktop = "{\"background\":false,\"reopen\":false," + oldDesktop.dropFirst()
        try verify(try JSONDecoder().decode(Companion.self,from:Data(previousDesktop.utf8)) == desktop, "ignore retired stay-open switches")
        try verify(HotKeys.codes.count == 27 && Set(HotKeys.codes.values).count == 27, "distinct physical keys")
        try verify(desktop.shortcuts.compactMap { HotKeys.codes[$0] } == [49,0,15,45], "Space, A, R, N hardware key codes")
        try verify((0..<4).map { HotKeys.equivalent(desktop,$0) } == [" ","a","r","n"], "foreground shortcuts match")
        try verify(HotKeys.flags("⌃⌥").contains(.control) && HotKeys.flags("⇧⌥").contains(.shift), "modifier alternatives")
        try verify(Set(["⌥","⌃⌥","⇧⌥"].map(HotKeys.carbonFlags)).count == 3, "global modifier alternatives")
        for (idx, code) in [49, 0, 15, 45].enumerated() {
            try verify(HotKeys.localAction(keyCode: UInt16(code), flags: .option, options: desktop) == idx, "route matching foreground key")
        }
        try verify(HotKeys.localAction(keyCode:0,flags:[],options:desktop) == nil, "regular text unaffected")
        try verify(HotKeys.localAction(keyCode:0,flags:[.option,.command],options:desktop) == nil, "don't steal other modifiers")
        try verify(HotKeys.localAction(keyCode:5,flags:.option,options:desktop) == nil, "other option characters unaffected")
        desktop.shortcuts[1] = ""
        try verify(HotKeys.localAction(keyCode:0,flags:.option,options:desktop) == nil, "disabled keys stay disabled")
        desktop.menuBar = false
        desktop.hideDock = true
        try verify(desktop.showStatusItem, "cannot hide dock and menu together")
        desktop.hideDock = false
        try verify(!desktop.showStatusItem && desktop.shortcuts[0] == "Space", "shortcuts independent of menu bar visibility")

        for frame in [CGRect(x:0,y:0,width:1280,height:690), CGRect(x:-1440,y:62,width:1440,height:835),
                      CGRect(x:111,y:-1200,width:1920,height:1040), CGRect(x:0,y:1120,width:3440,height:1360)] {
            let visibleStage = StageManagerState(enabled:true,autoHide:false)
            let hiddenStage = StageManagerState(enabled:true,autoHide:true)
            let usable = visibleStage.workArea(screen:frame,visible:frame)
            try verify(StageManagerState.off.workArea(screen:frame,visible:frame) == frame && hiddenStage.workArea(screen:frame,visible:frame) == frame, "no phantom margin")
            try verify(usable.minX > frame.minX && usable.maxX == frame.maxX && frame.contains(usable), "preserve Stage Manager strip")
            let dock = CGRect(x:frame.minX+56,y:frame.minY,width:frame.width-56,height:frame.height)
            let flipped = visibleStage.workArea(screen:frame,visible:dock)
            try verify(flipped.minX == dock.minX && flipped.maxX < dock.maxX, "dock on left")
            let grouped = PracticeLayout(visibleFrame:usable,chatting:true)
            let frames = [grouped.controls,grouped.note,grouped.browser] + (grouped.sharesNote ? [] : [grouped.chat!])
            try verify(frames.enumerated().allSatisfy { idx, rect in
                usable.contains(rect) && frames.prefix(idx).allSatisfy { !$0.intersects(rect) }
            }, "stage widgets fit without covering each other")
            let regular = PracticeLayout(visibleFrame:frame,chatting:false)
            let active = PracticeLayout(visibleFrame:frame,chatting:true)
            try verify(regular.browser == active.browser && regular.controls == active.controls, "AI keeps browser and controls stable")
            try verify(regular.chat == nil && regular.note.width > frame.width * 0.37 && regular.browser.width > frame.width * 0.57, "40/60 split")
            let boxes = [active.browser,active.note,active.controls] + (active.sharesNote ? [] : [active.chat!])
            for (i,box) in boxes.enumerated() {
                try verify(frame.contains(box) && !boxes.prefix(i).contains(where: { $0.intersects(box) }), "chat layout fully visible and disjoint")
                let coords = PracticeLayout.topLeft(box,primaryTop:900)
                try verify(coords.origin == CGPoint(x:box.minX,y:900-box.maxY) && box.size == coords.size, "external monitor conversion")
            }
        }
        try verify(NoteAccess.matches(note.absoluteString,file:note) && NoteAccess.matches(note.path,file:note), "encoded and literal note paths")
        try verify(!NoteAccess.matches("https://example.org/"+p.file,file:note) && !NoteAccess.matches("/other/"+p.file,file:note), "never close by title")
        let chrome = BrowserTarget(browser:.chrome,slug:p.slug,ids:["42","131"])
        let safari = BrowserTarget(browser:.safari,slug:p.slug,ids:["65"])
        try verify(chrome?.script().contains("131") == true && chrome?.script().contains(p.url) == true, "Chrome ID and URL checks")
        try verify(safari?.script().contains("count of tabs") == true && safari?.script().contains("close targetTab") == true, "Safari single-tab guard")
        try verify(safari?.script(moveTo:.zero).contains("close") == false, "arranging never closes")
        try verify(BrowserTarget(browser:.chrome,slug:p.slug,ids:["42"]) == nil && BrowserTarget(browser:.safari,slug:"slug\n",ids:["42"]) == nil, "reject ambiguous targets")
        if ProcessInfo.processInfo.environment["TYPETRACK_SCRIPT_TESTS"] == "1" {
            for item in [chrome!,safari!] {
                for source in [BrowserTarget.open(item.browser,problem:p,frame:.zero)!,item.script(),item.script(moveTo:.zero),item.script(moveTo:.zero,focus:true)] {
                    var err: NSDictionary?
                    // Parse against the installed dictionary, never execute the scripts.
                    let name = item.browser == .chrome ? "Google Chrome" : "Safari"
                    let path = "/Applications/\(name).app"
                    // A headless test runner cannot resolve Launch Services bundle IDs.
                    let code = source.replacingOccurrences(of:"application id \"\(item.browser.rawValue)\"",with:"application \"\(path)\"")
                    guard NSAppleScript(source:code)?.compileAndReturnError(&err) == true else {
                        fatalError("Browser dictionary: \(item.browser) \(err?.description ?? "missing script")")
                    }
                    count += 1
                }
            }
        }
        let student = "\n[my source](https://example.org)\n```python\nprint(1)\n```\n"
        let actions = " · [LeetCode](\(p.url)) · [Ask AI](\(p.askURL)) · [Log practice](\(p.action)) · [Dashboard](../00%20-%20LeetCode%20Hub.md)"
        let old = original.replacingOccurrences(of:"**Easy**", with:"**Easy**"+actions) + student
        try verify(Notebook.upgradedHeader(old,problem:p) == original + student, "clean only generated links")
        let windowsHeader = old.replacingOccurrences(of:"\n",with:"\r\n")
        try verify(Notebook.upgradedHeader(windowsHeader,problem:p) == (original+student).replacingOccurrences(of:"\n",with:"\r\n"),"CRLF preserved")
        let edited = old.replacingOccurrences(of:"[Dashboard]",with:"[My plan]")
        try verify(Notebook.upgradedHeader(edited,problem:p) == edited, "preserve ambiguous edits")
        try verify(NoteTemplate.removingTemplateLinks("**{{difficulty}}** · [LeetCode]({{url}}) · [Log]({{review_url}})") == "**{{difficulty}}**", "old action fields retire cleanly")
        let sanitized = Statement.sanitize("<p><a href=\"https://leetcode.com/problems/two-sum/\">Two Sum</a></p>")
        try verify(sanitized?.contains("Two Sum") == true && sanitized?.contains("href") == false, "statement strips hyperlinks")

        let practiceStore = Notebook(root:root.appendingPathComponent("Workspace"))
        try practiceStore.create(p)
        try old.write(to:practiceStore.location(p),atomically:true,encoding:.utf8)
        try practiceStore.prepareForPractice(p)
        try practiceStore.prepareForPractice(p)
        try verify(try Data(contentsOf:practiceStore.location(p)) == Data((original+student).utf8), "opening twice preserves learner notes byte for byte")
        let practice = Model()
        practice.settings = Preferences()
        practice.folder = practiceStore.root
        practice.active = p
        practice.grade(.yellow,problem:p)
        while practice.saving { try await Task.sleep(nanoseconds:1_000_000) }
        try verify(practice.active == p && practice.book.latest[p.id]?.level == .yellow, "rate without leaving workspace")
        practice.grade(.yellow,problem:p)
        while practice.saving { try await Task.sleep(nanoseconds:1_000_000) }
        practice.dashboard()
        try verify(practice.showingDashboard && practice.book.history.count == 1 && practice.active == p, "native overview refreshes saved history without opening another note")
        practice.showingDashboard = false
        practice.receive(.end(p.id))
        try verify(practice.active == p, "a legacy URL cannot end practice or close windows")
        let liveStore = Notebook(root:root.appendingPathComponent("Session"))
        try liveStore.create(p)
        try liveStore.create(two)
        let learner = Model()
        learner.folder = liveStore.root
        learner.settings = Preferences(language:.zh)
        learner.book = try liveStore.read()
        learner.active = p
        var requestsSeen = [TutorRequest]()
        let tutor = Chat { input, update in
            requestsSeen.append(input)
            update("draft")
            if input.question == "timeout" { throw URLError(.timedOut) }
            if input.question == "delayed" { try? await Task.sleep(nanoseconds: 10_000_000) }
            return "response \(requestsSeen.count)"
        }
        func settle() async throws {
            for _ in 0..<500 {
                if !tutor.busy { return }
                try await Task.sleep(nanoseconds: 1_000_000)
            }
            fatalError("reply stuck")
        }
        tutor.bind(learner)
        tutor.draft = "first"
        tutor.send(learner)
        try await settle()
        try verify(tutor.turns.count == 1 && requestsSeen.first?.note?.contains("moveZeroes") == true, "chat sends saved code")
        try verify(try liveStore.history(p) == tutor.turns, "complete replies persist")
        try liveStore.appendAnswer("updated on disk",for:p,expected:liveStore.savedNote(p))
        var choices = learner.settings.live
        try choices.ai.choose(["gpt-4.1","gpt-4.1-mini"])
        learner.settings.companion = choices
        try learner.selectModel("gpt-4.1-mini",defaults:prefsStore)
        try verify(Preferences.load(prefsStore).live.ai.model == "gpt-4.1-mini" && tutor.turns.count == 1, "switches persist without clearing chat")
        rejects("unselected model") { try learner.selectModel("gpt-4o",defaults:prefsStore) }
        tutor.draft = "second"
        tutor.send(learner)
        try await settle()
        try verify(requestsSeen.last?.note?.contains("updated on disk") == true && requestsSeen.last?.history.count == 1, "follow-up re-reads disk and carries context")
        try verify(requestsSeen.last?.settings.model == "gpt-4.1-mini", "follow-up uses chosen model")
        tutor.includeNote = false
        tutor.send(learner,regenerate:true)
        try await settle()
        try verify(requestsSeen.last?.note == nil && requestsSeen.last?.history.count == 1 && tutor.turns.count == 2, "regenerate replaces only last answer")
        tutor.send(learner,more:true)
        try await settle()
        try verify(requestsSeen.last?.question.contains("继续") == true && tutor.turns.count == 3, "continue as follow-up")
        tutor.draft = "timeout"
        tutor.send(learner)
        try await settle()
        try verify(!tutor.error.isEmpty && tutor.turns.count == 3 && tutor.draft == "timeout", "failed request keeps question")
        tutor.draft = "delayed"
        tutor.send(learner)
        learner.active = two
        tutor.bind(learner)
        try await Task.sleep(nanoseconds: 20_000_000)
        try verify(tutor.turns.isEmpty && tutor.draft.isEmpty && !tutor.busy && tutor.partial.isEmpty, "switch ignores late reply")
        learner.active = p
        tutor.bind(learner)
        try verify(tutor.turns.count == 3 && tutor.draft == "delayed", "restores draft and previous chat")
        var privateSession = Companion()
        privateSession.ai.keepHistory = false
        learner.settings.companion = privateSession
        tutor.reconfigure(old:TutorSettings(),model:learner)
        try verify(tutor.turns.isEmpty, "private session ignores saved history")
        tutor.draft = "in memory"
        tutor.mode = .hint
        tutor.send(learner)
        try await settle()
        try verify(try tutor.turns.count == 1 && liveStore.history(p).count == 3, "private session does not save messages")
        tutor.reset()
        try verify(tutor.turns.isEmpty && tutor.excerpt.isEmpty && tutor.draft.isEmpty, "end session clears sensitive state")
        try verify(Preferences().language == .en && Preferences().notes == .en, "English on fresh installs")
        try verify(legacySettings.language == .zh, "preserve saved language")
        for option in StudyPrompt.allCases {
            try verify(option.title(.en) != option.title(.zh) && option.label(.en) != option.label(.zh)
                       && option.placeholder(.en) != option.placeholder(.zh), "bilingual study prompt \(option)")
        }
        let intro = StudyContext(prompt:.concept, question:"讲一下滑动窗口", book:queue, catalog:catalog.entries)
        let ladder = StudyContext(prompt:.practice, question:"sliding window", book:queue, catalog:catalog.entries)
        try verify(intro.candidates == ladder.candidates && !intro.candidates.isEmpty, "match topics in both languages")
        try verify(intro.candidates.allSatisfy { $0.topic == 3 || $0.tags.contains("sliding-window") }, "relevant exercises")
        try verify(!ladder.summary.contains("due") && !ladder.summary.contains("Retry"), "no personal progress outside daily review")
        try verify(ladder.suggestions(for:"LC #76, LC #219, LC #209, LC #209 and LC #999999",catalog:catalog.entries).map(\.id) == [219,209,76], "verified exercise cards are sorted and deduplicated")
        try verify(ladder.suggestions(for:"Try these", catalog:catalog.entries).map(\.difficulty) == StudyContext.levels, "local progression when IDs omitted")
        let plan = StudyContext(prompt:.today,question:"",book:queue,catalog:catalog.entries)
        try verify(plan.summary.contains("Total due: 1") && plan.summary.contains("New: 1") && plan.summary.contains("Retry") && plan.summary.contains("LC #283"),"review plan has due and fresh metadata")
        let noPlan = StudyContext(prompt:.today, question:"",book:ProgressBook(notes:[],history:[],today:day),catalog:catalog.entries)
        try verify(noPlan.suggestions(for:"LC #283",catalog:catalog.entries).isEmpty && noPlan.summary.contains("Total due: 0"),"no fabricated reviews")
        var generalRequests = [TutorRequest]()
        let assistant = Chat(general:true) { request, update in
            generalRequests.append(request)
            update("Draft")
            return "Try LC #1"
        }
        func finishStudy() async throws {
            for _ in 0..<200 {
                if !assistant.busy { return }
                try await Task.sleep(nanoseconds:1_000_000)
            }
            fatalError("assistant stuck")
        }
        learner.active = nil
        assistant.prompt = .concept
        assistant.send(learner)
        try verify(!assistant.busy && generalRequests.isEmpty, "no send for blank topic")
        assistant.draft = "前缀和"
        assistant.send(learner)
        try await finishStudy()
        try verify(generalRequests.count == 1 && generalRequests[0].study?.prompt == .concept && generalRequests[0].problem == nil && generalRequests[0].note == nil, "general chat without selected problem")
        try verify(assistant.prompt == .ask && assistant.turns.count == 1, "ready for free follow-up")
        learner.active = p
        assistant.draft = "举个例子"
        assistant.send(learner)
        try await finishStudy()
        try verify(generalRequests[1].history == Array(assistant.turns.prefix(1)) && generalRequests[1].note == nil && generalRequests[1].review == nil && generalRequests[1].problem == nil, "isolated general history despite open note")
        assistant.prompt = .today
        assistant.send(learner)
        try await finishStudy()
        try verify(generalRequests[2].study?.summary.contains("New: 2") == true && generalRequests[2].note == nil, "daily prompt works without draft")
        let generalBody = String(decoding: try generalRequests[2].makeRequest(key:"fixture-only").httpBody!, as:UTF8.self)
        try verify(generalBody.contains("Total due") && !generalBody.contains("updated on disk") && !generalBody.contains("moveZeroes") && !generalBody.contains("fixture-only"), "daily request excludes note text and token")
        assistant.send(learner,regenerate:true)
        try await finishStudy()
        try verify(generalRequests[3].study?.prompt == .today && assistant.turns.count == 3, "regenerate preserves daily context")
        try verify(try liveStore.history(p).count == 3, "general chat never written to problem history")
        assistant.confirmAppend(assistant.turns[0],learner)
        try verify(assistant.pendingAppend == nil,"general chat cannot write notes")
        assistant.clear(learner)
        try verify(assistant.turns.isEmpty && assistant.suggestions.isEmpty && assistant.draft.isEmpty, "clear general chat")
        try verify(try liveStore.history(p).count == 3, "clearing general chat preserves problem history")
        count += try await ReviewChecks.run(root:root, catalog:catalog)
        count += try await UpgradeChecks.run(root:root,defaults:prefsStore)
        if ProcessInfo.processInfo.environment["TYPETRACK_WINDOW_TESTS"] == "1" {
            count += try await WindowChecks.run()
        }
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
