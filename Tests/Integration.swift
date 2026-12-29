#if !TEST
#error("Integration tests require isolated TEST implementations.")
#endif
import Foundation
import LocalAuthentication

private let fm = FileManager.default
private let token = "ExampleToken08"
private let fixture = "127.0.0.1"

private func require(_ condition: Bool, _ why: String) throws {
    guard condition else { throw SetupFailure("Test failed — " + why) }
}
private func expectFailure(_ why: String, _ operation: () throws -> Void) throws {
    do {
        try operation()
    } catch let error as SetupFailure {
        try require(!error.message.contains(token) && !error.message.contains("Ab3Xy9"), "Error exposed fixture secrets")
        return
    }
    throw SetupFailure("Unexpected success — " + why)
}
private func permissions(_ file: URL) throws -> Int {
    try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int ?? -1
}

@MainActor private func validation() async throws {
    for ip in ["10.0.0.1", "172.16.0.2", "172.31.0.1", "192.168.1.211"] {
        try require(localAddress(ip), "Private address rejected")
    }
    for ip in [fixture,"1.2.3.4","192.168.1.01","public.other","172.32.0.1","10.0.1.256","10.0.0.1\n","10.0.0.1 -i"] {
        try require(!localAddress(ip), "Invalid or public address accepted")
    }
    try require(validCode("Ab3Xy9") && !validCode("123 45") && !validCode("A11"), "Code validation")
    let store = PairingStore()
    try require(try await store.unlock() == nil, "First run should have no saved TV")
    let first = try TVPairing(address:"192.168.1.34",passphrase:"Ab3Xy9")
    try store.save(first, replacing:false)
    try require(try await store.unlock() == first, "Pairing did not round-trip")
    let second = try TVPairing(address:"10.1.1.1",passphrase:"Test82")
    try expectFailure("Accidental overwrite") { try store.save(second, replacing:false) }
    try require(try await store.unlock() == first, "A new pairing replaced the first one")
    try store.save(second, replacing:true)
    try require(try await store.unlock() == second, "Saved pairing did not update")
    try expectFailure("Invalid address") { _ = try TVPairing(address:"1.2.3.4",passphrase:"Ab3Xy9") }
    try expectFailure("Invalid pairing data") { _ = try TVPairing.decode(Data("invalid".utf8)) }
    try require(try await store.unlock() == second, "Invalid input displaced a saved TV")
    try store.forget()
    try store.forget()
    try require(try await store.unlock() == nil, "Forget did not clear pairing")
    let parsed = try TVSession.parseRenewalToken("[Info] Set target device : lgc9\r\n" + token + "\n")
    try require(parsed == token, "Unexpected token parsing")
    for raw in ["","Bad token",token+"\n"+token,"token&foo=1",String(repeating:"0",count:4097)] {
        try expectFailure("Invalid token") { _ = try TVSession.parseRenewalToken(raw) }
    }
    let old = "id : io.github.gfnwebos\n"
    try require(TVSession.originalListed(old + "version : 0.2.0"), "Missing original package")
    for raw in [old+"version : 1.4.3",old+"version : 0.2.01",old+"id : other\nversion : 0.2.0",
                "id : io.github.gfnwebos.other\nversion : 0.2.0"] {
        try require(!TVSession.originalListed(raw), "Wrong package targeted for removal")
    }
}

