import AppKit

/// Own a single practice tab, never the user's browser or its other windows.
struct BrowserTarget {
    enum Browser: String {
        case chrome = "com.google.Chrome"
        case safari = "com.apple.Safari"
    }
    let browser: Browser
    let slug: String
    let window: Int
    let tab: Int?
    let china: Bool
    let marker: UUID?
    init?(browser: Browser, slug: String, ids: [String], china:Bool = false, marker:UUID? = nil) {
        self.china = china
        self.marker = marker
        guard Problem.isSlug(slug), !slug.contains(where:\.isNewline),
              ids.count == (browser == .chrome ? 2 : 1), let w = Int(ids[0]), w > 0 else { return nil }
        let t = ids.count == 2 ? Int(ids[1]) : nil
        guard browser == .safari || (t ?? 0) > 0 else { return nil }
        self.browser = browser
        self.slug = slug
        window = w
        tab = t
    }

    static func bounds(_ rect: CGRect) -> String {
        let coords = [rect.minX,rect.minY,rect.maxX,rect.maxY].map { String(Int($0.rounded())) }
        return "{" + coords.joined(separator:", ") + "}"
    }
    static func open(_ browser: Browser, problem: Problem, frame: CGRect, china:Bool = false, marker:UUID? = nil) -> String? {
        guard problem.valid, !problem.slug.contains(where:\.isNewline) else { return nil }
        let url = problem.address(china:china) + (browser == .safari ? marker.map { "#typetrack-\($0.uuidString)" } ?? "" : "")
        let create = browser == .chrome ? """
            set w to make new window
            set URL of active tab of w to "\(url)"
            set handles to {(id of w as text), (id of active tab of w as text)}
            """ : """
            set priorWindows to id of every window
            make new document with properties {URL:"\(url)"}
            set w to front window
            if (id of w) is in priorWindows then return {}
            if (count of tabs of w) is not 1 then return {}
            set handles to {(id of w as text)}
            """
        return """
        tell application id "\(browser.rawValue)"
            with timeout of 6 seconds
            \(create)
            try
                set bounds of w to \(bounds(frame))
            end try
            activate
            return handles
            end timeout
        end tell
        """
    }
    /// Everything checked within one event sequence. Safari has no stable tab ID,
    /// so only touch the original window while it contains one tab.
    func script(moveTo frame: CGRect? = nil, focus:Bool = false) -> String {
        let check = tab.map { id in
            if frame == nil || focus {
                return """
                set targetTab to tab id \(id) of w
                if (id of targetTab as text) is not "\(id)" then return false
                """
            }
            return """
            if (id of active tab of w as text) is not "\(id)" then return false
            set targetTab to active tab of w
            """ } ?? """
            if (count of tabs of w) is not 1 then return false
            set targetTab to current tab of w
            """
        let action = frame.map { "set bounds of w to " + Self.bounds($0) } ?? "close targetTab"
        let base = (china ? "https://leetcode.cn" : "https://leetcode.com") + "/problems/\(slug)"
        let matchMarker = marker.map { "if addr does not end with \"#typetrack-\($0.uuidString)\" then return false" } ?? ""
        var bringToFront = ""
        if focus, let tab {
            bringToFront = """
            repeat with i from 1 to (count of tabs of w)
                if (id of tab i of w as text) is "\(tab)" then
                    set active tab index of w to i
                    exit repeat
                end if
            end repeat
            """
        }
        if focus { bringToFront += "\nset index of w to 1\nactivate" }
        return """
        if application id "\(browser.rawValue)" is not running then return false
        tell application id "\(browser.rawValue)"
            with timeout of 3 seconds
                set w to window id \(window)
                if (id of w as text) is not "\(window)" then return false
                \(check)
                set addr to URL of targetTab
                if addr is missing value then return false
                considering case
                    if addr is not "\(base)" and addr does not start with "\(base)/" then return false
                    \(matchMarker)
                end considering
                \(bringToFront)
                \(action)
                return true
            end timeout
        end tell
        """
    }
}

@MainActor final class ProblemBrowser {
    private var managed: (NSRunningApplication, BrowserTarget)?
    private(set) var manual = false

    private func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source:source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
    func open(_ problem: Problem, frame: CGRect, china:Bool = false) {
        guard let page = URL(string:problem.address(china:china)) else { return }
        manual = true
        managed = nil
        let token = UUID()
        let workspace = NSWorkspace.shared
        guard let app = workspace.urlForApplication(toOpen:page),
              let bundle = Bundle(url:app)?.bundleIdentifier,
              let browser = BrowserTarget.Browser(rawValue:bundle),
              let source = BrowserTarget.open(browser,problem:problem,frame:frame,china:china,marker:token),
              let result = run(source) else {
            workspace.open(page)
            return
        }
        let ids = (0..<result.numberOfItems).compactMap { result.atIndex($0+1)?.stringValue }
        guard let target = BrowserTarget(browser:browser,slug:problem.slug,ids:ids,china:china,marker:browser == .safari ? token : nil),
              let process = NSRunningApplication.runningApplications(withBundleIdentifier:bundle).first else { return }
        managed = (process,target)
        manual = false
    }
    @discardableResult func move(_ frame:CGRect,focus:Bool = false) -> Bool {
        guard let (process,target) = managed, !process.isTerminated else { return false }
        return run(target.script(moveTo:frame,focus:focus))?.booleanValue == true
    }
    func close() -> Bool {
        defer { managed = nil; manual = false }
        guard let (process,target) = managed, !process.isTerminated else { return false }
        return run(target.script())?.booleanValue == true
    }
}
