import SwiftUI

enum ModelAccessError: Error {
    case rejected, restricted
    func message(_ lang:Language) -> String {
        switch self {
        case .rejected: return lang.pick("Key rejected. Return to Settings and check the key. Your saved key is unchanged.",
                                         "新密钥无效，请返回设置检查。原密钥未更改。")
        case .restricted: return lang.pick("Model listing is restricted. Enter a model ID manually if you have access.",
                                           "没有模型列表权限。如有调用权限，可手动添加模型。")
        }
    }
}

struct ModelChoices {
    var catalog: AvailableModels
    var selected: Set<String>
    var manual: [String] = []
    var query = ""
    var onlySelected = false
    init(_ catalog: AvailableModels, saved: [String], replacing: Bool) {
        self.catalog = catalog
        let saved = saved.filter(TutorSettings.validModel)
        let available = Set(catalog.primary + catalog.versions)
        selected = replacing ? Set(saved).intersection(available) : Set(saved)
        if !replacing { manual = saved.filter { !available.contains($0) } }
    }
    var result: [String] {
        (catalog.primary + catalog.versions + manual).filter { selected.contains($0) }
    }
    mutating func add(_ id: String) {
        guard TutorSettings.validModel(id) else { return }
        if !(catalog.primary + catalog.versions + manual).contains(id) { manual.append(id) }
        selected.insert(id)
        query = ""
    }
    func matches(_ ids: [String]) -> [String] {
        let key = query.trimmingCharacters(in:.whitespacesAndNewlines)
        return ids.filter { (!onlySelected || selected.contains($0)) && (key.isEmpty || $0.localizedCaseInsensitiveContains(key)) }
    }
}

@MainActor final class CatalogSelection: ObservableObject {
    @Published var choices: ModelChoices
    @Published var message = ""
    @Published var working = false
    @Published private(set) var mayCommit = false
    var canFinish: Bool { mayCommit && !working && !choices.result.isEmpty }
    @Published var waitingForKey = false
    @Published var manual = ""
    private var job: Task<Void,Never>?
    private var timeout: Task<Void,Never>?
    private var token = UUID()

    init(saved: [String]) { choices = ModelChoices(AvailableModels([]), saved: saved, replacing: false) }
    func stop() {
        token = UUID()
        job?.cancel()
        timeout?.cancel()
        job = nil; timeout = nil
        working = false
    }
    func load(language lang: Language, key: String, saved: [String], replacing: Bool,
              read: @escaping () async throws -> String = { try await APIKey.credential() },
              fetch: @escaping (String) async throws -> AvailableModels = { try await AvailableModels.fetch(key:$0) },
              limit: UInt64 = 30_000_000_000) {
        stop()
        let id = token
        mayCommit = false
        working = true
        waitingForKey = key.isEmpty
        message = ""
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds:limit)
            guard let self, !Task.isCancelled, token == id else { return }
            stop()
            message = waitingForKey
                ? lang.pick("Keychain is waiting. Check for a macOS permission prompt and retry.", "钥匙串尚未响应。请检查 macOS 授权提示后重试。")
                : lang.pick("Model request timed out. Try again.", "获取模型列表超时，请重试。")
        }
        job = Task { [weak self] in
            do {
                let credential: String
                if key.isEmpty { credential = try await read() }
                else { credential = try APIKey.validated(key) }
                guard self?.token == id, !Task.isCancelled else { return }
                self?.waitingForKey = false
                let result = try await fetch(credential)
                guard let self, token == id, !Task.isCancelled else { return }
                mayCommit = true
                choices = ModelChoices(result, saved:saved, replacing:replacing)
                if result.count == 0 { message = lang.pick("No text chat models found. You can add one manually.", "未找到文字对话模型，可手动添加。") }
                stop()
            } catch {
                guard let self, token == id, !Task.isCancelled else { return }
                mayCommit = (error as? ModelAccessError) == .restricted
                message = lang.message(error)
                stop()
            }
        }
    }
}

