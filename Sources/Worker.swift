import Foundation
import Darwin
#if !TEST
import Security
#endif

// Tiny command-line helper. No credentials in arguments, environment, status, or diagnostics.
private enum Failure: Int32, Error {
    case token = 2, keychain = 3, network = 4, refused = 5, file = 6
}

private struct Status: Codable {
    let lastSuccess: Int64?
    let lastAttempt: Int64
    let ok: Bool

    enum CodingKeys: String, CodingKey { case lastSuccess, lastAttempt, ok }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(lastSuccess, forKey: .lastSuccess) // Keep the null key on first failure.
        try c.encode(lastAttempt, forKey: .lastAttempt)
        try c.encode(ok, forKey: .ok)
    }
}

private struct Files {
    let directory: URL
    var statusFile: URL { directory.appendingPathComponent("status.json") }

    func previousSuccess() -> Int64? {
        guard let data = try? Data(contentsOf: statusFile),
              let previous = try? JSONDecoder().decode(Status.self, from: data) else { return nil }
        return previous.lastSuccess
    }

    func write(_ status: Status) throws {
        let path = directory.appendingPathComponent(".status-" + UUID().uuidString).path
        let fd = open(path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw Failure.file }
        defer { close(fd); unlink(path) }
        let bytes = try JSONEncoder().encode(status)
        let count = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        guard count == bytes.count, rename(path, statusFile.path) == 0 else { throw Failure.file }
    }

    func forget() throws {
        guard unlink(statusFile.path) == 0 || errno == ENOENT else { throw Failure.file }
    }
}

