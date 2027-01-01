import Foundation
import CryptoKit

enum UpgradeChecks {
    @MainActor static func run(root: URL, defaults: UserDefaults) async throws -> Int {
        var count = 0
        func check(_ condition: @autoclosure () throws -> Bool,_ name:String) throws {
            guard try condition() else { fatalError(name) }
            count += 1
        }
        func rejects(_ name:String,_ block:() throws -> Void) {
            do { try block(); fatalError(name) } catch { count += 1 }
        }
        try check(AppVersion.displayVersion("0.3.0",build:"77",development:false) == "0.3.0","stable hides internal build")
        try check(AppVersion.displayVersion("0.3.0",build:"77",development:true) == "0.3.0 (77)","developer shows build")
        let fm = FileManager.default
        let testSite = root.appendingPathComponent("Test install")
        try fm.createDirectory(at:testSite,withIntermediateDirectories:true)
        func application(at path: URL, version: String) throws {
            let contents = path.appendingPathComponent("Contents")
            let program = contents.appendingPathComponent("MacOS/TypeTrack")
            try fm.createDirectory(at:program.deletingLastPathComponent(),withIntermediateDirectories:true)
            let info = ["CFBundleIdentifier": Installation.identifier, "CFBundleExecutable":"TypeTrack",
                        "CFBundlePackageType":"APPL","CFBundleShortVersionString":version, "CFBundleVersion":"1"]
            try PropertyListSerialization.data(fromPropertyList:info, format:.xml, options:0)
                .write(to:contents.appendingPathComponent("Info.plist"))
            // Sign a copy of the test runner, never the user's installed app.
            try fm.copyItem(at:URL(fileURLWithPath:CommandLine.arguments[0]),to:program)
            try Installation.run("/usr/bin/codesign",["--force","--sign","-","--identifier",Installation.identifier,path.path])
        }
        let existing = testSite.appendingPathComponent("TypeTrack.app")
        let next = root.appendingPathComponent("Build/TypeTrack.app")
        try application(at:existing,version:"0.2.0")
        try application(at:next,version:"1.0.0")
        let archive = root.appendingPathComponent("update.zip")
        try Installation.run("/usr/bin/ditto",["-c","-k","--norsrc","--noextattr","--keepParent",next.path,archive.path])
        let package = try Data(contentsOf:archive)
        let hash = SHA256.hash(data:package).map{ String(format:"%02x",$0) }.joined()
        let asset = PublishedRelease.archive
        let url = "https://github.com/ShawnMenz/TypeTrack/releases/download/v1.0.0/\(asset)"
        let metadata = """
        {"tag_name":"v1.0.0","draft":false,"prerelease":false,"assets":[{"name":"\(asset)","browser_download_url":"\(url)","size":\(package.count),"digest":"sha256:\(hash)"}]}
        """
        func decode(_ string:String) throws -> PublishedRelease { try JSONDecoder().decode(PublishedRelease.self, from:Data(string.utf8)) }
        let release = try decode(metadata)
        try check(AppVersion("0.10.0")! > AppVersion("0.9.99")!, "semantic version comparisons")
        for bad in ["1.2","-1.0.0","0.1.1-rc.1","1.00.1","../1.2.3"] { try check(AppVersion(bad) == nil, "invalid version \(bad)") }
        for flag in ["draft","prerelease"] {
            rejects("not a stable release") { _ = try decode(metadata.replacingOccurrences(of:"\"\(flag)\":false",with:"\"\(flag)\":true")).stableVersion() }
        }
        rejects("untrusted asset") { _ = try decode(metadata.replacingOccurrences(of:"github.com",with:"example.org")).package() }
        rejects("wrong digest") { try release.verify(Data(repeating:0,count:package.count)) }
        rejects("missing digest") { _ = try decode(metadata.replacingOccurrences(of:"sha256:",with:"none:")).package() }
        let listing = try Installation.run("/usr/bin/zipinfo",["-l",archive.path])
        try PublishedRelease.checkContents(listing)
        rejects("path traversal") { try PublishedRelease.checkContents(listing.replacingOccurrences(of:"Contents/",with:"../Contents/")) }
        rejects("links in archive") { try PublishedRelease.checkContents(listing.replacingOccurrences(of:"-rwx",with:"lrwx")) }
        let duplicate = testSite.appendingPathComponent("TypeTrack-20261230-120000.app")
        try fm.copyItem(at:existing,to:duplicate)
        let unrelated = testSite.appendingPathComponent("MyTypeTrack.app")
        try fm.copyItem(at:existing,to:unrelated)
        try check(try Installation.olderCopies(beside:existing).map(\.lastPathComponent) == [duplicate.lastPathComponent],"only known old app names")
        try fm.removeItem(at:duplicate)
        try fm.removeItem(at:unrelated)
        let unrelatedFile = testSite.appendingPathComponent("notes.md")
        try Data("intact".utf8).write(to:unrelatedFile)
        let broken = root.appendingPathComponent("broken.app")
        try fm.copyItem(at:next,to:broken)
        try Data("broken".utf8).write(to:broken.appendingPathComponent("Contents/MacOS/TypeTrack"))
        rejects("invalid bundle fails safely") { try Installation.install(broken,at:existing,expected:AppVersion("1.0.0")!) }
        rejects("mismatched package version") { try Installation.install(next,at:existing,expected:AppVersion("2.0.0")!) }
        try check(try Installation.inspect(existing) == AppVersion("0.2.0"), "original after failed verification")
        rejects("destination symlink") {
            let link = root.appendingPathComponent("link.app")
            try fm.createSymbolicLink(at:link,withDestinationURL:existing)
            try Installation.install(next,at:link,expected:AppVersion("1.0.0")!)
        }
        var calls = [URL]()
        let mock: (URL,Int) async throws -> Data = { target, _ in
            calls.append(target)
            return target == PublishedRelease.endpoint ? Data(metadata.utf8) : package
        }
        func waitFor(_ test:() -> Bool) async throws {
            for _ in 0..<2000 {
                if test() { return }
                try await Task.sleep(nanoseconds:1_000_000)
            }
            fatalError("async test timed out")
        }
        let controller = UpdateController(store:defaults,fetch:mock)
        controller.configure(enabled:false)
        controller.checkIfDue()
        try check(calls.isEmpty, "no automatic checks without consent")
        controller.check()
        try await waitFor { !controller.busy }
        try check(controller.phase == .newer && calls == [PublishedRelease.endpoint], "manual check only gets metadata")
        controller.download()
        try await waitFor { !controller.busy }
        try check(controller.phase == .ready && calls.last?.absoluteString == url, "verified package ready")
        controller.cancelDownload()
        controller.finishOnQuit(at:existing)
        try check(try Installation.inspect(existing) == AppVersion("0.2.0"),"cancel keeps installed version")
        try check(controller.skipped,"cancel remembers selected release")
        let skipped = UpdateController(store:defaults,fetch:mock)
        skipped.configure(enabled:true)
        skipped.checkIfDue(now:Date().addingTimeInterval(3600))
        try check(calls.count == 2 && !skipped.busy,"skip suppresses hourly download")
        skipped.checkIfDue(now:Date().addingTimeInterval(90000))
        try await waitFor { !skipped.busy }
        try check(skipped.skipped && skipped.phase == .newer && calls.count == 3,"daily metadata check does not reinstall skipped version")
        skipped.configure(enabled:false)
        defaults.removeObject(forKey:UpdateController.skippedKey)
        defaults.removeObject(forKey:"UpdateLastChecked")
        let automatic = UpdateController(store:defaults,fetch:mock)
        automatic.configure(enabled:true)
        try await waitFor { automatic.phase == .ready || automatic.phase == .failed }
        try check(automatic.phase == .ready && calls.count == 5, "automatic download when enabled")
        automatic.finishOnQuit(at:existing)
        try check(try Installation.inspect(existing) == AppVersion("1.0.0"), "quit swaps verified update")
        try check(try fm.contentsOfDirectory(atPath:testSite.path).sorted() == ["TypeTrack.app","notes.md"],"no orphan copy or staging folder")
        try check(try Data(contentsOf:unrelatedFile) == Data("intact".utf8),"preserve other files")
        rejects("never reinstall an older or equal release") { try release.install(package,at:existing) }
        let old = UpdateController(store:defaults) { _,_ in Data(metadata.replacingOccurrences(of:"v1.0.0",with:"v0.2.0").utf8) }
        old.check()
        try await waitFor { !old.busy }
        try check(old.phase == .current, "unpublished preview does not downgrade")
        old.finishOnQuit(at:existing)
        let bad = UpdateController(store:defaults) { target,_ in target == PublishedRelease.endpoint ? Data(metadata.utf8) : Data("wrong".utf8) }
        bad.check()
        try await waitFor { !bad.busy }
        bad.download()
        try await waitFor { !bad.busy }
        try check(bad.phase == .failed,"reject unverified download")
        let modelList = try await AvailableModels.fetch(key:"fixture-only",config:StreamFixture.configuration)
        var choices = ModelChoices(modelList,saved:["o4-mini","gpt-4.1","gpt-image-1"],replacing:false)
        try check(choices.selected == ["o4-mini","gpt-4.1"] && choices.manual == ["gpt-4.1"],"precheck chosen and missing models")
        choices.query = "MINI"
        choices.onlySelected = true
        try check(choices.matches(modelList.primary) == ["o4-mini"], "filter doesn't lose selection")
        choices.selected.remove("gpt-4.1")
        choices.selected.insert("gpt-5.4-mini")
        try check(choices.result == ["gpt-5.4-mini","o4-mini"],"only checked choices reach the menu")
        var tutor = TutorSettings()
        tutor.model = "gpt-4.1"
        try check(tutor.menuModels == ["gpt-4.1"],"preserve older model on migration")
        try tutor.choose(choices.result)
        try check(tutor.model == "gpt-5.4-mini","uncheck active model uses first selected")
        tutor.model = "o4-mini"
        try tutor.choose(choices.result)
        try check(tutor.model == "o4-mini","keep active model if still checked")
        rejects("do not allow empty shortlist") { try tutor.choose([]) }
        rejects("do not save pasted credentials as a model") { try tutor.choose(["sk-example"]) }
        let replacing = ModelChoices(modelList,saved:["gpt-4.1","o4-mini"],replacing:true)
        try check(replacing.selected == ["o4-mini"] && replacing.manual.isEmpty,"key replacement removes obsolete choices")
        var preferences = Preferences()
        var opts = Companion()
        opts.ai = tutor
        opts.autoUpdate = true
        preferences.companion = opts
        try preferences.save(defaults)
        try check(Preferences.load(defaults).live.ai.menuModels == choices.result && Preferences.load(defaults).live.automaticallyUpdates,"persist model menu and updates")
        opts.ai.model = "gpt-image-1"
        opts.ai.selectedModels = ["gpt-image-1","o4-mini","gpt-4o-realtime-preview"]
        preferences.companion = opts
        try preferences.save(defaults)
        let migrated = Preferences.load(defaults).live.ai
        try check(migrated.model == "o4-mini" && migrated.menuModels == ["o4-mini"],"remove previously selected non-chat models")
        opts.ai.selectedModels = nil
        opts.ai.migrateModels()
        try check(opts.ai.model == TutorSettings().model,"reset a legacy non-chat ID")
        choices.add("gpt-image-1")
        try check(!choices.selected.contains("gpt-image-1"), "manual entry rejects image model")
        let cache = CredentialCache()
        let first = try await cache.value { "fixture-one" }
        let reused = try await cache.value { fatalError("unexpected second read") }
        try check(first == reused && cache.hasValue, "reuse credential across requests")
        cache.replace(with: "fixture-two")
        let updated = try await cache.value { fatalError("unexpected read after replacement") }
        try check(updated == "fixture-two", "replace cached credential")
        cache.replace(with: nil)
        try check(!cache.hasValue,"remove cached credential")
        do {
            _ = try await cache.value { throw CancellationError() }
            fatalError("expected read failure")
        } catch { try check(!cache.hasValue, "failed key read is retryable") }
        let stopped = Task {
            try await cache.value { try? await Task.sleep(nanoseconds:40_000_000); return "cancelled" }
        }
        try await Task.sleep(nanoseconds:5_000_000)
        stopped.cancel()
        do {
            _ = try await stopped.value
            fatalError("cached a cancelled read")
        } catch { try check(!cache.hasValue,"cancelled keychain reads never populate the cache") }
        let inFlight = Task {
            try await cache.value { try? await Task.sleep(nanoseconds: 250_000_000); return "obsolete" }
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        cache.replace(with: "replacement")
        do {
            _ = try await inFlight.value
            fatalError("stale key read")
        } catch { try check(cache.hasValue,"late read cannot repopulate an obsolete credential") }
        let fresh = try await cache.value { fatalError("second read") }
        try check(fresh == "replacement", "late keychain result discarded")
        let state = CatalogSelection(saved:[])
        var reads = 0
        state.load(language:.en,key:"fixture",saved:["o4-mini"],replacing:true,read:{fatalError("unexpected keychain read")},fetch:{ _ in modelList })
        try await waitFor { !state.working }
        try check(state.choices.selected == ["o4-mini"],"new key model flow")
        state.load(language:.zh,key:"",saved:choices.result,replacing:false,read:{ reads += 1;return "fixture" },fetch:{ _ in modelList })
        try await waitFor { !state.working }
        try check(reads == 1 && state.choices.result == choices.result,"manual refresh uses keychain and restores multi-select")
        state.load(language:.zh,key:"",saved:choices.result,replacing:false,read:{try await Task.sleep(nanoseconds:100_000_000);return "fixture"},fetch:{_ in fatalError("late request")},limit:1_000_000)
        try await waitFor { !state.working }
        try check(state.message.contains("钥匙串") && state.choices.result == choices.result,"keychain timeout is recoverable")
        return count
    }
}
