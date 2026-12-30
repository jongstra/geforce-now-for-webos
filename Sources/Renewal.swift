import Foundation
import Darwin
import SwiftUI

struct RenewalStatus: Decodable, Equatable, Sendable {
    let lastSuccess: Double?
    let lastAttempt: Double
    let ok: Bool
}

// The state file is atomically replaced on every enrollment or renewal.
// Include its identity so two approvals within the same second cannot collide.
struct WeeklyRenewal: Equatable, Sendable {
    let isOn: Bool
    let hasSetup: Bool
    let result: RenewalStatus?
    fileprivate let files: [ino_t]
    static let off = WeeklyRenewal(isOn:false, hasSetup:false, result:nil, files:[])

    var title: String {
        if isOn { return "Weekly Mac renewal is on" }
        return hasSetup ? "Weekly Mac renewal is inactive" : "Weekly Mac renewal is off"
    }
    var needsAttention: Bool {
        guard isOn else { return hasSetup }
        guard let result, result.ok, let time = result.lastSuccess else { return true }
        return Date().timeIntervalSince1970 - time > 8 * 86400
    }
    var detail: String? {
        guard hasSetup else { return nil }
        guard isOn else { return "This Mac is set up but can’t renew automatically." }
        guard let result, let time = result.lastSuccess else {
            return "No successful renewal recorded. Check Developer Mode on the TV."
        }
        let date = Date(timeIntervalSince1970:time).formatted(date:.abbreviated, time:.shortened)
        if !result.ok { return "Last attempt failed. Last success " + date }
        return (needsAttention ? "Overdue. Last renewed " : "Last renewed ") + date
    }
}

enum RenewalAction { case renew, remove, replace }

// Shared Mac control. An installed schedule belongs to one LG session.
// Never infer that a connected TV matches it from the IP or passphrase.
struct RenewalPanel: View {
    let weekly: WeeklyRenewal
    let canReplace: Bool
    let perform: (RenewalAction, WeeklyRenewal) -> Void
    private struct Confirmation: Identifiable {
        let id = UUID()
        let action: RenewalAction
        let expected: WeeklyRenewal
    }
    @State private var confirmation: Confirmation?

