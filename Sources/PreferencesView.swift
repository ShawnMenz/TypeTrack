import SwiftUI

private final class EditorState: ObservableObject {
    @Published var draft: Preferences
    @Published var days: [String]
    @Published var editingLanguage: Language
    @Published var tab = 0
    @Published var preview = false
    @Published var problem = ""
    @Published var confirmReset = false
    init(_ prefs: Preferences) {
        draft = prefs
        days = Level.allCases.map { String(prefs.intervals[$0]) }
        editingLanguage = prefs.notes
    }
}

@MainActor struct PreferencesView: View {
    @ObservedObject var model: Model
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form: EditorState
    init(model: Model) {
        self.model = model
        _form = StateObject(wrappedValue: EditorState(model.settings))
    }
    func t(_ en: String, _ zh: String) -> String { form.draft.language.pick(en, zh) }
    var valid: Bool { form.days.allSatisfy { Intervals.range.contains(Int($0) ?? 0) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(t("Settings", "设置")).font(.title2.weight(.semibold))
                Spacer()
                Picker("", selection: $form.draft.language) {
                    ForEach(Language.allCases) { lang in Text(lang.name).tag(lang) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 190)
                .onChange(of: form.draft.language) { _ in
                    if form.draft.noteLanguage == nil { form.editingLanguage = form.draft.notes }
                }
            }
            Picker("", selection: $form.tab) {
                Text(t("Practice & import","复习与导入")).tag(0)
                Text(t("Note templates","笔记模板")).tag(1)
            }.labelsHidden().pickerStyle(.segmented)
            if form.tab == 0 { general } else { templates }
            if !form.problem.isEmpty { Text(form.problem).foregroundStyle(.red).font(.callout).lineLimit(2) }
            Divider()
            HStack {
                Text(t("New notes and future ratings only.", "仅影响新笔记与之后的评分。"))
                    .foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button(t("Cancel", "取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(t("Save", "保存")) { save() }.keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent).disabled(!valid)
            }
        }.padding(24).frame(width: 580)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(t("Review intervals", "复习间隔")).font(.headline)
                Spacer()
                Button(t("Reset intervals", "恢复默认间隔")) { form.days = ["1", "3", "7"] }.buttonStyle(.link)
            }
            HStack(spacing: 14) {
                ForEach(0..<3, id: \.self) { i in
                    let level = Level.allCases[i]
                    VStack(alignment: .leading, spacing: 8) {
                        Text(level.dot + "  " + form.draft.language.label(level)).fontWeight(.medium)
                        HStack {
                            TextField("1–3650", text: $form.days[i]).textFieldStyle(.roundedBorder)
                                .accessibilityLabel(form.draft.language.label(level)).monospacedDigit()
                            Text(t("days", "天")).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity)
                }
            }
            if !valid {
                Text(t("Use whole numbers from 1 to 3650.", "请输入 1 到 3650 之间的整数。")).foregroundStyle(.red)
            }
            Divider()
            Picker(t("Language for new notes", "新笔记语言"), selection: $form.draft.noteLanguage) {
                Text(t("Match interface", "跟随界面")).tag(nil as Language?)
                ForEach(Language.allCases) { lang in Text(lang.name).tag(Optional(lang)) }
            }.onChange(of: form.draft.noteLanguage) { _ in form.editingLanguage = form.draft.notes }
            Toggle(t("Look up problems missing from the offline catalog", "联网查找离线索引未收录的题目"), isOn: $form.draft.online)
            Toggle(t("Include the full problem statement", "自动获取完整题面"), isOn: $form.draft.includeStatement)
                .disabled(!form.draft.online)
            Text(form.draft.online
                 ? t("Uses public LeetCode pages. Chinese notes try leetcode.cn first, then English. If unavailable, the note keeps a link.",
                     "仅查询公开内容。中文笔记优先请求力扣中文题面，缺失时尝试英文。获取失败时保留原题链接。")
                 : t("Offline mode skips all requests, including statements.", "离线模式会跳过所有联网请求，包括题面。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 8)
    }
    private var templates: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker(t("Edit", "编辑"), selection: $form.editingLanguage) {
                    ForEach(Language.allCases) { lang in Text(lang.name).tag(lang) }
                }.frame(width: 180)
                Spacer()
                Button(form.preview ? t("Edit Markdown", "编辑 Markdown") : t("Preview #283", "预览第 283 题")) { form.preview.toggle() }
                Button(t("Restore default", "恢复默认模板")) { form.confirmReset = true }
                    .confirmationDialog(t("Replace this template?", "替换当前语言的模板？"), isPresented: $form.confirmReset) {
                        Button(t("Restore", "恢复"), role: .destructive) {
                            form.draft.setTemplate(NoteTemplate.standard(form.editingLanguage), for: form.editingLanguage)
                            form.problem = ""
                        }
                    }
            }
            Group {
                if form.preview {
                    ScrollView {
                        Text(sample).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                    }
                } else {
                    TextEditor(text: Binding(get: { form.draft.template(form.editingLanguage) }, set: {
                        form.draft.setTemplate($0, for: form.editingLanguage)
                        form.problem = ""
                    })).id(form.editingLanguage).padding(5)
                }
            }.font(.system(size: 12, design: .monospaced)).frame(height: 255)
                .background(Color(nsColor: .textBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.secondary.opacity(0.25)))
            Text(t("Edit the body only. TypeTrack adds YAML automatically.", "只需编辑正文，TypeTrack 自动添加 YAML。"))
                .font(.callout).foregroundStyle(.secondary)
            Text(NoteTemplate.fields.map { "{{\($0)}}" }.joined(separator: "  "))
                .font(.system(size: 11, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var sample: String {
        var prefs = form.draft
        prefs.noteLanguage = form.editingLanguage
        let example = Problem(id: 283, slug: "move-zeroes", title: "Move Zeroes", difficulty: "Easy",
                              topic: 2, tags: ["array", "two-pointers"])
        do {
            return try NoteTemplate.render(example, date: Day.today, settings: prefs,
                statement: form.editingLanguage.pick("[Public problem text]", "[公开题面]"))
        } catch { return form.draft.language.message(error) }
    }
    private func save() {
        guard valid else { return }
        form.draft.intervals = Intervals(red: Int(form.days[0])!, yellow: Int(form.days[1])!, green: Int(form.days[2])!)
        do {
            try model.apply(form.draft)
            dismiss()
        } catch { form.problem = form.draft.language.message(error) }
    }
}
