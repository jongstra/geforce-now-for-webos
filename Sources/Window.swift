import Foundation
import SwiftUI
import AppKit

enum Step { case pair, review, done }
@MainActor final class Wizard: ObservableObject {
    static let shared = Wizard()
    @Published var address = ""
    @Published var code = ""
    @Published var status = ""
    @Published var problem = ""
    @Published var details = ""
    @Published var stage = Step.pair
    @Published var opened = false
    @Published var artwork: LauncherIcon
    @Published var hasOriginal = false
    @Published var removeOld = false
    @Published var enableOnInstall = false
    @Published var oldResult = ""
    @Published private(set) var weekly: WeeklyRenewal = .off
    @Published private(set) var remember: Bool
    @Published var passphraseVisible = false
    @Published private(set) var lastAddress: String
    @Published private var savedAddress: String
    @Published private(set) var pairingRevision: PairingRevision?
    @Published private var storageUnavailable = false
    var hasPairing: Bool { pairingRevision != nil }
    @Published private var enteringCode = false
    let schedule: Renewal
    private let installerDefaults: UserDefaults?
    private let pairing: any PairingStore
    private var remembered: TVPairing?
    private var pairingRequest: UUID?
    private var initialized = false

    private init(schedule: Renewal, defaults: UserDefaults?, pairing: any PairingStore) {
        self.schedule = schedule
        self.installerDefaults = defaults
        self.pairing = pairing
        artwork = LauncherIcon.preferred(defaults?.string(forKey:"launcherIconV2"))
        remember = defaults?.object(forKey:"rememberPairing") as? Bool ?? true
        lastAddress = defaults?.string(forKey:"lastTVAddress") ?? ""
        savedAddress = ""
    }

    #if TEST
    convenience init(testRoot: URL = FileManager.default.temporaryDirectory, defaults: UserDefaults? = nil,
                     pairing: (any PairingStore)? = nil) {
        self.init(schedule:Renewal(testRoot:testRoot), defaults:defaults, pairing:pairing ?? MemoryPairing())
    }
    var macAvailable = true
    #else
    convenience init() {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/GFN Installer", isDirectory:true)
        self.init(schedule:Renewal(), defaults:.standard, pairing:MacUnlock(folder:folder))
    }
    let macAvailable = MacUnlock.available
    #endif

    // Keep the 1.4.12+ Mac unlock record and address hint. An address alone
    // never means we have a passphrase or permission to retrieve one.
    var canRemember: Bool { remember && macAvailable && !storageUnavailable }
    var canUseSaved: Bool { canRemember && hasPairing && ip == savedAddress }
    var macPairingReady: Bool { canUseSaved && remembered?.address == ip }
    var usingSavedPassphrase: Bool {
        macPairingReady && !enteringCode && remembered?.passphrase == code
    }
    var showUnlock: Bool { canUseSaved && remembered == nil && !enteringCode && code.isEmpty }
    var canConnect: Bool { localAddress(ip) && validCode(code) }
    var manualOverride: Bool {
        canRemember && hasPairing && !code.isEmpty && (remembered?.address != ip || remembered?.passphrase != code)
    }
    var connectLabel: String {
        if manualOverride { return "Connect once" }
        return canRemember && !hasPairing ? "Connect and save" : "Connect"
    }
    var pairingHelp: String {
        if !macAvailable { return "Mac unlock is unavailable. Enter the TV code to connect without saving it. Any saved pairing stays unchanged." }
        if !remember { return "GFN remembers only the TV address. Any shared passphrase stays saved until you choose Forget TV." }
        if storageUnavailable { return "Can’t access Mac unlock. Enter the TV code to connect once." }
        if showUnlock { return "Use Touch ID or your Mac password to fill the saved code. Choose Enter code to connect manually." }
        if usingSavedPassphrase { return "Your TV passphrase stays unlocked until you lock it or close this window." }
        if manualOverride { return "Connect once keeps the saved TV. Replacing it updates all installers using this pairing after the TV accepts the code." }
        if canUseSaved { return "Enter the six characters from Developer Mode or choose Use saved TV." }
        if hasPairing { return "The saved pairing belongs to another TV address. Enter this TV’s code to connect." }
        return "Enter the six characters from Developer Mode. Next time, use Touch ID or your Mac password."
    }

