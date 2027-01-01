import Foundation

struct ImportResult {
    var created = 0
    var reused = 0
    var errors = [String]()
    var failed = [String]()
    var missingText = [Int]()
    var selected: Problem?
    func summary(_ lang: Language) -> String {
        let summary = lang.pick("\(created) new, \(reused) existing, \(errors.count) failed.",
                  "新增 \(created) 道，已有 \(reused) 道，失败 \(errors.count) 道。")
        return summary + (missingText.isEmpty ? "" : lang.pick(" \(missingText.count) missing statements.", " 缺少 \(missingText.count) 份题面。"))
    }
}

extension Notebook {
    static let statementMarkers = ["## Problem\n\nProblem statement unavailable.", "## 题目描述\n\n暂时无法获取题面。"]
    static func hasMissingStatement(_ text:String) -> Bool {
        statementMarkers.contains { text.contains($0 + "\n") }
    }
    func fillMissing(_ p:Problem, fetch:(Problem,Language) async throws -> String? = Statement.fetch) async throws -> Bool {
        guard settings.online else { return false }
        let before = try savedNote(p)
        guard let marker = Self.statementMarkers.first(where: { before.components(separatedBy:$0+"\n").count == 2 && before.components(separatedBy:$0).count == 2 }),
              let value = try await fetch(p,settings.notes), !value.isEmpty else { return false }
        try Task.checkCancellation()
        let replacement = String(marker.prefix(while:{!$0.isNewline})) + "\n\n" + value
        let url = location(p)
        guard try savedNote(p) == before else {
            throw ProblemError("Note changed while fetching. Retry after saving.", "获取期间笔记已修改，请保存后重试。")
        }
        try Data(before.replacingOccurrences(of:marker,with:replacement).utf8).write(to:url,options:.atomic)
        return true
    }

    func runBatch(_ raw: String, catalog: Catalog, online: Bool,
                  report: @escaping @MainActor (String) -> Void = { _ in },
                  fetch: (String) async throws -> Problem = LeetCode.fetch,
                  getText: (Problem, Language) async throws -> String? = Statement.fetch) async throws -> ImportResult {
        let items = Problem.inputs(raw)
        let lang = settings.language
        guard !items.isEmpty else { throw ProblemError("Enter an ID, slug or URL.", "先输入题号、短名或链接。") }
        var notes = try refresh().notes
        var result = ImportResult()
        var skipNetwork = false
        for (index, input) in items.enumerated() {
            if Task.isCancelled { break }
            await report(lang.pick("Importing", "正在导入") + " \(index + 1) / \(items.count)　\(input)")
            do {
                let key = try Problem.key(input)
                let p: Problem
                if let local = notes.first(where: { $0.matches(key) }) ?? catalog.lookup(key) {
                    p = local
                } else {
                    guard online && !skipNetwork else {
                        throw ProblemError("Not in the offline catalog. Retry online.", "离线索引未收录，联网后可重试。")
                    }
                    do { p = try await fetch(key) }
                    catch let error as URLError {
                        if [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains(error.code) {
                            skipNetwork = true
                        }
                        throw error
                    }
                }
                try Task.checkCancellation()
                if let old = notes.first(where: { $0.id == p.id || $0.slug == p.slug }) {
                    result.reused += 1
                    result.selected = old
                    if online && settings.online && settings.includeStatement,
                       let text = try? savedNote(old),
                       Self.hasMissingStatement(text),
                       !result.missingText.contains(old.id) { result.missingText.append(old.id) }
                } else {
                    var statement: String?
                    if online && settings.online && settings.includeStatement {
                        if !skipNetwork { statement = try? await getText(p, settings.notes) }
                        try Task.checkCancellation()
                        if statement == nil { result.missingText.append(p.id) }
                    }
                    try create(p, statement: statement)
                    result.created += 1
                    result.selected = p
                    notes.append(p)
                }
            } catch is CancellationError { break }
              catch {
                result.failed.append(input)
                result.errors.append("\(input)　\(lang.message(error))")
            }
        }
        try refresh()
        return result
    }
}
