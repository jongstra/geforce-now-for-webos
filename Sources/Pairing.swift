import Foundation

// Both installers keep the verified address inside the encrypted record.
// A preference can prefill the form but cannot authorize a different TV.
struct TVPairing: Codable, Equatable, Sendable {
    let address: String
    let passphrase: String

    init(address: String, passphrase: String) throws {
        guard localAddress(address), validCode(passphrase) else {
            throw SetupFailure("Check the TV address and the six characters in Developer Mode.")
        }
        self.address = address
        self.passphrase = passphrase
    }

    static func decode(_ data: Data) throws -> Self {
        guard let pair = try? JSONDecoder().decode(Self.self, from: data),
              localAddress(pair.address), validCode(pair.passphrase) else {
            throw SetupFailure("The saved pairing is invalid. Enter the code from your TV.")
        }
        return pair
    }
}

struct PairingRevision: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    let seconds: Int
    let nanos: Int
}

enum PairingAccess: Error { case cancelled, changed }

protocol PairingStore: Sendable {
    @MainActor func revision() throws -> PairingRevision?
    func unlock(_ expected: PairingRevision) async throws -> TVPairing
    func save(_ pairing: TVPairing, replacing expected: PairingRevision?) async throws -> PairingRevision
    @MainActor func forget(_ expected: PairingRevision) throws
}
