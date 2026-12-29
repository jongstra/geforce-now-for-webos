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
    @Published var artwork = LauncherIcon(rawValue: UserDefaults.standard.string(forKey:"launcherIconV2") ?? "") ?? .eclipse
    @Published var hasOriginal = false
    @Published var removeOld = false
    @Published var renew = false
    @Published var oldResult = ""
    @Published var renewalLine = ""
    @Published var managed = false
    @Published var confirmed = false
    @Published var remember = UserDefaults.standard.object(forKey: "rememberPairing") as? Bool ?? true
    @Published var hasPairing = false
    private var pairing = PairingStore()
    private var autofilledAddress: String?
    private var initialized = false

    func loadPairing() {
        guard remember else { return }
        do {
            if let saved = try pairing.read() {
                hasPairing = true
                guard address.isEmpty || ip == saved.address else { return }
                address = saved.address
                code = saved.passphrase
                autofilledAddress = saved.address
            }
        } catch {
            hasPairing = true
            problem = error.localizedDescription
        }
    }
    func start() {
        guard !initialized else { return }
        initialized = true
        updateStatus()
        loadPairing()
    }
    func changeAddress(_ value: String) {
        address = value
        if let saved = autofilledAddress, saved != ip {
            code = ""
            autofilledAddress = nil
        }
    }
    func forgetTV() {
        do {
            try pairing.forget()
            hasPairing = false
            autofilledAddress = nil
            address = ""
            code = ""
        } catch { problem = error.localizedDescription }
    }
    func setRemember(_ value: Bool) {
        guard !busy else { return }
        if !value && hasPairing {
            do {
                try pairing.forget()
                hasPairing = false
                if autofilledAddress != nil { code = "" }
                autofilledAddress = nil
            } catch { problem = error.localizedDescription; return }
        }
        remember = value
        UserDefaults.standard.set(value, forKey:"rememberPairing")
    }
    func back() {
        reset()
        if hasPairing { loadPairing() }
    }

    let schedule = Renewal()
    var session: TVSession?
    func updateStatus() {
        managed = schedule.configured || schedule.installed
        confirmed = schedule.configured && schedule.loaded
        guard confirmed else {
            renewalLine = managed ? "Mac schedule inactive. Reconnect to set up renewal." : "Renewal from this Mac is off."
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
    private var expiry: Timer?
    var ip: String { address.trimmingCharacters(in: .whitespacesAndNewlines) }
    var busy: Bool { !status.isEmpty }
    func reset() {
        autofilledAddress = nil
        expiry?.invalidate()
        session?.clear()
        session = nil
        code = ""
        hasOriginal = false
        removeOld = false
        renew = false
        status = ""
        stage = .pair
    }
    func connect() {
        guard !busy, localAddress(ip), validCode(code) else { return }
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
                let old = active.originalInstalled()
                DispatchQueue.main.async {
                    if self.remember {
                        do {
                            try self.pairing.save(TVPairing(address:host, passphrase:pass))
                            self.hasPairing = true
                        } catch { self.problem = error.localizedDescription }
                    }
                    self.details = info
                    self.hasOriginal = old
                    self.updateStatus()
                    self.session = active
                    self.stage = .review
                    self.status = ""
                    self.expiry = Timer.scheduledTimer(withTimeInterval: 600, repeats: false) { _ in
                        DispatchQueue.main.async {
                            if !self.busy && self.stage == .review {
                                self.reset()
                                self.problem = "The connection closed after 10 minutes. Turn Key Server back on and connect again."
                            }
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.reset()
                    self.problem = error.localizedDescription
                }
            }
        }
    }
    func install(renewOnly: Bool = false) {
        guard !busy, stage == .review, let active = session else { return }
        expiry?.invalidate()
        let artwork = self.artwork
        let enroll = renew || renewOnly, erase = removeOld && hasOriginal, scheduler = schedule
        status = renewOnly ? "Checking the session…" : "Sending GFN C9 Test to your TV…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                if !renewOnly {
                    try active.install(icon:artwork)
                    UserDefaults.standard.set(artwork.rawValue, forKey:"launcherIconV2")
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
                active.clear()
                let note = notice, old = result
                DispatchQueue.main.async {
                    self.reset()
                    self.updateStatus()
                    self.opened = launched
                    self.oldResult = old
                    if !renewOnly { self.stage = .done } else if self.hasPairing { self.loadPairing() }
                    self.problem = note
                }
            } catch {
                active.clear()
                DispatchQueue.main.async { self.reset(); self.problem = error.localizedDescription }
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
    let guide = URL(string:"https://webostv.developer.lge.com/develop/getting-started/developer-mode-app")!
    let project = URL(string:"https://github.com/Maurxp/GFNwebOS/blob/v1.4.3/docs/TECHNICAL-NOTES.md#wi-fi")!
    var title: String {
        switch model.stage {
        case .pair: return "Connect to your LG C9"
        case .review: return "Install GFN C9 Test"
        case .done: return "GFN C9 Test is installed"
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
                    Text("GFN C9 TEST   /   WEBOS").font(.caption.weight(.bold)).tracking(1).foregroundStyle(.secondary)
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
                            SecureField("6 characters",text:$model.code).accessibilityLabel("TV passphrase")
                        }.frame(width:165)
                    }.textFieldStyle(.roundedBorder).controlSize(.large).disabled(model.busy)
                    HStack {
                        Toggle("Remember this TV in Keychain",isOn:Binding(get:{model.remember},set:model.setRemember))
                        Spacer()
                        if model.hasPairing { Button("Forget TV") { model.forgetTV() } }
                    }.disabled(model.busy)
                    Text(model.hasPairing ? "If the TV shows a different passphrase, replace it here. A successful connection updates the saved details." : "Use the case-sensitive passphrase on the TV. When enabled, Keychain saves the IP and passphrase after a successful connection.")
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
                    item("shippingbox","GFN C9 Test  ·  1.4.7  ·  Unofficial","Sign-in is stored on the TV. Game mode and Wi-Fi Direct discovery may change during play. The app attempts to restore them on exit.")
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
                VStack(alignment:.leading,spacing:17) {
                    item("person.crop.circle", model.opened ? "Check GFN C9 Test on your TV" : "Open GFN C9 Test from TV Home","If prompted, verify the NVIDIA sign-in page on your phone. Turn Key Server off and leave Dev Mode Status on.")
                    item("clock.arrow.circlepath","Renew Developer Mode on the TV","In GFN Settings → General, turn on Renew on launch. If you haven’t played recently, check the timer in Developer Mode and use Extend before it expires.")
                    item("gamecontroller","Connect your Xbox controller","Open Controllers in the TV app. Hold Pair on the Xbox controller until the logo flashes rapidly, then select it on screen.")
                    item("play.rectangle","Start with Balanced  ·  1080p60","Press the red button on the remote during play. If the sound skips, check Peak packet gap and Wi-Fi Direct. Try Motion for faster play or Detail for a sharper picture if available.")
                    if !model.oldResult.isEmpty { Text(model.oldResult).foregroundStyle(.secondary) }
                }
            }
            if model.stage != .review {
                Spacer(minLength:14)
                VStack(alignment:.leading,spacing:8) {
                    Label(model.renewalLine,systemImage:model.confirmed ? "clock.badge.checkmark" : "clock")
                        .fontWeight(.medium)
                    if model.managed {
                        HStack {
                            if model.confirmed { Button("Renew now") { model.manage(disable:false) } }
                            Button("Turn off renewal") { model.manage(disable:true) }
                        }.disabled(model.busy)
                    } else {
                        Text(model.stage == .pair ? "After connecting, you can add this Mac as a backup." : "You can add weekly Mac renewal by connecting again.")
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
                        Button("Connect") { model.connect() }.keyboardShortcut(.defaultAction).buttonStyle(ActionStyle())
                            .disabled(!localAddress(model.ip) || !validCode(model.code))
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
        .frame(width:552,height:620,alignment:.topLeading)
        .onAppear { model.start() }
        .interactiveDismissDisabled(model.busy)
        .onChange(of:model.busy) { _, value in
            NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain })?.standardWindowButton(.closeButton)?.isEnabled = !value
        }
        .alert("GFN C9 Installer",isPresented:Binding(get:{ !model.problem.isEmpty },set:{ if !$0 { model.problem = "" } })) {
            Button("OK") { model.problem = "" }
        } message: { Text(model.problem) }
    }
}
@main struct SetupApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        Window("GFN C9 Installer",id:"main") { SetupWindow(model:Wizard.shared) }
            .windowResizability(.contentSize)
            .restorationBehavior(.disabled)
    }
}
