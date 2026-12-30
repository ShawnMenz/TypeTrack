import Foundation

extension ProgressBook {
    static let marker = "<!-- TypeTrack Hub v2 -->"
    static let legacyMarker = "<!-- TypeTrack Hub v1 · 自动更新，请在单题笔记中编辑。 -->"
    func dashboard(_ language: Language = .system) -> String {
        let t = language.pick
        let queue = due
        let unseen = fresh
        let groups = Dictionary(grouping: notes, by: \.topic)
        var lines = [Self.marker, "", "# LeetCode", "",
            "\(today)　 ·　[新增 / 批量导入](typetrack://add)　 ·　[刷新今日计划](typetrack://hub)", "",
            "**\(queue.count) 道待复习**　 ·　\(unseen.count) 道未练　 ·　已练 \(notes.count - unseen.count) / \(notes.count)　 ·　连续 \(streak) 天", ""]
        if language == .en {
            lines[4] = "\(today) · [Add problems](typetrack://add) · [Refresh](typetrack://hub)"
            lines[6] = "**\(queue.count) due** · \(unseen.count) new · \(notes.count - unseen.count) / \(notes.count) practiced · \(streak)-day streak"
        }
        if notes.isEmpty {
            lines += [t("Enter `283` or paste a LeetCode URL in TypeTrack. Click **Log practice** in your note when you finish.", "先在 TypeTrack 输入 `283` 或粘贴 LeetCode 题目链接。写完题解后，点击笔记顶部的「记录练习」。"), ""]
            return lines.joined(separator: "\n")
        }
        func table(_ items: [Problem]) {
            lines += [t("| Problem | Difficulty | Mastery | Next review |", "| 题目 | 难度 | 掌握程度 | 下次复习 |"), "| :--- | :--- | :--- | :--- |"]
            for p in items {
                let r = latest[p.id]
                let label = r.map { "\($0.level.dot) \(language.label($0.level))" } ?? t("New", "未练习")
                lines.append("| \(p.link) | \(language.difficulty(p.difficulty)) | [\(label)](\(p.action)) | \(r?.next ?? "—") |")
            }
            lines.append("")
        }
        lines += [t("## Due today", "## 今日复习"), ""]
        if !queue.isEmpty {
            table(queue)
        } else if let date = latest.filter({ key, _ in notes.contains { $0.id == key } }).map(\.value.next).min() {
            lines += [t("All caught up. Next review on **\(date)**.", "今天的复习已完成。下次复习在 **\(date)**。"), ""]
        } else {
            lines += [t("Log your first practice to schedule a review.", "还没有排期。第一次记录练习后，这里会列出到期题目。"), ""]
        }
        lines += [t("## Progress by topic", "## 知识点进度"), "",
            ["Easy", "Medium", "Hard"].map { level in
                let items = notes.filter { $0.difficulty == level }
                return "\(language.difficulty(level))　\(items.filter { latest[$0.id] != nil }.count) / \(items.count)"
            }.joined(separator: "　 ·　"), "",
            t("| Topic | New | 🔴 Retry | 🟡 Practice | 🟢 Fluent | Practiced / total |", "| 知识点 | 未练 | 🔴 重练 | 🟡 巩固 | 🟢 熟练 | 已练 / 总数 |"), "| :--- | ---: | ---: | ---: | ---: | ---: |"]
        func progress(_ label: String, _ items: [Problem]) -> String {
            let graded = items.compactMap { latest[$0.id]?.level }
            let counts = Level.allCases.map { l in String(graded.filter { $0 == l }.count) }.joined(separator: " | ")
            return "| \(label) | \(items.count - graded.count) | \(counts) | \(graded.count) / \(items.count) |"
        }
        for i in groups.keys.sorted() { lines.append(progress(language.topic(i), groups[i]!)) }
        lines += [progress(t("**Total**", "**全部**"), notes), "", t("## All problems", "## 题目索引"), ""]
        for i in groups.keys.sorted() {
            lines += ["### \(language.topic(i))", ""]
            table(groups[i]!)
        }
        if !history.isEmpty { lines += [t("[Review history](01%20-%20Review%20Log.md)", "[查看练习记录](01%20-%20Review%20Log.md)"), ""] }
        return lines.joined(separator: "\n")
    }
}

enum Route: Equatable {
    case add, hub, review(Int)
    init?(_ url: URL) {
        guard url.scheme == "typetrack", url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil else { return nil }
        switch url.host {
        case "add" where url.path.isEmpty: self = .add
        case "hub" where url.path.isEmpty: self = .hub
        case "review":
            guard url.pathComponents.count == 2, let id = Int(url.lastPathComponent), id > 0 else { return nil }
            self = .review(id)
        default: return nil
        }
    }
}