#if !TEST
private struct Keychain {
    // SecItem without the data-protection entitlement targets the user's default
    // file-based Keychain. Both enrollment and renewal run in this same binary.
    private let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "local.gfnweboscompanion.renewal",
        kSecAttrAccount as String: "LG Developer Mode"
    ]

    func save(_ data: Data) throws {
        let change = [kSecValueData as String: data]
        var status = SecItemUpdate(item as CFDictionary, change as CFDictionary)
        if status == errSecItemNotFound {
            var addition = item
            addition[kSecValueData as String] = data
            status = SecItemAdd(addition as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.keychain }
    }

    func read(scheduled: Bool) throws -> Data {
        // The modern LAContext flag does not reliably suppress interaction for
        // the legacy file-based Keychain. This process performs just one job.
        if scheduled && SecKeychainSetUserInteractionAllowed(false) != errSecSuccess {
            throw Failure.keychain
        }
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { throw Failure.keychain }
        return data
    }

    func forget() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain }
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private func perform(_ request: URLRequest) async throws -> (Int, Data) {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.urlCredentialStorage = nil
    config.httpCookieStorage = nil
    config.httpShouldSetCookies = false
    config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
    config.waitsForConnectivity = false
    config.timeoutIntervalForRequest = 10
    config.timeoutIntervalForResource = 15
    let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw Failure.network }
    return (http.statusCode, data)
}
#else
// The test build contains neither the Security implementation nor a URLSession.
// It accepts a single fake token and records only a marker beside the test binary.
private let dummy = Data("ExampleToken08".utf8)
private var mode: String { ProcessInfo.processInfo.environment["GFN_TEST_RESPONSE"] ?? "success" }
private struct Keychain {
    private var marker: URL { Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("test-marker") }
    func save(_ data: Data) throws {
        guard data == dummy, mode != "save-error", FileManager.default.createFile(atPath: marker.path, contents: nil)
            else { throw Failure.keychain }
    }
    func read(scheduled: Bool) throws -> Data {
        guard FileManager.default.fileExists(atPath: marker.path), mode != "locked" else { throw Failure.keychain }
        return dummy
    }
    func forget() throws {
        guard unlink(marker.path) == 0 || errno == ENOENT else { throw Failure.keychain }
    }
}
private func perform(_ request: URLRequest) async throws -> (Int, Data) {
    guard request.url?.absoluteString == "https://developer.lge.com/secure/ResetDevModeSession.dev?sessionToken=ExampleToken08",
          request.httpMethod == "GET" else { throw Failure.network }
    let ok = Data(#"{"result":"success","errorCode":"200","errorMsg":"GNL"}"#.utf8)
    switch mode {
    case "offline": throw URLError(.notConnectedToInternet)
    case "redirect": return (302, ok)
    case "http-error": return (500, ok)
    case "refuse": return (200, Data(#"{"result":"fail","errorCode":"ERR_006"}"#.utf8))
    case "malformed": return (200, Data("<html>success</html>".utf8))
    case "wrong-object": return (200, Data(#"[{"result":"success"}]"#.utf8))
    case "multiple": return (200, ok + ok)
    default: return (200, ok)
    }
}
#endif

private func tokenFromInput() throws -> Data {
    guard isatty(STDIN_FILENO) == 0 else { throw Failure.token }
    var data = Data()
    while let chunk = try FileHandle.standardInput.read(upToCount: 4099 - data.count), !chunk.isEmpty {
        data.append(chunk)
        guard data.count <= 4098 else { throw Failure.token }
    }
    if data.last == 10 {
        data.removeLast()
        if data.last == 13 { data.removeLast() }
    }
    return data
}

private func renew(_ token: Data) async throws {
    guard (1...4096).contains(token.count),
          token.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) })
        else { throw Failure.token }
    var endpoint = URLComponents()
    endpoint.scheme = "https"
    endpoint.host = "developer.lge.com"
    endpoint.path = "/secure/ResetDevModeSession.dev"
    endpoint.queryItems = [URLQueryItem(name: "sessionToken", value: String(decoding: token, as: UTF8.self))]
    guard let url = endpoint.url else { throw Failure.network }
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
    let (status, data) = try await perform(request)
    struct Reply: Decodable { let result: String }
    guard (200...299).contains(status), data.count <= 65536,
          let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw Failure.network }
    switch reply.result {
    case "success": return
    case "fail", "failure": throw Failure.refused
    default: throw Failure.network
    }
}

@main
private struct WebOSRenewal {
    static func main() async {
        umask(0o077)
        guard CommandLine.arguments.count == 2,
              ["--enable","--renew","--scheduled","--disable"].contains(CommandLine.arguments[1])
            else { exit(Failure.token.rawValue) }
        let result = await run(CommandLine.arguments[1])
        exit(result)
    }

    static func run(_ action: String) async -> Int32 {
        guard let binary = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return Failure.file.rawValue }
        // Serialize simultaneous login, calendar and manual requests without leaving a lock file.
        let fd = open(binary.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return Failure.file.rawValue }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { return Failure.file.rawValue }
        let files = Files(directory: binary.deletingLastPathComponent())
        let keychain = Keychain()
        if action == "--disable" {
            do { try keychain.forget() } catch { return Failure.keychain.rawValue }
            do { try files.forget() } catch { return Failure.file.rawValue }
            return 0
        }

        let now = Int64(Date().timeIntervalSince1970)
        let last = files.previousSuccess()
        let scheduled = action == "--scheduled"
        if scheduled, let success = last, success <= now, success > now - 7 * 86400 { return 0 }

        let outcome: Int32
        do {
            let token = try action == "--enable" ? tokenFromInput() : keychain.read(scheduled: scheduled)
            try await renew(token)
            if action == "--enable" { try keychain.save(token) }
            outcome = 0
        } catch let failure as Failure {
            outcome = failure.rawValue
        } catch {
            // URL errors can contain the entire request URL. Never log the exception.
            outcome = Failure.network.rawValue
        }
        let status = Status(lastSuccess: outcome == 0 ? now : last, lastAttempt: now, ok: outcome == 0)
        do { try files.write(status) } catch { return Failure.file.rawValue }
        return outcome
    }
}
