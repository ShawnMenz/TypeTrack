import SwiftUI
import AppKit

final class LifeCycle: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main struct TypeTrack: App {
    @NSApplicationDelegateAdaptor(LifeCycle.self) var delegate
    @StateObject private var model = Model()
    var body: some Scene {
        Window("TypeTrack", id: "typetrack") {
            Palette(m: model)
                .frame(width: 550)
                .sheet(isPresented: $model.editing) { PreferencesView(model: model) }
                .onAppear { model.start() }
                .onOpenURL { url in
                    model.start()
                    if let route = Route(url) { model.receive(route) }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(model.t("Settings…", "设置…")) { model.editing = true }
                    .keyboardShortcut(",").disabled(model.running)
            }
            CommandGroup(replacing: .newItem) {
                Button(model.t("Open folder…", "打开笔记目录…")) { model.choose() }
                    .keyboardShortcut("o").disabled(model.running)
                Button(model.t("Open dashboard", "查看今日总览")) { model.receive(.hub) }
                    .keyboardShortcut("d").disabled(model.running || model.folder == nil)
            }
        }
    }
}

struct Palette: View {
    @ObservedObject var m: Model
    @FocusState var focused: Bool
    func t(_ en: String, _ zh: String) -> String { m.t(en, zh) }
    let accent = Color(nsColor: .systemTeal)
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.rectangle.stack.fill").foregroundStyle(accent).font(.title2)
                Text("TypeTrack").font(.system(size: 17, weight: .semibold, design: .rounded))
                Spacer()
                if let root = m.folder {
                    Menu {
                        Button(t("Show in Finder", "在 Finder 中显示")) { NSWorkspace.shared.open(root) }
                        Button(t("Switch folder…", "更换笔记目录…")) { m.switchFolder() }
                    } label: { Label(root.lastPathComponent, systemImage:"folder") }
                    .fixedSize().menuStyle(.borderlessButton).disabled(m.running).help(root.path)
                }
                Button { m.editing = true } label: {
                    Image(systemName: "gearshape").font(.title3)
                }.buttonStyle(.plain).disabled(m.running)
                    .help(t("Settings (⌘,)", "设置 (⌘,)")).accessibilityLabel(t("Settings", "设置"))
            }
            if m.folder == nil { welcome }
            else if let p = m.current { review(p) }
            else { home }
            if !m.status.isEmpty {
                HStack {
                    if m.running { ProgressView().controlSize(.small) }
                    Text(m.status).font(.callout).lineLimit(2)
                    Spacer()
                    if m.running { Button(t("Stop", "停止")) { m.stop() } }
                }
            }
            if !m.warning.isEmpty {
                ScrollView {
                    Text(m.warning).frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(.orange).textSelection(.enabled)
                }.frame(height: 60)
            }
        }
        .padding(.horizontal, 25).padding(.top, 29).padding(.bottom, 22)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { focused = true }
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(t("Write LeetCode notes in Typora", "用 Typora 写题解")).font(.system(size: 25, weight: .semibold))
            Text(t("Start with a problem ID. Write your solution in Markdown, then log practice to set your next review.", "输入题号，生成 Markdown 笔记。练完记一次掌握程度，下一次打开总览就能看到到期的题目。"))
                .foregroundStyle(.secondary).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            HStack {
                Image(systemName: "folder")
                TextField(t("Notes folder", "笔记目录"), text: $m.path).textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Button(t("Browse…", "另选目录…")) { m.choose() }
            }.padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            HStack {
                Button { m.editing = true } label: {
                    Label("English / 简体中文", systemImage: "globe")
                }.buttonStyle(.link)
                Spacer()
                Button(t("Use this folder", "使用此目录")) { m.usePath() }
                    .keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }
    }
    private var home: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                TextField(t("Problem ID, slug or LeetCode URL", "题号、题目短名或 LeetCode 链接"), text: $m.query, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...4)
                    .font(.system(size: 16)).focused($focused).disabled(m.running)
                    .onSubmit { m.importInput() }
                Button(Problem.inputs(m.query).count > 1 ? t("Import all", "批量导入") : t("Open", "打开")) { m.importInput() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(m.running || Problem.inputs(m.query).isEmpty)
            }
            .padding(10).background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(focused ? accent.opacity(0.85) : .secondary.opacity(0.3), lineWidth: 1.25))
            HStack {
                Text(t("Paste a list separated by commas or new lines.", "支持粘贴多行或逗号分隔的题单")).foregroundStyle(.secondary)
                Spacer()
                Text(t("⌘ ↩  Open", "⌘ ↩  打开")).foregroundStyle(.secondary)
            }.font(.caption)
            Divider()
            HStack {
                Text(t("Due \(m.book.due.count)", "待复习 \(m.book.due.count)")).fontWeight(.semibold)
                Text(t("New \(m.book.fresh.count)", "未练 \(m.book.fresh.count)")).foregroundStyle(.secondary)
                Spacer()
                Button { m.receive(.hub) } label: {
                    Label(t("Open dashboard in Typora", "在 Typora 看总览"), systemImage: "arrow.up.forward.square")
                }.disabled(m.running)
            }
            if m.book.notes.isEmpty {
                HStack {
                    Text(t("Try", "试一题")).foregroundStyle(.secondary)
                    ForEach(["283. Move Zeroes","1. Two Sum","253. Meeting Rooms II"], id: \.self) { s in
                        Button(s) { m.query = String(s.prefix(while: { $0.isNumber })); m.importInput() }
                            .controlSize(.small).disabled(m.running)
                    }
                }.padding(.vertical, 8)
            } else {
                let results = m.visible
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if results.isEmpty { Text(t("Open to create a new note.", "打开后将新建笔记。")).foregroundStyle(.secondary).padding() }
                        ForEach(results) { p in
                            HStack {
                                Button { m.show(p) } label: {
                                    Text(p.label).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain).help(t("Open in Typora · ", "在 Typora 打开 ") + p.title)
                                if let r = m.book.latest[p.id] {
                                    Text(r.next <= m.book.today ? t("Due", "到期") : String(r.next.suffix(5)))
                                        .foregroundStyle(r.next <= m.book.today ? Color.orange : Color.secondary)
                                        .monospacedDigit().font(.callout)
                                }
                                Button(m.book.latest[p.id].map { m.lang.label($0.level) } ?? t("Log", "记录")) {
                                    m.warning = ""; m.status = ""; m.current = p
                                }.controlSize(.small).help(t("Log practice or change mastery", "记录练习或修改掌握程度"))
                            }.frame(height: 34)
                            Divider()
                        }
                    }.padding(.trailing, 5)
                }.frame(height: 175).disabled(m.running)
            }
        }
    }
    private func review(_ p: Problem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(p.label).font(.title2.weight(.semibold)).lineLimit(2)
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
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 10).padding(.horizontal, 8).contentShape(Rectangle())
                }.buttonStyle(.bordered)
            }
            HStack {
                Button(t("Back", "返回")) { m.current = nil; focused = true }.keyboardShortcut(.cancelAction)
                Spacer()
                if let last = m.book.latest[p.id] {
                    Button(t("Keep rating · \(m.lang.label(last.level))", "已复习，保持\(m.lang.label(last.level))")) { m.grade(last.level) }
                }
                Button(t("Open note", "打开题解")) { m.show(p) }
            }
        }
    }
}