    private func saveAddress(_ value: String) {
        lastAddress = value
        if value.isEmpty { installerDefaults?.removeObject(forKey:"lastTVAddress") }
        else { installerDefaults?.set(value, forKey:"lastTVAddress") }
    }
    private func savePairingAddress(_ value: String) {
        savedAddress = value
        if value.isEmpty { installerDefaults?.removeObject(forKey:"macUnlockTVAddress") }
        else { installerDefaults?.set(value, forKey:"macUnlockTVAddress") }
    }
    func rememberConnectedTV(_ pair: TVPairing, once: Bool = false,
                             replacing expected: PairingRevision? = nil) async throws {
        if once { return }
        saveAddress(pair.address)
        guard canRemember else { return }
        if remembered == pair {
            guard try pairing.revision() == pairingRevision else { throw PairingAccess.changed }
            return
        }
        // A nil approval permits only a first save, even if a different
        // installer wrote a new code during the TV connection.
        guard expected == pairingRevision else { throw PairingAccess.changed }
        pairingRevision = try await pairing.save(pair, replacing:expected)
        remembered = pair
        savePairingAddress(pair.address)
    }
    private func fill(_ saved: TVPairing) {
        guard ip.isEmpty || ip == saved.address else {
            problem = "The saved passphrase belongs to a different TV address. Enter the current passphrase."
            return
        }
        remembered = saved
        if saved.address != savedAddress { savePairingAddress(saved.address) }
        if saved.address != lastAddress { saveAddress(saved.address) }
        address = saved.address
        passphraseVisible = false
        enteringCode = false
        code = saved.passphrase
    }
    func unlockWithMac() async {
        guard !closed, !busy, stage == .pair, showUnlock, let expected = pairingRevision else { return }
        let request = UUID()
        pairingRequest = request
        status = "Waiting for Mac unlock…"
        passphraseVisible = false
        defer {
            if pairingRequest == request {
                pairingRequest = nil
                status = ""
            }
        }
        do {
            let saved = try await pairing.unlock(expected)
            guard pairingRequest == request, !Task.isCancelled, !closed, stage == .pair, showUnlock else { return }
            guard try pairing.revision() == expected else { throw PairingAccess.changed }
            fill(saved)
        } catch PairingAccess.changed {
            if pairingRequest == request { pairingChanged() }
        } catch PairingAccess.cancelled {
            // Leave the code locked. A new click is required to try again.
        } catch {
            if pairingRequest == request && !Task.isCancelled { problem = error.localizedDescription }
        }
    }
    func lockMacPairing() {
        guard !busy, stage == .pair, usingSavedPassphrase else { return }
        remembered = nil
        passphraseVisible = false
        code = ""
    }
    func editPassphrase() {
        guard !busy, stage == .pair else { return }
        passphraseVisible = false
        enteringCode = true
        code = ""
    }
    func useSavedTV() {
        guard !busy, !closed, stage == .pair, canUseSaved, code.isEmpty else { return }
        enteringCode = false
        passphraseVisible = false
        if let remembered { fill(remembered) }
    }
    func togglePassphrase() {
        guard !busy, stage == .pair else { return }
        passphraseVisible.toggle()
    }
    func start() {
        closed = false
        guard !initialized else { return }
        initialized = true
        updateStatus()
        address = localAddress(lastAddress) ? lastAddress : ""
        refreshPairing(force:true)
    }
    // Check metadata only. Discard a previously unlocked code if another
    // installer replaced or removed it while this window was in the background.
    func refreshPairing(force: Bool = false) {
        guard !closed, force || (!busy && stage == .pair) else { return }
        do {
            let current = try pairing.revision()
            guard force || storageUnavailable || current != pairingRevision else { return }
            storageUnavailable = false
            pairingRevision = current
            let hint = installerDefaults?.string(forKey:"macUnlockTVAddress") ?? ""
            savedAddress = current != nil && localAddress(hint) ? hint : ""
        } catch {
            storageUnavailable = true
            pairingRevision = nil
            savedAddress = ""
        }
        let keepManual = !code.isEmpty && (remembered == nil || enteringCode)
        remembered = nil
        passphraseVisible = false
        if !keepManual {
            enteringCode = false
            code = ""
            if canRemember && hasPairing { address = savedAddress }
        }
    }
    private func pairingChanged() {
        refreshPairing(force:true)
        problem = "The shared pairing changed. Check the TV address and try again."
    }
    func changeAddress(_ value: String) {
        let wasFilled = usingSavedPassphrase
        address = value
        passphraseVisible = false
        enteringCode = false
        if wasFilled && remembered?.address != ip { code = "" }
        if canUseSaved, code.isEmpty, let remembered, remembered.address == ip { fill(remembered) }
    }
    func forgetTV(_ expected: PairingRevision? = nil) {
        guard !busy else { return }
        do {
            guard expected == pairingRevision else { throw PairingAccess.changed }
            if let expected {
                try pairing.forget(expected)
                pairingRevision = nil
                savePairingAddress("")
            }
            remembered = nil
            enteringCode = false
            passphraseVisible = false
            saveAddress("")
            address = ""
            code = ""
        } catch PairingAccess.changed {
            pairingChanged()
        } catch { problem = error.localizedDescription }
    }
    func setRemember(_ value: Bool) {
        guard !busy, value != remember else { return }
        if usingSavedPassphrase { code = "" }
        remembered = nil
        enteringCode = false
        passphraseVisible = false
        remember = value
        installerDefaults?.set(value, forKey:"rememberPairing")
        if value { refreshPairing(force:true) }
    }
    func back() {
        guard !busy else { return }
        reset()
        refreshPairing()
        if canUseSaved, let remembered { fill(remembered) }
    }

