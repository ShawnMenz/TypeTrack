import SwiftUI
import CryptoKit

struct PublishedRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: URL
        let size: Int
        let digest: String?
    }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]
    static let endpoint = URL(string:"https://api.github.com/repos/ShawnMenz/TypeTrack/releases/latest")!
    static let page = URL(string:"https://github.com/ShawnMenz/TypeTrack/releases/latest")!
    static let archive = "TypeTrack-macOS-universal.zip"
    static let limit = 64 * 1024 * 1024
    static var invalid: ProblemError {
        ProblemError("Release verification failed. Your app was kept.", "版本校验失败，保留了原应用。")
    }
    func stableVersion() throws -> AppVersion {
        guard !draft, !prerelease, tag_name.hasPrefix("v"), let version = AppVersion(String(tag_name.dropFirst())) else { throw Self.invalid }
        return version
    }
    func package() throws -> Asset {
        _ = try stableVersion()
        let url = "https://github.com/ShawnMenz/TypeTrack/releases/download/\(tag_name)/\(Self.archive)"
        guard let asset = assets.first(where: { $0.name == Self.archive }),
              asset.browser_download_url.absoluteString == url,
              (1...Self.limit).contains(asset.size),
              let digest = asset.digest, digest.range(of:#"^sha256:[a-f0-9]{64}$"#,options:.regularExpression) != nil else {
            throw Self.invalid
        }
        return asset
    }
    func verify(_ bytes: Data) throws {
        let asset = try package()
        guard bytes.count == asset.size,
              asset.digest == "sha256:" + SHA256.hash(data:bytes).map({String(format:"%02x",$0)}).joined() else { throw Self.invalid }
    }

    /// Only the GitHub ZIP for TypeTrack is supported. Validate the archive
    /// directory, expanded size and entry types before invoking ditto.
    static func checkContents(_ listing: String) throws {
        let lines = listing.split(separator:"\n")
        guard lines.count > 3, lines.count < 1024 else { throw invalid }
        var size = 0, paths = Set<String>()
        for line in lines.dropFirst(2).dropLast() {
            let parts = line.split(separator:" ",maxSplits:9)
            guard parts.count == 10, let length = Int(parts[3]), (0...Self.limit).contains(length),
                  parts[0].first == "-" || parts[0].first == "d" else { throw invalid }
            let name = String(parts[9])
            guard name.hasPrefix("TypeTrack.app/"), !name.contains("\\"),
                  !name.split(separator:"/").contains(where: { $0 == ".." || $0 == "." }),
                  paths.insert(name.lowercased()).inserted else { throw invalid }
            size += length
            guard size <= Self.limit * 3 else { throw invalid }
        }
        guard paths.contains("typetrack.app/contents/info.plist"),
              paths.contains("typetrack.app/contents/macos/typetrack") else { throw invalid }
    }
    func install(_ data: Data, at destination: URL) throws {
        try verify(data)
        let version = try stableVersion()
        let previous = try Installation.inspect(destination)
        let samePreview = previous == version && Installation.isDevelopment(destination)
        guard previous < version || samePreview else { throw Self.invalid }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:dir) }
        let archive = dir.appendingPathComponent("update.zip")
        try data.write(to:archive,options:.withoutOverwriting)
        try Self.checkContents(Installation.run("/usr/bin/zipinfo",["-l",archive.path]))
        try Installation.run("/usr/bin/ditto",["-x","-k",archive.path,dir.path])
        let incoming = dir.appendingPathComponent(Installation.filename)
        guard !Installation.isDevelopment(incoming) else { throw Self.invalid }
        try Installation.install(incoming,at:destination,expected:version,allowSame:samePreview)
    }
}

private final class ReleaseHost: NSObject, URLSessionTaskDelegate {
    static func allowed(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              let host = url.host else { return false }
        return ["github.com","release-assets.githubusercontent.com","objects.githubusercontent.com"].contains(host)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(task.originalRequest?.url != PublishedRelease.endpoint && Self.allowed(request.url) ? request : nil)
    }
}