    var body: some View {
        HStack(spacing:12) {
            Image(systemName:weekly.needsAttention ? "exclamationmark.triangle.fill" :
                  (weekly.isOn ? "checkmark.circle.fill" : "clock"))
                .foregroundStyle(weekly.needsAttention ? Color.orange : (weekly.isOn ? .green : .secondary))
                .font(.system(size:17)).frame(width:24).accessibilityHidden(true)
            VStack(alignment:.leading, spacing:4) {
                Text(weekly.title).fontWeight(.semibold)
                if let detail = weekly.detail {
                    Text(detail).foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
                }
                if weekly.isOn {
                    Text("One shared backup for all Developer Mode apps on one TV.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
                }
            }
            Spacer(minLength:6)
            if weekly.isOn {
                Menu("Manage") {
                    Button("Renew now") { perform(.renew, weekly) }
                    if canReplace {
                        Button("Use this TV…") { confirmation = Confirmation(action:.replace, expected:weekly) }
                    }
                    Divider()
                    Button("Turn off…", role:.destructive) {
                        confirmation = Confirmation(action:.remove, expected:weekly)
                    }
                }.fixedSize().accessibilityLabel("Manage weekly Mac renewal")
            } else if weekly.hasSetup {
                Button("Remove setup…") { confirmation = Confirmation(action:.remove, expected:weekly) }
            }
        }
        .alert(item:$confirmation) { request in
            let replace = request.action == .replace
            return Alert(
                title:Text(replace ? "Use this TV for weekly renewal?" : "Remove weekly Mac renewal?"),
                message:Text(replace
                    ? "This Mac can renew one TV. This will renew the selected TV now and replace the saved LG session for all installers. The previous TV will lose its Mac backup."
                    : "This removes the shared schedule, helper and LG session for all installers on this Mac. Saved TV codes and renewal on the TV stay unchanged."),
                primaryButton:.destructive(Text(replace ? "Use this TV" : "Remove for all apps")) {
                    perform(request.action, request.expected)
                }, secondaryButton:.cancel())
        }
    }
}

struct Renewal: Sendable {
    // Keep the existing job label, Keychain service and directory. Both
    // installers manage one schedule, including installs made before the rename.
    static let label = "local.gfnweboscompanion.renewal"
    static let helperName = "webOS Renewal"
    let support: URL
    let plist: URL
    let source: URL
    let launchctl: URL
    let domain: String
    private var current: URL { support.appendingPathComponent(Self.helperName) }
    private var legacy: URL { support.appendingPathComponent("GFNRefresh") }
    private func inode(_ url: URL) -> ino_t {
        var attrs = stat()
        return lstat(url.path, &attrs) == 0 ? attrs.st_ino : 0
    }
    var binary: URL { inode(legacy) != 0 ? legacy : current }
    var state: URL { support.appendingPathComponent("status.json") }
    var configured: Bool { FileManager.default.fileExists(atPath: plist.path) }
    var installed: Bool { FileManager.default.fileExists(atPath: binary.path) }
    var status: RenewalStatus? {
        let fd = open(state.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var attrs = stat()
        guard fstat(fd, &attrs) == 0, attrs.st_mode & S_IFMT == S_IFREG,
              attrs.st_uid == getuid(), attrs.st_nlink == 1, (1...4096).contains(attrs.st_size),
              let data = try? handle.read(upToCount: 4096) else { return nil }
        return try? JSONDecoder().decode(RenewalStatus.self, from: data)
    }

    #if TEST
    init(testRoot: URL) {
        support = testRoot.appendingPathComponent("Test Support")
        plist = testRoot.appendingPathComponent("Agents/test.plist")
        source = testRoot.appendingPathComponent("worker")
        launchctl = testRoot.appendingPathComponent("launchctl")
        domain = "gui/test"
    }
    #else
    init() {
        let library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        support = library.appendingPathComponent("Application Support/GFNWebOSCompanion")
        plist = library.appendingPathComponent("LaunchAgents/" + Self.label + ".plist")
        source = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/" + Self.helperName)
        launchctl = URL(fileURLWithPath: "/bin/launchctl")
        domain = "gui/" + String(getuid())
    }
    #endif

    // No shell. Never put the session token into an argument, environment or plist.
    private func run(_ exe: URL, _ args: [String], input: String? = nil) throws -> Int32 {
        let proc = Process(), pipe = Pipe()
        proc.executableURL = exe
        proc.arguments = args
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        if input == nil { proc.standardInput = FileHandle.nullDevice } else { proc.standardInput = pipe }
        try proc.run()
        if let input {
            try pipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try pipe.fileHandleForWriting.close()
        }
        proc.waitUntilExit()
        return proc.terminationStatus
    }
    var loaded: Bool {
        (try? run(launchctl, ["print", domain + "/" + Self.label])) == 0
    }

    private var matchesSchedule: Bool {
        let fd = open(plist.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return false }
        let handle = FileHandle(fileDescriptor:fd, closeOnDealloc:true)
        defer { try? handle.close() }
        var attrs = stat()
        guard fstat(fd, &attrs) == 0, attrs.st_mode & S_IFMT == S_IFREG,
              attrs.st_uid == getuid(), (1...16384).contains(attrs.st_size),
              let data = try? handle.read(upToCount:16384),
              let job = try? PropertyListSerialization.propertyList(from:data, format:nil) as? [String:Any]
              else { return false }
        return job["Label"] as? String == Self.label &&
            job["ProgramArguments"] as? [String] == [binary.path, "--scheduled"]
    }

    private var conflictingHelpers: Bool { inode(current) != 0 && inode(legacy) != 0 }

    var weekly: WeeklyRenewal {
        let files = [plist, current, legacy, state].map(inode)
        guard files.contains(where: { $0 != 0 }) else { return .off }
        let active = !conflictingHelpers && matchesSchedule &&
            FileManager.default.isExecutableFile(atPath:binary.path) && loaded
        return WeeklyRenewal(isOn:active, hasSetup:true, result:status, files:files)
    }

    // Preserve the installed helper's Keychain identity, including earlier
    // Apple silicon and universal builds. Never replace a working executable.
    private func validateHelper() throws {
        var attrs = stat()
        guard lstat(binary.path, &attrs) == 0, attrs.st_mode & S_IFMT == S_IFREG,
              attrs.st_uid == getuid(), attrs.st_nlink == 1, attrs.st_mode & 0o022 == 0,
              (1...4_194_304).contains(attrs.st_size) else {
            throw SetupFailure("Check the permissions of the installed renewal helper.")
        }
        let hash = try digest(binary)
        if hash == (try digest(source)) { return }
        #if !TEST
        if hash == "2545c945162591c39c6e8ceb4aa981ef7dcadbbc8cad230712ba34ddc6f90757" ||
           hash == "b1af6aabc39f9ba16397143f9afc2d80415538069e9d47889065d4cddb119bfc" { return }
        #endif
        throw SetupFailure("A different renewal helper is installed. Manage it with the installer that set it up.")
    }

    // Installer actions share this short-lived lock. The helper also serializes
    // its own requests with the existing scheduled login and calendar runs.
    private func change(_ expected: WeeklyRenewal, create: Bool = false, action: () throws -> Void) throws {
        let changed = SetupFailure("Weekly renewal changed in another window. Check its status and try again.")
        if create && mkdir(support.path, 0o700) != 0 && errno != EEXIST {
            throw SetupFailure("Couldn’t create the private Mac renewal folder.")
        }
        let fd = open(support.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw changed }
        defer { close(fd) }
        var attrs = stat()
        guard fstat(fd, &attrs) == 0, attrs.st_uid == getuid(), attrs.st_mode & 0o077 == 0 else {
            throw SetupFailure("Check the permissions of the Mac renewal folder.")
        }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0, weekly == expected else { throw changed }
        guard !conflictingHelpers else {
            throw SetupFailure("Two renewal helpers were found. Check the Mac renewal folder before making changes.")
        }
        // Do not replace a job whose files disappeared while launchd still has it.
        if create && !expected.isOn && loaded { throw changed }
        for file in [state, plist, binary] {
            if lstat(file.path, &attrs) != 0 {
                if errno == ENOENT { continue }
                throw changed
            }
            guard attrs.st_mode & S_IFMT == S_IFREG, attrs.st_nlink == 1,
                  attrs.st_uid == getuid(), attrs.st_mode & 0o022 == 0 else {
                throw SetupFailure("Check the permissions of the Mac renewal files.")
            }
        }
        if installed { try validateHelper() }
        try action()
    }

    private func worker(_ command: String, token: String? = nil) throws {
        switch try run(binary, [command], input: token) {
        case 0: return
        case 2,5: throw SetupFailure("LG did not accept the session. Use Extend on the TV while time remains, then connect again.")
        case 3: throw SetupFailure("The renewal helper could not use your login Keychain. Unlock it and try again.")
        case 4: throw SetupFailure("LG did not confirm renewal. Check this Mac’s internet connection and try again.")
        default: throw SetupFailure("The renewal helper could not complete its task. Check the Mac’s storage and try again.")
        }
    }

    func job() throws -> Data {
        let config: [String:Any] = [
            "Label": Self.label,
            "ProgramArguments": [binary.path, "--scheduled"],
            "RunAtLoad": true,
            "StartCalendarInterval": ["Hour": 12, "Minute": 15],
            "ProcessType": "Background",
            "LimitLoadToSessionType": "Aqua"
        ]
        return try PropertyListSerialization.data(fromPropertyList: config, format: .xml, options: 0)
    }
    // The default is intentionally create-only. Replacements must supply
    // the exact state the user confirmed, captured before pairing with LG.
    // Read the TV session only after taking the shared lock and validating
    // the confirmed state. A stale window must never even request a token.
    func enable(token: @autoclosure () throws -> String, replacing expected: WeeklyRenewal = .off) throws {
        try change(expected, create:true) {
            let fm = FileManager.default
            try fm.createDirectory(at:plist.deletingLastPathComponent(), withIntermediateDirectories:true,
                                   attributes:[.posixPermissions:0o700])
            if !installed {
                try fm.copyItem(at:source, to:binary)
                try validateHelper()
            }
            var savedSession = false
            do {
                try worker("--enable", token:token())
                savedSession = true
                guard !expected.isOn else { return }
                try job().write(to:plist, options:.atomic)
                try fm.setAttributes([.posixPermissions:0o600], ofItemAtPath:plist.path)
                guard try run(launchctl, ["bootstrap",domain,plist.path]) == 0, loaded else {
                    throw SetupFailure("LG confirmed a one-time renewal, but macOS did not start the schedule. Check Login Items & Extensions and try again.")
                }
            } catch {
                // A failed attempt to replace or restore never tears down a
                // pre-existing setup or stops the working helper.
                if !expected.hasSetup {
                    if savedSession { try? removeSetup() }
                    else {
                        // A rejected token didn't create a Keychain entry. Do
                        // not ask Keychain to delete an older, unrelated one.
                        _ = unlink(state.path)
                        _ = unlink(binary.path)
                    }
                }
                throw error
            }
        }
    }

    func refresh(_ expected: WeeklyRenewal) throws {
        guard expected.isOn else { throw SetupFailure("Weekly renewal is inactive. Connect to the TV to enable it.") }
        try change(expected) { try worker("--renew") }
    }

    func disable(_ expected: WeeklyRenewal) throws {
        guard expected.hasSetup else { return }
        try change(expected) { try removeSetup() }
    }

    private func removeSetup() throws {
        let fm = FileManager.default
        if loaded {
            _ = try run(launchctl, ["bootout", domain + "/" + Self.label])
            if loaded { throw SetupFailure("macOS could not stop the renewal schedule. Please try again.") }
        }
        if configured { try fm.removeItem(at:plist) }
        if installed {
            try worker("--disable")
            try fm.removeItem(at:binary)
        }
        if fm.fileExists(atPath:state.path) { try fm.removeItem(at:state) }
        // Keep the private, empty directory as the common lock location.
    }
}
