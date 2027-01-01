import AppKit
import ApplicationServices

/// These read-only WindowManager preferences are hints. The overlay behavior
/// itself is public AppKit functionality and works even if a key is missing.
struct StageManagerState: Equatable {
    var enabled: Bool
    var autoHide: Bool
    static let off = Self(enabled:false,autoHide:false)

    static var current: Self {
        func flag(_ name:String) -> Bool {
            (CFPreferencesCopyAppValue(name as CFString,"com.apple.WindowManager" as CFString) as? NSNumber)?.boolValue ?? false
        }
        return Self(enabled:flag("GloballyEnabled"), autoHide:flag("AutoHide"))
    }

    func workArea(screen:CGRect, visible:CGRect) -> CGRect {
        guard enabled && !autoHide else { return visible }
        // macOS doesn't publish the exact width of the thumbnail strip. Reserve
        // a bounded margin, leaving room for both documents on small displays.
        let width = min(max(0,visible.width-840), min(168,max(108,ceil(screen.width * 0.08))))
        let dockOnLeft = visible.minX - screen.minX > 24
        return CGRect(x:visible.minX + (dockOnLeft ? 0 : width),y:visible.minY,
                      width:visible.width - width,height:visible.height)
    }
}

/// AppKit coordinates throughout. Only convert at the boundary with other apps.
struct PracticeLayout {
    let note: CGRect
    let browser: CGRect
    let controls: CGRect
    let chat: CGRect?
    var sharesNote: Bool { chat == note }

    init(visibleFrame frame: CGRect, chatting: Bool) {
        let gap: CGFloat = 8
        let work = frame.insetBy(dx:gap,dy:gap)
        let left = min(max(floor((work.width-gap)*0.4), 432),max(400,work.width-gap-320),work.width-100)
        let right = work.width-left-gap
        browser = CGRect(x:work.minX+left+gap,y:work.minY,width:right,height:work.height)
        controls = CGRect(x:work.minX,y:work.minY,width:min(left,490),height:60)
        let column = CGRect(x:work.minX,y:controls.maxY+gap,width:left,height:work.height-controls.height-gap)
        if !chatting {
            note = column
            chat = nil
        } else if left >= 1000 {
            // On an ultrawide screen the left column already fits two full-height windows.
            let width = min(580, floor(left * 0.45))
            note = CGRect(x:column.minX,y:column.minY,width:left-width-gap,height:column.height)
            chat = CGRect(x:note.maxX+gap,y:work.minY,width:width,height:work.height)
        } else if column.height < 785 || left < 420 {
            // The assistant temporarily occupies the note pane. Esc brings the document back.
            note = column
            chat = column
        } else {
            let height = min(630,max(500, floor((column.height-gap)*0.54)))
            chat = CGRect(x:column.minX,y:column.minY,width:left,height:height)
            note = CGRect(x:column.minX,y:column.minY+height+gap,width:left,height:column.height-height-gap)
        }
    }
    static func topLeft(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x:rect.minX, y:primaryTop-rect.maxY, width:rect.width, height:rect.height)
    }
}

enum NoteAccess {
    static var allowed: Bool { AXIsProcessTrusted() }
    static func request() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
    }
    static func matches(_ document: String, file: URL) -> Bool {
        let candidate = document.hasPrefix("/") ? URL(fileURLWithPath:document) : URL(string:document)
        guard let candidate, candidate.isFileURL, candidate.host == nil || candidate.host == "" || candidate.host == "localhost" else { return false }
        return candidate.standardizedFileURL.resolvingSymlinksInPath().path == file.standardizedFileURL.resolvingSymlinksInPath().path
    }
    private static func value(_ element: AXUIElement,_ attr: String) -> CFTypeRef? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element,attr as CFString,&ref) == .success else { return nil }
        return ref
    }
    static func windows(_ pid: pid_t) -> [AXUIElement]? {
        guard allowed else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.35)
        return value(app,kAXWindowsAttribute) as? [AXUIElement]
    }
    static func document(_ element: AXUIElement) -> String? {
        if let document = value(element,kAXDocumentAttribute) as? String { return document }
        if let url = value(element,kAXURLAttribute) as? URL { return url.absoluteString }
        return value(element,kAXURLAttribute) as? String
    }
    static func window(for file: URL, in windows: [AXUIElement]) -> AXUIElement? {
        let matching = windows.filter { w in document(w).map { matches($0,file:file) } == true }
        return matching.count == 1 ? matching[0] : nil
    }
    static func alreadyOpen(_ file:URL) -> Bool {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier:EditorWindow.bundle)
        for app in apps {
            // Avoid migrating a note if a running editor might have unsaved changes.
            guard let list = windows(app.processIdentifier) else { return true }
            if list.contains(where: { document($0).map { matches($0,file:file) } ?? true }) { return true }
        }
        return false
    }
    static func move(_ window: AXUIElement, file:URL, frame:CGRect) -> Bool {
        guard let path = document(window), matches(path,file:file),
              (value(window,"AXFullScreen") as? Bool) != true,
              (value(window,kAXMinimizedAttribute) as? Bool) != true else { return false }
        var origin = frame.origin
        var size = frame.size
        guard let pos = AXValueCreate(.cgPoint,&origin), let dimensions = AXValueCreate(.cgSize,&size) else { return false }
        _ = AXUIElementSetAttributeValue(window,kAXSizeAttribute as CFString,dimensions)
        let moved = AXUIElementSetAttributeValue(window,kAXPositionAttribute as CFString,pos)
        let resized = AXUIElementSetAttributeValue(window,kAXSizeAttribute as CFString,dimensions)
        return moved == .success && resized == .success
    }
    /// Ask the verified document window to perform its normal close action.
    /// Never send a global shortcut, quit Typora or answer a save dialog.
    static func close(_ window: AXUIElement, file:URL) -> Bool {
        guard let button = value(window,kAXCloseButtonAttribute),
              CFGetTypeID(button) == AXUIElementGetTypeID(),
              let path = document(window), matches(path,file:file) else { return false }
        return AXUIElementPerformAction(button as! AXUIElement,kAXPressAction as CFString) == .success
    }
}