private func scheduler(_ root: URL, _ received: String) throws {
    let job = Renewal(testRoot: root)
    func inactive() throws {
        try require(!job.configured && !job.installed && !job.loaded && job.status == nil,
                    "Unwanted schedule or leftover worker")
        try require(!fm.fileExists(atPath:job.support.appendingPathComponent("test-marker").path),
                    "Mock token marker left behind")
    }
    try inactive()
    try expectFailure("Inactive refresh") { try job.refresh() }
    try expectFailure("Bad enrollment") { try job.enable(token:"Bad token") }
    try inactive()
    let reject = root.appendingPathComponent("reject")
    try Data().write(to:reject)
    try expectFailure("Failed bootstrap") { try job.enable(token:received) }
    try inactive()
    try fm.removeItem(at:reject)

    try job.enable(token:received)
    try require(job.configured && job.loaded && job.status?.ok == true, "Initial renewal and schedule")
    try require(try permissions(job.support) == 0o700, "Unexpected directory permissions")
    for file in [job.plist, job.state] {
        try require(try permissions(file) == 0o600, "Unexpected status or schedule permissions")
        let bytes = try Data(contentsOf:file)
        try require(bytes.range(of:Data(received.utf8)) == nil, "Token written to job or status")
    }
    let data = try Data(contentsOf:job.plist)
    let plist = try PropertyListSerialization.propertyList(from:data, format:nil) as? [String:Any]
    try require(plist?["Label"] as? String == Renewal.label &&
                plist?["ProgramArguments"] as? [String] == [job.binary.path,"--scheduled"] &&
                plist?["RunAtLoad"] as? Bool == true &&
                plist?["StartCalendarInterval"] as? [String:Int] == ["Hour":12,"Minute":15],
                "Unexpected launch schedule or arguments")
    try job.enable(token:received)
    try job.refresh()
    try require(job.status?.lastSuccess != nil && job.loaded, "Manual renewal")
    try job.disable()
    try job.disable()
    try inactive()
}

@MainActor private func waitForIdle(_ wizard: Wizard) async throws {
    let limit = ContinuousClock.now.advanced(by:.seconds(45))
    while wizard.busy && ContinuousClock.now < limit { try await Task.sleep(for:.milliseconds(25)) }
    try require(!wizard.busy && wizard.problem.isEmpty, "Wizard operation failed")
}

private func macPairingFiles(_ root: URL) throws {
    let vault = MacUnlock(folder:root.appendingPathComponent("Mac storage"))
    let record = vault.folder.appendingPathComponent("TVPairing.v1")
    let first = Data("synthetic record".utf8), second = Data("replacement".utf8)
    try require(try vault.read() == nil, "Empty folder had a Mac pairing")
    try vault.write(first, replacing:false)
    try require(try permissions(vault.folder) == 0o700 && permissions(record) == 0o600, "Mac pairing permissions")
    try expectFailure("First save over an existing Mac pairing") { try vault.write(second, replacing:false) }
    try require(try vault.read() == first, "Could not read the Mac pairing file")
    try vault.write(second)
    try require(try vault.read() == second && fm.contentsOfDirectory(atPath:vault.folder.path).count == 1,
                "Atomic replacement left an old copy")
    try fm.setAttributes([.posixPermissions:0o644], ofItemAtPath:record.path)
    try expectFailure("Insecure file permissions") { _ = try vault.read() }
    try vault.forget()
    try vault.forget()
    try require(try vault.read() == nil, "Mac pairing was not deleted")
    let other = root.appendingPathComponent("stand-in")
    try first.write(to:other)
    try fm.createSymbolicLink(at:record, withDestinationURL:other)
    try expectFailure("Linked record") { _ = try vault.read() }
    try vault.write(second)
    try require(try Data(contentsOf:other) == first, "Write followed a file link")
    let linked = MacUnlock(folder:root.appendingPathComponent("link"))
    try fm.createSymbolicLink(at:linked.folder, withDestinationURL:vault.folder)
    try expectFailure("Linked folder") { try linked.write(first) }
    try expectFailure("Delete through folder link") { try linked.forget() }
    try require(try vault.read() == second, "Linked folder changed stored pairing")
    try vault.forget()

    // Optional real hardware check. A successful silent read is a failure.
    // No interactive prompts, login Keychain items or real credentials.
    if ProcessInfo.processInfo.environment["GFN_TEST_SECURE_ENCLAVE"] == "1" {
        let pair = try TVPairing(address:"192.168.1.34", passphrase:"Ab3Xy9")
        try vault.save(pair, replacing:false)
        defer { try? vault.forget() }
        guard let data = try vault.read() else { throw SetupFailure("No test record") }
        try require(data.range(of:Data(pair.passphrase.utf8)) == nil && data.range(of:Data(pair.address.utf8)) == nil,
                    "Mac pairing contained plaintext")
        let context = LAContext()
        context.interactionNotAllowed = true
        defer { context.invalidate() }
        do {
            _ = try MacUnlock.unprotect(data, context:context)
            throw SetupFailure("Mac unlock accepted a silent read")
        } catch let error as LAError where error.code == .notInteractive {
            print("Secure Enclave required authentication for the test record.")
        }
    }
}

