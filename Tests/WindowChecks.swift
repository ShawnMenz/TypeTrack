import AppKit

/// Exercises WindowServer reporting for the test process's own temporary windows.
/// Requires a logged-in Mac, so enable separately from the headless test suite.
@MainActor enum WindowChecks {
    static func run() async throws -> Int {
        _ = NSApplication.shared
        let pid = ProcessInfo.processInfo.processIdentifier
        func sample() -> [EditorWindow]? { EditorWindow.snapshot(pid:pid) }
        func makeWindow() -> NSWindow {
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:220,height:150),
                                  styleMask:[.titled,.closable], backing:.buffered, defer:false)
            window.isReleasedWhenClosed = false
            window.title = "TypeTrack test"
            window.orderFront(nil)
            return window
        }
        var first: NSWindow? = makeWindow()
        try await Task.sleep(nanoseconds:150_000_000)
        let prior = Set((sample() ?? []).map(\.id))
        var second: NSWindow? = makeWindow()
        let id = CGWindowID(second!.windowNumber)
        var session = EditorSession(pid:pid, file:URL(fileURLWithPath:"/fixture.md"), previous:prior)
        defer { first?.close(); second?.close() }
        try await Task.sleep(nanoseconds:100_000_000)
        guard prior.contains(CGWindowID(first!.windowNumber)) && !session.closed(in:sample()) && session.target == id else {
            throw ProblemError("WindowServer did not report the expected window.", "窗口服务器没有报告预期窗口。")
        }
        first?.close()
        first = nil
        try await Task.sleep(nanoseconds:200_000_000)
        guard !session.closed(in:sample()), !session.closed(in:sample()) else {
            throw ProblemError("Unrelated close ended the session.", "关闭其他窗口错误地结束了练习。")
        }
        second?.close()
        second = nil
        try await Task.sleep(nanoseconds:750_000_000)
        guard !session.closed(in:sample()), session.closed(in:sample()) else {
            throw ProblemError("Document close not detected.", "没有检测到窗口关闭。")
        }
        return 3
    }
}
