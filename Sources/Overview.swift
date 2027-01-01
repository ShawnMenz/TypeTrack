import SwiftUI

@MainActor struct Overview: View {
    @ObservedObject var model: Model
    @Environment(\.dismiss) private var dismiss
    private func t(_ en: String,_ zh: String) -> String { model.t(en,zh) }
    private var book: ProgressBook { model.book }

    var body: some View {
        VStack(alignment:.leading, spacing:16) {
            HStack {
                Text(t("Overview","练习总览")).font(.system(size:20,weight:.semibold))
                Spacer()
                Text(book.today).foregroundStyle(.secondary)
                Button(t("Done","完成")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing:16) {
                metric(book.due.count,t("Due today","今日到期")).foregroundStyle(Color.accentColor)
                metric(book.fresh.count,t("New","未练"))
                metric(book.notes.count - book.fresh.count,t("Practiced","已练"))
                metric(book.streak,t("Day streak","连续天数"))
            }
            Picker(t("View","查看"),selection:$model.overviewTab) {
                Text(t("Today","今日")).tag(0)
                Text(t("History","历史")).tag(1)
                Text(t("Topics","知识点")).tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            if model.overviewTab == 1 {
                TextField(t("Find a problem or date","搜索题号、题名或日期"),text:$model.historyQuery)
                    .textFieldStyle(.roundedBorder)
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12) {
                    if model.overviewTab == 0 {
                    Text(t("Review queue","待复习")).fontWeight(.semibold)
                    if book.due.isEmpty {
                        Text(t("No reviews due today.","今天没有到期的复习题。")).foregroundStyle(.secondary)
                    }
                    ForEach(book.due) { p in
                        HStack {
                            Text(p.label).lineLimit(1)
                            Spacer()
                            Text(book.latest[p.id]?.next ?? "").foregroundStyle(.secondary)
                            Button(t("Practice", "练习")) {
                                dismiss()
                                model.show(p)
                            }.controlSize(.small)
                        }
                    }
                    } else if model.overviewTab == 2 {
                        if book.notes.isEmpty { Text(t("No notes yet.","尚未添加笔记。")).foregroundStyle(.secondary) }
                        HStack {
                            Text(t("Topic","知识点")).fontWeight(.semibold)
                            Spacer()
                            Text(t("Practiced / Total", "已练 / 总数")).font(.system(size:13))
                            Text(t("Fluent","熟练")).frame(width:75,alignment:.trailing)
                        }
                        let groups = Dictionary(grouping: book.notes, by:\.topic)
                        ForEach(groups.keys.sorted(),id:\.self) { topic in
                            let notes = groups[topic] ?? []
                            let practiced = notes.filter { book.latest[$0.id] != nil }.count
                            HStack {
                                Text(model.lang.topic(topic)).frame(width:192,alignment:.leading)
                                ProgressView(value:Double(practiced),total:Double(max(1,notes.count))).tint(.teal)
                                Text("\(practiced) / \(notes.count)").monospacedDigit().frame(width:80,alignment:.trailing)
                                let fluent = notes.filter { book.latest[$0.id]?.level == .green }.count
                                Text(String(fluent)).foregroundStyle(.green).monospacedDigit().frame(width:75,alignment:.trailing)
                            }
                        }
                    } else {
                    Text(t("Practice history","练习记录")).fontWeight(.semibold)
                    if book.history.isEmpty {
                        Text(t("Your first rating will appear here.", "评分后会在这里显示练习记录。")).foregroundStyle(.secondary)
                    } else {
                        let notes = Dictionary(uniqueKeysWithValues: book.notes.map { ($0.id, $0.label) })
                        HStack {
                            Text(t("Date","日期")).frame(width:98,alignment:.leading)
                            Text(t("Problem","题目"))
                            Spacer()
                            Text(t("Mastery","掌握程度")).frame(width:100,alignment:.leading)
                            Text(t("Next review","下次复习")).frame(width:100,alignment:.trailing)
                        }.foregroundStyle(.secondary).font(.system(size:13))
                        let query = model.historyQuery.trimmingCharacters(in:.whitespacesAndNewlines)
                        let results = book.history.indices.reversed().filter { i in
                            let item = book.history[i]
                            return query.isEmpty || item.date.contains(query) || (notes[item.id] ?? String(item.id)).localizedCaseInsensitiveContains(query)
                        }
                        if results.isEmpty { Text(t("No matches.","无匹配记录。")).foregroundStyle(.secondary) }
                        ForEach(results,id:\.self) { i in
                            let row = book.history[i]
                            HStack {
                                Text(row.date).monospacedDigit().frame(width:98,alignment:.leading)
                                Text(notes[row.id] ?? "#\(row.id)").lineLimit(1)
                                Spacer()
                                HStack(spacing:6) {
                                    Circle().fill(row.level.color).frame(width:8,height:8)
                                    Text(model.lang.label(row.level))
                                }.frame(width:100,alignment:.leading)
                                Text(row.next).monospacedDigit().frame(width:100,alignment:.trailing)
                            }.font(.system(size:14))
                        }
                    }
                    }
                }.padding(.trailing,8)
            }.id(model.overviewTab)
        }.font(.system(size:15)).padding(24).frame(width:646,height:520)
    }
    private func metric(_ count:Int,_ label:String) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Text(String(count)).font(.system(size:22,weight:.semibold,design:.rounded))
            Text(label).font(.system(size:13)).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