    @Published var session: TVSession?
    // Installing an update must never refresh or remove an existing Mac schedule.
    var shouldEnroll: Bool { enableOnInstall && !weekly.isOn }
    func updateStatus() {
        let current = schedule.weekly
        if current.isOn || current != weekly { enableOnInstall = false }
        weekly = current
    }
    func manage(_ action: RenewalAction, expected: WeeklyRenewal) {
        guard !busy, expected == weekly else { return }
        if action == .replace {
            replaceWeeklySession()
            return
        }
        let disable = action == .remove
        guard disable ? weekly.hasSetup : weekly.isOn else { return }
        let scheduler = schedule
        status = disable ? "Removing the schedule and Keychain entry…" : "Requesting an extension from LG…"
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                if disable { try scheduler.disable(expected) } else { try scheduler.refresh(expected) }
            } catch {
                DispatchQueue.main.async { self.problem = error.localizedDescription }
            }
            DispatchQueue.main.async { self.status = ""; self.updateStatus() }
        }
    }
    private var closed = false
    private var expiry: Task<Void, Never>?
    private var expiresAt = ContinuousClock.now
    var ip: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    var busy: Bool { !status.isEmpty }
    private func clearSession() {
        expiry?.cancel()
        expiry = nil
        session?.clear()
        session = nil
    }
    func windowClosed() {
        passphraseVisible = false
        enteringCode = false
        remembered = nil
        code = ""
        initialized = false
        if pairingRequest != nil { pairingRequest = nil; status = "" }
        closed = true
        clearSession()
    }
    private func expire() {
        remembered = nil
        clearSession()
        if stage == .review {
            reset()
            refreshPairing()
            problem = "The connection closed after 10 minutes. Turn Key Server back on and connect again."
        }
    }
    // Installation and the Done screen share the deadline set at pairing.
    func hold(_ active: TVSession, until deadline: ContinuousClock.Instant) {
        guard !closed else { active.clear(); return }
        session = active
        expiresAt = deadline
        guard ContinuousClock.now < deadline else { expire(); return }
        expiry = Task { [weak self] in
            do { try await Task.sleep(until:deadline, clock:.continuous) }
            catch { return }
            guard !Task.isCancelled else { return }
            self?.expire()
        }
    }
    // A worker owns the session exclusively until it finishes. A timeout or
    // window close cannot remove the key directory from under a running CLI.
    private func takeSession() -> TVSession? {
        guard let active = session else { return nil }
        guard ContinuousClock.now < expiresAt else { expire(); return nil }
        expiry?.cancel()
        expiry = nil
        session = nil
        return active
    }
    func reset() {
        passphraseVisible = false
        enteringCode = false
        clearSession()
        code = ""
        hasOriginal = false
        removeOld = false
        enableOnInstall = false
        status = ""
        stage = .pair
    }
    func connect(replacing expected: PairingRevision? = nil) {
        guard !busy, stage == .pair, canConnect else { return }
        if expected != nil && (!manualOverride || expected != pairingRevision) {
            pairingChanged()
            return
        }
        passphraseVisible = false
        let host = ip
        status = "Checking Key Server…"
        Task {
            do {
                try await TVSession.checkKeyServer(host)
                self.status = ""
                guard !self.closed, self.ip == host, self.stage == .pair else { return }
                try self.pairWithTV(replacing:expected)
            } catch PairingAccess.changed {
                self.status = ""
                self.pairingChanged()
            } catch {
                self.status = ""
                self.problem = error.localizedDescription
            }
        }
    }
    private func pairWithTV(replacing expected: PairingRevision?) throws {
        let once = manualOverride && expected == nil
        guard validCode(code) else { return }
        if canRemember && !once {
            guard try pairing.revision() == pairingRevision else { throw PairingAccess.changed }
        }
        let host = ip, pass = code, resources = Bundle.main.resourceURL!
        code = ""
        status = "Checking the installer files…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let active = try TVSession(resources)
                try active.prepare()
                DispatchQueue.main.async { self.status = "Checking the TV at " + host + "…" }
                let info = try active.pair(address: host, code: pass)
                let deadline = ContinuousClock.now.advanced(by:.seconds(600))
                let old = active.originalInstalled()
                Task { @MainActor in
                    guard !self.closed else { active.clear(); self.reset(); return }
                    do {
                        try await self.rememberConnectedTV(TVPairing(address:host, passphrase:pass), once:once,
                                                           replacing:expected)
                    } catch PairingAccess.changed {
                        // Keep the address of the TV just paired until Back.
                        self.remembered = nil
                        self.problem = "Another installer changed the saved TV. This connection is for one use only."
                    } catch {
                        self.problem = "Mac unlock couldn’t save this code. You can still install GFN."
                    }
                    guard !self.closed else { active.clear(); self.reset(); return }
                    self.details = info
                    self.hasOriginal = old
                    self.updateStatus()
                    self.stage = .review
                    self.status = ""
                    self.hold(active, until:deadline)
                }
            } catch {
                DispatchQueue.main.async {
                    self.reset()
                    self.refreshPairing()
                    if !self.closed && self.remember, let pair = self.remembered,
                       pair.address == self.ip && pair.passphrase == pass {
                        self.fill(pair)
                    }
                    self.problem = error.localizedDescription
                }
            }
        }
    }
    func install(renewOnly: Bool = false) {
        guard !busy, stage == .review else { return }
        if enableOnInstall { updateStatus() }
        guard !renewOnly || (shouldEnroll && !removeOld), let active = takeSession() else { return }
        let deadline = expiresAt
        let artwork = self.artwork
        let enroll = shouldEnroll, erase = removeOld && hasOriginal, scheduler = schedule, expected = weekly
        status = renewOnly ? "Checking the session…" : "Sending GFN to your TV…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                if !renewOnly { try active.install(icon:artwork) }
                var notice = ""
                if enroll {
                    DispatchQueue.main.async { self.status = "Requesting renewal from LG…" }
                    do { try scheduler.enable(token:active.renewalToken(), replacing:expected) }
                    catch { notice = "Mac renewal setup failed. " + error.localizedDescription }
                }
                let launched = !renewOnly && active.launch()
                var result = ""
                if !renewOnly && erase {
                    if launched {
                        DispatchQueue.main.async { self.status = "Checking the earlier app before removal…" }
                        result = active.removeOriginal() ? "Removed GFN webOS 0.2.0." : "Could not confirm removal of the earlier app."
                    } else { result = "Kept the earlier app because launch was not confirmed." }
                }
                let note = notice, old = result
                DispatchQueue.main.async {
                    self.reset()
                    self.updateStatus()
                    self.opened = launched
                    self.oldResult = old
                    if !renewOnly {
                        self.installerDefaults?.set(artwork.rawValue, forKey:"launcherIconV2")
                        self.remembered = nil
                        self.stage = .done
                    }
                    if !enroll && !self.weekly.isOn {
                        self.hold(active, until:deadline)
                    } else {
                        active.clear()
                    }
                    if renewOnly, self.canUseSaved, let saved = self.remembered, !self.closed { self.fill(saved) }
                    self.problem = note
                }
            } catch {
                active.clear()
                DispatchQueue.main.async { self.reset(); self.problem = error.localizedDescription }
            }
        }
    }
    func enableWeeklyRenewal() {
        guard stage == .done, !weekly.isOn else { return }
        saveRenewalSession()
    }
    func replaceWeeklySession() {
        guard stage == .review, weekly.isOn else { return }
        saveRenewalSession()
    }
    private func saveRenewalSession() {
        guard !busy, let active = takeSession() else { return }
        let keepPairing = stage == .review
        let scheduler = schedule, deadline = expiresAt, expected = weekly
        status = "Requesting renewal from LG…"
        DispatchQueue.global(qos:.userInitiated).async {
            let notice: String
            do {
                guard ContinuousClock.now < deadline else {
                    throw SetupFailure("The connection expired. Reconnect to enable renewal.")
                }
                try scheduler.enable(token:active.renewalToken(), replacing:expected)
                notice = ""
            } catch {
                notice = "Mac renewal setup failed. " + error.localizedDescription
            }
            if !keepPairing { active.clear() }
            DispatchQueue.main.async {
                self.updateStatus()
                self.problem = notice
                self.status = ""
                // Changing the LG session must not extend the TV pairing deadline.
                if keepPairing { self.hold(active, until:deadline) }
            }
        }
    }
}
@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Wizard.shared.busy { return .terminateCancel }
        Wizard.shared.reset()
        return .terminateNow
    }
}
struct ActionStyle: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight:.semibold))
            .foregroundStyle(enabled ? Color.white : Color.secondary)
            .padding(.horizontal,16).frame(height:30)
            .background(enabled ? Color(red:0.06,green:0.35,blue:0.31) : Color.secondary.opacity(0.13),
                        in: RoundedRectangle(cornerRadius:7))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
