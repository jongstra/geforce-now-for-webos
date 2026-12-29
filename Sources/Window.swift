import Foundation
import SwiftUI
import AppKit

#if TEST
private let installerDefaults: UserDefaults? = nil
#else
private let installerDefaults: UserDefaults? = .standard
#endif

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
    @Published var artwork = LauncherIcon.preferred(installerDefaults?.string(forKey:"launcherIconV2"))
    @Published var hasOriginal = false
    @Published var removeOld = false
    @Published var renew = false
    @Published var oldResult = ""
    @Published var renewalLine = ""
    @Published var managed = false
    @Published var confirmed = false
    @Published var remember = installerDefaults?.object(forKey: "rememberPairing") as? Bool ?? true
    @Published var passphraseVisible = false
    @Published private(set) var lastAddress = installerDefaults?.string(forKey:"lastTVAddress") ?? ""
    @Published var hasPairing = installerDefaults?.bool(forKey:"hasSavedTVPairing") ?? false
    // A successful connection only needs a write if its details changed.
    // Reuse the already-unlocked pair for a retry or Back in this window.
    private let pairing = PairingStore()
    private var remembered: TVPairing?
    private var pairingRequest: UUID?
    #if TEST
    var pairingAccesses: [Int] { [pairing.reads, pairing.writes] }
    func cancelNextUnlock() { pairing.cancelNextRead = true }
    func removeTestPairing() throws { try pairing.forget() }
    #endif

    private var autofilledAddress: String?
    private var initialized = false

    // Preferences contain only the address and a hint that this TV was saved.
    // Always check the binding inside Keychain before using the saved passphrase.
    private func saveAddress(_ value: String, paired: Bool) {
        lastAddress = value
        hasPairing = paired
        if value.isEmpty { installerDefaults?.removeObject(forKey:"lastTVAddress") }
        else { installerDefaults?.set(value, forKey:"lastTVAddress") }
        installerDefaults?.set(paired, forKey:"hasSavedTVPairing")
    }
    var canUseSaved: Bool { remember && hasPairing && localAddress(ip) && ip == lastAddress }
    var usingSavedPassphrase: Bool { autofilledAddress == ip && !code.isEmpty }
    var locked: Bool { canUseSaved && remembered == nil }
    var canConnect: Bool { localAddress(ip) && validCode(code) }
    // A code typed in place of a saved credential is temporary unless the
    // user explicitly chooses to replace the saved value.
    var manualOverride: Bool { canUseSaved && !code.isEmpty && remembered?.passphrase != code }
    var pairingHelp: String {
        if manualOverride { return "Connect once leaves the saved passphrase unchanged. Connect and save updates it in Keychain." }
        if pairingRequest != nil { return "If macOS asks, allow GFN Installer to read your saved TV pairing." }
        if locked { return "Choose Unlock saved TV to try again, or enter the six characters from Developer Mode." }
        if usingSavedPassphrase { return "TV passphrase filled from Keychain. If the code on the TV changed, select Edit." }
        if canUseSaved { return "Enter the new code from Developer Mode or choose Use saved TV." }
        return "This Mac remembers the IP after you connect. Enter the six characters exactly as shown on the TV."
    }
    func rememberConnectedTV(_ pair: TVPairing, once: Bool = false) throws {
        if once { return }
        guard remember else { saveAddress(pair.address, paired:false); return }
        if remembered != pair {
            do { try pairing.save(pair) }
            catch { saveAddress(pair.address, paired:false); throw error }
            remembered = pair
        }
        saveAddress(pair.address, paired:true)
    }
    private func fill(_ saved: TVPairing) {
        guard ip.isEmpty || ip == saved.address else {
            problem = "The saved passphrase belongs to a different TV address. Enter the current passphrase."
            return
        }
        remembered = saved
        if !hasPairing || saved.address != lastAddress { saveAddress(saved.address, paired:true) }
        address = saved.address
        passphraseVisible = false
        autofilledAddress = saved.address
        code = saved.passphrase
    }
    func loadPairing() async {
        guard remember, !closed, !busy, stage == .pair, code.isEmpty else { return }
        if let remembered { fill(remembered); return }
        let request = UUID()
        pairingRequest = request
        status = "Loading saved TV from Keychain…"
        passphraseVisible = false
        defer {
            if pairingRequest == request {
                pairingRequest = nil
                status = ""
            }
        }
        do {
            let result = try await pairing.read()
            guard pairingRequest == request, !Task.isCancelled, !closed,
                  remember, stage == .pair, code.isEmpty else { return }
            guard let saved = result else {
                saveAddress(lastAddress, paired:false)
                problem = "No saved TV in Keychain. Enter the details shown in Developer Mode."
                return
            }
            fill(saved)
        } catch PairingAccess.cancelled {
            // Keep the pairing. Only an explicit Unlock should request access again.
        } catch {
            if pairingRequest == request && !Task.isCancelled { problem = error.localizedDescription }
        }
    }
    func editPassphrase() {
        guard !busy, stage == .pair else { return }
        passphraseVisible = false
        autofilledAddress = nil
        code = ""
    }
    func togglePassphrase() {
        guard !busy, stage == .pair else { return }
        passphraseVisible.toggle()
    }
    func start() async {
        closed = false
        guard !initialized else { return }
        initialized = true
        updateStatus()
        if localAddress(lastAddress) { address = lastAddress }
        if canUseSaved { await loadPairing() }
    }
    func changeAddress(_ value: String) {
        address = value
        passphraseVisible = false
        if let saved = autofilledAddress, saved != ip {
            editPassphrase()
        } else if canUseSaved, code.isEmpty, let remembered, remembered.address == ip {
            fill(remembered)
        }
    }
    func forgetTV() {
        guard !busy else { return }
        passphraseVisible = false
        do {
            if remember { try pairing.forget() }
            remembered = nil
            saveAddress("", paired:false)
            autofilledAddress = nil
            address = ""
            code = ""
        } catch { problem = error.localizedDescription }
    }
    func setRemember(_ value: Bool) {
        guard !busy, value != remember else { return }
        passphraseVisible = false
        // Previous versions may have a Keychain record without a preference hint.
        if !value {
            do {
                try pairing.forget()
                remembered = nil
                saveAddress(lastAddress, paired:false)
                if autofilledAddress != nil { code = "" }
                autofilledAddress = nil
            } catch { problem = error.localizedDescription; return }
        }
        remember = value
        installerDefaults?.set(value, forKey:"rememberPairing")
    }
    func back() {
        guard !busy else { return }
        reset()
        if canUseSaved, let remembered { fill(remembered) }
    }

    #if TEST
    let schedule: Renewal
    init(testRoot: URL = FileManager.default.temporaryDirectory) { schedule = Renewal(testRoot:testRoot) }
    #else
    let schedule = Renewal()
    #endif
    @Published var session: TVSession?
    func updateStatus() {
        managed = schedule.configured || schedule.installed
        confirmed = schedule.configured && schedule.loaded
        guard confirmed else {
            renewalLine = managed ? "Weekly Mac renewal is inactive." : "Renewal from this Mac is off."
            return
        }
        if let status = schedule.status, let t = status.lastSuccess {
            let when = Date(timeIntervalSince1970: t).formatted(date: .abbreviated, time:.shortened)
            renewalLine = (status.ok ? "Weekly Mac renewal on. Last success " : "Mac retry pending. Last success ") + when
        } else {
            renewalLine = "Check your TV. No successful Mac renewal on record."
        }
    }
    func manage(disable: Bool) {
        guard !busy else { return }
        let scheduler = schedule
        status = disable ? "Removing the schedule and Keychain entry…" : "Requesting an extension from LG…"
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                if disable { try scheduler.disable() } else { try scheduler.refresh() }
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
        remembered = nil
        code = ""
        autofilledAddress = nil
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
        autofilledAddress = nil
        clearSession()
        code = ""
        hasOriginal = false
        removeOld = false
        renew = false
        status = ""
        stage = .pair
    }
    func connect(updateSaved: Bool = false) {
        guard !busy, stage == .pair, canConnect else { return }
        passphraseVisible = false
        let host = ip
        status = "Checking Key Server…"
        Task {
            do {
                try await TVSession.checkKeyServer(host)
                self.status = ""
                guard !self.closed, self.ip == host, self.stage == .pair else { return }
                self.pairWithTV(updateSaved:updateSaved)
            } catch {
                self.status = ""
                self.problem = error.localizedDescription
            }
        }
    }
    private func pairWithTV(updateSaved: Bool) {
        let once = manualOverride && !updateSaved
        guard validCode(code) else { return }
        let host = ip, pass = code, resources = Bundle.main.resourceURL!
        code = ""
        autofilledAddress = nil
        status = "Checking the installer files…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let active = try TVSession(resources)
                try active.prepare()
                DispatchQueue.main.async { self.status = "Checking the TV at " + host + "…" }
                let info = try active.pair(address: host, code: pass)
                let deadline = ContinuousClock.now.advanced(by:.seconds(600))
                let old = active.originalInstalled()
                DispatchQueue.main.async {
                    guard !self.closed else { active.clear(); self.reset(); return }
                    do { try self.rememberConnectedTV(TVPairing(address:host, passphrase:pass), once:once) }
                    catch { self.problem = error.localizedDescription }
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
        guard !busy, stage == .review, let active = takeSession() else { return }
        let deadline = expiresAt
        let artwork = self.artwork
        let enroll = renew || renewOnly, erase = removeOld && hasOriginal, scheduler = schedule
        status = renewOnly ? "Checking the session…" : "Sending GFN to your TV…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                if !renewOnly {
                    try active.install(icon:artwork)
                    installerDefaults?.set(artwork.rawValue, forKey:"launcherIconV2")
                }
                var notice = ""
                if enroll {
                    DispatchQueue.main.async { self.status = "Requesting renewal from LG…" }
                    do { try scheduler.enable(token:active.renewalToken()) }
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
                    if !renewOnly { self.remembered = nil; self.stage = .done }
                    if !enroll && !self.confirmed {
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
        guard !busy, stage == .done, !confirmed, let active = takeSession() else { return }
        let scheduler = schedule, deadline = expiresAt
        status = "Requesting renewal from LG…"
        DispatchQueue.global(qos:.userInitiated).async {
            let notice: String
            do {
                guard ContinuousClock.now < deadline else {
                    throw SetupFailure("The connection expired. Reconnect to enable renewal.")
                }
                // Fetch only on explicit opt-in. The helper needs no TV files.
                let token = try active.renewalToken()
                active.clear()
                try scheduler.enable(token:token)
                notice = ""
            } catch {
                active.clear()
                notice = "Mac renewal setup failed. " + error.localizedDescription
            }
            DispatchQueue.main.async {
                self.updateStatus()
                self.problem = notice
                self.status = ""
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
                            TextField("192.168.1.34",text:Binding(get:{model.address},set:model.changeAddress)).accessibilityLabel("TV IP address")
                        }
                        VStack(alignment:.leading,spacing:6) {
                            Text("TV passphrase").fontWeight(.medium)
                            HStack(spacing:6) {
                                if model.usingSavedPassphrase {
                                    // A read-only value keeps Password AutoFill out of the saved-TV flow.
                                    HStack {
                                        Text(model.passphraseVisible ? model.code : "••••••")
                                            .monospaced().privacySensitive().accessibilityLabel("Saved TV passphrase")
                                        Spacer()
                                        Button("Edit") {
                                            model.editPassphrase()
                                            editingPassphrase = true
                                        }.buttonStyle(.link).accessibilityLabel("Edit TV passphrase")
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
                                let label = model.passphraseVisible ? "Hide passphrase" : "Show passphrase"
                                Button(action:model.togglePassphrase) {
                                    Image(systemName:model.passphraseVisible ? "eye.slash" : "eye")
                                        .frame(width:28,height:28).contentShape(Rectangle())
                                }.buttonStyle(.plain).help(label).accessibilityLabel(label)
                            }
                        }.frame(width:198)
                    }.textFieldStyle(.roundedBorder).controlSize(.large).disabled(model.busy)
                    HStack {
                        Toggle("Save passphrase in Keychain",isOn:Binding(get:{model.remember},set:model.setRemember))
                        Spacer()
                        if model.canUseSaved && model.code.isEmpty && !model.busy {
                            Button(model.locked ? "Unlock saved TV" : "Use saved TV") {
                                Task { await model.loadPairing() }
                            }
                        }
                        if !model.lastAddress.isEmpty {
                            Button("Forget TV") { model.forgetTV() }
                        } else if model.remember {
                            Button("Use saved TV") { Task { await model.loadPairing() } }
                                .disabled(!model.code.isEmpty || !model.ip.isEmpty)
                        }
                    }.disabled(model.busy)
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
                    item("shippingbox","GFN  ·  1.4.12","Sign-in is stored on the TV. Game mode and Wi-Fi Direct discovery may change during play. The app attempts to restore them on exit.")
                    if model.hasOriginal {
                        Toggle("Remove GFN webOS 0.2.0 after the new app opens",isOn:$model.removeOld)
                    }
                    Divider()
                    Text("On the TV, turn on **GFN Settings → General → Renew on launch**.")
                        .fixedSize(horizontal:false, vertical:true)
                    VStack(alignment:.leading,spacing:5) {
                        Toggle(model.managed ? "Refresh weekly renewal from this Mac" : "Renew Developer Mode weekly from this Mac",isOn:$model.renew)
                            .fontWeight(.semibold)
                        Text("Optional backup. A helper stores the LG session in Keychain and checks daily and at login. This Mac needs internet access.")
                            .foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
                    }
                    Text("Pairing closes after 10 minutes.").font(.callout).foregroundStyle(.secondary)
                }.disabled(model.busy)
            } else {
                VStack(alignment:.leading,spacing:12) {
                    item("person.crop.circle", model.opened ? "Check GFN on your TV" : "Open GFN from TV Home","Verify the NVIDIA sign-in page on your phone. Turn off Key Server and leave Dev Mode Status on.")
                    item("clock.arrow.circlepath","Renew Developer Mode on the TV","In GFN Settings → General, enable Renew on launch. GFN tries silently at each full start. Developer Mode may open once a week if needed.")
                    item("gamecontroller","Connect your Xbox controller","In Controllers, select your saved Xbox controller and choose Reconnect. For a new one, hold Pair until the logo flashes rapidly and select it under Nearby.")
                    item("play.rectangle","Start with Balanced  ·  1080p60","Press the red button for stats. If audio skips, check Peak packet gap and Wi-Fi Direct.")
                    if !model.oldResult.isEmpty { Text(model.oldResult).foregroundStyle(.secondary) }
                }
            }
            if model.stage != .review {
                Spacer(minLength:14)
                VStack(alignment:.leading,spacing:8) {
                    Label(model.renewalLine,systemImage:model.confirmed ? "clock.badge.checkmark" : "clock")
                        .fontWeight(.medium)
                    if model.stage == .done && !model.confirmed && !model.busy {
                        if model.session != nil {
                            Text("This Mac saves your LG session in Keychain and requests renewal now, then weekly. Keep it online regularly.")
                                .foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
                            Button("Enable weekly Mac renewal") { model.enableWeeklyRenewal() }
                        } else {
                            Text("Turn Key Server back on and reconnect. Select weekly Mac renewal, then choose Renew only to skip installation.")
                                .foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
                            Button("Reconnect to TV") { model.back() }
                        }
                    }
                    if model.managed {
                        HStack {
                            if model.confirmed { Button("Renew now") { model.manage(disable:false) } }
                            Button("Turn off renewal") { model.manage(disable:true) }
                        }.disabled(model.busy)
                    } else if model.stage == .pair {
                        Text("After connecting, you can add this Mac as a backup.")
                            .foregroundStyle(.secondary)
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
                        if model.manualOverride {
                            Button("Connect and save") { model.connect(updateSaved:true) }.disabled(!model.canConnect)
                        }
                        Button(model.manualOverride ? "Connect once" : "Connect") { model.connect() }
                            .keyboardShortcut(.defaultAction).buttonStyle(ActionStyle())
                            .disabled(!model.canConnect)
                    } else if model.stage == .review {
                        if model.renew && !model.removeOld {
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
        .task { await model.start() }
        .onDisappear { model.windowClosed() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in
            model.passphraseVisible = false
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
    var body: some Scene {
        Window("GFN Installer",id:"main") { SetupWindow(model:Wizard.shared) }
            .windowResizability(.contentSize)
            .restorationBehavior(.disabled)
    }
}
#endif
