import SwiftUI
import ServiceManagement

private final class EditorState: ObservableObject {
    @Published var draft: Preferences
    @Published var days: [String]
    @Published var editingLanguage: Language
    @Published var tab = 0
    @Published var preview = false
    @Published var problem = ""
    @Published var confirmReset = false
    @Published var picking = false
    @Published var matchesKey = false
    var finishAfterChoosing = false
    var commitOnDismiss = false
    @Published var live: Companion
    @Published var apiKey = ""
    @Published var forgetKey = false
    @Published var replacingKey = false
    @Published var access = NoteAccess.allowed
    @Published var login: Bool
    var initialLogin: Bool
    let pendingApproval = SMAppService.mainApp.status == .requiresApproval
    init(_ prefs: Preferences, tab initial: Int) {
        let enabled = SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval
        login = enabled
        initialLogin = enabled
        live = prefs.live
        tab = initial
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
        _form = StateObject(wrappedValue: EditorState(model.settings, tab: model.settingsTab))
    }
    func t(_ en: String, _ zh: String) -> String { form.draft.language.pick(en, zh) }
    @FocusState private var invalidDay: Int?
    var badDay: Int? { form.days.firstIndex { !Intervals.range.contains(Int($0) ?? 0) } }
    var valid: Bool { badDay == nil }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(t("Settings", "设置")).font(.system(size:19,weight:.semibold))
                Spacer()
                Picker(t("Interface language","界面语言"), selection: $form.draft.language) {
                    ForEach(Language.allCases) { lang in Text(lang.name).tag(lang) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 190)
                .onChange(of: form.draft.language) { _ in
                    if form.draft.noteLanguage == nil { form.editingLanguage = form.draft.notes }
                }
            }
            SettingsTabs(selection: $form.tab, titles: [
                t("Practice & import", "复习与导入") + (valid ? "" : " ⚠"), t("Note templates", "笔记模板"),
                t("AI Assistant", "AI 助手"), t("System & keys", "系统与快捷键"), t("Updates", "更新")
            ], equalWidths: form.draft.language == .zh)
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    switch form.tab {
                    case 0: general
                    case 1: templates
                    case 2: tutor
                    case 3: shortcuts
                    default: UpdatePane(controller:model.updater,lang:form.draft.language,automatic:Binding(
                        get:{form.live.automaticallyUpdates},set:{form.live.autoUpdate = $0}))
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,3)
            }.id(form.tab).frame(height:min(385,max(220,(NSScreen.main?.visibleFrame.height ?? 830)-223)))
            if !form.problem.isEmpty {
                Text(form.problem).foregroundStyle(.red).font(.system(size:14)).lineLimit(3).textSelection(.enabled)
            }
            Divider()
            HStack {
                if let badDay {
                    Button(t("Invalid interval · Fix…","复习间隔无效 · 前往修正")) {
                        form.tab = 0
                        DispatchQueue.main.async { invalidDay = badDay }
                    }.buttonStyle(.link).foregroundStyle(.red)
                } else {
                    Text(form.tab < 2 ? t("New notes and future ratings only.", "仅影响新笔记与之后的评分。") :
                        (AppVersion.development ? t("Development","开发版") : "TypeTrack") + "  ·  \(AppVersion.current) (\(AppVersion.build))")
                        .foregroundStyle(.secondary).font(.system(size:13))
                }
                Spacer()
                Button(t("Cancel", "取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(t("Save", "保存")) { save() }.keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent).disabled(!valid)
            }
        }.font(.system(size: 15)).padding(24).frame(width: 646)
        .onChange(of: form.apiKey) { _ in form.matchesKey = false }
        .sheet(isPresented: $form.picking, onDismiss: {
            if form.commitOnDismiss {
                form.commitOnDismiss = false
                save()
            }
        }) {
            ModelPicker(language: form.draft.language, key: form.apiKey, saved: form.live.ai.menuModels,
                        replacing: !form.apiKey.isEmpty && !form.matchesKey) { ids in
                if let ids {
                    do {
                        try form.live.ai.choose(ids)
                        form.matchesKey = true
                        form.commitOnDismiss = form.finishAfterChoosing
                    } catch { form.problem = form.draft.language.message(error) }
                }
                form.picking = false
            }
        }
    }

    private func chooseModels(finish: Bool) {
        form.finishAfterChoosing = finish
        form.commitOnDismiss = false
        form.problem = ""
        form.picking = true
    }
    private var modelSelector: some View {
        VStack(alignment:.leading, spacing:6) {
            HStack(spacing:8) {
                Text(t("Default model", "默认模型")).fixedSize()
                ModelMenu(selection: $form.live.ai.model, items: form.live.ai.menuModels,
                          label: t("Model", "模型"))
                    .frame(maxWidth:.infinity).help(form.live.ai.model)
                Button { chooseModels(finish:false) } label: {
                    Label(t("Manage models…","管理模型…"),systemImage:"checklist")
                }.fixedSize().help(t("Refresh the model list and choose which models to show","重新获取模型列表并勾选要显示的模型"))
                    .disabled(form.forgetKey || (!model.hasKey && form.apiKey.isEmpty))
            }
            if !form.apiKey.isEmpty && !form.matchesKey {
                Text(t("Save to fetch models for this key and choose your favorites.", "点击保存，将通过新密钥获取列表并选择常用模型。"))
                    .font(.system(size:13)).foregroundStyle(.secondary)
            }
        }
    }

    private var tutor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("OpenAI API", systemImage: "key").font(.system(size:15, weight:.semibold))
                if model.hasKey {
                    Text(form.forgetKey ? t("Removal pending","待移除") : t("Saved in Keychain","已存入钥匙串"))
                        .font(.system(size:13)).foregroundStyle(.secondary)
                }
                Spacer()
                if model.hasKey && !form.forgetKey {
                    Button(form.replacingKey ? t("Keep current","保留原密钥") : t("Replace…","更换…")) {
                        form.replacingKey.toggle()
                        form.apiKey = ""
                    }
                }
                if model.hasKey {
                    Button(form.forgetKey ? t("Undo removal","撤销移除") : t("Remove…","移除…")) {
                        form.apiKey = ""
                        form.forgetKey.toggle()
                    }.buttonStyle(.link)
                }
            }
            if (!model.hasKey || form.replacingKey) && !form.forgetKey {
                SecureField(t("Enter an OpenAI API key","输入 OpenAI API 密钥"),text:$form.apiKey)
                    .accessibilityLabel(t("OpenAI API key","OpenAI API 密钥")).textFieldStyle(.roundedBorder)
            }
            if form.forgetKey {
                Text(t("Saving will delete this key from Keychain.", "保存后将从钥匙串移除密钥。")).foregroundStyle(.orange)
            }
            modelSelector
            HStack(spacing:10) {
                Picker(t("Reply language", "回答语言"),selection:$form.live.ai.language) {
                    Text(t("Match interface", "跟随界面")).tag(nil as Language?)
                    ForEach(Language.allCases) { lang in Text(lang.name).tag(Optional(lang)) }
                }.fixedSize()
                Spacer()
                Text(t("Example language","代码示例语言"))
                TextField("Python",text:$form.live.ai.code).textFieldStyle(.roundedBorder).frame(width:111)
                    .accessibilityLabel(t("Example language","代码示例语言"))
            }
            TextField(t("Custom instructions, e.g. ask me to reason first", "自定义指令，例如先引导我思考"), text: $form.live.ai.instructions, axis: .vertical)
                .lineLimit(2...4).textFieldStyle(.roundedBorder)
            Divider()
            Toggle(t("Include the saved Markdown note by default", "默认附带已保存的 Markdown 笔记"), isOn: $form.live.ai.includeNote)
            Toggle(t("Save problem chats in the notes folder (.typetrack/chats)", "在笔记目录保存单题对话（.typetrack/chats）"), isOn: $form.live.ai.keepHistory)
            Text(t("Model lookup contacts OpenAI. Messages may cost money. Saved chats are plain text and may sync with this folder. Turning history off keeps existing files.",
                   "获取模型会连接 OpenAI，发送消息可能产生费用。对话以明文保存，可能随文件夹同步。关闭历史会保留已有文件。"))
                .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(t("Show menu bar icon", "显示菜单栏图标"), isOn: $form.live.menuBar).disabled(form.live.hideDock)
                Toggle(t("Hide Dock icon", "隐藏 Dock 图标"), isOn: $form.live.hideDock)
                    .onChange(of: form.live.hideDock) { on in if on { form.live.menuBar = true } }
                HStack {
                    Toggle(t("Launch at login", "登录时启动"), isOn: $form.login).disabled(AppVersion.development)
                    if form.pendingApproval && form.login { Text(t("Approval pending","等待系统批准")).foregroundStyle(.orange) }
                    Spacer()
                }
                HStack {
                    Label(t("Typora window control","Typora 窗口控制"),systemImage:"macwindow")
                    Spacer()
                    if form.access {
                        Label(t("Allowed","已授权"),systemImage:"checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button(t("Enable Accessibility…","开启辅助功能…")) { NoteAccess.request() }
                    }
                    Button { form.access = NoteAccess.allowed } label: { Image(systemName:"arrow.clockwise") }
                        .accessibilityLabel(t("Recheck access","重新检查权限"))
                }.onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
                    form.access = NoteAccess.allowed
                }
                if !form.access {
                    Text(t("This build needs access to arrange and close notes. You can also manage them manually.",
                           "此构建需要辅助功能权限才能自动排列和关闭笔记。也可手动管理窗口。"))
                        .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                Divider()
                HStack {
                    Text(t("Global shortcuts", "全局快捷键")).font(.system(size:15, weight:.semibold))
                    Spacer()
                    Picker(t("Shortcut modifier","快捷键修饰键"), selection: $form.live.modifier) {
                        ForEach(["⌥", "⌃⌥", "⇧⌥"], id: \.self) { Text($0).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 180)
                }
                let actions = [t("Open TypeTrack","打开主窗口"), t("Ask AI","问 AI"), t("Log practice","记录练习"), t("Next problem","下一题")]
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                    ForEach(0..<4, id: \.self) { index in
                        HStack {
                            if index == 1 {
                                Label(actions[index], systemImage:"sparkles")
                            } else { Text(actions[index]) }
                            Spacer()
                            if model.shortcutConflicts.contains(form.live.modifier + form.live.shortcuts[index]) {
                                Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                                    .help(t("Conflict · in-app only","全局快捷键冲突，仅应用内可用"))
                            }
                            Picker(actions[index], selection: $form.live.shortcuts[index]) {
                                Text(t("Off", "关闭")).tag("")
                                ForEach(HotKeys.choices, id: \.self) { key in Text(form.live.modifier + key).tag(key) }
                            }.labelsHidden().frame(width: 110)
                        }.padding(.trailing, 6)
                    }
                }
            }
            Text(t("Open a problem to show the practice panel. Esc hides the AI window. Quit TypeTrack with ⌘Q.", "选题后自动显示练习面板。Esc 隐藏 AI 窗口，⌘Q 退出 TypeTrack。"))
                .font(.system(size:14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var general: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(t("Review intervals", "复习间隔")).font(.system(size:15, weight:.semibold))
                Spacer()
                Button(t("Reset intervals", "恢复默认间隔")) { form.days = ["1", "3", "7"] }.buttonStyle(.link)
            }
            HStack(spacing: 14) {
                ForEach(0..<3, id: \.self) { i in
                    let level = Level.allCases[i]
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing:7) {
                            Circle().fill(level.color).frame(width:9,height:9)
                            Text(form.draft.language.label(level)).fontWeight(.medium)
                        }
                        HStack {
                            TextField("1–3650", text: $form.days[i]).textFieldStyle(.roundedBorder).frame(width:85).focused($invalidDay,equals:i)
                                .accessibilityLabel(form.draft.language.label(level)).monospacedDigit()
                            Text(t("days", "天")).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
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
            Picker(t("Practice website","练习网站"), selection:Binding(get:{form.draft.chinaSite ?? false},set:{form.draft.chinaSite = $0})) {
                Text("leetcode.com").tag(false)
                Text("leetcode.cn").tag(true)
            }
            Toggle(t("Look up problems missing from the offline catalog", "联网查找离线索引未收录的题目"), isOn: $form.draft.online)
            Toggle(t("Include the full problem statement", "自动获取完整题面"), isOn: $form.draft.includeStatement)
                .disabled(!form.draft.online)
            Text(form.draft.online
                 ? t("Uses public LeetCode pages. Chinese notes try leetcode.cn first, then English. The problem also opens in your browser.",
                     "仅查询公开内容。中文笔记优先请求力扣中文题面，缺失时尝试英文。浏览器会同时打开原题。")
                 : t("Online lookup is off. Practice still opens the problem in your browser.", "已关闭联网查询。开始练习时仍会在浏览器打开原题。"))
                .font(.system(size:14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 8)
    }
    private var templates: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker(t("Edit", "编辑"), selection: $form.editingLanguage) {
                    ForEach(Language.allCases) { lang in Text(lang.name).tag(lang) }
                }.frame(width: 180)
                Spacer()
                Button(form.preview ? t("Edit Markdown", "编辑 Markdown") : t("Generated text · #283", "预览生成文本 · #283")) { form.preview.toggle() }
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
            }.font(.system(size: 14, design: .monospaced)).frame(height: 255)
                .background(Color(nsColor: .textBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.secondary.opacity(0.25)))
            Text(t("Edit the body only. TypeTrack adds YAML automatically.", "只需编辑正文，TypeTrack 自动添加 YAML。"))
                .font(.system(size:14)).foregroundStyle(.secondary)
            HStack {
                Text(t("Place the cursor in the template to insert a field.","将光标移到模板里，再插入变量。"))
                    .font(.system(size:13)).foregroundStyle(.secondary)
                Spacer()
                Menu(t("Insert field","插入变量")) {
                    ForEach(NoteTemplate.fields,id:\.self) { field in
                        Button("{{\(field)}}") {
                            let value = "{{\(field)}}"
                            if let editor = NSApp.keyWindow?.firstResponder as? NSTextView,
                               editor.isEditable, !editor.isFieldEditor, editor.string == form.draft.template(form.editingLanguage) {
                                editor.insertText(value,replacementRange:editor.selectedRange())
                            } else {
                                form.draft.setTemplate(form.draft.template(form.editingLanguage) + value,for:form.editingLanguage)
                            }
                        }
                    }
                }.fixedSize().disabled(form.preview)
            }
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
        var loginChanged = false
        form.draft.intervals = Intervals(red: Int(form.days[0])!, yellow: Int(form.days[1])!, green: Int(form.days[2])!)
        do {
            form.live.ai.model = form.live.ai.model.trimmingCharacters(in: .whitespacesAndNewlines)
            form.live.ai.code = form.live.ai.code.trimmingCharacters(in: .whitespacesAndNewlines)
            try form.live.validate()
            for lang in Language.allCases {
                do { try NoteTemplate.validate(form.draft.template(lang)) }
                catch {
                    form.tab = 1; form.editingLanguage = lang; form.preview = false
                    form.problem = lang.name + " · " + form.draft.language.message(error)
                    return
                }
            }
            if !form.forgetKey && !form.apiKey.isEmpty && !form.matchesKey {
                _ = try APIKey.validated(form.apiKey)
                chooseModels(finish:true)
                return
            }
            let login = SMAppService.mainApp
            let requested = form.login
            if !AppVersion.development && requested != form.initialLogin {
                if requested && login.status != .enabled && login.status != .requiresApproval {
                    try login.register()
                    loginChanged = true
                }
                if !requested && (login.status == .enabled || login.status == .requiresApproval) {
                    try login.unregister()
                    loginChanged = true
                }
            }
            if form.forgetKey { try APIKey.remove(); form.live.ai.selectedModels = nil }
            else if !form.apiKey.isEmpty { try APIKey.set(form.apiKey) }
            form.apiKey = ""
            form.draft.companion = form.live
            try model.apply(form.draft)
            dismiss()
        } catch {
            form.problem = form.draft.language.message(error)
            if loginChanged {
                do {
                    if form.initialLogin { try SMAppService.mainApp.register() }
                    else { try SMAppService.mainApp.unregister() }
                } catch {
                    form.problem += t(" Login item rollback failed.", "登录项未能恢复。")
                }
            }
            if form.initialLogin != (SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval) {
                form.problem += t(" Review the login item in System Settings.", "请在系统设置中检查登录项。")
            }
        }
    }
}

