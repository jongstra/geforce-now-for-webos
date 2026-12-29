import Foundation
import CryptoKit
import Darwin
import Network

struct SetupFailure: LocalizedError {
    let message: String
    init(_ msg: String) { message = msg }
    var errorDescription: String? { message }
}

func localAddress(_ ip: String) -> Bool {
    let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
    let nums = parts.compactMap { UInt8($0) }
    guard nums.count == 4 && nums.map({ String($0) }).joined(separator: ".") == ip else { return false }
    return nums[0] == 10 || (nums[0] == 172 && (16...31).contains(nums[1])) ||
           (nums[0] == 192 && nums[1] == 168)
}
func validCode(_ code: String) -> Bool {
    code.utf8.count == 6 && code.utf8.allSatisfy { (33...126).contains($0) }
}
func digest(_ url: URL) throws -> String {
    let data = try Data(contentsOf: url, options: [.mappedIfSafe])
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

enum LauncherIcon: String, CaseIterable, Sendable {
    case eclipse, swirl, sunset, orbit, fold, racing, ribbon
    static let defaultChoice = LauncherIcon.ribbon
    static func preferred(_ saved: String?) -> LauncherIcon {
        saved.flatMap { LauncherIcon(rawValue: $0) } ?? defaultChoice
    }

    var title: String {
        switch self {
        case .eclipse: return "Eclipse"
        case .swirl: return "Green G"
        case .sunset: return "Sunset"
        case .orbit: return "Orbit"
        case .fold: return "Folded G"
        case .racing: return "Racing"
        case .ribbon: return "Ribbon"
        }
    }
    var digest: String { BuildInfo.iconDigests[self] ?? "" }
    var directory: String { self == .eclipse ? "" : rawValue + "/" }
}

final class TVSession: Sendable {
    let base: URL
    let resources: URL
    let appID = "local.gfn.c9test"
    let filename = "local.gfn.c9test_1.4.12_arm.ipk"
    let shaTools = BuildInfo.toolsDigest
    let node = [BuildInfo.node, "/opt/homebrew/bin/node", "/usr/local/bin/node"]
        .first { FileManager.default.isExecutableFile(atPath:$0) } ?? BuildInfo.node
    init(_ resources: URL) throws {
        self.resources = resources
        let fm = FileManager.default
        base = fm.temporaryDirectory.appendingPathComponent("C9-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }
    func clear() { try? FileManager.default.removeItem(at: base) }
    deinit { clear() }
    // Some CLI messages contain pairing details. Keep raw output private.
    private func run(_ exe: String, _ args: [String], timeout: Double, code: String? = nil, error: String) throws -> String {
        let p = Process()
        let feed = Pipe(), capture = Pipe()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.currentDirectoryURL = base
        p.environment = ["HOME":base.path, "TMPDIR":base.path, "APPDATA":base.path,
                         "PATH":"/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                         "LANG":"en_US.UTF-8", "NO_COLOR":"1"]
        p.standardOutput = capture
        p.standardError = capture
        if code == nil { p.standardInput = FileHandle.nullDevice } else { p.standardInput = feed }
        try p.run()
        let deadline = DispatchTime.now() + timeout
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: deadline, execute: stop)
        defer { stop.cancel() }
        var result = Data()
        var sent = false
        let prompt = Data("input passphrase:".utf8)
        while true {
            let bytes = capture.fileHandleForReading.availableData
            if bytes.isEmpty { break }
            result.append(bytes)
            if let pass = code, !sent, result.range(of: prompt) != nil {
                sent = true
                try feed.fileHandleForWriting.write(contentsOf: Data((pass + "\n").utf8))
                try feed.fileHandleForWriting.close()
            }
            if result.count > 262144 {
                if p.isRunning { p.terminate() }
                p.waitUntilExit()
                throw SetupFailure(error)
            }
        }
        p.waitUntilExit()
        let out = String(decoding: result, as: UTF8.self)
        guard DispatchTime.now() < deadline, p.terminationStatus == 0, (code == nil || sent) else {
            if code != nil && !sent {
                throw SetupFailure("Couldn’t get a key from the TV. Your passphrase hasn’t been checked. Verify the TV IP, turn Key Server off and on, and allow Local Network access on this Mac.")
            }
            if out.localizedCaseInsensitiveContains("wrong passphrase") || out.contains("authentication methods failed") {
                throw SetupFailure("Check the six characters on your TV. Capital letters matter. Then connect again.")
            }
            throw SetupFailure(error)
        }
        return out
    }
    private func cli(_ command: String, _ args: [String], timeout: Double = 20, code: String? = nil,
                     error: String) throws -> String {
        try run(node, ["bin/ares-" + command + ".js"] + args, timeout: timeout, code: code, error: error)
    }
    func prepare() throws {
        guard FileManager.default.isExecutableFile(atPath: node) else {
            throw SetupFailure("The local Node.js installation was not found. Install Node.js and rebuild the app.")
        }
        let tools = resources.appendingPathComponent("webOS-tools.tar.gz")
        let failure = SetupFailure("The installer files did not pass the integrity check. Stop and use an intact copy.")
        guard try digest(tools) == shaTools else { throw failure }
        for icon in LauncherIcon.allCases {
            let path = icon.directory + filename
            let ipk = resources.appendingPathComponent(path)
            guard try digest(ipk) == icon.digest else { throw failure }
            let target = base.appendingPathComponent(path)
            try FileManager.default.createDirectory(at:target.deletingLastPathComponent(), withIntermediateDirectories:true)
            try FileManager.default.copyItem(at:ipk, to:target)
        }
        _ = try run("/usr/bin/tar", ["-xzf",tools.path], timeout: 40, error: "Could not unpack the LG tools on this Mac.")
        let version = try cli("install",["--version"],error: "Could not start LG’s webOS tools.")
        guard version.contains("3.2.6") else { throw SetupFailure("Unexpected LG tools version.") }
    }
    // Check access from this app, since a shell or another installer can have
    // different macOS permissions. No pairing data is sent on this connection.
    static func checkKeyServer(_ address: String) async throws {
        #if TEST
        guard address == "127.0.0.1" else { throw SetupFailure("Test requires a local simulator.") }
        #else
        guard localAddress(address) else { throw SetupFailure("Enter the TV’s local IPv4 address.") }
        #endif
        let connection = NWConnection(host:NWEndpoint.Host(address), port:9991, using:.tcp)
        let (states, events) = AsyncStream<NWConnection.State>.makeStream()
        connection.stateUpdateHandler = { events.yield($0) }
        let timeout = Task {
            try await Task.sleep(for:.seconds(10))
            events.finish()
        }
        defer {
            timeout.cancel()
            events.finish()
            connection.cancel()
        }
        connection.start(queue:DispatchQueue(label:"local.gfnc9.installer.keyserver"))
        // A first-time permission alert can put the connection in .waiting
        // until macOS receives the user's choice and retries automatically.
        for await state in states {
            switch state {
            case .ready: return
            case .waiting(.posix(.ECONNREFUSED)), .failed(.posix(.ECONNREFUSED)):
                throw SetupFailure("The address refused the connection. Check the TV IP and switch on Key Server in Developer Mode. Your passphrase hasn’t been checked.")
            case .failed, .cancelled: events.finish()
            default: break
            }
        }
        if connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
            throw SetupFailure("macOS blocked local network access. Allow GFN Installer in System Settings → Privacy & Security → Local Network, then click Connect again. Your passphrase hasn’t been checked.")
        }
        throw SetupFailure("Key Server didn’t respond. Check the TV IP, Key Server and home network. Your passphrase hasn’t been checked.")
    }
    func pair(address: String, code: String) throws -> String {
        #if TEST
        guard address == "127.0.0.1" else { throw SetupFailure("Test requires a local simulator.") }
        #else
        guard localAddress(address) else { throw SetupFailure("Enter the TV’s local IPv4 address, such as 192.168.1.34.") }
        #endif
        guard validCode(code) else { throw SetupFailure("Enter the six characters from Developer Mode.") }
        _ = try cli("setup-device", ["--add","lgc9","-i","host=" + address,"-i","port=9922","-i","username=prisoner"],
                    error: "LG’s tools could not prepare the TV connection.")
        let keyFailure = "Check the TV address, enable Key Server again and allow Local Network access on the Mac. Both devices need to be on the same home network."
        _ = try cli("novacom",["-d","lgc9","--getkey"], timeout: 30, code: code, error: keyFailure)
        let details = try cli("device", ["-d","lgc9","--system-info"], timeout: 38,
                              error: "Got the TV key, but couldn’t read the TV details. Check that Dev Mode Status is on and the TV is still connected.")
        var attributes = [String:String]()
        for line in details.split(whereSeparator: { $0.isNewline }) {
            let pair = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, ["modelName","firmwareVersion","sdkVersion","boardType"].contains(pair[0]),
               pair[1].range(of: #"^[A-Za-z0-9._ -]{1,48}$"#, options: .regularExpression) != nil {
                attributes[pair[0]] = pair[1]
            }
        }
        let fields = [attributes["modelName"] ?? attributes["boardType"], attributes["firmwareVersion"].map { "Firmware " + $0 },
                      attributes["sdkVersion"].map { "SDK " + $0 }].compactMap { $0 }
        guard !fields.isEmpty else { throw SetupFailure("The TV did not report its software details. Check Developer Mode and try again.") }
        return fields.joined(separator: "  ·  ")
    }
    static func parseRenewalToken(_ raw: String) throws -> String {
        let lines = raw.split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "[Info] Set target device : lgc9" }
        guard lines.count == 1, let token = lines.first, token.utf8.count <= 4096,
              token.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) })
        else { throw SetupFailure("No valid session was returned. Check Developer Mode on the TV.") }
        return token
    }
    func renewalToken() throws -> String {
        let raw = try cli("novacom", ["-d","lgc9","--run","cat /var/luna/preferences/devmode_enabled"],
                          error:"Could not read the Developer Mode session. Check the TV is still connected.")
        return try Self.parseRenewalToken(raw)
    }
    static func originalListed(_ listing: String) -> Bool {
        var original = false
        for line in listing.split(whereSeparator: { $0.isNewline }) {
            if line.hasPrefix("id : ") { original = line == "id : io.github.gfnwebos" }
            if original && line == "version : 0.2.0" { return true }
        }
        return false
    }
    func originalInstalled() -> Bool {
        guard let list = try? cli("install",["-d","lgc9","-F"],timeout:12,error:"Could not check installed packages.") else { return false }
        return Self.originalListed(list)
    }
    func removeOriginal() -> Bool {
        guard originalInstalled() else { return false }
        let output = try? cli("install",["-d","lgc9","-r","io.github.gfnwebos"],timeout:30,error:"Could not remove the earlier app.")
        return output?.contains("Removed package io.github.gfnwebos") == true
    }
    func install(icon: LauncherIcon = .defaultChoice) throws {
        let package = base.appendingPathComponent(icon.directory + filename)
        guard try digest(package) == icon.digest else { throw SetupFailure("The TV package failed its integrity check. Installation stopped.") }
        let err = "Installation was not confirmed. Check TV Home for GFN before retrying. Make sure Developer Mode has time left and the TV has free space."
        let out = try cli("install", ["-d","lgc9",package.path], timeout: 150, error: err)
        guard out.contains("Success") else { throw SetupFailure(err) }
    }
    func launch() -> Bool {
        let result = try? cli("launch", ["-d","lgc9",appID], timeout: 30, error: "Use TV Home to start GFN.")
        return result?.contains("Launched application " + appID) == true
    }
}
