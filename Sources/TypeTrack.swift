import SwiftUI
import AppKit

struct Palette: View {
    @ObservedObject var m: Model
    @FocusState var focused: Bool
    func t(_ en: String, _ zh: String) -> String { m.t(en, zh) }
    let accent = Color.accentColor
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.rectangle.stack.fill").foregroundStyle(.teal).font(.title2)
                Text(AppVersion.development ? "TypeTrack Dev" : "TypeTrack").font(.system(size: 19, weight: .semibold, design: .rounded))
                Spacer()
                if let root = m.folder {
                    Menu {
                        Button(t("Show in Finder", "在 Finder 中显示")) { NSWorkspace.shared.open(root) }
                        Button(t("Switch folder…", "更换笔记目录…")) { m.switchFolder() }
                    } label: {
                        Label(root.lastPathComponent == "TypeTrack" ? t("Notes","笔记目录") : root.lastPathComponent, systemImage:"folder")
                            .lineLimit(1).truncationMode(.middle)
                    }.menuStyle(.borderlessButton).fixedSize().frame(maxWidth:220,alignment:.trailing)
                        .clipped().disabled(m.running || m.saving).help(root.path)
                }
                Button { m.preferences() } label: {
                    Image(systemName: "gearshape").font(.title3)
                }.buttonStyle(.plain).disabled(m.running)
                    .help(t("Settings (⌘,)", "设置 (⌘,)")).accessibilityLabel(t("Settings", "设置"))
            }
            if m.readOnly, let store = m.store {
                HStack {
                    Button { m.showErrors.toggle() } label: {
                        Label(t("Read-only · \(m.issues.count) issues","只读浏览 · \(m.issues.count) 项异常"),systemImage:"exclamationmark.triangle")
                    }.buttonStyle(.link)
                    Spacer()
                    Button(t("Show folder","查看目录")) { NSWorkspace.shared.open(store.root) }
                    Button(t("Reload","重新载入")) { m.reload(store) }
                }
                if m.showErrors {
                    ScrollView {
                        Text(m.issues.joined(separator:"\n")).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(height:60)
                } else { Text(m.issues.first ?? "").lineLimit(2).font(.system(size:13)).foregroundStyle(.secondary) }
            }
            if m.folder == nil { welcome }
            else if let p = m.current { review(p) }
            else { home }
            if !m.status.isEmpty || !m.missed.isEmpty || m.undoReview != nil {
                HStack {
                    if m.running || m.saving { ProgressView().controlSize(.regular) }
                    Text(m.status).font(.system(size:14)).lineLimit(2)
                    if m.hubFailed, let store = m.store {
                        Button(t("Refresh overview","重试总览")) { m.reload(store) }.disabled(m.saving)
                    }
                    Spacer()
                    if let last = m.undoReview, !m.running && !m.saving && m.current == nil {
                        Button(t("Undo #\(last.id)","撤销 #\(last.id)")) { m.undoLast() }.disabled(m.readOnly)
                    }
                    if !m.missed.isEmpty && !m.running {
                        Button(t("Retry statements (\(m.missed.count))","补题面 (\(m.missed.count))")) { m.retryMissing() }
                            .disabled(!m.settings.online || m.readOnly || m.saving)
                    }
                    if m.running { Button(t("Stop", "停止")) { m.stop() } }
                }
            }
            if !m.shortcutsWarning.isEmpty {
                Button(m.shortcutsWarning) { m.preferences(3) }.buttonStyle(.link).font(.system(size:13)).foregroundStyle(.orange)
            }
            if !m.warning.isEmpty {
                ScrollView {
                    Text(m.warning).frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(.orange).textSelection(.enabled)
                }.frame(height: 60)
            }
        }
        .font(.system(size: 15))
        .padding(.horizontal,25).padding(.top,13).padding(.bottom, 22)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { focused = true }
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(t("Write LeetCode notes in Typora", "用 Typora 写题解")).font(.system(size: 27, weight: .semibold))
            Text(t("Start with a problem ID. Write your solution in Markdown, then log practice to set your next review.", "输入题号，生成 Markdown 笔记。练完记一次掌握程度，下一次打开总览就能看到到期的题目。"))
                .foregroundStyle(.secondary).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            HStack {
                Image(systemName: "folder")
                TextField(t("Notes folder", "笔记目录"), text: $m.path).textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Button(t("Browse…", "另选目录…")) { m.choose() }
            }.padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            HStack {
                Button { m.preferences() } label: {
                    Label("English / 简体中文", systemImage: "globe")
                }.buttonStyle(.link)
                Spacer()
                assistantButton
                Button(t("Use this folder", "使用此目录")) { m.usePath() }
                    .keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }
    }
    private var home: some View {
        let rows = m.visible
        let selected = m.selected?.id
        let count = Problem.inputs(m.query).count
        return VStack(alignment:.leading,spacing:13) {
            HStack(spacing:10) {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField(t("Search notes or enter a problem ID or URL","搜索题目、知识点，或输入题号和链接"),text:$m.query,axis:.vertical)
                    .textFieldStyle(.plain).lineLimit(1...3).font(.system(size:17))
                    .focused($focused).disabled(m.running).onSubmit { m.submit() }
                if !m.query.isEmpty {
                    Button { m.query = ""; focused = true } label: { Image(systemName:"xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel(t("Clear search","清空搜索"))
                }
                Button(count > 1 ? t("Import \(count)","导入 \(count) 道") :
                        (selected == nil && count > 0 ? t("Add & open","添加并打开") : t("Open","打开"))) { m.submit() }
                    .keyboardShortcut(.return,modifiers:.command)
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(!m.canSubmit).help(t("Open the selected problem (Return)", "回车打开选中的题目"))
            }
            .padding(.horizontal,12).padding(.vertical,9)
            .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).stroke(focused ? accent.opacity(0.65) : .secondary.opacity(0.3)))
            if count > 1 {
                Text(t("Import a list separated by commas or new lines.","批量导入，支持逗号和换行分隔。"))
                    .foregroundStyle(.secondary).font(.system(size:13))
            }
            HStack {
                Picker(t("Filter notes","筛选笔记"),selection:$m.filter) {
                    Text(t("All","全部")).tag(Model.Filter.all)
                    Text(t("Due \(m.book.due.count)","到期 \(m.book.due.count)")).tag(Model.Filter.due)
                    Text(t("New \(m.book.fresh.count)","未练 \(m.book.fresh.count)")).tag(Model.Filter.fresh)
                }.labelsHidden().pickerStyle(.segmented).frame(width:290)
                    .onChange(of:m.filter) { value in
                        m.highlighted = nil
                        if value != .all { m.query = "" }
                    }
                Spacer()
                Button { m.dashboard() } label: { Label(t("Overview","总览"),systemImage:"chart.bar") }
                    .disabled(m.running || m.saving)
            }
            if m.book.notes.isEmpty && !m.readOnly {
                VStack(alignment:.leading,spacing:12) {
                    Text(t("Enter a problem or paste a list separated by commas or new lines.","输入题号，或粘贴以逗号或换行分隔的题单。"))
                        .foregroundStyle(.secondary)
                    HStack {
                        ForEach(["283. Move Zeroes","1. Two Sum","253. Meeting Rooms II"],id:\.self) { title in
                            Button(title) { m.query = String(title.prefix(while:\.isNumber)); m.submit() }
                        }
                    }
                }.padding(.vertical,12).disabled(m.running)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:2) {
                            if rows.isEmpty {
                                Text(emptyText).foregroundStyle(.secondary).padding(.top,34)
                            }
                            ForEach(rows) { p in
                                row(p,selected:selected == p.id).id(p.id)
                            }
                        }
                    }.onChange(of:selected) { id in
                        if let id { proxy.scrollTo(id) }
                    }
                }.frame(minHeight:126, idealHeight:CGFloat(max(3,min(7,rows.count)))*44,maxHeight:.infinity)
                 .disabled(m.running || m.saving)
            }
            Divider()
            HStack(spacing:8) {
                if let p = m.active {
                    Button { m.show(p) } label: {
                        Label(t("Resume #","继续练习 #") + String(p.id),systemImage:"play.fill")
                    }.disabled(m.saving || m.running)
                }
                Spacer()
                assistantButton
            }
        }
    }
    private var emptyText: String {
        if m.query.isEmpty { return t("Nothing in this view.","这个分类暂无题目。") }
        return m.canSubmit ? t("No saved match. Open to add a note.","本地没有匹配的题目，可新建笔记。") :
            t("No matching notes.","没有匹配的笔记。")
    }
    private func row(_ p:Problem,selected:Bool) -> some View {
        HStack(spacing:10) {
            Button { m.show(p) } label: {
                HStack(spacing:10) {
                    Text(String(p.id)).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width:49,alignment:.trailing)
                    Text(p.title).lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(t("Open note and LeetCode · ","打开笔记和 LeetCode · ") + p.title)
            if let r = m.book.latest[p.id] {
                let due = r.next <= m.book.today
                HStack(spacing:6) {
                    Circle().fill(r.level.color).frame(width:7,height:7)
                    Text(m.lang.label(r.level))
                }.foregroundStyle(.secondary).font(.system(size:13))
                Text(due ? t("Due","到期") : String(r.next.suffix(5))).monospacedDigit()
                    .foregroundStyle(due ? Color.orange : Color.secondary).frame(width:52,alignment:.trailing)
            }
            Button(t("Rate…","评分…")) { m.review(p) }
                .accessibilityLabel(t("Rate \(p.label)","为 \(p.label) 评分"))
                .disabled(m.readOnly)
        }.padding(.horizontal,7).frame(height:42)
            .background(selected ? accent.opacity(0.13) : Color.clear,in:RoundedRectangle(cornerRadius:7))
    }
    private var assistantButton: some View {
        Button { m.desk?.showAssistant() } label: {
            Label(t("AI Assistant", "AI 助手"), systemImage:"sparkles")
        }.controlSize(.regular).disabled(m.running)
    }
    private func review(_ p: Problem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(p.label).font(.system(size:19,weight:.semibold)).lineLimit(2)
            if let r = m.book.latest[p.id] {
                Text(t("Last practice \(r.date) · \(m.lang.label(r.level)) · Due \(r.next)", "上次练习 \(r.date)　·　\(m.lang.label(r.level))　·　原计划 \(r.next)")).foregroundStyle(.secondary)
            } else { Text(t("First practice", "第一次记录练习")).foregroundStyle(.secondary) }
            ForEach(Level.allCases, id: \.self) { l in
                Button { m.grade(l) } label: {
                    HStack(spacing: 10) {
                        Circle().fill(l == .red ? Color.red : (l == .yellow ? .yellow : .green)).frame(width: 9, height: 9)
                        Text(m.lang.label(l)).fontWeight(.semibold)
                        Text(l == .red ? t("Missed the idea", "还没掌握思路") : (l == .yellow ? t("Got stuck on the code", "思路清楚，代码有卡点") : t("Solved independently", "可以独立写对")))
                            .foregroundStyle(.secondary)
                        Spacer()
                        let days = m.settings.intervals[l]
                        Text(t(days == 1 ? "In 1 day" : "In \(days) days", "\(days) 天后")).monospacedDigit()
                        Image(systemName: "chevron.right").font(.system(size:13)).foregroundStyle(.secondary)
                    }.padding(.vertical, 10).padding(.horizontal, 8).contentShape(Rectangle())
                }.buttonStyle(.bordered)
            }
            HStack {
                Button(t("Back", "返回")) { m.current = nil; focused = true; if m.active != nil { m.desk?.finishAction() } }.keyboardShortcut(.cancelAction)
                Spacer()
                if let last = m.book.latest[p.id] {
                    Button(t("Log again · \(m.lang.label(last.level))", "按上次评级记录 · \(m.lang.label(last.level))")) { m.grade(last.level) }
                }
                Button(t("Start practice", "开始练习")) { m.show(p) }
            }
        }.disabled(m.saving)
    }
}

extension Level {
    var color: Color { self == .red ? .red : self == .yellow ? .orange : .green }
}
