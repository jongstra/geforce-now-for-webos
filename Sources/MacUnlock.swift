// Shared Mac unlock format, compatible with GFN Installer 1.4.14 (MIT).
// Preserve the envelope, HPKE context and filenames across installer updates.
import Foundation
import CryptoKit
import Darwin
import LocalAuthentication
import Security

struct MacUnlock: PairingStore {
    let folder: URL
    private let name = "TVPairing.v1"
    private let invalidFile = SetupFailure("Can’t access the saved pairing. Check its permissions or enter the TV code.")
    static var available: Bool {
        SecureEnclave.isAvailable && LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    private struct Record: Codable {
        let deviceKey: Data
        let encapsulatedKey: Data
        let ciphertext: Data
    }
    private static let info = Data("local.gfnc9.installer.tv-pairing.v1".utf8)

    static func protect(_ pair: TVPairing) throws -> Data {
        guard SecureEnclave.isAvailable,
              let control = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                            [.privateKeyUsage, .userPresence], nil) else {
            throw SetupFailure("Mac unlock requires the Secure Enclave and a Mac login password.")
        }
        let context = LAContext()
        context.interactionNotAllowed = true
        defer { context.invalidate() }
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: control, authenticationContext: context)
        var sender = try HPKE.Sender(recipientKey: key.publicKey, ciphersuite: .P256_SHA256_AES_GCM_256, info: info)
        let sealed = try sender.seal(JSONEncoder().encode(pair))
        return try JSONEncoder().encode(Record(deviceKey: key.dataRepresentation,
                                               encapsulatedKey: sender.encapsulatedKey, ciphertext: sealed))
    }

    static func unprotect(_ data: Data, context: LAContext) throws -> TVPairing {
        let record = try JSONDecoder().decode(Record.self, from: data)
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: record.deviceKey,
                                                                authenticationContext: context)
        // The key operation requests user presence. A separate evaluatePolicy
        // would create a second prompt.
        var recipient = try HPKE.Recipient(privateKey: key, ciphersuite: .P256_SHA256_AES_GCM_256,
                                           info: info, encapsulatedKey: record.encapsulatedKey)
        return try TVPairing.decode(recipient.open(record.ciphertext))
    }

    // Open relative to a private, user-owned directory. Never follow links to a
    // different record or use a file supplied through an address preference.
    private func directory(create: Bool = false) throws -> Int32? {
        if create && mkdir(folder.path, 0o700) != 0 && errno != EEXIST { throw invalidFile }
        let fd = open(folder.path, O_DIRECTORY | O_NOFOLLOW | O_RDONLY | O_CLOEXEC)
        if fd < 0 && errno == ENOENT && !create { return nil }
        guard fd >= 0 else { throw invalidFile }
        var attrs = stat()
        guard fstat(fd, &attrs) == 0, attrs.st_uid == getuid(), attrs.st_mode & 0o077 == 0 else {
            close(fd)
            throw invalidFile
        }
        return fd
    }

    private func revision(_ attrs: stat) throws -> PairingRevision {
        guard attrs.st_mode & S_IFMT == S_IFREG, attrs.st_nlink == 1, attrs.st_uid == getuid(),
              attrs.st_mode & 0o077 == 0, (1...16384).contains(attrs.st_size) else { throw invalidFile }
        return PairingRevision(device: attrs.st_dev, inode: attrs.st_ino,
                               seconds: attrs.st_mtimespec.tv_sec, nanos: attrs.st_mtimespec.tv_nsec)
    }

    private func revision(in dir: Int32) throws -> PairingRevision? {
        var attrs = stat()
        guard fstatat(dir, name, &attrs, AT_SYMLINK_NOFOLLOW) == 0 else {
            if errno == ENOENT { return nil }
            throw invalidFile
        }
        return try revision(attrs)
    }

    // At launch we only need file metadata. Another installer may change the record
    // while this window is open or while the TV verifies a replacement.
    func revision() throws -> PairingRevision? {
        guard let dir = try directory() else { return nil }
        defer { close(dir) }
        return try revision(in: dir)
    }

    func read(_ expected: PairingRevision) throws -> Data {
        guard let dir = try directory() else { throw PairingAccess.changed }
        defer { close(dir) }
        let fd = openat(dir, name, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw PairingAccess.changed }
        defer { close(fd) }
        var attrs = stat()
        guard fstat(fd, &attrs) == 0, try revision(attrs) == expected else { throw PairingAccess.changed }
        guard let data = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: Int(attrs.st_size)),
              data.count == attrs.st_size else { throw invalidFile }
        return data
    }

    @discardableResult
    func write(_ data: Data, replacing expected: PairingRevision?) throws -> PairingRevision {
        guard (1...16384).contains(data.count), let dir = try directory(create: true) else { throw invalidFile }
        defer { close(dir) }
        let temp = "." + UUID().uuidString
        let fd = openat(dir, temp, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw invalidFile }
        defer { close(fd); unlinkat(dir, temp, 0) }
        try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: data)
        var attrs = stat()
        guard fstat(fd, &attrs) == 0 else { throw invalidFile }
        let saved = try revision(attrs)
        try lockForChange(in: dir, expected: expected)
        let flags = expected == nil ? UInt32(RENAME_EXCL) : 0
        guard renameatx_np(dir, temp, dir, name, flags) == 0 else { throw invalidFile }
        return saved
    }

    // Serialize the final check and rename/unlink across installers. Closing
    // the directory releases this lock, including on an error or process exit.
    private func lockForChange(in dir: Int32, expected: PairingRevision?) throws {
        guard flock(dir, LOCK_EX | LOCK_NB) == 0,
              try revision(in: dir) == expected else { throw PairingAccess.changed }
    }

    func forget(_ expected: PairingRevision) throws {
        guard let dir = try directory() else { throw PairingAccess.changed }
        defer { close(dir) }
        try lockForChange(in: dir, expected: expected)
        guard unlinkat(dir, name, 0) == 0 else { throw invalidFile }
    }

    func save(_ pair: TVPairing, replacing expected: PairingRevision?) async throws -> PairingRevision {
        try write(Self.protect(pair), replacing: expected)
    }

    func unlock(_ expected: PairingRevision) async throws -> TVPairing {
        let context = LAContext()
        let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "this installer"
        context.localizedReason = "Unlock your saved LG TV passphrase for \(app)."
        defer { context.invalidate() }
        let data = try read(expected)
        do {
            return try Self.unprotect(data, context: context)
        } catch let error as LAError where [.userCancel, .systemCancel, .appCancel].contains(error.code) {
            throw PairingAccess.cancelled
        } catch {
            throw SetupFailure("Mac unlock couldn’t open this pairing. Try again or choose Enter code.")
        }
    }
}
