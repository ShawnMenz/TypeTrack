import SwiftUI

@MainActor struct TutorView: View {
    @ObservedObject var model: Model
    @ObservedObject var chat: Chat
    @FocusState private var focused: Bool
    @AppStorage(APIKey.verifiedBuildKey) private var verifiedBuild = ""
    private var newBuild: Bool { AppVersion.development && verifiedBuild != APIKey.buildLabel }
    private func t(_ a: String, _ b: String) -> String { model.t(a, b) }
    private let accent = Color(nsColor: .systemTeal)

    var body: some View {
        GeometryReader { size in
            content(compact:size.size.height < 465)
        }
    }

    private func content(compact:Bool) -> some View {
        VStack(spacing: 0) {
            if chat.general || model.active != nil {
                header(chat.general ? nil : model.active, compact:compact)
                Divider()
                if chat.preview {
                    ScrollView {
                        Text(verbatim: chat.excerpt).font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding(12)
                    }.frame(maxHeight:compact ? .infinity : 145)
                    Divider()
                }
                if !compact || !chat.preview { conversation }
                if (newBuild || chat.needsKeyApproval) && !chat.busy && model.hasKey {
                    HStack(spacing:8) {
                        if !chat.needsKeyApproval {
                            Text(t("New build may need access.","新构建可能需要授权。"))
                                .font(.system(size:13)).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Button(t("Unlock Keychain…","解锁钥匙串…")) { chat.unlock(model) }
                            .controlSize(.small)
                            .help(t("Check access without sending your question","只检查访问权限，不发送问题"))
                    }.padding(.horizontal,10).padding(.vertical,6)
                }
                if chat.conflict {
                    Button(t("Reload saved chat…","重新载入已保存的对话…")) { chat.confirmReload = true }
                        .disabled(chat.busy)
                        .confirmationDialog(t("Discard local unsaved answers and reload?", "舍弃本地未保存的回答并重新载入？"),
                                            isPresented:$chat.confirmReload) {
                            Button(t("Reload","重新载入"),role:.destructive) { chat.reload(model) }
                        }
                }
                if !chat.info.isEmpty || !chat.error.isEmpty {
                    HStack {
                        Text(chat.error.isEmpty ? chat.info : chat.error)
                            .foregroundStyle(chat.error.isEmpty ? Color.secondary : Color.orange)
                            .lineLimit(3).textSelection(.enabled)
                        Spacer()
                        Button { chat.info = ""; chat.error = "" } label: { Image(systemName:"xmark") }.buttonStyle(.plain).accessibilityLabel(t("Dismiss notice","关闭提示"))
                    }.font(.system(size:14)).padding(.horizontal, 14).padding(.vertical, 6)
                }
                Divider()
                composer(compact:compact)
            }
        }.font(.system(size: 15)).background(Color(nsColor:.windowBackgroundColor))
        .onAppear { focused = true }
        .onChange(of: chat.focus) { _ in focused = true }
        .onExitCommand { model.desk?.hideChat() }
        .alert(item: $chat.pendingAppend) { turn in
            Alert(title: Text(t("Append to #\(model.active?.id ?? 0)?", "追加到第 \(model.active?.id ?? 0) 题？")),
                  message: Text(t("Save your edits in Typora first. This adds the answer as Markdown at the end of the saved file. If Typora has unsaved changes, copy and paste instead.",
                                  "请先在 Typora 保存。回答将以 Markdown 追加到已保存文件的末尾。如果还有未保存的改动，建议使用复制粘贴。")),
                  primaryButton: .default(Text(t("Append","追加"))) { chat.append(turn, model) },
                  secondaryButton: .cancel(Text(t("Cancel", "取消"))))
        }
    }
    private func header(_ problem: Problem?,compact:Bool) -> some View {
        VStack(alignment: .leading, spacing:compact ? 4 : 9) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(accent)
                if let problem {
                    Menu {
                        ForEach(model.book.notes) { p in Button(p.label) { model.desk?.ask(p) } }
                    } label: { Text(problem.label).font(.system(size:15, weight:.semibold)).lineLimit(1) }
                        .menuStyle(.borderlessButton).disabled(chat.busy).help(t("Switch problem","切换题目"))
                } else {
                    Text(chat.prompt.label(model.lang)).font(.system(size:16,weight:.semibold))
                }
                Spacer()
                if model.sharedPane {
                    Button(t("Note","笔记")) { model.desk?.hideChat() }
                        .help(t("Return to Typora (Esc)","返回 Typora (Esc)"))
                }
                Button { chat.pinned.toggle(); model.desk?.setPin() } label: {
                    Image(systemName: chat.pinned ? "pin.fill" : "pin")
                        .foregroundStyle(chat.pinned ? accent : Color.secondary)
                }.help(t("Keep on top", "保持置顶"))
                 .accessibilityLabel(chat.pinned ? t("Unpin window","取消置顶") : t("Pin window","窗口置顶"))
                Button { model.preferences(2) } label: { Image(systemName:"gearshape") }
                    .help(t("AI settings", "AI 设置")).accessibilityLabel(t("AI settings", "AI 设置"))
                Button { chat.clearConfirmation = true } label: { Image(systemName:"trash") }
                    .accessibilityLabel(t("Clear chat","清空对话")).disabled(chat.busy || chat.turns.isEmpty).help(t("Clear chat","清空对话"))
                    .confirmationDialog(chat.general ? t("Clear this conversation?", "清空这段对话？") : t("Clear this problem’s chat?", "清空这道题的对话？"), isPresented: $chat.clearConfirmation) {
                        Button(t("Clear chat","清空对话"), role: .destructive) { chat.clear(model) }
                    }
            }.buttonStyle(.plain)
            if let problem {
                HStack(spacing: 8) {
                    Toggle(t("Include saved note", "附带已保存笔记"), isOn: $chat.includeNote)
                        .disabled(chat.busy)
                        .onChange(of: chat.includeNote) { _ in chat.refreshNote(model) }
                    if chat.includeNote {
                        Button(chat.preview ? t("Hide","收起") : t("Preview","预览")) {
                            chat.refreshNote(model)
                            chat.preview.toggle()
                        }.buttonStyle(.link).disabled(chat.busy)
                        Button { chat.refreshNote(model) } label: { Image(systemName:"arrow.clockwise") }
                            .buttonStyle(.plain).accessibilityLabel(t("Refresh note","刷新笔记")).help(t("Read the latest saved note","重新读取已保存的笔记"))
                    }
                    Spacer()
                    if !compact {
                        Button(t("Open note","打开笔记")) { model.show(problem) }.controlSize(.small)
                            .disabled(model.running)
                    }
                }.font(.system(size:14))
            }
        }.padding(.horizontal, 16).padding(.vertical,compact ? 6 : 13)
    }
    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 17) {
                    if chat.turns.isEmpty && !chat.busy && chat.partial.isEmpty {
                        if chat.general { studyWelcome } else { welcome }
                    }
                    ForEach(chat.turns) { turn in
                        question(turn.question)
                        answer(turn)
                    }
                    if chat.busy || !chat.partial.isEmpty {
                        if !chat.asking.isEmpty { question(chat.asking) }
                        if chat.busy && chat.partial.isEmpty {
                            HStack(spacing:8) {
                                ProgressView().controlSize(.small)
                                Text(chat.keyPending ? t("Waiting for Keychain… Check for a macOS prompt.","正在等待钥匙串，请查看 macOS 授权提示。") :
                                                     t("Waiting for OpenAI…","正在等待 OpenAI…"))
                            }.font(.system(size:13)).foregroundStyle(.secondary)
                        }
                        if !chat.partial.isEmpty {
                            Text(verbatim: chat.partial).textSelection(.enabled).lineSpacing(3)
                            if !chat.busy { Text(t("Partial answer · not saved", "回答未完成 · 未保存")).font(.system(size:13)).foregroundStyle(.orange) }
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }.padding(16).background(ScrollWatcher(chat:chat))
            }.background(Color(nsColor:.textBackgroundColor))
            .onAppear { if !chat.turns.isEmpty { proxy.scrollTo("bottom") } }
            .overlay(alignment:.bottomTrailing) {
                if !chat.following {
                    Button(t("Latest ↓","回到最新 ↓")) {
                        chat.following = true
                        proxy.scrollTo("bottom", anchor:.bottom)
                    }.padding(9)
                }
            }
            .onChange(of: chat.partial) { _ in if chat.following { proxy.scrollTo("bottom",anchor:.bottom) } }
            .onChange(of: chat.turns.last?.id) { _ in if chat.following { proxy.scrollTo("bottom", anchor:.bottom) } }
            .onChange(of: chat.busy) { _ in if chat.following { proxy.scrollTo("bottom", anchor:.bottom) } }
        }
    }
    private var studyWelcome: some View {
        VStack(alignment:.leading, spacing:14) {
            Text(t("What would you like to learn?", "今天想学点什么？"))
                .font(.system(size:22, weight:.semibold, design:.rounded))
            Text(t("Ask about any topic, or pick a starting point. You can add a goal or time limit before sending.",
                   "直接提问，或选一个方向。发送前可以补充学习目标和可用时间。"))
                .lineSpacing(3).foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
            ForEach([StudyPrompt.today, .concept, .practice]) { option in
                Button {
                    chat.prompt = option
                    focused = true
                } label: {
                    HStack(spacing:10) {
                        Image(systemName:option.symbol).frame(width:22).foregroundStyle(accent)
                        VStack(alignment:.leading,spacing:4) {
                            Text(option.title(model.lang)).fontWeight(.medium).fixedSize(horizontal:false,vertical:true)
                            if option == .today {
                                Text(model.folder == nil || model.readOnly ? t("Choose a notes folder first","请先选择可用的笔记目录") : t("\(model.book.due.count) due · \(model.book.fresh.count) new",
                                       "到期 \(model.book.due.count) 道 · 未练 \(model.book.fresh.count) 道"))
                                    .font(.system(size:13)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName:chat.prompt == option ? "checkmark" : "chevron.right")
                            .font(.system(size:13)).foregroundStyle(chat.prompt == option ? accent : Color.secondary)
                    }.padding(12).background(accent.opacity(chat.prompt == option ? 0.15 : 0.06), in: RoundedRectangle(cornerRadius:10))
                }.buttonStyle(.plain).disabled(option == .today && (model.folder == nil || model.readOnly))
            }
            Text(t("This conversation stays in memory until you clear it, change folders or quit.",
                   "通用对话仅在内存中保留，清空对话、更换目录或退出应用后清除。"))
                .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(.vertical, 8)
    }

    private var welcome: some View {
        VStack(alignment:.leading, spacing: 13) {
            Text(t("Where are you stuck?", "卡在哪一步了？")).font(.system(size: 22, weight:.semibold, design:.rounded))
            Text(t("Save your code in Typora with ⌘S. Ask a question or pick a starting point below.",
                   "先在 Typora 按 ⌘S 保存代码。可以直接提问，也可以选一种方式开始。"))
                .lineSpacing(3).foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
            ForEach([TutorMode.hint, .debug, .interview]) { mode in
                Button {
                    chat.mode = mode
                    focused = true
                } label: {
                    HStack {
                        Image(systemName: mode == .hint ? "lightbulb" : (mode == .debug ? "ladybug" : "bubble.left.and.bubble.right"))
                            .foregroundStyle(accent).frame(width: 20)
                        Text(mode.label(model.lang)).fontWeight(.medium)
                        Spacer()
                        Image(systemName: chat.mode == mode ? "checkmark" : "chevron.right").font(.system(size:13)).foregroundStyle(.secondary)
                    }.padding(10).background(accent.opacity(chat.mode == mode ? 0.14 : 0.055), in: RoundedRectangle(cornerRadius:9))
                }.buttonStyle(.plain)
            }
            if !model.hasKey {
                Button(t("Set up OpenAI API key…","设置 OpenAI API 密钥…")) { model.preferences(2) }.buttonStyle(.link)
            }
        }.padding(.vertical, 8)
    }
    private func question(_ text: String) -> some View {
        Text(verbatim: text).textSelection(.enabled).padding(11)
            .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            .frame(maxWidth:.infinity, alignment:.trailing).padding(.leading, 25)
    }
    private func answer(_ turn: Exchange) -> some View {
        VStack(alignment:.leading, spacing: 9) {
            Label(turn.studyPrompt?.label(model.lang) ?? turn.mode.label(model.lang), systemImage:"sparkles").font(.system(size:14,weight:.medium)).foregroundStyle(accent)
            AnswerText(text:turn.answer,language:model.lang)
            if chat.general, (turn.studyPrompt == .practice || turn.studyPrompt == .concept), chat.suggestions[turn.id]?.isEmpty == true {
                Text(t("No matching cards in the offline catalog.","离线题库中暂无匹配的题目卡片。"))
                    .font(.system(size:13)).foregroundStyle(.secondary)
            }
            if let items = chat.suggestions[turn.id], !items.isEmpty {
                ForEach(items) { p in
                    HStack(spacing:8) {
                        Text(model.lang.difficulty(p.difficulty)).font(.system(size:12, weight:.medium))
                            .foregroundStyle(p.difficulty == "Easy" ? Color.green : p.difficulty == "Medium" ? Color.orange : Color.red)
                        Link(p.label, destination: URL(string:p.address(china:model.settings.chinaSite == true))!).lineLimit(1).truncationMode(.tail).help(p.label)
                        Spacer()
                        if model.folder != nil && !model.readOnly {
                            Button(model.book.notes.contains(where: { $0.id == p.id }) ? t("Open", "打开") : t("Add & open", "添加并打开")) {
                                model.practice(p)
                            }.controlSize(.small).disabled(model.running || chat.busy)
                        }
                    }.padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius:8))
                }
            }
            HStack(spacing: 12) {
                Button(t("Copy","复制")) { chat.copy(turn.answer, model) }
                if !chat.general && !model.readOnly { Button(t("Save to note","存入笔记")) { chat.confirmAppend(turn, model) } }
                if chat.turns.last?.id == turn.id && !chat.busy {
                    Button(turn.studyPrompt == .today ? t("Reuse plan data","复用摘要重生成") : t("Regenerate","重新生成")) { chat.send(model, regenerate:true) }
                    Button(t("Continue","继续")) { chat.send(model, more:true) }.disabled(!chat.includeHistory)
                }
            }.buttonStyle(.link).font(.system(size:13))
        }
    }
    private func composer(compact:Bool) -> some View {
        VStack(spacing:compact ? 5 : 9) {
            HStack {
                if chat.general {
                    Picker(t("Study mode","学习模式"), selection:$chat.prompt) {
                        ForEach(StudyPrompt.allCases.filter { $0 != .today || (model.folder != nil && !model.readOnly) }) { option in Text(option.label(model.lang)).tag(option) }
                    }.labelsHidden().frame(width:174).disabled(chat.busy)
                } else {
                    Picker(t("Mode","模式"), selection:$chat.mode) {
                        ForEach(TutorMode.allCases) { option in Text(option.label(model.lang)).tag(option) }
                    }.labelsHidden().frame(width: 148).disabled(chat.busy)
                }
                Spacer()
                ModelMenu(selection: Binding(get: { model.settings.live.ai.model }, set: { id in
                    do { try model.selectModel(id) }
                    catch { chat.error = model.lang.message(error) }
                }), items: model.settings.live.ai.menuModels, label: t("Model", "模型"))
                    .frame(minWidth:110, maxWidth:220)
                    .disabled(chat.busy)
                    .help(t("Changes the default for both chats", "更改两种助手的默认模型") + " · " + model.settings.live.ai.model)
            }
            HStack(alignment:.bottom, spacing: 9) {
                TextField(chat.general ? chat.prompt.placeholder(model.lang) :
                          (chat.mode == .ask ? t("Ask or follow up…", "提问或继续追问…") : t("Extra details (optional)", "补充信息（可选）")),
                          text:$chat.draft, axis:.vertical)
                    .lineLimit(compact ? 1...3 : 2...6).textFieldStyle(.plain).focused($focused)
                    .onSubmit { if model.hasKey { chat.send(model) } }
                if chat.busy {
                    Button(t("Stop", "停止")) { chat.cancel() }
                } else if !model.hasKey {
                    Button(t("Set up", "设置")) { model.preferences(2) }.buttonStyle(.borderedProminent)
                } else {
                    Button { chat.send(model) } label: { Image(systemName:"arrow.up.circle.fill").font(.title) }
                        .keyboardShortcut(.return, modifiers:.command)
                        .buttonStyle(.plain).foregroundStyle(accent)
                        .help(t("Send (⌘ Return)", "发送（⌘ 回车）")).accessibilityLabel(t("Send","发送"))
                        .disabled((chat.general ? chat.prompt != .today : chat.mode == .ask) && chat.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }.padding(compact ? 7 : 10).background(Color(nsColor:.textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            HStack(spacing:7) {
                if !chat.turns.isEmpty {
                    Toggle(t("Recent chat","近期对话"),isOn:$chat.includeHistory)
                        .disabled(chat.busy)
                        .help(t("Include up to six recent exchanges","附带最近最多六轮问答"))
                }
                Spacer(minLength:0)
                Text(chat.general ? (chat.prompt == .today
                     ? t("OpenAI · review summary","OpenAI · 复习摘要")
                     : t("OpenAI · no notes","OpenAI · 无笔记"))
                     : (chat.includeNote ? t("OpenAI · note #\(model.active?.id ?? 0)","OpenAI · 附带 #\(model.active?.id ?? 0) 笔记")
                       : t("OpenAI · no note","OpenAI · 无笔记")))
                    .lineLimit(2)
                Text("⌘↩").accessibilityHidden(true)
            }.font(.system(size:13)).foregroundStyle(.secondary)
        }.padding(.horizontal,13).padding(.vertical,compact ? 6 : 13)
    }
}

private struct AnswerText: View {
    let text: String
    let language: Language
    var body: some View {
        let blocks = text.components(separatedBy: "```")
        ForEach(blocks.indices, id:\.self) { i in
            if i % 2 == 1 {
                let code = blocks[i].split(separator:"\n", maxSplits:1, omittingEmptySubsequences:false)
                HStack {
                    Text(code.count > 1 ? String(code[0]) : "").foregroundStyle(.secondary)
                    Spacer()
                    Button(language.pick("Copy code","复制代码")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(String(code.last ?? ""),forType:.string)
                    }.buttonStyle(.link)
                }.font(.system(size:13))
                ScrollView(.horizontal) {
                    Text(verbatim: String(code.last ?? "")).font(.system(size:14, design:.monospaced))
                        .textSelection(.enabled).padding(10)
                }.background(.quaternary, in:RoundedRectangle(cornerRadius:8))
            } else {
                let body = blocks[i].trimmingCharacters(in:.newlines)
                if !body.isEmpty {
                    Text((try? AttributedString(markdown: body, options: .init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(body))
                        .lineSpacing(3).textSelection(.enabled).fixedSize(horizontal:false, vertical:true)
                        .environment(\.openURL, OpenURLAction { url in
                            guard url.scheme == "https" else { return .discarded }
                            return .systemAction
                        })
                }
            }
        }
    }
}

/// Only pause following on user scrolling. Stream-driven size changes never count as a gesture.
private struct ScrollWatcher: NSViewRepresentable {
    let chat: Chat
    final class WatchView: NSView {
        weak var chat: Chat?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if window != nil {
                NotificationCenter.default.addObserver(self,selector:#selector(moved(_:)),
                    name:NSScrollView.didLiveScrollNotification,object:nil)
            }
        }
        @objc private func moved(_ event: Notification) {
            guard let scroll = event.object as? NSScrollView, scroll === enclosingScrollView,
                  let document = scroll.documentView else { return }
            let visible = scroll.documentVisibleRect
            chat?.following = document.isFlipped ? visible.maxY >= document.bounds.maxY-28 : visible.minY <= 28
        }
    }
    func makeNSView(context:Context) -> WatchView { WatchView() }
    func updateNSView(_ view:WatchView,context:Context) { view.chat = chat }
}
