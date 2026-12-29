import Foundation

struct TVPairing: Codable, Equatable, Sendable {
    let address: String
    let passphrase: String

    init(address: String, passphrase: String) throws {
        guard localAddress(address), validCode(passphrase) else {
            throw SetupFailure("Check the IP and passphrase in Developer Mode.")
        }
        self.address = address
        self.passphrase = passphrase
    }

    static func decode(_ data: Data) throws -> Self {
        guard let pair = try? JSONDecoder().decode(Self.self, from: data),
              localAddress(pair.address), validCode(pair.passphrase) else {
            throw SetupFailure("The remembered TV is invalid. Forget it and connect again.")
        }
        return pair
    }
}

enum PairingAccess: Error { case cancelled }

// Only an explicit user action can request the saved passphrase.
// A launch checks for the file without reading its contents.
@MainActor final class PairingStore {
    #if TEST
    private var bytes: Data?
    private(set) var reads = 0, writes = 0
    var cancelNextRead = false
    var hasRecord: Bool { bytes != nil }
    func save(_ pair: TVPairing, replacing: Bool) throws {
        guard replacing || bytes == nil else { throw SetupFailure("A Mac pairing already exists.") }
        bytes = try JSONEncoder().encode(pair)
        writes += 1
    }
    func unlock() async throws -> TVPairing? {
        reads += 1
        await Task.yield()
        if cancelNextRead {
            cancelNextRead = false
            throw PairingAccess.cancelled
        }
        return try bytes.map(TVPairing.decode)
    }
    func forget() throws { bytes = nil }
    #else
    private let vault = MacUnlock(folder:FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/GFN Installer", isDirectory:true))
    var hasRecord: Bool { vault.hasRecord }
    func save(_ pair: TVPairing, replacing: Bool) throws {
        try vault.save(pair, replacing:replacing)
    }
    func unlock() async throws -> TVPairing? {
        // Waiting for Touch ID or a Mac password must not block the window.
        try await Task.detached(priority:.userInitiated) { [vault] in try vault.unlock() }.value
    }
    func forget() throws { try vault.forget() }
    #endif
}
