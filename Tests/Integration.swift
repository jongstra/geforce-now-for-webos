#if !TEST
#error("Integration tests require isolated TEST implementations.")
#endif
import Foundation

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
    try require(try await store.read() == nil, "First run should have no saved TV")
    let first = try TVPairing(address:"192.168.1.34",passphrase:"Ab3Xy9")
    try store.save(first)
    try require(try await store.read() == first, "Pairing did not round-trip")
    let second = try TVPairing(address:"10.1.1.1",passphrase:"Test82")
    try store.save(second)
    try require(try await store.read() == second, "Saved pairing did not update")
    try expectFailure("Invalid address") { _ = try TVPairing(address:"1.2.3.4",passphrase:"Ab3Xy9") }
    try expectFailure("Invalid Keychain data") { _ = try TVPairing.decode(Data("invalid".utf8)) }
    try require(try await store.read() == second, "Invalid input displaced a saved TV")
    try store.forget()
    try store.forget()
    try require(try await store.read() == nil, "Forget did not clear pairing")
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

@MainActor private func doneScreen(_ session: TVSession, _ root: URL) async throws {
    let wizard = Wizard(testRoot:root)
    try require(wizard.schedule.source.path == root.appendingPathComponent("worker").path, "Unexpected test helper")
    func waitForIdle() async throws {
        let limit = ContinuousClock.now.advanced(by:.seconds(45))
        while wizard.busy && ContinuousClock.now < limit { try await Task.sleep(for:.milliseconds(25)) }
        try require(!wizard.busy && wizard.problem.isEmpty, "Wizard operation failed")
    }
    func log() throws -> String {
        try String(contentsOf:root.appendingPathComponent("fixture.log"),encoding:.utf8)
    }
    let before = try log()
    wizard.stage = .review
    wizard.hold(session, until:.now.advanced(by:.seconds(60)))
    wizard.install()
    try await waitForIdle()
    let installed = try log()
    try require(wizard.stage == .done && wizard.opened && wizard.session === session, "Lost pairing after install")
    try require(!installed.dropFirst(before.count).contains("Simulated token request"), "Unrequested token fetch")
    wizard.enableWeeklyRenewal()
    wizard.enableWeeklyRenewal()
    try await waitForIdle()
    try require(try log().dropFirst(installed.count) == "Simulated token request\n", "Unexpected TV action on Done")
    try require(wizard.stage == .done && wizard.opened && wizard.confirmed && wizard.session == nil,
                "Done screen renewal did not complete")
    try require(!fm.fileExists(atPath:session.base.path), "Renewal retained pairing files")
    wizard.manage(disable:true)
    try await waitForIdle()
    try require(!wizard.managed, "Turning off renewal from Done failed")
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
    try await TVSession.checkKeyServer(fixture)
    let pairing = Wizard(testRoot:root)
    await pairing.start()
    try require(pairing.pairingAccesses == [0,0] && !pairing.canConnect, "First launch asked for Keychain access")
    try require(pairing.artwork == .ribbon, "Ribbon should be selected on first use")
    try require(LauncherIcon.preferred("unknown") == .ribbon, "Unknown saved icon should fall back to Ribbon")
    for icon in LauncherIcon.allCases {
        try require(LauncherIcon.preferred(icon.rawValue) == icon, "Lost saved icon \(icon.title)")
    }
    let first = try TVPairing(address:"192.168.1.34",passphrase:"Ab3Xy9")
    try pairing.rememberConnectedTV(first)
    pairing.windowClosed()
    pairing.address = ""
    // Simulate overlapping SwiftUI lifecycle callbacks while the Keychain read yields.
    let anotherStart = Task { @MainActor in await pairing.start() }
    await pairing.start()
    await anotherStart.value
    await pairing.start()
    try require(pairing.ip == first.address && pairing.code == first.passphrase && pairing.canConnect &&
                pairing.usingSavedPassphrase && !pairing.passphraseVisible && !pairing.busy &&
                pairing.pairingAccesses == [1,1], "Startup should fill the saved pair once and keep it hidden")
    pairing.togglePassphrase()
    try require(pairing.passphraseVisible && pairing.code == first.passphrase, "Saved passphrase reveal")
    pairing.togglePassphrase()
    try require(!pairing.passphraseVisible && pairing.canConnect, "Hiding passphrase lost input")
    pairing.editPassphrase()
    try require(!pairing.usingSavedPassphrase && pairing.code.isEmpty && !pairing.canConnect, "Edit retained the saved code")
    pairing.code = "New123"
    await pairing.loadPairing()
    try require(pairing.manualOverride && pairing.code == "New123", "An unlock replaced manual input")
    pairing.code = ""
    await pairing.loadPairing()
    try require(pairing.usingSavedPassphrase && pairing.code == first.passphrase &&
                pairing.pairingAccesses == [1,1], "Use saved TV asked twice")
    pairing.back()
    try pairing.rememberConnectedTV(first)
    try require(pairing.pairingAccesses == [1,1], "Unchanged TV triggered another Keychain request")
    pairing.togglePassphrase()
    pairing.changeAddress("192.168.1.35")
    try require(pairing.code.isEmpty && !pairing.passphraseVisible && !pairing.canConnect,
                "A new address reused the old passphrase")
    await pairing.loadPairing()
    try require(pairing.code.isEmpty && !pairing.canConnect, "Wrong TV accepted saved passphrase")
    pairing.problem = ""
    let next = try TVPairing(address:"192.168.1.35",passphrase:"Test82")
    try pairing.rememberConnectedTV(next)
    pairing.back()
    try require(pairing.code == next.passphrase && pairing.pairingAccesses == [1,2], "Updated pairing was not saved once")
    pairing.setRemember(false)
    try pairing.rememberConnectedTV(first)
    pairing.windowClosed()
    await pairing.start()
    try require(!pairing.hasPairing && pairing.ip == first.address && pairing.code.isEmpty &&
                !pairing.canConnect && pairing.pairingAccesses == [1,2], "IP-only preference failed")
    pairing.setRemember(true)
    await pairing.loadPairing()
    try require(!pairing.hasPairing && pairing.code.isEmpty, "Forgotten TV persisted in memory")
    pairing.problem = ""
    try pairing.rememberConnectedTV(first)
    pairing.forgetTV()
    pairing.windowClosed()
    await pairing.start()
    try require(pairing.ip.isEmpty && pairing.lastAddress.isEmpty && !pairing.hasPairing &&
                pairing.code.isEmpty && !pairing.canConnect, "Forget TV left saved details")
    let protected = Wizard(testRoot:root)
    try protected.rememberConnectedTV(first)
    protected.windowClosed()
    protected.cancelNextUnlock()
    let repeatedStart = Task { @MainActor in await protected.start() }
    await protected.start()
    await repeatedStart.value
    await protected.start()
    try require(protected.locked && !protected.canConnect && protected.code.isEmpty &&
                !protected.busy && protected.problem.isEmpty && protected.pairingAccesses == [1,1],
                "Cancelled access should preserve the saved entry without another prompt")
    protected.togglePassphrase()
    try require(protected.passphraseVisible && protected.code.isEmpty && protected.pairingAccesses == [1,1],
                "Eye tried to unlock a protected item")
    protected.code = "New123"
    try require(protected.manualOverride && protected.canConnect, "No one-time option")
    try protected.rememberConnectedTV(TVPairing(address:first.address, passphrase:protected.code), once:true)
    try require(protected.pairingAccesses == [1,1], "One-time connection touched Keychain")
    protected.reset()
    await protected.loadPairing()
    try require(!protected.locked && protected.code == first.passphrase &&
                protected.pairingAccesses == [2,1], "Explicit unlock did not restore the original passphrase")
    protected.windowClosed()
    try require(protected.code.isEmpty && !protected.usingSavedPassphrase, "Closing kept the passphrase")
    try protected.removeTestPairing()
    await protected.start()
    try require(protected.ip == first.address && !protected.hasPairing && !protected.canConnect &&
                protected.code.isEmpty && !protected.busy, "A removed Keychain item left a false saved state")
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