enum ReleaseClient {
    static func get(_ url: URL, limit: Int) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 90
        let session = URLSession(configuration:config,delegate:ReleaseHost(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url:url,timeoutInterval:20)
        req.setValue("TypeTrack/\(AppVersion.current)",forHTTPHeaderField:"User-Agent")
        let api = url == PublishedRelease.endpoint
        if api { req.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept") }
        let (bytes,response) = try await session.bytes(for:req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw ProblemError("GitHub is unavailable. Try again later.", "暂时无法从 GitHub 获取更新，请稍后重试。")
        }
        guard api ? response.url == PublishedRelease.endpoint : ReleaseHost.allowed(response.url),
              response.expectedContentLength <= limit else { throw PublishedRelease.invalid }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw PublishedRelease.invalid }
            data.append(byte)
        }
        return data
    }
}

@MainActor final class UpdateController: ObservableObject {
    enum Phase: Equatable { case idle, checking, current, newer, downloading, ready, failed }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var release: PublishedRelease?
    @Published private(set) var failure: Error?
    private var staged: Data?
    private var auto = false
    private var automaticDownload = false
    private var timer: Task<Void,Never>?
    private var worker: Task<Void,Never>?
    private let store: UserDefaults
    private let fetch: (URL, Int) async throws -> Data
    private static let failureKey = "UpdateInstallationFailed"
    static let skippedKey = "UpdateSkippedRelease"
    private static let checkKey = "UpdateLastChecked"
    private static let day: TimeInterval = 24 * 60 * 60
    init(store: UserDefaults = .standard, fetch: @escaping (URL,Int) async throws -> Data = ReleaseClient.get) {
        self.store = store
        self.fetch = fetch
        if store.bool(forKey:Self.failureKey) {
            phase = .failed
            failure = ProblemError("Installation failed. Check that the app folder is writable and try again.", "上次安装失败，请检查应用目录是否可写后重试。")
        }
    }
    var skipped: Bool { !tag.isEmpty && store.string(forKey:Self.skippedKey) == tag }
    var lastCheck: Date? { store.object(forKey:Self.checkKey) as? Date }
    var busy: Bool { phase == .checking || phase == .downloading }
    var tag: String { release?.tag_name ?? "" }
    func configure(enabled: Bool) {
        guard enabled != auto else { return }
        auto = enabled
        timer?.cancel()
        if !enabled {
            if automaticDownload { cancelDownload() }
            return
        }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                self?.checkIfDue()
                try? await Task.sleep(nanoseconds:3_600_000_000_000)
            }
        }
    }
    func checkIfDue(now: Date = Date()) {
        let last = store.object(forKey:Self.checkKey) as? Date ?? .distantPast
        if auto && (now < last || now.timeIntervalSince(last) >= Self.day) { check() }
    }
    func check() {
        guard !busy, phase != .ready else { return }
        phase = .checking
        failure = nil
        release = nil
        worker = Task {
            do {
                let data = try await fetch(PublishedRelease.endpoint, 2_000_000)
                try Task.checkCancellation()
                let found = try JSONDecoder().decode(PublishedRelease.self,from:data)
                let version = try found.stableVersion()
                guard let installed = AppVersion(AppVersion.current) else { throw PublishedRelease.invalid }
                release = found
                store.set(Date(), forKey:Self.checkKey)
                store.removeObject(forKey:Self.failureKey)
                if version < installed || (version == installed && !AppVersion.development) { phase = .current }
                else {
                    phase = .newer
                    if auto && !skipped && !AppVersion.development { download(automatic:true) }
                }
            } catch { if !Task.isCancelled { failure = error; phase = .failed } }
        }
    }
    func download(automatic: Bool = false) {
        guard !AppVersion.development, phase == .newer, let release else { return }
        if !automatic { store.removeObject(forKey:Self.skippedKey) }
        phase = .downloading
        automaticDownload = automatic
        worker = Task {
            do {
                let asset = try release.package()
                let data = try await fetch(asset.browser_download_url,asset.size)
                try Task.checkCancellation()
                try release.verify(data)
                staged = data
                phase = .ready
            } catch {
                if !Task.isCancelled {
                    store.removeObject(forKey: Self.checkKey)
                    automaticDownload = false
                    failure = error; phase = .failed
                }
            }
        }
    }
    func cancelDownload() {
        guard phase == .downloading || phase == .ready else { return }
        store.set(tag,forKey:Self.skippedKey)
        worker?.cancel()
        staged = nil
        automaticDownload = false
        phase = .newer
    }
    func finishOnQuit(at url: URL = Bundle.main.bundleURL) {
        worker?.cancel()
        timer?.cancel()
        guard phase == .ready, let release, let staged else { return }
        do {
            try release.install(staged,at:url)
            store.removeObject(forKey:Self.failureKey)
        } catch {
            store.set(true,forKey:Self.failureKey)
            store.removeObject(forKey:Self.checkKey)
        }
    }
}