@MainActor struct ModelPicker: View {
    @StateObject private var state: CatalogSelection
    let lang: Language
    let key: String
    let saved: [String]
    let replacing: Bool
    let done: ([String]?) -> Void
    init(language: Language, key: String, saved: [String], replacing: Bool, done: @escaping ([String]?) -> Void) {
        self.lang = language
        self.key = key
        self.saved = saved
        self.replacing = replacing
        self.done = done
        _state = StateObject(wrappedValue: CatalogSelection(saved:replacing ? [] : saved))
    }
    private func t(_ a: String,_ b: String) -> String { lang.pick(a,b) }
    private func reload() { state.load(language:lang,key:key,saved:saved,replacing:replacing) }
    @ViewBuilder private func group(_ title: String,_ ids: [String]) -> some View {
        let list = state.choices.matches(ids)
        if !list.isEmpty {
            Text(title).font(.system(size:13,weight:.semibold)).foregroundStyle(.secondary).padding(.top,5)
            ForEach(list,id:\.self) { id in
                Toggle(isOn:Binding(get:{state.choices.selected.contains(id)},set:{ on in
                    if on { state.choices.selected.insert(id) } else { state.choices.selected.remove(id) }
                })) {
                    Text(verbatim:id).lineLimit(1).truncationMode(.middle).frame(maxWidth:.infinity,alignment:.leading)
                }.toggleStyle(.checkbox).help(id)
            }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(t("Choose models", "选择常用模型")).font(.system(size:19,weight:.semibold))
                Spacer()
                let n = state.choices.selected.count
                Text(t("\(n) selected","已选 \(n) 个")).foregroundStyle(.secondary)
            }
            Text(t("Choose the text chat models to show in the menu.",
                   "勾选常用的文字对话模型，只有选中的模型会出现在下拉菜单里。"))
                .font(.system(size:14)).foregroundStyle(.secondary)
            if state.working {
                HStack(spacing:12) {
                    ProgressView().controlSize(.small)
                    Text(state.waitingForKey ? t("Waiting for Keychain access…","正在等待钥匙串授权…") : t("Fetching models from OpenAI…","正在获取 OpenAI 模型…"))
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                if !state.message.isEmpty {
                    HStack {
                        Text(state.message).foregroundStyle(.orange).lineLimit(3)
                        Spacer()
                        Button(t("Retry","重试")) { reload() }
                    }.font(.system(size:13))
                }
                if state.mayCommit {
                HStack {
                    TextField(t("Search models","搜索模型"),text:$state.choices.query).textFieldStyle(.roundedBorder)
                    Toggle(t("Selected only","仅看已选"),isOn:$state.choices.onlySelected)
                    Button(t("Clear", "清空")) { state.choices.selected.removeAll() }.buttonStyle(.link)
                }
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:10) {
                        group(t("Text models","文字模型"),state.choices.catalog.primary)
                        group(t("Dated versions","指定日期版本"),state.choices.catalog.versions)
                        group(t("Unverified · manual or no longer listed","未验证 · 手动添加或不在列表中"),state.choices.manual)
                        if state.choices.matches(state.choices.catalog.primary + state.choices.catalog.versions +
                            state.choices.manual).isEmpty {
                            Text(t("No matching models", "没有匹配的模型")).foregroundStyle(.secondary).padding()
                        }
                    }.padding(12)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:9))
                HStack {
                    TextField(t("Add a text model ID manually","手动输入文字模型名称"),text:$state.manual).textFieldStyle(.roundedBorder)
                    Button(t("Add","添加")) { state.choices.add(state.manual); state.manual = "" }
                        .disabled(!TutorSettings.validModel(state.manual))
                }
                } else { Spacer() }
            }
            Divider()
            HStack {
                Text(state.working || !state.mayCommit ? "" : t("Choose at least one model.", "请至少保留一个模型。")).font(.system(size:13)).foregroundStyle(.secondary)
                Spacer()
                Button(t("Cancel","取消")) { state.stop(); done(nil) }.keyboardShortcut(.cancelAction)
                Button(t("Done", "完成")) { done(state.choices.result) }.keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent).disabled(!state.canFinish)
            }
        }.padding(22).font(.system(size:15)).frame(width:548,height:506)
            .onAppear { reload() }.onDisappear { state.stop() }
    }
}
