import Foundation
#if !TEST
import Security
import LocalAuthentication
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

enum PairingAccess: Error { case approvalNeeded }

// Keep the address binding inside the protected record, including legacy pairs.
// Preferences can supply the address but never the passphrase.
struct PairingStore {
    #if TEST
    private var bytes: Data?
    private(set) var reads = 0
    private(set) var writes = 0
    var needsApproval = false
    init() {}
    mutating func save(_ pair: TVPairing) throws { bytes = try JSONEncoder().encode(pair); writes += 1 }
    mutating func read(allowPrompt: Bool = true) throws -> TVPairing? {
        reads += 1
        if !allowPrompt && needsApproval { throw PairingAccess.approvalNeeded }
        return try bytes.map(TVPairing.decode)
    }
    mutating func forget() throws { bytes = nil }
    #else
    private let item: [String:Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "local.gfnc9.installer.tv-pairing",
        kSecAttrAccount as String: "LG Developer Mode pairing"
    ]

    func save(_ pair: TVPairing) throws {
        let data = try JSONEncoder().encode(pair)
        let changes: [String:Any] = [kSecValueData as String:data]
        var status = SecItemUpdate(item as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var addition = item
            addition[kSecAttrLabel as String] = "GFN Installer — TV pairing"
            addition[kSecValueData as String] = data
            status = SecItemAdd(addition as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw SetupFailure("Connected, but Keychain couldn’t save this TV. You can still install.")
        }
    }

    @MainActor func read(allowPrompt: Bool = true) throws -> TVPairing? {
        if allowPrompt { return try readItem(silent:false) }
        // The file-based login Keychain can ignore the per-query LAContext.
        // Suppress prompts for just this synchronous lookup in the installer
        // process. No authorization is granted and the helper runs separately.
        var previous: DarwinBoolean = false
        guard SecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess,
              SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
            throw PairingAccess.approvalNeeded
        }
        defer { _ = SecKeychainSetUserInteractionAllowed(previous.boolValue) }
        return try readItem(silent:true)
    }

    private func readItem(silent: Bool) throws -> TVPairing? {
        var query = item
        if silent {
            let context = LAContext()
            context.interactionNotAllowed = true
            query[kSecUseAuthenticationContext as String] = context
        }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        // A missing result during a silent lookup can also be a locked item.
        // Only an explicit lookup may invalidate the saved pairing hint.
        if silent && status != errSecSuccess { throw PairingAccess.approvalNeeded }
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = result as? Data else {
            throw SetupFailure("Couldn’t read this TV from Keychain. Unlock your login Keychain or enter the details again.")
        }
        return try TVPairing.decode(bytes)
    }

    func forget() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SetupFailure("Keychain couldn’t delete the saved TV. Unlock your login Keychain and try again.")
        }
    }
    #endif
}