struct UpdatePane: View {
    @ObservedObject var controller: UpdateController
    let lang: Language
    @Binding var automatic: Bool
    func t(_ en:String, _ zh:String) -> String { lang.pick(en,zh) }
    private var status: String {
        let tag = controller.tag
        switch controller.phase {
        case .idle: return t("Check for the latest stable release on GitHub.", "从 GitHub 检查最新正式版。")
        case .checking: return t("Checking GitHub…","正在检查更新…")
        case .current: return t("You’re up to date. Latest release: \(tag).", "当前无需更新。已发布的最新版为 \(tag)。")
        case .newer: return controller.skipped ? t("Skipped \(tag). You can still install it manually.", "已跳过 \(tag)，仍可手动安装。") : t("\(tag) is available.", "发现新版本 \(tag)。")
        case .downloading: return t("Downloading and verifying \(tag)…","正在下载并校验 \(tag)…")
        case .ready: return t("\(tag) is ready. Quit TypeTrack and reopen it to use the update.","\(tag) 已就绪，退出 TypeTrack 后会自动安装。重新打开即可使用。")
        case .failed: return controller.failure.map(lang.message) ?? t("Update failed.", "更新失败。")
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Label("TypeTrack  \(AppVersion.current) (\(AppVersion.build))" + (AppVersion.development ? t(" · Development"," · 开发版") : t(" · Stable"," · 正式版")),systemImage:"arrow.triangle.2.circlepath").font(.headline)
                Spacer()
                if controller.busy { ProgressView().controlSize(.small) }
                Button(t("Check for updates", "检查更新")) { controller.check() }
                    .disabled(controller.busy || controller.phase == .ready)
            }
            if let date = controller.lastCheck {
                Text(t("Last checked ","上次检查 ") + date.formatted(date:.abbreviated,time:.shortened))
                    .foregroundStyle(.secondary).font(.system(size:13))
            }
            Text(Bundle.main.bundlePath).font(.system(size:12,design:.monospaced))
                .lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(Bundle.main.bundlePath)
            Text(status).fixedSize(horizontal:false,vertical:true)
                .foregroundStyle(controller.phase == .failed ? Color.orange : Color.secondary)
            if !AppVersion.development && controller.phase == .newer {
                Button(t("Download and install on quit", "下载并在退出时安装")) { controller.download() }
            } else if controller.phase == .ready || controller.phase == .downloading {
                Button(t("Skip this version", "跳过此版本")) { controller.cancelDownload() }
            }
            Divider()
            Toggle(AppVersion.development ? t("Check for stable releases daily", "每天检查新正式版") : t("Automatically update to the latest stable version", "自动更新至最新正式版"),isOn:$automatic)
            Text(AppVersion.development ? t("Development builds only check for updates. Open TypeTrack to install stable releases.",
                    "开发版仅检查更新。请在 TypeTrack 正式版中安装更新。") : t("When enabled, TypeTrack checks GitHub daily while running. A verified update replaces this app on quit. Your notes, settings and Keychain entry stay in place.",
                   "开启后，TypeTrack 运行时每天检查一次 GitHub。校验通过后，退出时会在原位置替换应用，保留笔记、设置和钥匙串条目。"))
                .font(.system(size:14)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Link(t("View releases on GitHub", "查看 GitHub 发布页"),destination:PublishedRelease.page)
        }.padding(.vertical,10)
    }
}
