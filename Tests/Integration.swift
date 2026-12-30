#if !TEST
#error("Integration tests require isolated TEST implementations.")
#endif
import Foundation
import Darwin
import LocalAuthentication

private var fm: FileManager { .default }
private let token = "ExampleToken08"
private let fixture = "127.0.0.1"

@MainActor final class MemoryPairing: PairingStore {
    private var item: TVPairing?
    private var generation: ino_t = 0
    private var reads = 0, writes = 0
    var accesses: [Int] { [reads, writes] }
    var cancelNextRead = false
    var onUnlock: (() throws -> Void)?

    func revision() -> PairingRevision? {
        guard item != nil else { return nil }
        return PairingRevision(device:1, inode:generation, seconds:0, nanos:0)
    }
    func unlock(_ expected: PairingRevision) async throws -> TVPairing {
        guard revision() == expected, let item else { throw PairingAccess.changed }
        reads += 1
        await Task.yield()
        if cancelNextRead {
            cancelNextRead = false
            throw PairingAccess.cancelled
        }
        try onUnlock?()
        return item
    }
    func save(_ pair: TVPairing, replacing expected: PairingRevision?) async throws -> PairingRevision {
        guard revision() == expected else { throw PairingAccess.changed }
        item = pair
        generation += 1
        writes += 1
        return revision()!
    }
    func forget(_ expected: PairingRevision) throws {
        guard revision() == expected else { throw PairingAccess.changed }
        item = nil
    }
}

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
    let store = MemoryPairing()
    try require(store.revision() == nil, "First run should have no saved TV")
    let first = try TVPairing(address:"192.168.1.34",passphrase:"Ab3Xy9")
    let initial = try await store.save(first, replacing:nil)
    try require(try await store.unlock(initial) == first, "Pairing did not round-trip")
    let second = try TVPairing(address:"10.1.1.1",passphrase:"Test82")
    do {
        _ = try await store.save(second, replacing:nil)
        throw SetupFailure("Accidental overwrite")
    } catch PairingAccess.changed {}
    try require(try await store.unlock(initial) == first, "A new pairing replaced the first one")
    let replacement = try await store.save(second, replacing:initial)
    try require(try await store.unlock(replacement) == second, "Saved pairing did not update")
    try expectFailure("Invalid address") { _ = try TVPairing(address:"1.2.3.4",passphrase:"Ab3Xy9") }
    try expectFailure("Invalid pairing data") { _ = try TVPairing.decode(Data("invalid".utf8)) }
    try require(try await store.unlock(replacement) == second, "Invalid input displaced a saved TV")
    try store.forget(replacement)
    try require(store.revision() == nil, "Forget did not clear pairing")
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
    try expectFailure("Inactive refresh") { try job.refresh(job.weekly) }
    try expectFailure("Bad enrollment") { try job.enable(token:"Bad token") }
    try inactive()
    // A prior Keychain item must not be deleted on a failed first request.
    let marker = job.support.appendingPathComponent("test-marker")
    try Data().write(to:marker)
    try expectFailure("Rejected token over existing item") { try job.enable(token:"Bad token") }
    try require(fm.fileExists(atPath:marker.path), "Removed an unrelated pre-existing item")
    try fm.removeItem(at:marker)
    let orphan = root.appendingPathComponent("active")
    try Data().write(to:orphan)
    try expectFailure("Replacing a loaded job with missing files") { try job.enable(token:received) }
    try require(job.loaded && !job.installed, "Disturbed a loaded job")
    try fm.removeItem(at:orphan)
    let reject = root.appendingPathComponent("reject")
    try Data().write(to:reject)
    try expectFailure("Failed bootstrap") { try job.enable(token:received) }
    try inactive()
    try fm.removeItem(at:reject)

    try job.enable(token:received)
    try require(job.binary.lastPathComponent == "webOS Renewal", "Unexpected helper name")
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
    let first = job.weekly
    let otherInstaller = Renewal(testRoot:root)
    try require(otherInstaller.weekly == first, "A new installer did not see the same schedule")
    try expectFailure("Silent session replacement") { try otherInstaller.enable(token:received) }
    try otherInstaller.enable(token:received, replacing:first)
    var sessionReads = 0
    func readSession() -> String { sessionReads += 1; return received }
    try expectFailure("Stale approval to replace") { try job.enable(token:readSession(), replacing:first) }
    try require(sessionReads == 0, "A stale approval accessed the TV")
    try expectFailure("Stale approval to disable") { try job.disable(first) }
    try require(job.weekly.isOn && job.weekly == otherInstaller.weekly, "Schedule lost during replacement")
    try job.refresh(job.weekly)
    try require(job.status?.lastSuccess != nil && job.loaded, "Manual renewal")
    try job.disable(job.weekly)
    try job.disable(job.weekly)
    try inactive()
}