/// Equal-width English segments need more space than the sheet's 598-point
/// content area. Distribute the available width without changing the sheet insets.
private struct SettingsTabs: NSViewRepresentable {
    @Binding var selection: Int
    let titles: [String]
    let equalWidths: Bool

    final class Coordinator: NSObject {
        var selection: Binding<Int>
        init(_ selection: Binding<Int>) { self.selection = selection }
        @objc func picked(_ control: NSSegmentedControl) {
            if control.selectedSegment >= 0 { selection.wrappedValue = control.selectedSegment }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator($selection) }
    func makeNSView(context: Context) -> NSSegmentedControl {
        let tabs = NSSegmentedControl(labels: titles, trackingMode: .selectOne,
                                      target: context.coordinator, action: #selector(Coordinator.picked(_:)))
        tabs.setContentHuggingPriority(.defaultLow, for: .horizontal)
        tabs.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return tabs
    }
    func updateNSView(_ tabs: NSSegmentedControl, context: Context) {
        context.coordinator.selection = $selection
        for (index, title) in titles.enumerated() where tabs.label(forSegment: index) != title {
            tabs.setLabel(title, forSegment: index)
        }
        tabs.segmentDistribution = equalWidths ? .fillEqually : .fillProportionally
        tabs.selectedSegment = selection
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: nsView.intrinsicContentSize.height)
    }
}

/// SwiftUI's menu picker centers a content-sized button even inside a wide frame.
/// Let the native pop-up use the entire space between the label and the checklist.
struct ModelMenu: NSViewRepresentable {
    @Binding var selection: String
    let items: [String]
    let label: String

    final class Coordinator: NSObject {
        var selection: Binding<String>
        init(_ selection: Binding<String>) { self.selection = selection }
        @objc func picked(_ sender: NSPopUpButton) {
            if let value = sender.titleOfSelectedItem { selection.wrappedValue = value }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator($selection) }
    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.setContentHuggingPriority(.defaultLow, for:.horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for:.horizontal)
        button.cell?.lineBreakMode = .byTruncatingMiddle
        button.target = context.coordinator
        button.action = #selector(Coordinator.picked(_:))
        return button
    }
    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.selection = $selection
        button.setAccessibilityLabel(label)
        if button.itemTitles != items {
            button.removeAllItems()
            button.addItems(withTitles:items)
        }
        button.selectItem(withTitle:selection)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width:width, height:nsView.intrinsicContentSize.height)
    }
}
