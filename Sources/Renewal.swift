import Foundation
import Darwin

struct RenewalStatus: Decodable, Sendable {
    let lastSuccess: Double?
    let lastAttempt: Double
    let ok: Bool
}

// A loaded schedule and a successful request to LG are separate facts.
enum WeeklyRenewal {
    case off, inactive, on(RenewalStatus?)

    var isOn: Bool {
        if case .on = self { return true }
        return false
    }

    var hasSetup: Bool {
        if case .off = self { return false }
        return true
    }
}

struct Renewal: Sendable {
    static let label = "local.gfnweboscompanion.renewal"
    let support: URL
    let plist: URL
    let source: URL
    let launchctl: URL
    let domain: String
    var binary: URL { support.appendingPathComponent("GFNRefresh") }
    var state: URL { support.appendingPathComponent("status.json") }
    var configured: Bool { FileManager.default.fileExists(atPath: plist.path) }
    var installed: Bool { FileManager.default.fileExists(atPath: binary.path) }
    var status: RenewalStatus? {
        guard let data = try? Data(contentsOf: state) else { return nil }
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
        source = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/GFNRefresh")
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

    var weekly: WeeklyRenewal {
        let hasJob = configured, hasHelper = installed
        guard hasJob || hasHelper else { return .off }
        guard hasJob, hasHelper, FileManager.default.isExecutableFile(atPath:binary.path), loaded else {
            return .inactive
        }
        return .on(status)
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
    func enable(token: String) throws {
        let fm = FileManager.default
        let attrs: [FileAttributeKey:Any] = [.posixPermissions:0o700]
        try fm.createDirectory(at: support, withIntermediateDirectories: true, attributes:attrs)
        try fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories:true,attributes:attrs)
        guard try support.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw SetupFailure("The renewal folder is a link. Choose a standard Mac user library.")
        }
        try fm.setAttributes(attrs, ofItemAtPath:support.path)
        let alreadyActive = configured && loaded
        if !installed {
            try fm.copyItem(at:source, to:binary)
        } else if try digest(source) != digest(binary) {
            throw SetupFailure("A different version of the renewal helper is installed. Turn renewal off before enabling the new version.")
        }
        do {
            try worker("--enable", token:token)
        } catch {
            if !configured {
                try? worker("--disable")
                try? fm.removeItem(at:binary)
            }
            throw error
        }
        guard !alreadyActive else { return }
        do {
            try job().write(to:plist,options:.atomic)
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:plist.path)
            guard try run(launchctl, ["bootstrap",domain,plist.path]) == 0, loaded else {
                throw SetupFailure("The Mac did not start the schedule.")
            }
        } catch {
            try? disable()
            throw SetupFailure("LG confirmed a one-time renewal, but macOS did not start the schedule. Check System Settings → General → Login Items & Extensions, then try again.")
        }
    }
    func refresh() throws {
        guard configured && loaded else { throw SetupFailure("The renewal schedule is inactive. Connect to the TV to enable it again.") }
        try worker("--renew")
    }
    func disable() throws {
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
        if fm.fileExists(atPath: state.path) { try fm.removeItem(at:state) }
        _ = rmdir(support.path)
    }
}