struct SetupWindow: View {
    @ObservedObject var model: Wizard
    @FocusState private var editingPassphrase: Bool
    private enum PairingAction: Identifiable {
        case replace(PairingRevision), forget(PairingRevision)
        var id: String {
            switch self { case .replace: return "replace"; case .forget: return "forget" }
        }
    }
    @State private var pairingAction: PairingAction?
    private var enrollmentLabel: String {
        model.weekly.hasSetup ? "Restore weekly Mac renewal" : "Enable weekly Mac renewal"
    }
    private var enrollmentInfo: some View {
        Text("Shared by all Developer Mode apps on one TV. This Mac saves the LG session in Keychain and renews now, then weekly while online.")
            .foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
    }
    let guide = URL(string:"https://webostv.developer.lge.com/develop/getting-started/developer-mode-app")!
    let project = URL(string:"https://github.com/Maurxp/GFNwebOS/blob/v1.4.3/docs/TECHNICAL-NOTES.md#wi-fi")!
    var title: String {
        switch model.stage {
        case .pair: return "Connect to your LG TV"
        case .review: return "Install GFN"
        case .done: return "GFN is installed"
        }
    }
    func item(_ icon: String, _ heading: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: icon).foregroundStyle(.secondary).font(.system(size: 17,weight: .medium)).frame(width: 24,height: 19)
            VStack(alignment: .leading,spacing: 4) {
                Text(heading).fontWeight(.semibold)
                Text(body).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal:false, vertical:true)
            }
        }
    }
    func iconPreview(_ choice: LauncherIcon, side: CGFloat) -> some View {
        Image(nsImage: NSImage(named: choice.rawValue) ?? NSImage())
            .resizable().interpolation(.high).frame(width:side,height:side)
            .clipShape(RoundedRectangle(cornerRadius:side * 0.21,style:.continuous))
    }
    func iconButton(_ choice: LauncherIcon) -> some View {
        let selected = model.artwork == choice
        return Button {
            model.artwork = choice
        } label: {
            VStack(spacing:6) {
                iconPreview(choice,side:54)
                    .overlay(alignment:.bottomTrailing) {
                        if selected {
                            Image(systemName:"checkmark.circle.fill")
                                .font(.system(size:16,weight:.bold))
                                .foregroundStyle(.white, Color(red:0.06,green:0.45,blue:0.33))
                                .background(.white,in:Circle())
                                .offset(x:4,y:3)
                        }
                    }
                Text(choice.title).font(.system(size:12,weight:.semibold)).lineLimit(1)
            }
            .frame(maxWidth:.infinity).padding(.vertical,8).contentShape(Rectangle())
            .background(selected ? Color.green.opacity(0.09) : Color.secondary.opacity(0.04), in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(selected ? Color.green : Color.secondary.opacity(0.26),lineWidth:selected ? 1.5 : 1))
        }.buttonStyle(.plain).accessibilityLabel(choice.title)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private var renewalStatus: some View {
        RenewalPanel(weekly:model.weekly, canReplace:model.stage == .review) { action, expected in
            model.manage(action, expected:expected)
        }.disabled(model.busy)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 15) {
                iconPreview(model.artwork, side:55).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:3) {
                    Text("UNOFFICIAL   /   LG WEBOS").font(.caption.weight(.bold)).tracking(1).foregroundStyle(.secondary)
                    Text(title).font(.system(size:23,weight:.bold))
                }
            }
            .padding(.bottom,20)
            if model.stage == .pair {
                VStack(alignment:.leading,spacing:17) {
                    item("network","Use the same home network","Use the same router for this Mac and TV. Try 5 GHz Wi-Fi on the TV. HDMI can stay connected.")
                    item("switch.2","Open Developer Mode on the TV","Turn on Key Server. First time here? Install Developer Mode from LG Content Store, sign in, enable Dev Mode Status and reopen it after the TV restarts.")
                    HStack(alignment:.top,spacing:14) {
                        VStack(alignment:.leading,spacing:6) {
                            Text("TV IP address").fontWeight(.medium)
                            TextField("192.168.1.34",text:Binding(get:{model.address},set:{model.changeAddress($0)})).accessibilityLabel("TV IP address")
                        }
                        VStack(alignment:.leading,spacing:6) {
                            Text("TV passphrase").fontWeight(.medium)
                            HStack(spacing:6) {
                                if model.showUnlock || model.usingSavedPassphrase {
                                    // A read-only value keeps Password AutoFill out of the saved-TV flow.
                                    HStack {
                                        if model.showUnlock {
                                            Label("Locked", systemImage:"lock.fill").foregroundStyle(.secondary)
                                        } else {
                                            Text(model.passphraseVisible ? model.code : "••••••")
                                                .monospaced().privacySensitive().accessibilityLabel("Saved TV passphrase")
                                        }
                                        Spacer()
                                        Button(model.showUnlock ? "Enter code" : "Edit") {
                                            model.editPassphrase()
                                            editingPassphrase = true
                                        }.buttonStyle(.link)
                                            .accessibilityLabel(model.showUnlock ? "Enter TV code" : "Edit TV passphrase")
                                    }
                                    .padding(.horizontal,10).frame(height:30)
                                    .background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:6))
                                    .overlay(RoundedRectangle(cornerRadius:6).stroke(.quaternary))
                                } else {
                                    Group {
                                        if model.passphraseVisible {
                                            TextField("6 characters",text:$model.code)
                                        } else {
                                            SecureField("6 characters",text:$model.code)
                                        }
                                    }
                                    .textContentType(.oneTimeCode).autocorrectionDisabled()
                                    .accessibilityLabel("TV passphrase").focused($editingPassphrase)
                                }
                                if !model.showUnlock {
                                    let label = model.passphraseVisible ? "Hide passphrase" : "Show passphrase"
                                    Button(action:model.togglePassphrase) {
                                        Image(systemName:model.passphraseVisible ? "eye.slash" : "eye")
                                            .frame(width:28,height:28).contentShape(Rectangle())
                                    }.buttonStyle(.plain).help(label).accessibilityLabel(label)
                                }
                            }
                        }.frame(width:198)
                    }.textFieldStyle(.roundedBorder).controlSize(.large).disabled(model.busy)
                    HStack(spacing:10) {
                        if model.macAvailable {
                            Toggle("Remember passphrase with Mac unlock",isOn:Binding(get:{model.remember},set:{model.setRemember($0)}))
                        } else {
                            Label("Manual entry",systemImage:"keyboard").foregroundStyle(.secondary)
                        }
                        Spacer()
                        if model.canUseSaved && !model.showUnlock && model.code.isEmpty && !model.busy {
                            Button("Use saved TV") { model.useSavedTV() }
                        }
                        if !model.lastAddress.isEmpty || model.hasPairing {
                            Button(model.hasPairing ? "Forget TV…" : "Forget TV") {
                                if let revision = model.pairingRevision { pairingAction = .forget(revision) }
                                else { model.forgetTV() }
                            }
                        }
                    }.disabled(model.busy)
                    .alert(item:$pairingAction) { action in
                        switch action {
                        case .forget(let revision):
                            return Alert(title:Text("Forget the TV and shared passphrase?"),
                                         message:Text("GFN will forget its TV address. All installers using this pairing will lose the saved code. Weekly renewal stays unchanged."),
                                         primaryButton:.destructive(Text("Forget TV")) { model.forgetTV(revision) },
                                         secondaryButton:.cancel())
                        case .replace(let revision):
                            return Alert(title:Text("Replace the shared TV pairing?"),
                                         message:Text("After the TV accepts this code, all installers using this pairing will use the new one. To keep the current pairing, cancel and choose Connect once."),
                                         primaryButton:.destructive(Text("Replace and connect")) { model.connect(replacing:revision) },
                                         secondaryButton:.cancel())
                        }
                    }
                    Text(model.pairingHelp)
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
                }
            } else if model.stage == .review {
                VStack(alignment:.leading,spacing:11) {
                    item("checkmark.circle","Connected to " + model.ip,model.details)
                    VStack(alignment:.leading,spacing:8) {
                        Text("TV Home icon").fontWeight(.semibold)
                        HStack(spacing:8) {
                            ForEach(LauncherIcon.allCases, id: \.self) { choice in
                                iconButton(choice)
                            }
                        }
                    }
                    item("shippingbox","GFN for TV  ·  1.4.12","Sign-in is stored on the TV. Game mode and Wi-Fi Direct discovery may change during play. The app attempts to restore them on exit.")
                    if model.hasOriginal {
                        Toggle("Remove GFN webOS 0.2.0 after the new app opens",isOn:$model.removeOld)
                    }
                    Divider()
                    Text("For renewal on the TV, enable **GFN → Settings → General → Renew on launch**.")
                        .fixedSize(horizontal:false, vertical:true)
                    if model.weekly.hasSetup { renewalStatus }
                    if !model.weekly.isOn {
                        VStack(alignment:.leading,spacing:5) {
                            Toggle(enrollmentLabel,isOn:$model.enableOnInstall).fontWeight(.semibold)
                            enrollmentInfo
                        }
                    }
                    Text(model.macPairingReady ? "Mac unlock is set up. This connection closes after 10 minutes." : "This connection closes after 10 minutes.")
                        .font(.callout).foregroundStyle(.secondary)
                }.disabled(model.busy)
            } else {
                VStack(alignment:.leading,spacing:12) {
                    item("person.crop.circle", model.opened ? "Check GFN on your TV" : "Open GFN from TV Home","Verify the NVIDIA sign-in page on your phone. Turn off Key Server and leave Dev Mode Status on.")
                    item("clock.arrow.circlepath","Renew Developer Mode on the TV","In GFN Settings → General, Renew on launch runs at each full start. This is separate from weekly renewal on your Mac.")
                    item("gamecontroller","Connect your Xbox controller","In Controllers, select your saved Xbox controller and choose Reconnect. For a new one, hold Pair until the logo flashes rapidly and select it under Nearby.")
                    item("play.rectangle","Start with Balanced  ·  1080p60","Press the red button for stats. If audio skips, check Peak packet gap and Wi-Fi Direct.")
                    if !model.oldResult.isEmpty { Text(model.oldResult).foregroundStyle(.secondary) }
                }
            }
            if model.stage != .review {
                Spacer(minLength:14)
                VStack(alignment:.leading,spacing:8) {
                    renewalStatus
                    if model.stage == .done && !model.weekly.isOn && !model.busy {
                        if model.session != nil {
                            enrollmentInfo
                            Button(enrollmentLabel) { model.enableWeeklyRenewal() }
                        } else {
                            Text("Turn Key Server back on and reconnect. Select weekly Mac renewal, then choose Renew only to skip installation.")
                                .foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
                            Button("Reconnect to TV") { model.back() }
                        }
                    } else if model.stage == .pair && !model.weekly.isOn {
                        Text("Connect to your TV to set up weekly renewal.").foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength:17)
            Divider()
            HStack(spacing:12) {
                if model.busy {
                    ProgressView().controlSize(.small)
                    Text(model.status).foregroundStyle(.secondary)
                } else {
                    Link(model.stage == .pair ? "LG setup guide" : "Wi-Fi notes", destination: model.stage == .pair ? guide : project)
                    Spacer()
                    if model.stage == .pair {
                        if model.showUnlock {
                            Button("Unlock with Mac") { Task { await model.unlockWithMac() } }
                                .keyboardShortcut(.defaultAction).buttonStyle(ActionStyle())
                        } else {
                            if model.usingSavedPassphrase {
                                Button("Lock") { model.lockMacPairing() }
                                    .help("Lock the TV passphrase on this Mac")
                            } else if model.manualOverride, let revision = model.pairingRevision {
                                Button("Replace and connect…") { pairingAction = .replace(revision) }.disabled(!model.canConnect)
                            }
                            Button(model.connectLabel) { model.connect() }
                                .keyboardShortcut(.defaultAction).buttonStyle(ActionStyle())
                                .disabled(!model.canConnect)
                        }
                    } else if model.stage == .review {
                        if model.shouldEnroll && !model.removeOld {
                            Button("Renew only") { model.install(renewOnly:true) }
                        }
                        Button("Back") { model.back() }
                        Button("Install and open") { model.install() }.buttonStyle(ActionStyle())
                    } else {
                        Button("Done") { NSApplication.shared.terminate(nil) }.keyboardShortcut(.defaultAction).buttonStyle(ActionStyle())
                    }
                }
            }.controlSize(.large).frame(height:36).padding(.top,16)
        }
        .padding(.horizontal,30).padding(.top,20).padding(.bottom,21)
        .frame(width:636,height:620,alignment:.topLeading)
        .onAppear { model.start() }
        .onDisappear { model.windowClosed() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in
            model.passphraseVisible = false
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            if !model.busy { model.updateStatus(); model.refreshPairing() }
        }
        .task(id:model.passphraseVisible) {
            guard model.passphraseVisible else { return }
            do { try await Task.sleep(for:.seconds(15)) } catch { return }
            model.passphraseVisible = false
        }
        .interactiveDismissDisabled(model.busy)
        .onChange(of:model.busy) { _, value in
            NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain })?.standardWindowButton(.closeButton)?.isEnabled = !value
        }
        .alert("GFN Installer",isPresented:Binding(get:{ !model.problem.isEmpty },set:{ if !$0 { model.problem = "" } })) {
            Button("OK") { model.problem = "" }
        } message: { Text(model.problem) }
    }
}
#if !TEST
@main struct SetupApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    private let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
    var body: some Scene {
        Window("GFN Installer \(version)",id:"main") { SetupWindow(model:Wizard.shared) }
            .windowResizability(.contentSize)
            .restorationBehavior(.disabled)
    }
}
#endif
