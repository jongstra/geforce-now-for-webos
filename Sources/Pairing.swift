import Foundation
#if !TEST
import Security
#endif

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

// Keep the address binding inside the protected record, including legacy pairs.
// Preferences can supply the address but never the passphrase.
@MainActor final class PairingStore {
    #if TEST
    private var bytes: Data?
    private(set) var reads = 0
    private(set) var writes = 0
    var cancelNextRead = false
    func save(_ pair: TVPairing) throws { bytes = try JSONEncoder().encode(pair); writes += 1 }
    func read() async throws -> TVPairing? {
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
    private nonisolated static var item: [String:Any] { [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "local.gfnc9.installer.tv-pairing",
        kSecAttrAccount as String: "LG Developer Mode pairing"
    ] }

    func save(_ pair: TVPairing) throws {
        let data = try JSONEncoder().encode(pair)
        let changes: [String:Any] = [kSecValueData as String:data]
        var status = SecItemUpdate(Self.item as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var addition = Self.item
            addition[kSecAttrLabel as String] = "GFN Installer — TV pairing"
            addition[kSecValueData as String] = data
            status = SecItemAdd(addition as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw SetupFailure("Connected, but Keychain couldn’t save this TV. You can still install.")
        }
    }

    // Let macOS authorize this one item. The installer never asks for a Mac password.
    // The blocking Security call may wait for a system dialog, so keep it off the UI thread.
    func read() async throws -> TVPairing? {
        try await Task.detached(priority:.userInitiated) { try Self.readItem() }.value
    }

    private nonisolated static func readItem() throws -> TVPairing? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        if status == errSecUserCanceled || status == errSecAuthFailed || status == errSecInteractionNotAllowed {
            throw PairingAccess.cancelled
        }
        guard status == errSecSuccess, let bytes = result as? Data else {
            throw SetupFailure("Couldn’t read this TV from Keychain. Unlock your login Keychain or enter the details again.")
        }
        return try TVPairing.decode(bytes)
    }

    func forget() throws {
        let status = SecItemDelete(Self.item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SetupFailure("Keychain couldn’t delete the saved TV. Unlock your login Keychain and try again.")
        }
    }
    #endif
}
