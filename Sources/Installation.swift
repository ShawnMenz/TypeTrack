import Foundation
import Darwin

struct AppVersion: Comparable, CustomStringConvertible {
    let numbers: [Int]
    var description: String { numbers.map(String.init).joined(separator:".") }
    static var development: Bool { Bundle.main.infoDictionary?["TypeTrackDevelopment"] as? Bool == true }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0" }
    static var current: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.3.0"
    }
    static func displayVersion(_ version: String, build: String, development: Bool) -> String {
        development ? "\(version) (\(build))" : version
    }
    static var display: String { displayVersion(current, build:build, development:development) }
    init?(_ version: String) {
        let parts = version.split(separator:".", omittingEmptySubsequences:false)
        let parsed = parts.compactMap { Int($0) }
        guard parts.count == 3, parsed.count == 3, parsed.allSatisfy({ $0 >= 0 }),
              parsed.map(String.init).joined(separator:".") == version else { return nil }
        numbers = parsed
    }
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.numbers.lexicographicallyPrecedes(rhs.numbers) }
}

enum Installation {
    #if TYPETRACK_DEV_INSTALLER
    static let identifier = "local.typetrack.TyporaCompanion.dev"
    #else
    static let identifier = "local.typetrack.TyporaCompanion"
    #endif
    static let filename = "TypeTrack.app"
    private static let fs = FileManager.default
    static var invalid: NSError { NSError(domain:"TypeTrack.Install", code:1, userInfo:[
        NSLocalizedDescriptionKey:"Unexpected application, version, or package contents. Installation stopped."]) }

    static func isDevelopment(_ url:URL) -> Bool {
        guard let data = try? Data(contentsOf:url.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any] else { return false }
        return info["TypeTrackDevelopment"] as? Bool == true
    }
    static func inspect(_ url: URL) throws -> AppVersion {
        let info = url.appendingPathComponent("Contents/Info.plist")
        let binary = url.appendingPathComponent("Contents/MacOS/TypeTrack")
        for file in [url, info.deletingLastPathComponent(), info, binary.deletingLastPathComponent(), binary] {
            guard try file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink == false else { throw invalid }
        }
        guard let plist = try PropertyListSerialization.propertyList(from:Data(contentsOf:info),format:nil) as? [String:Any],
              plist["CFBundleIdentifier"] as? String == identifier, plist["CFBundleExecutable"] as? String == "TypeTrack",
              plist["CFBundlePackageType"] as? String == "APPL", fs.isExecutableFile(atPath:binary.path),
              let string = plist["CFBundleShortVersionString"] as? String, let version = AppVersion(string) else { throw invalid }
        return version
    }
    @discardableResult static func run(_ path: String,_ args: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath:path)
        process.arguments = args
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let string = String(data:data,encoding:.utf8) else { throw invalid }
        return string
    }
    static func verify(_ bundle: URL, version: AppVersion) throws {
        guard try inspect(bundle) == version else { throw invalid }
        try run("/usr/bin/codesign", ["--verify","--deep","--strict","-R=identifier \"\(identifier)\"",bundle.path])
    }
    /// Staging lives on the same volume as the destination. The only operation
    /// changing the installed path is an atomic exchange or exclusive rename.
    static func install(_ source: URL, at destination: URL, expected: AppVersion, allowSame: Bool = false) throws {
        guard source.standardizedFileURL != destination.standardizedFileURL, destination.pathExtension == "app" else { throw invalid }
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".typetrack-\(UUID().uuidString)")
        try fs.createDirectory(at:staging,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fs.removeItem(at:staging) }
        let incoming = staging.appendingPathComponent(filename)
        try fs.copyItem(at:source,to:incoming)
        try verify(incoming, version: expected)
        let exists = fs.fileExists(atPath:destination.path)
        if exists {
            let installed = try inspect(destination)
            guard installed < expected || (allowSame && installed == expected) else { throw invalid }
        }
        let flags = exists ? RENAME_SWAP : RENAME_EXCL
        guard renamex_np(incoming.path,destination.path,UInt32(flags)) == 0 else {
            throw NSError(domain:NSPOSIXErrorDomain,code:Int(errno))
        }
    }
    // Restrict legacy cleanup to timestamped names produced by Build.command
    // in the same installation directory. Never search or remove user folders.
    static func olderCopies(beside current: URL) throws -> [URL] {
        let version = try inspect(current)
        try verify(current,version:version)
        let siblings = try fs.contentsOfDirectory(at: current.deletingLastPathComponent(), includingPropertiesForKeys:nil)
        return siblings.filter { item in
            guard item.lastPathComponent != current.lastPathComponent,
                  item.lastPathComponent.range(of: #"^TypeTrack-\d{8}-\d{6}\.app$"#,options:.regularExpression) != nil,
                  let other = try? inspect(item), other <= version, isDevelopment(item) == isDevelopment(current) else { return false }
            return (try? verify(item,version:other)) != nil
        }
    }
}

#if LOCAL_INSTALLER
@main enum LocalInstall {
    static func main() throws {
        let app = URL(fileURLWithPath:CommandLine.arguments[1])
        let target = URL(fileURLWithPath:CommandLine.arguments[2])
        let version = try Installation.inspect(app)
        try Installation.install(app,at:target,expected:version,allowSame:true)
    }
}
#endif