@MainActor private func waitForIdle(_ wizard: Wizard) async throws {
    let limit = ContinuousClock.now.advanced(by:.seconds(45))
    while wizard.busy && ContinuousClock.now < limit { try await Task.sleep(for:.milliseconds(25)) }
    try require(!wizard.busy && wizard.problem.isEmpty, "Wizard operation failed")
}

@MainActor private func macPairingFiles(_ root: URL) async throws {
    let vault = MacUnlock(folder:root.appendingPathComponent("Mac storage"))
    let record = vault.folder.appendingPathComponent("TVPairing.v1")
    let first = Data("synthetic record".utf8), second = Data("replacement".utf8)
    func rejectChange(_ operation: () throws -> Void) throws {
        do { try operation() }
        catch PairingAccess.changed { return }
        throw SetupFailure("Changed a pairing without approval for that revision")
    }
    try require(try vault.revision() == nil, "Empty folder had a Mac pairing")
    let original = try vault.write(first, replacing:nil)
    try require(try permissions(vault.folder) == 0o700 && permissions(record) == 0o600, "Mac pairing permissions")
    try rejectChange { try vault.write(second, replacing:nil) }
    try require(try vault.read(original) == first, "Could not read the Mac pairing file")
    let peer = open(vault.folder.path, O_DIRECTORY | O_RDONLY)
    try require(peer >= 0 && flock(peer, LOCK_EX | LOCK_NB) == 0, "Test lock failed")
    try rejectChange { try vault.write(second, replacing:original) }
    try rejectChange { try vault.forget(original) }
    close(peer)
    let fresh = try vault.write(second, replacing:original)
    try rejectChange { try vault.write(first, replacing:original) }
    try rejectChange { try vault.forget(original) }
    try rejectChange { _ = try vault.read(original) }
    try require(try vault.read(fresh) == second && fm.contentsOfDirectory(atPath:vault.folder.path).count == 1,
                "Atomic replacement left an old copy")
    try fm.setAttributes([.posixPermissions:0o644], ofItemAtPath:record.path)
    try expectFailure("Insecure file permissions") { _ = try vault.read(fresh) }
    try fm.setAttributes([.posixPermissions:0o600], ofItemAtPath:record.path)
    try vault.forget(fresh)
    try require(try vault.revision() == nil, "Mac pairing was not deleted")
    let other = root.appendingPathComponent("stand-in")
    try first.write(to:other)
    try fm.createSymbolicLink(at:record, withDestinationURL:other)
    try expectFailure("Linked record") { _ = try vault.revision() }
    try expectFailure("Replace through link") { try vault.write(second, replacing:nil) }
    try require(try Data(contentsOf:other) == first, "Write followed a file link")
    try fm.removeItem(at:record)
    let linked = MacUnlock(folder:root.appendingPathComponent("link"))
    try fm.createSymbolicLink(at:linked.folder, withDestinationURL:vault.folder)
    try expectFailure("Linked folder") { try linked.write(first, replacing:nil) }
    try expectFailure("Delete through folder link") { try linked.forget(fresh) }
    try require(try vault.revision() == nil, "Linked folder changed stored pairing")

    // Optional real hardware check. A successful silent read is a failure.
    // No interactive prompts, login Keychain items or real credentials.
    if ProcessInfo.processInfo.environment["GFN_TEST_SECURE_ENCLAVE"] == "1" {
        let pair = try TVPairing(address:"192.168.1.34", passphrase:"Ab3Xy9")
        let revision = try await vault.save(pair, replacing:nil)
        defer { try? vault.forget(revision) }
        let data = try vault.read(revision)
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
    let store = MemoryPairing()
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
    try require(store.accesses == [0,0] && !wizard.canConnect && !wizard.hasPairing,
                "First launch requested a passphrase")
    // An upgrade from a Keychain-only build retains just the address.
    wizard.windowClosed()
    defaults.set(first.address, forKey:"lastTVAddress")
    defaults.set("keychain", forKey:"pairingMethod")
    defaults.set(true, forKey:"hasSavedTVPairing")
    wizard = launch()
    await wizard.unlockWithMac()
    try require(wizard.ip == first.address && !wizard.showUnlock && wizard.connectLabel == "Connect and save" &&
                wizard.code.isEmpty && store.accesses == [0,0], "Old IP hint treated as a saved code")
    try await wizard.rememberConnectedTV(first)
    try require(wizard.macPairingReady && store.accesses == [0,1], "Did not save a verified pairing once")
    try require(defaults.string(forKey:"macUnlockTVAddress") == first.address &&
                defaults.string(forKey:"lastTVAddress") == first.address &&
                !(defaults.persistentDomain(forName:suite)?.description.contains(first.passphrase) ?? false),
                "Preferences must store the address without the passphrase")
    wizard.windowClosed()
    wizard = launch()
    wizard.start()
    wizard.updateStatus()
    try require(wizard.showUnlock && wizard.ip == first.address && store.accesses == [0,1] &&
                wizard.code.isEmpty && !wizard.canConnect, "A saved Mac pairing prompted at launch")

    wizard.editPassphrase()
    wizard.code = fresh.passphrase
    await wizard.unlockWithMac()
    try require(wizard.manualOverride && wizard.canConnect && wizard.connectLabel == "Connect once" &&
                wizard.code == fresh.passphrase, "A manual code was replaced or would be saved implicitly")
    try await wizard.rememberConnectedTV(fresh, once:true)
    wizard.code = ""
    wizard.useSavedTV()
    try require(wizard.showUnlock && store.accesses == [0,1], "Manual entry accessed storage")

    store.cancelNextRead = true
    await wizard.unlockWithMac()
    wizard.start()
    wizard.updateStatus()
    try require(wizard.showUnlock && store.accesses == [1,1] && wizard.problem.isEmpty &&
                !wizard.busy, "Cancelling retried or lost the saved TV")
    let duplicate = Task { @MainActor [wizard] in await wizard.unlockWithMac() }
    await wizard.unlockWithMac()
    await duplicate.value
    try require(wizard.usingSavedPassphrase && wizard.code == first.passphrase &&
                store.accesses == [2,1] && wizard.canConnect && !wizard.passphraseVisible,
                "Unlock did not use exactly one authentication")
    wizard.togglePassphrase()
    try require(wizard.passphraseVisible && wizard.code == first.passphrase, "Saved passphrase reveal")
    wizard.editPassphrase()
    try require(!wizard.passphraseVisible && wizard.code.isEmpty && !wizard.canConnect, "Edit exposed the code")
    wizard.useSavedTV()
    wizard.back()
    try await wizard.rememberConnectedTV(first)
    try require(wizard.code == first.passphrase && store.accesses == [2,1],
                "Editing, Back or retry triggered another prompt")
    wizard.togglePassphrase()
    wizard.changeAddress(other.address)
    await wizard.unlockWithMac()
    try require(wizard.code.isEmpty && !wizard.passphraseVisible && !wizard.canConnect &&
                store.accesses == [2,1], "A different address got the old passphrase")
    wizard.code = other.passphrase
    try require(wizard.manualOverride && wizard.connectLabel == "Connect once", "New TV would replace a pairing")
    try await wizard.rememberConnectedTV(other, once:true)
    wizard.code = ""
    wizard.changeAddress(first.address)
    try require(wizard.code == first.passphrase && store.accesses == [2,1], "One-time TV changed storage")
    wizard.togglePassphrase()
    wizard.lockMacPairing()
    wizard.back()
    try require(wizard.showUnlock && !wizard.passphraseVisible && wizard.code.isEmpty &&
                !wizard.canConnect && !wizard.macPairingReady, "Lock retained the unlocked pairing")
    await wizard.unlockWithMac()
    try require(store.accesses == [3,1] && wizard.code == first.passphrase, "Relock did not require a new prompt")
    wizard.editPassphrase()
    wizard.code = fresh.passphrase
    do {
        try await wizard.rememberConnectedTV(fresh)
        throw SetupFailure("No explicit confirmation before replacement")
    } catch PairingAccess.changed {}
    try await wizard.rememberConnectedTV(fresh, replacing:wizard.pairingRevision)
    wizard.windowClosed()
    try require(wizard.code.isEmpty && !wizard.usingSavedPassphrase, "Closing kept the passphrase")
    wizard.start()
    await wizard.unlockWithMac()
    try require(store.accesses == [4,2] && wizard.code == fresh.passphrase, "Explicit replacement failed")

    // A Mac without device authentication can still install manually.
    wizard.windowClosed()
    wizard.macAvailable = false
    wizard.start()
    await wizard.unlockWithMac()
    try require(!wizard.showUnlock && !wizard.canRemember && wizard.connectLabel == "Connect",
                "Mac unlock unavailable but still offered")
    try await wizard.rememberConnectedTV(first)
    wizard.windowClosed()
    wizard.macAvailable = true
    wizard.start()
    await wizard.unlockWithMac()
    try require(store.accesses == [5,2] && wizard.code == fresh.passphrase,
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
    try require(wizard.code.isEmpty && wizard.hasPairing && !wizard.canRemember, "Opt-out removed a shared code")
    try await wizard.rememberConnectedTV(other)
    wizard.windowClosed()
    wizard = launch()
    try require(!wizard.remember && !wizard.canRemember && wizard.hasPairing && wizard.ip == other.address &&
                !wizard.canConnect && wizard.connectLabel == "Connect", "Opt-out did not survive a fresh launch")
    wizard.setRemember(true)
    try require(wizard.showUnlock && wizard.ip == first.address, "Opt-out changed the shared TV")
    wizard.changeAddress(other.address)
    wizard.code = other.passphrase
    try await wizard.rememberConnectedTV(other, replacing:wizard.pairingRevision)
    wizard.windowClosed()
    wizard = launch()
    try require(wizard.remember && wizard.showUnlock && wizard.ip == other.address, "Re-enabling did not persist")
    try store.forget(store.revision()!)
    await wizard.unlockWithMac()
    try require(!wizard.hasPairing && !wizard.problem.isEmpty && wizard.ip == other.address && wizard.code.isEmpty,
                "Missing file left a false saved state")
    wizard.problem = ""
    try await wizard.rememberConnectedTV(first)
    // A second installer can change the record while a confirmation is open.
    let oldApproval = wizard.pairingRevision!
    let elsewhere = try await store.save(other, replacing:oldApproval)
    defaults.set(other.address, forKey:"macUnlockTVAddress")
    do {
        try await wizard.rememberConnectedTV(fresh, replacing:oldApproval)
        throw SetupFailure("A stale approval replaced another installer's pairing")
    } catch PairingAccess.changed {}
    wizard.forgetTV(oldApproval)
    try require(store.revision() == elsewhere && wizard.showUnlock && wizard.ip == other.address &&
                !wizard.problem.isEmpty && wizard.code.isEmpty, "A stale confirmation removed a newer pairing")
    wizard.problem = ""
    // Also reject changes made while macOS was authenticating.
    store.onUnlock = { try store.forget(elsewhere) }
    await wizard.unlockWithMac()
    store.onUnlock = nil
    try require(!wizard.hasPairing && wizard.code.isEmpty && !wizard.problem.isEmpty,
                "Unlock filled a code removed by the other installer")
    wizard.problem = ""
    _ = try await store.save(first, replacing:nil)
    defaults.set(first.address, forKey:"macUnlockTVAddress")
    wizard.refreshPairing()
    try require(wizard.showUnlock && wizard.ip == first.address, "Missed a new shared TV on focus")
    await wizard.unlockWithMac()
    _ = try await store.save(fresh, replacing:store.revision())
    wizard.refreshPairing()
    try require(wizard.showUnlock && wizard.code.isEmpty, "Stale passphrase remained after a change")
    // Disabling or re-enabling saving must not lose a manually typed code.
    wizard.editPassphrase()
    wizard.code = first.passphrase
    wizard.setRemember(false)
    wizard.setRemember(true)
    try require(wizard.code == first.passphrase && wizard.manualOverride && wizard.connectLabel == "Connect once",
                "Changing the preference discarded a manual code or allowed implicit replacement")
    wizard.connect(replacing:oldApproval)
    try require(!wizard.busy && !wizard.problem.isEmpty && wizard.code == first.passphrase,
                "An out-of-date replacement confirmation started a TV connection")
    wizard.problem = ""
    wizard.forgetTV(wizard.pairingRevision)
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
    wizard.manage(.renew, expected:wizard.weekly)
    try await waitForIdle(wizard)
    try require(try events() == before && !wizard.weekly.needsAttention && wizard.session === session,
                "Renew now should reuse the Mac session without contacting the TV")

    wizard.manage(.remove, expected:wizard.weekly)
    try await waitForIdle(wizard)
    try require(!wizard.weekly.hasSetup && !wizard.shouldEnroll && wizard.session === session,
                "Removing renewal in review changed the TV pairing or selected enrollment")
    try job.enable(token:token)
    try fm.removeItem(at:root.appendingPathComponent("active"))
    wizard.updateStatus()
    try require(wizard.weekly.hasSetup && !wizard.weekly.isOn && wizard.weekly.needsAttention &&
                !wizard.shouldEnroll, "Unloaded schedule should offer opt-in recovery")
    try job.enable(token:token, replacing:job.weekly)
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
    try job.disable(job.weekly)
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
    wizard.manage(.remove, expected:wizard.weekly)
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
    try await macPairingFiles(root)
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