@MainActor private func macPairing(_ root: URL) async throws {
    let first = try TVPairing(address:"192.168.1.34",passphrase:"Ab3Xy9")
    let fresh = try TVPairing(address:first.address,passphrase:"New123")
    let other = try TVPairing(address:"192.168.1.35",passphrase:"Test82")
    let suite = "local.gfnc9.tests." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName:suite) else { throw SetupFailure("No test preferences") }
    defer { defaults.removePersistentDomain(forName:suite) }
    let store = PairingStore()
    func launch() -> Wizard {
        let next = Wizard(testRoot:root, defaults:defaults, pairing:store)
        next.start()
        return next
    }
    var wizard = launch()
    try require(wizard.remember && wizard.canRemember && wizard.connectLabel == "Connect and save",
                "Remember passphrase with Mac unlock must be checked on first launch")
    wizard.start()
    try require(wizard.artwork == .ribbon && LauncherIcon.preferred("unknown") == .ribbon,
                "Ribbon should be the default")
    for icon in LauncherIcon.allCases {
        try require(LauncherIcon.preferred(icon.rawValue) == icon, "Lost saved icon " + icon.title)
    }
    try require(wizard.pairingAccesses == [0,0] && !wizard.canConnect && !wizard.hasPairing,
                "First launch requested a passphrase")
    // An upgrade from a Keychain-only build retains just the address.
    wizard.windowClosed()
    defaults.set(first.address, forKey:"lastTVAddress")
    defaults.set("keychain", forKey:"pairingMethod")
    defaults.set(true, forKey:"hasSavedTVPairing")
    wizard = launch()
    await wizard.unlockWithMac()
    try require(wizard.ip == first.address && !wizard.showUnlock && wizard.connectLabel == "Connect and save" &&
                wizard.code.isEmpty && wizard.pairingAccesses == [0,0], "Old IP hint treated as a saved code")
    try wizard.rememberConnectedTV(first)
    try require(wizard.macPairingReady && wizard.pairingAccesses == [0,1], "Did not save a verified pairing once")
    try require(defaults.string(forKey:"macUnlockTVAddress") == first.address &&
                defaults.string(forKey:"lastTVAddress") == first.address &&
                !(defaults.persistentDomain(forName:suite)?.description.contains(first.passphrase) ?? false),
                "Preferences must store the address without the passphrase")
    wizard.windowClosed()
    wizard = launch()
    wizard.start()
    wizard.updateStatus()
    try require(wizard.showUnlock && wizard.ip == first.address && wizard.pairingAccesses == [0,1] &&
                wizard.code.isEmpty && !wizard.canConnect, "A saved Mac pairing prompted at launch")

    wizard.editPassphrase()
    wizard.code = fresh.passphrase
    await wizard.unlockWithMac()
    try require(wizard.manualOverride && wizard.canConnect && wizard.connectLabel == "Connect once" &&
                wizard.code == fresh.passphrase, "A manual code was replaced or would be saved implicitly")
    try wizard.rememberConnectedTV(fresh, once:true)
    wizard.code = ""
    wizard.useSavedTV()
    try require(wizard.showUnlock && wizard.pairingAccesses == [0,1], "Manual entry accessed storage")

    wizard.cancelNextUnlock()
    await wizard.unlockWithMac()
    wizard.start()
    wizard.updateStatus()
    try require(wizard.showUnlock && wizard.pairingAccesses == [1,1] && wizard.problem.isEmpty &&
                !wizard.busy, "Cancelling retried or lost the saved TV")
    let duplicate = Task { @MainActor [wizard] in await wizard.unlockWithMac() }
    await wizard.unlockWithMac()
    await duplicate.value
    try require(wizard.usingSavedPassphrase && wizard.code == first.passphrase &&
                wizard.pairingAccesses == [2,1] && wizard.canConnect && !wizard.passphraseVisible,
                "Unlock did not use exactly one authentication")
    wizard.togglePassphrase()
    try require(wizard.passphraseVisible && wizard.code == first.passphrase, "Saved passphrase reveal")
    wizard.editPassphrase()
    try require(!wizard.passphraseVisible && wizard.code.isEmpty && !wizard.canConnect, "Edit exposed the code")
    wizard.useSavedTV()
    wizard.back()
    try wizard.rememberConnectedTV(first)
    try require(wizard.code == first.passphrase && wizard.pairingAccesses == [2,1],
                "Editing, Back or retry triggered another prompt")
    wizard.togglePassphrase()
    wizard.changeAddress(other.address)
    await wizard.unlockWithMac()
    try require(wizard.code.isEmpty && !wizard.passphraseVisible && !wizard.canConnect &&
                wizard.pairingAccesses == [2,1], "A different address got the old passphrase")
    wizard.code = other.passphrase
    try require(wizard.manualOverride && wizard.connectLabel == "Connect once", "New TV would replace a pairing")
    try wizard.rememberConnectedTV(other, once:true)
    wizard.code = ""
    wizard.changeAddress(first.address)
    try require(wizard.code == first.passphrase && wizard.pairingAccesses == [2,1], "One-time TV changed storage")
    wizard.togglePassphrase()
    wizard.lockMacPairing()
    wizard.back()
    try require(wizard.showUnlock && !wizard.passphraseVisible && wizard.code.isEmpty &&
                !wizard.canConnect && !wizard.macPairingReady, "Lock retained the unlocked pairing")
    await wizard.unlockWithMac()
    try require(wizard.pairingAccesses == [3,1] && wizard.code == first.passphrase, "Relock did not require a new prompt")
    wizard.editPassphrase()
    wizard.code = fresh.passphrase
    try wizard.rememberConnectedTV(fresh)
    wizard.windowClosed()
    try require(wizard.code.isEmpty && !wizard.usingSavedPassphrase, "Closing kept the passphrase")
    wizard.start()
    await wizard.unlockWithMac()
    try require(wizard.pairingAccesses == [4,2] && wizard.code == fresh.passphrase, "Explicit replacement failed")

    // A Mac without device authentication can still install manually.
    wizard.windowClosed()
    wizard.macAvailable = false
    wizard.start()
    await wizard.unlockWithMac()
    try require(!wizard.showUnlock && !wizard.canRemember && wizard.connectLabel == "Connect",
                "Mac unlock unavailable but still offered")
    try wizard.rememberConnectedTV(first)
    wizard.windowClosed()
    wizard.macAvailable = true
    wizard.start()
    await wizard.unlockWithMac()
    try require(wizard.pairingAccesses == [5,2] && wizard.code == fresh.passphrase,
                "Manual fallback changed the existing pairing")

    // Check the address against the one inside the encrypted record.
    wizard.windowClosed()
    defaults.set(other.address, forKey:"lastTVAddress")
    defaults.set(other.address, forKey:"macUnlockTVAddress")
    wizard = launch()
    await wizard.unlockWithMac()
    try require(!wizard.problem.isEmpty && !wizard.canConnect && wizard.code.isEmpty,
                "Mismatched preferences exposed a passphrase")
    wizard.problem = ""
    wizard.windowClosed()
    defaults.removeObject(forKey:"macUnlockTVAddress")
    wizard = launch()
    try require(wizard.showUnlock && wizard.ip.isEmpty, "Missing hint prevented recovery of a Mac pairing")
    await wizard.unlockWithMac()
    try require(wizard.code == fresh.passphrase && wizard.ip == first.address, "Failed to recover the saved IP")

    wizard.setRemember(false)
    try require(wizard.code.isEmpty && !wizard.hasPairing && !wizard.canRemember, "Opt-out retained a passphrase")
    try wizard.rememberConnectedTV(other)
    wizard.windowClosed()
    wizard = launch()
    try require(!wizard.remember && !wizard.canRemember && !wizard.hasPairing && wizard.ip == other.address &&
                !wizard.canConnect && wizard.connectLabel == "Connect", "Opt-out did not survive a fresh launch")
    wizard.setRemember(true)
    try wizard.rememberConnectedTV(other)
    wizard.windowClosed()
    wizard = launch()
    try require(wizard.remember && wizard.showUnlock && wizard.ip == other.address, "Re-enabling did not persist")
    try wizard.removeTestPairing()
    await wizard.unlockWithMac()
    try require(!wizard.hasPairing && !wizard.problem.isEmpty && wizard.ip == other.address && wizard.code.isEmpty,
                "Missing file left a false saved state")
    wizard.problem = ""
    try wizard.rememberConnectedTV(first)
    wizard.forgetTV()
    wizard.windowClosed()
    wizard = launch()
    try require(wizard.ip.isEmpty && wizard.lastAddress.isEmpty && !wizard.hasPairing && wizard.code.isEmpty,
                "Forget TV left saved details")
}

