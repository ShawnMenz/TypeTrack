import Foundation

enum ReviewChecks {
    @MainActor static func run(root:URL, catalog:Catalog) async throws -> Int {
        var count = 0
        func check(_ condition:@autoclosure () throws -> Bool, _ name:String) throws {
            guard try condition() else { fatalError(name) }
            count += 1
        }
        func wait(_ busy:() -> Bool) async throws {
            for _ in 0..<3000 {
                if !busy() { return }
                try await Task.sleep(nanoseconds:1_000_000)
            }
            fatalError("Timed out waiting for local fixture")
        }
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        defaults.set(Data("invalid preferences".utf8),forKey:Preferences.key)
        let safe = Preferences.load(defaults)
        try check(!safe.live.ai.includeNote && !safe.live.ai.keepHistory && !safe.online,"sensitive choices stay off during recovery")
        try check(defaults.data(forKey:Preferences.key+".backup") != nil,"corrupt settings retained")
        let p = catalog.lookup("283")!, b = catalog.lookup("1")!
        let store = Notebook(root:root.appendingPathComponent("Review cases"))
        try store.create(p)
        try store.create(b)
        let m = Model()
        try check(m.path == "~/Documents/TypeTrack_Notes" && m.defaultRoot.lastPathComponent == "TypeTrack_Notes","notes default is home-relative and separate from the project")
        m.settings = Preferences()
        m.folder = store.root
        m.active = p
        m.book = try store.refresh()
        m.query = "zeroes"
        try check(m.selected == p && m.canSubmit,"partial name activates visible row")
        m.query = "双指针"
        try check(m.selected == p,"Chinese topic in English UI")
        m.query = "28"
        try check(m.selected == nil && m.canSubmit,"new numeric input never opens a partial match")
        m.query = "1,283"
        try check(m.selected == nil && m.canSubmit,"batch bypasses local selection")
        m.query = ""
        m.move(1)
        try check(m.selected == b,"keyboard selection")
        try check(Problem.inputs("https://leetcode.com/problems/move-zeroes/?q=array,1").count == 1,"preserve comma in URL")
        try check(p.address(china:true).contains("leetcode.cn/"),"practice site preference")
        try check(NoteTemplate.removingTemplateLinks("See ({{url}}) for more.") == "See () for more.","balanced legacy punctuation")
        try check(!Day.valid("") && !Day.valid("2025-02-29") && Day.valid("2024-02-29"),"strict dates")
        try check((try? Review(line:"| 2026-12-30 | 283 | red |  |")) == nil,"blank review date rejected")
        let assisted = Desk()
        assisted.model.settings = Preferences()
        assisted.model.folder = store.root
        assisted.model.active = p
        assisted.chat.bind(assisted.model)
        assisted.chat.draft = "private draft"
        assisted.chat.includeNote = false
        for problem in [b,p] {
            assisted.endSession(showHome:false,switching:true)
            assisted.model.active = problem
            assisted.chat.bind(assisted.model)
        }
        try check(assisted.chat.draft == "private draft" && !assisted.chat.includeNote,"desktop switch preserves per-problem drafts")
        assisted.endSession(showHome:false)
        try check(assisted.chat.draft.isEmpty,"explicit end clears draft")
        let locked = Chat(general:true) { _,_ in throw CredentialIssue.approvalNeeded }
        locked.draft = "What is a stack?"
        locked.send(m)
        try await wait { locked.busy }
        try check(locked.needsKeyApproval && !locked.keyPending && !locked.error.isEmpty,"keychain approval is actionable")
        try check(locked.draft == "What is a stack?" && locked.turns.isEmpty,"keychain denial preserves the unsent prompt")
        var requests = [TutorRequest]()
        let chat = Chat { request,_ in
            requests.append(request)
            return String(repeating:"x",count:6500) + "ENDING"
        }
        chat.bind(m)
        chat.includeNote = false
        let initial = m.settings.live.ai
        var live = m.settings.live
        live.ai.keepHistory = false
        m.settings.companion = live
        chat.reconfigure(old:initial,model:m)
        chat.mode = .hint
        chat.send(m)
        try await wait { chat.busy }
        try check(requests.count == 1 && requests[0].note == nil,"storage preference never reattaches a note")
        chat.send(m,more:true)
        try await wait { chat.busy }
        try check(requests.last?.mode == .hint,"continue teaching constraints")
        let body = try requests.last!.makeRequest(key:"fixture").httpBody!
        try check(String(decoding:body,as:UTF8.self).contains("ENDING"),"keep end of long answer")
        chat.includeNote = true
        chat.preview = true
        chat.refreshNote(m)
        try store.appendAnswer("changed",for:p,expected:store.savedNote(p))
        chat.draft = "hello"
        chat.send(m)
        try check(!chat.busy && requests.count == 2 && chat.preview && chat.draft == "hello","changed preview needs user confirmation")
        chat.includeHistory = false
        chat.send(m)
        try await wait { chat.busy }
        try check(!chat.preview && requests.last?.history.isEmpty == true,"reveal answer and omit history")
        let daily = Chat(general:true) { req,_ in requests.append(req); return "plan" }
        daily.prompt = .today
        daily.send(m)
        try await wait { daily.busy }
        let summary = requests.last!.study!.summary
        m.review(b)
        m.grade(.green,problem:p)
        try check(!m.saving && m.current == b,"floating rating cannot override another review")
        m.current = nil
        m.grade(.green,problem:p)
        try await wait { m.saving }
        try check(m.undoReview?.id == p.id && m.book.history.count == 1,"rating result and undo token")
        daily.send(m,regenerate:true)
        try await wait { daily.busy }
        try check(requests.last!.study!.summary == summary,"regeneration reuses authorized snapshot")
        m.undoLast()
        try await wait { m.saving }
        try check(m.book.history.isEmpty && m.undoReview == nil,"undo exact last grade")
        m.switchFolder(defaults:defaults)
        let n = requests.count
        daily.prompt = .today
        daily.send(m)
        try check(!daily.busy && requests.count == n && m.book.notes.isEmpty && m.folder == nil,"no previous metadata without a folder")
        m.settings = Preferences()
        m.folder = store.root
        m.active = p
        let a = Exchange(mode:.ask,question:"a",answer:"a")
        let other = Exchange(mode:.ask,question:"b",answer:"b")
        try store.writeHistory([a],for:p)
        let sync = Chat { _,_ in "c" }
        sync.bind(m)
        try store.writeHistory([a,other],for:p)
        sync.draft = "next"; sync.send(m)
        try await wait { sync.busy }
        try check(try store.history(p) == [a,other] && sync.conflict,"preserve synchronized changes")
        sync.clear(m)
        try check(try store.history(p) == [a,other] && sync.turns.count == 2,"conflicted deletion blocked")
        sync.reload(m)
        try check(!sync.conflict && sync.turns == [a,other],"manual reload after conflict")
        let url = store.root.appendingPathComponent(".typetrack/chats/283.json")
        try Data("bad".utf8).write(to:url)
        sync.bind(m)
        try JSONEncoder().encode(Conversation(problemID:p.id,slug:p.slug,messages:[a])).write(to:url)
        sync.draft = "new"; sync.send(m)
        try await wait { sync.busy }
        try check(try store.history(p) == [a] && sync.conflict,"do not overwrite a repaired file")
        for code in [401,403] {
            let state = CatalogSelection(saved:[])
            state.load(language:.en,key:"fixture",saved:[],replacing:true,fetch:{ _ in
                throw code == 401 ? ModelAccessError.rejected : ModelAccessError.restricted
            })
            try await wait { state.working }
            state.choices.add("gpt-4.1")
            try check(state.canFinish == (code == 403),"manual model allowed only with restricted listing")
        }
        let hub = try String(contentsOf:store.hub)
        try (hub + "my extra notes").write(to:store.hub,atomically:true,encoding:.utf8)
        try store.refresh()
        let copies = try FileManager.default.contentsOfDirectory(at:store.root.appendingPathComponent(".typetrack/recovery"),includingPropertiesForKeys:nil)
        try check(try copies.contains { try String(contentsOf:$0).contains("my extra notes") },"save modified hub before refresh")
        try "existing unrelated document".write(to:store.hub,atomically:true,encoding:.utf8)
        let result = try store.grade(p.id,.red)
        try check(result.hubWarning != nil && result.book.history.count == 1,"successful grade with failed report")
        let invalid = try store.savedNote(b).replacingOccurrences(of:"typetrack-id: 1",with:"typetrack-id: 99")
        try invalid.write(to:store.location(b),atomically:true,encoding:.utf8)
        try (Notebook.logHeader+"| invalid | 1 | red | invalid |\n").write(to:store.log,atomically:true,encoding:.utf8)
        m.reload(store)
        try check(m.readOnly && m.book.notes == [p] && m.issues.count == 2,"healthy notes remain accessible in recovery")
        var settings = Preferences()
        settings.includeStatement = true
        let otherStore = Notebook(root:root.appendingPathComponent("Statements"),settings:settings)
        let result2 = try await otherStore.runBatch("283",catalog:catalog,online:true,getText:{_,_ in nil})
        try check(result2.summary(.en).contains("missing") && result2.summary(.zh).contains("缺少"),"bilingual missing summary")
        let filled = try await otherStore.fillMissing(p) { _,_ in "example" }
        try check(try filled && otherStore.savedNote(p).contains("example"),"fill placeholder")
        let twice = try await otherStore.fillMissing(p) { _,_ in fatalError("overwriting existing statement") }
        try check(!twice,"only fill missing once")
        func candidates(_ q:String) -> StudyContext {
            StudyContext(prompt:.practice,question:q,book:m.book,catalog:catalog.entries)
        }
        let heap = candidates("堆").candidates
        try check(!heap.isEmpty && candidates("priority queue").candidates == heap && candidates("优先队列").candidates == heap,"aliases agree")
        try check(candidates("minimum spanning tree").candidates.isEmpty,"no binary tree fallback")
        try check(candidates("subarray sum equals k").candidates.map(\.id) == [560],"exact title takes priority")
        try check(candidates("arrays").suggestions(for:"LC #560",catalog:catalog.entries).map(\.id) == [560],"respect explicit recommendation")
        for (w,h) in [(1024,560),(720,1024),(1280,690),(1440,835)] {
            let box = CGRect(x:0,y:0,width:w,height:h)
            let layout = PracticeLayout(visibleFrame:box,chatting:true)
            try check(layout.chat!.width >= 400 && layout.note.height >= 270 && layout.chat!.height >= 440 && box.contains(layout.chat!),"small screen fit")
        }
        let safari = BrowserTarget(browser:.safari,slug:p.slug,ids:["123"],china:true,marker:UUID())
        try check(safari!.script().contains("#typetrack-") && safari!.script().contains("leetcode.cn"),"Safari tab ownership marker")
        return count
    }
}
