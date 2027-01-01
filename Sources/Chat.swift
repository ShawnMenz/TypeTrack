import SwiftUI
import AppKit

@MainActor final class Chat: ObservableObject {
    typealias Stream = (TutorRequest, @escaping @MainActor (String) -> Void) async throws -> String
    private let stream: Stream?
    let general: Bool
    @Published var prompt: StudyPrompt = .ask
    @Published private(set) var suggestions: [UUID: [Problem]] = [:]
    init(general: Bool = false, stream: Stream? = nil) {
        self.general = general
        self.stream = stream
        includeNote = !general
    }

    @Published var turns = [Exchange]()
    @Published var mode: TutorMode = .ask
    @Published var draft = ""
    @Published var pinned = true
    @Published var includeNote = true
    @Published var includeHistory = true
    @Published private(set) var conflict = false
    private var saved: [Int:[Exchange]] = [:]
    private var attachments: [Int:Bool] = [:]
    private var historyChoices: [Int:Bool] = [:]
    private var modes: [Int:TutorMode] = [:]
    private var dailyPlan: StudyContext?
    private var directory: URL?
    @Published var preview = false
    @Published var following = true
    @Published var confirmReload = false
    @Published var excerpt = ""
    @Published var busy = false
    @Published var keyPending = false
    @Published var needsKeyApproval = false
    private var timeout: Task<Void,Never>?
    func unlock(_ model:Model) {
        guard !busy else { return }
        error = ""; info = ""; busy = true; keyPending = true
        generation += 1
        let token = generation
        armTimeout(model,token:token,interactive:true)
        task = Task {
            defer {
                if generation == token { timeout?.cancel(); busy = false; keyPending = false; task = nil }
            }
            do {
                _ = try await APIKey.credential()
                guard generation == token, !Task.isCancelled else { return }
                needsKeyApproval = false
                info = model.t("Keychain unlocked. Send when ready.","钥匙串已解锁，请确认后发送。")
            } catch {
                if generation == token { self.error = model.lang.message(error) }
            }
        }
    }
    private func armTimeout(_ model:Model,token:Int,interactive:Bool) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds:interactive ? 60_000_000_000 : 5_000_000_000)
            guard !Task.isCancelled, let self, generation == token, busy, keyPending else { return }
            cancel()
            needsKeyApproval = true
            error = interactive
                ? model.t("Keychain timed out. Check the macOS prompt. Nothing was sent.",
                          "等待钥匙串超时。请检查 macOS 授权弹窗，问题尚未发送。")
                : model.t("Check the macOS prompt or unlock Keychain here. Nothing was sent.",
                          "请查看 macOS 授权提示，或在这里解锁钥匙串。问题尚未发送。")
        }
    }
    @Published var partial = ""
    @Published var asking = ""
    @Published var info = ""
    @Published var error = ""
    @Published var focus = 0
    @Published var clearConfirmation = false
    @Published var pendingAppend: Exchange?
    private var expectedNote = ""
    private var messages = [Int: [Exchange]]()
    private var drafts = [Int: String]()
    private var bound: Int?
    private var task: Task<Void, Never>?
    private var generation = 0


    func reset() {
        cancel()
        bound = nil
        suggestions.removeAll()
        prompt = .ask
        messages.removeAll()
        drafts.removeAll()
        saved.removeAll()
        modes.removeAll()
        attachments.removeAll()
        historyChoices.removeAll()
        conflict = false
        directory = nil
        dailyPlan = nil
        needsKeyApproval = false
        includeHistory = true
        turns = []
        following = true
        draft = ""; excerpt = ""; error = ""; info = ""; partial = ""
        preview = false
        pendingAppend = nil
        expectedNote = ""
        clearConfirmation = false
    }
    // Switching tasks is reversible. Only an explicit end, folder change or quit discards memory.
    func suspend() {
        cancel()
        guard let old = bound else { return }
        drafts[old] = draft
        attachments[old] = includeNote
        historyChoices[old] = includeHistory
        modes[old] = mode
        bound = nil
        pendingAppend = nil
        expectedNote = ""
        preview = false
        excerpt = ""
    }
    func bind(_ model: Model) {
        guard !general else { return }
        guard let p = model.active, let store = model.store else { reset(); return }
        if directory != nil && directory != store.root { reset() }
        suspend()
        directory = store.root
        bound = p.id
        draft = drafts[p.id] ?? ""
        following = true
        mode = modes[p.id] ?? .ask
        clearConfirmation = false
        includeNote = attachments[p.id] ?? model.settings.live.ai.includeNote
        includeHistory = historyChoices[p.id] ?? true
        error = ""; info = ""; partial = ""
        conflict = false
        let cached = messages[p.id]
        turns = cached ?? []
        guard model.settings.live.ai.keepHistory else { return }
        do {
            let disk = try store.history(p)
            if let cached, cached != saved[p.id] {
                conflict = true
                error = model.t("Unsaved messages. Copy your answer before reloading.", "有未保存的消息，请先复制回答再重新载入。")
            } else {
                turns = disk
                saved[p.id] = disk
                messages[p.id] = disk
            }
        } catch {
            conflict = true
            self.error = model.lang.message(error)
        }
    }
    func reload(_ model: Model) {
        guard let p = model.active, let store = model.store, bound == p.id, !busy else { return }
        do {
            let disk = try store.history(p)
            saved[p.id] = disk
            messages[p.id] = disk
            turns = disk
            conflict = false
            error = ""
        } catch { self.error = model.lang.message(error) }
    }
    func reconfigure(old: TutorSettings, model: Model) {
        let prefs = model.settings.live.ai
        if old.keepHistory != prefs.keepHistory {
            // Switching storage policy never promotes private turns into persisted history.
            suspend()
            messages.removeAll()
            saved.removeAll()
            bind(model)
        }
        if old.includeNote != prefs.includeNote {
            attachments.removeAll()
            includeNote = prefs.includeNote
            refreshNote(model)
        }
    }
    func refreshNote(_ model: Model) {
        excerpt = ""
        guard !general, includeNote, let p = model.active, let store = model.store else { preview = false; return }
        do { excerpt = TutorRequest.excerpt(try store.savedNote(p)) }
        catch { self.error = model.lang.message(error) }
    }
    @discardableResult private func persist(_ model: Model) -> Bool {
        guard !general, let p = model.active, let store = model.store,
              directory == store.root, bound == p.id else { return false }
        messages[p.id] = turns
        guard model.settings.live.ai.keepHistory && !model.readOnly else { return true }
        guard let baseline = saved[p.id], !conflict else {
            conflict = true
            error = model.t("Chat not saved. Copy new messages before reloading.", "对话未保存，请复制新消息后重新载入。")
            return false
        }
        do {
            try store.writeHistory(turns, for:p, expected:baseline)
            saved[p.id] = turns
            return true
        } catch {
            conflict = true
            self.error = model.lang.message(error)
            return false
        }
    }
    func clear(_ model: Model) {
        cancel()
        if general { reset(); return }
        let before = turns
        turns = []; partial = ""; error = ""; info = ""
        if !persist(model) {
            turns = before
            if let id = bound { messages[id] = before }
        }
    }
    func cancel() {
        task?.cancel()
        timeout?.cancel()
        keyPending = false
        task = nil
        if busy && draft.isEmpty { draft = asking }
        busy = false
        asking = ""
        generation += 1
    }
    func send(_ model: Model, regenerate: Bool = false, more: Bool = false) {
        guard !busy, !more || includeHistory else { return }
        let settings = model.settings.live.ai
        let last = regenerate ? turns.last : nil
        let selected = last?.mode ?? (more ? turns.last?.mode ?? mode : mode)
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let studyMode = last?.studyPrompt ?? (more ? .ask : prompt)
        let fallback = general && studyMode == .today ? studyMode.title(model.lang) :
            (selected != .ask ? selected.label(model.lang) : "")
        let question = last?.question ?? (more ? model.t("Continue the previous answer.", "请继续上一次回答。") :
            (text.isEmpty ? fallback : text))
        guard !question.isEmpty else { return }
        guard question.count <= 16000 else {
            error = model.t("Shorten the question to 16,000 characters.", "请将问题缩短到 16,000 字以内。")
            return
        }
        error = ""; info = ""
        do {
            let history = includeHistory || more ? (last == nil ? turns : Array(turns.dropLast())) : []
            let input: TutorRequest
            if general {
                let study: StudyContext
                if studyMode == .today {
                    guard let store = model.store, !model.readOnly else {
                        error = model.t("Choose a healthy notes folder before planning a review.", "请先选择可正常读取的笔记目录。")
                        return
                    }
                    if regenerate, let dailyPlan, directory == store.root { study = dailyPlan }
                    else {
                        model.book = try store.read()
                        study = StudyContext(prompt:studyMode,question:question,book:model.book)
                    }
                    directory = store.root
                } else {
                    study = StudyContext(prompt:studyMode,question:question,book:model.book)
                }
                input = TutorRequest(settings: settings, language: model.lang, problem: nil, review: nil,
                                     note: nil, history: history, mode: .ask, question: question, study: study)
            } else {
                guard let p = model.active, let store = model.store, directory == store.root, bound == p.id else { return }
                let note = includeNote ? try store.savedNote(p) : nil
                let latest = note.map(TutorRequest.excerpt) ?? ""
                if includeNote && preview && latest != excerpt {
                    excerpt = latest
                    error = model.t("Note changed. Check this refreshed preview and send again.", "笔记有更新，请核对最新预览再发送。")
                    return
                }
                excerpt = latest
                preview = false
                input = TutorRequest(settings: settings, language: model.lang, problem: p, review: model.book.latest[p.id],
                                     note: note, history: history, mode: selected, question: question)
            }
            if !regenerate && !more { draft = "" }
            following = true
            busy = true
            partial = ""
            asking = question
            generation += 1
            let token = generation
            task = Task { [self] in
                defer {
                    if generation == token { timeout?.cancel(); keyPending = false; busy = false; asking = ""; task = nil }
                }
                do {
                    let operation: Stream
                    if let stream { operation = stream }
                    else {
                        keyPending = true
                        armTimeout(model,token:token,interactive:false)
                        let key = try await APIKey.credential(interactive:false)
                        guard generation == token, !Task.isCancelled else { return }
                        timeout?.cancel()
                        keyPending = false
                        needsKeyApproval = false
                        operation = { request,update in
                            try await Responses.stream(request,key:key,update:update)
                        }
                    }
                    let answer = try await operation(input) { [weak self] chunk in
                        guard let self, self.generation == token else { return }
                        self.partial = chunk
                    }
                    guard generation == token, !Task.isCancelled else { return }
                    let turn = Exchange(mode: selected, question: question, answer: answer, studyPrompt: input.study?.prompt)
                    if let study = input.study {
                        dailyPlan = study.prompt == .today ? study : nil
                        if let last { suggestions[last.id] = nil }
                        suggestions[turn.id] = study.suggestions(for: answer)
                        prompt = .ask
                    }
                    turns = history + [turn]
                    partial = ""
                    if selected != .hint && selected != .interview { mode = .ask }
                    persist(model)
                } catch {
                    guard generation == token, !Task.isCancelled else { return }
                    if error is CredentialIssue {
                        needsKeyApproval = true
                        self.error = model.t("macOS needs permission to read your saved key. Nothing was sent.",
                                             "macOS 需要授权读取已保存的密钥。问题尚未发送。")
                    } else { self.error = model.lang.message(error) }
                    if draft.isEmpty { draft = question }
                }
            }
        } catch { self.error = model.lang.message(error) }
    }
    func confirmAppend(_ turn: Exchange, _ model: Model) {
        guard !general, !model.readOnly, let p = model.active, let store = model.store else { return }
        do {
            expectedNote = try store.savedNote(p)
            pendingAppend = turn
        } catch { self.error = model.lang.message(error) }
    }
    func append(_ turn: Exchange, _ model: Model) {
        guard !general, !model.readOnly, let p = model.active, let store = model.store, turns.contains(turn) else { return }
        do {
            try store.appendAnswer(turn.answer, for: p, expected: expectedNote)
            expectedNote = ""
            refreshNote(model)
            info = model.t("Appended to #\(p.id).", "已追加到第 \(p.id) 题。")
        } catch { self.error = model.lang.message(error) }
    }
    func copy(_ text: String, _ model: Model) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        info = model.t("Copied", "已复制")
    }
}