@MainActor private func reviewRenewal(_ resources: URL, _ root: URL) async throws {
    let wizard = Wizard(testRoot:root)
    let job = wizard.schedule
    let log = root.appendingPathComponent("fixture.log")
    func events() throws -> String { try String(contentsOf:log, encoding:.utf8) }
    func review() throws -> TVSession {
        let session = try TVSession(resources)
        try session.prepare()
        _ = try session.pair(address:fixture, code:"Ab3Xy9")
        wizard.stage = .review
        wizard.hold(session, until:.now.advanced(by:.seconds(90)))
        wizard.updateStatus()
        return session
    }
    let session = try review()
    try require(!wizard.weekly.hasSetup && !wizard.shouldEnroll, "New schedules must be opt-in")
    wizard.install(renewOnly:true)
    try require(!wizard.busy && wizard.session === session, "Renew only bypassed opt-in")

    // A schedule can become active while a review screen is already open.
    wizard.enableOnInstall = true
    try job.enable(token:token)
    wizard.install(renewOnly:true)
    try require(!wizard.busy && wizard.weekly.isOn && !wizard.enableOnInstall && !wizard.shouldEnroll,
                "Existing schedule left a pending enrollment")
    try require(!wizard.weekly.needsAttention && wizard.weekly.detail != nil, "Successful schedule missing")

    try fm.removeItem(at:job.state)
    wizard.updateStatus()
    try require(wizard.weekly.isOn && wizard.weekly.needsAttention, "Missing status looked successful")
    try Data(#"{"lastSuccess":1234567890,"lastAttempt":1234567900,"ok":false}"#.utf8).write(to:job.state)
    wizard.updateStatus()
    try require(wizard.weekly.isOn && wizard.weekly.needsAttention && !wizard.shouldEnroll,
                "Failed request confused with a disabled schedule")
    let before = try events()
    wizard.manage(disable:false)
    try await waitForIdle(wizard)
    try require(try events() == before && !wizard.weekly.needsAttention && wizard.session === session,
                "Renew now should reuse the Mac session without contacting the TV")

    wizard.manage(disable:true)
    try await waitForIdle(wizard)
    try require(!wizard.weekly.hasSetup && !wizard.shouldEnroll && wizard.session === session,
                "Removing renewal in review changed the TV pairing or selected enrollment")
    try job.enable(token:token)
    try fm.removeItem(at:root.appendingPathComponent("active"))
    wizard.updateStatus()
    try require(wizard.weekly.hasSetup && !wizard.weekly.isOn && wizard.weekly.needsAttention &&
                !wizard.shouldEnroll, "Unloaded schedule should offer opt-in recovery")
    try job.enable(token:token)
    wizard.updateStatus()
    wizard.replaceWeeklySession()
    wizard.replaceWeeklySession()
    try await waitForIdle(wizard)
    try require(try events().dropFirst(before.count) == "Simulated token request\n" &&
                wizard.weekly.isOn && wizard.stage == .review && wizard.session === session,
                "Replacing a session should read one token and keep the installer connected")

    let marker = Data(#"{"lastSuccess":1234567890,"lastAttempt":1234567890,"ok":true}"#.utf8)
    try marker.write(to:job.state)
    let reviewed = try events()
    wizard.install()
    try await waitForIdle(wizard)
    let changes = try events().dropFirst(reviewed.count)
    try require(changes.contains("Simulated install") && !changes.contains("Simulated token request") &&
                wizard.stage == .done && wizard.opened && wizard.weekly.isOn && wizard.session == nil,
                "Ordinary GFN update touched the saved TV session or left a pairing open")
    try require(try Data(contentsOf:job.state) == marker && job.loaded, "Update renewed or stopped the schedule")

    // Restore an inactive schedule without reinstalling or removing a TV app.
    try fm.removeItem(at:root.appendingPathComponent("active"))
    let retry = try review()
    let previous = try events()
    wizard.replaceWeeklySession()
    wizard.enableWeeklyRenewal()
    try require(!wizard.busy && !wizard.shouldEnroll, "Inactive setup bypassed opt-in")
    wizard.enableOnInstall = true
    wizard.removeOld = true
    wizard.install(renewOnly:true)
    try require(!wizard.busy && wizard.session === retry, "Renew only accepted a pending removal")
    wizard.removeOld = false
    wizard.install(renewOnly:true)
    try await waitForIdle(wizard)
    try require(try events().dropFirst(previous.count) == "Simulated token request\n" &&
                wizard.weekly.isOn && wizard.stage == .pair && !wizard.shouldEnroll &&
                !fm.fileExists(atPath:retry.base.path), "Restore should leave the TV app alone")
    try job.disable()
}

@MainActor private func doneScreen(_ session: TVSession, _ root: URL) async throws {
    let wizard = Wizard(testRoot:root)
    try require(wizard.schedule.source.path == root.appendingPathComponent("worker").path, "Unexpected test helper")
    func log() throws -> String {
        try String(contentsOf:root.appendingPathComponent("fixture.log"),encoding:.utf8)
    }
    let before = try log()
    wizard.stage = .review
    wizard.hold(session, until:.now.advanced(by:.seconds(60)))
    wizard.install()
    try await waitForIdle(wizard)
    let installed = try log()
    try require(wizard.stage == .done && wizard.opened && wizard.session === session, "Lost pairing after install")
    try require(!installed.dropFirst(before.count).contains("Simulated token request"), "Unrequested token fetch")
    wizard.enableWeeklyRenewal()
    wizard.enableWeeklyRenewal()
    try await waitForIdle(wizard)
    try require(try log().dropFirst(installed.count) == "Simulated token request\n", "Unexpected TV action on Done")
    try require(wizard.stage == .done && wizard.opened && wizard.weekly.isOn && wizard.session == nil,
                "Done screen renewal did not complete")
    try require(!fm.fileExists(atPath:session.base.path), "Renewal retained pairing files")
    wizard.manage(disable:true)
    try await waitForIdle(wizard)
    try require(!wizard.weekly.hasSetup, "Turning off renewal from Done failed")
    let stale = try TVSession(session.resources)
    wizard.hold(stale, until:.now)
    wizard.enableWeeklyRenewal()
    try require(wizard.stage == .done && !wizard.busy && wizard.session == nil &&
                !fm.fileExists(atPath:stale.base.path), "Expired session reused")
    wizard.back()
    try require(wizard.stage == .pair, "Cannot reconnect from Done")
}

@MainActor private func exercise(_ resources: URL, _ root: URL) async throws {
    try await validation()
    try macPairingFiles(root)
    try await macPairing(root)
    try await TVSession.checkKeyServer(fixture)
    let bad = try TVSession(resources)
    defer { bad.clear() }
    try bad.prepare()
    try expectFailure("Incorrect passphrase") { _ = try bad.pair(address:fixture, code:"Ab3Xy8") }
    bad.clear()
    try require(!fm.fileExists(atPath:bad.base.path), "Failed session cleanup")

    let session = try TVSession(resources)
    defer { session.clear() }
    try require(session.appID == "local.gfn.c9test" && session.filename == "local.gfn.c9test_1.4.12_arm.ipk",
                "Unexpected TV application or version")
    try session.prepare()
    try require(try permissions(session.base) == 0o700, "TV key directory permissions")
    let details = try session.pair(address:fixture, code:"Ab3Xy9")
    try require(details.contains("WEBOS4.5") && details.contains("05.50.00") && details.contains("4.10.0"),
                "Unexpected device information")
    try require(session.originalInstalled(), "Old installation missing")
    let received = try session.renewalToken()
    try require(received == token, "Session token read")
    try scheduler(root, received)

    let file = session.base.appendingPathComponent(LauncherIcon.ribbon.directory + session.filename)
    let original = try Data(contentsOf:file)
    try Data("changed".utf8).write(to:file)
    try expectFailure("Changed TV package") { try session.install() }
    try original.write(to:file)
    try session.install()
    try require(session.launch(), "TV app launch")
    try require(session.originalInstalled(), "Original removed without an explicit request")
    try require(session.removeOriginal(), "Removal of 0.2.0")
    try require(!session.originalInstalled() && !session.removeOriginal(), "Original should be absent")
    try require(session.launch(), "New package removed with old one")
    let choices = LauncherIcon.allCases
    try require(choices == [.eclipse, .swirl, .sunset, .orbit, .fold, .racing, .ribbon],
                "Expected Eclipse first, with Ribbon as the seventh option")
    for icon in choices where icon != .ribbon {
        let alternate = session.base.appendingPathComponent(icon.directory + session.filename)
        let variant = try Data(contentsOf:alternate)
        try original.write(to:alternate)
        try expectFailure("Swapped icon package") { try session.install(icon:icon) }
        try variant.write(to:alternate)
        try session.install(icon:icon)
        try require(session.launch(), "Alternative artwork launch for \(icon.title)")
    }
    let log = try String(contentsOf:root.appendingPathComponent("fixture.log"),encoding:.utf8)
    for icon in choices {
        try require(log.contains("SHA-256 " + icon.digest), "Upload integrity for \(icon.title)")
    }
    try require(log.components(separatedBy:"Simulated install").count == choices.count + 1, "Unexpected install count")
    try await doneScreen(session, root)
    try await reviewRenewal(resources, root)
    try require(!fm.fileExists(atPath:session.base.path), "Pairing data left on disk")
}

@main private struct Integration {
    @MainActor static func main() async {
        do {
            let args = CommandLine.arguments
            let resources = URL(fileURLWithPath:args[1])
            if args.last == "--verify" {
                try require(try digest(resources.appendingPathComponent("webOS-tools.tar.gz")) == BuildInfo.toolsDigest,
                            "Unverified test dependencies")
                return
            }
            try await exercise(resources, URL(fileURLWithPath:args[2], isDirectory:true))
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}
