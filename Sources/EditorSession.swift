import AppKit
import CoreGraphics

/// The document window is identified once, then tracked by process and window ID.
/// Typora can retain closed NSWindows, as well as small panels and menu strips.
struct EditorWindow {
    let id: CGWindowID
    var title: String? = nil
    var visible = true
    var documentSize = true

    static let bundle = "abnerworks.Typora"
    static func snapshot(pid: pid_t, onScreenOnly: Bool = false) -> [Self]? {
        let options: CGWindowListOption = onScreenOnly ? [.optionOnScreenOnly, .excludeDesktopElements] : [.optionAll, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]],
              !list.isEmpty else { return nil }
        return list.compactMap { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
                  info[kCGWindowLayer as String] as? Int == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID else { return nil }
            // Stage Manager scales inactive windows down, including auxiliary panels.
            // Use size for initial selection only, never to drop an already bound ID.
            let bounds = info[kCGWindowBounds as String] as? [String:Any]
            let width = (bounds?["Width"] as? NSNumber)?.doubleValue ?? 0
            let height = (bounds?["Height"] as? NSNumber)?.doubleValue ?? 0
            return Self(id: id, title: info[kCGWindowName as String] as? String,
                        visible: info[kCGWindowIsOnscreen as String] as? Bool ?? false,
                        documentSize: width >= 36 && height >= 45)
        }
    }

    static func beforeOpen() -> Set<CGWindowID> {
        var ids = Set<CGWindowID>()
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundle) {
            if let windows = snapshot(pid: app.processIdentifier) { ids.formUnion(windows.map(\.id)) }
        }
        return ids
    }
}

struct EditorSession {
    let pid: pid_t
    let file: URL
    let previous: Set<CGWindowID>
    private(set) var target: CGWindowID?
    private var samples = 0
    private var misses = 0
    private(set) var uncertain = false

    init(pid: pid_t, file: URL, previous: Set<CGWindowID>) {
        self.pid = pid
        self.file = file
        self.previous = previous
    }

    func matchesQuit(_ bundle: String?, pid: pid_t) -> Bool {
        bundle == EditorWindow.bundle && self.pid == pid
    }

    /// Debounce missing IDs and retained, closed windows separately. Hiding the
    /// whole app or moving to a different Space should not end a session.
    mutating func closed(in snapshot: [EditorWindow]?, hidden: Bool = false, stageManager: Bool = false,
                         front: () -> CGWindowID? = { nil }) -> Bool {
        guard let snapshot, !hidden else { misses = 0; uncertain = true; return false }
        if let target {
            guard let tracked = snapshot.first(where: { $0.id == target }) else {
                uncertain = false
                misses += 1
                return misses >= 2
            }
            misses = 0
            // A sibling becoming visible also happens on minimize and on Space changes.
            uncertain = !tracked.visible
            return false
        }
        let windows = snapshot.filter(\.documentSize)
        samples += 1
        let stem = file.deletingPathExtension().lastPathComponent
        let matched = windows.filter { window in
            guard let title = window.title else { return false }
            return title == stem || title.contains(file.lastPathComponent) || title.hasPrefix(stem + " ")
        }
        // macOS may withhold window titles. Prefer the newly created window.
        let added = windows.filter { !previous.contains($0.id) && $0.visible }
        if matched.count == 1 { target = matched[0].id }
        else if added.count == 1 { target = added[0].id }
        else if samples >= 5 {
            // Opening an existing document can bring its old window forward.
            let visible = windows.filter(\.visible)
            if visible.count == 1 { target = visible[0].id }
            else if windows.count == 1 { target = windows[0].id }
            else if !visible.isEmpty, let id = front(), visible.contains(where: { $0.id == id }) { target = id }
        }
        return false
    }
}
