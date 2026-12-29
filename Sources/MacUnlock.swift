import Foundation
import CryptoKit
import LocalAuthentication
import Security

// The private key operation itself requires the user's presence.
struct MacUnlock: Sendable {
    static var available: Bool {
        SecureEnclave.isAvailable && LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error:nil)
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
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl:control, authenticationContext:context)
        var sender = try HPKE.Sender(recipientKey:key.publicKey, ciphersuite:.P256_SHA256_AES_GCM_256, info:info)
        let sealed = try sender.seal(JSONEncoder().encode(pair))
        // dataRepresentation is a hardware-bound opaque handle. The private key
        // stays in the Secure Enclave and no plaintext pairing goes to disk.
        return try JSONEncoder().encode(Record(deviceKey:key.dataRepresentation,
                                              encapsulatedKey:sender.encapsulatedKey, ciphertext:sealed))
    }

    static func unprotect(_ data: Data, context: LAContext) throws -> TVPairing {
        let record = try JSONDecoder().decode(Record.self, from:data)
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation:record.deviceKey,
                                                               authenticationContext:context)
        // One authenticated hardware operation. Calling evaluatePolicy first
        // would add a second, independent request for authentication.
        var recipient = try HPKE.Recipient(privateKey:key, ciphersuite:.P256_SHA256_AES_GCM_256,
                                           info:info, encapsulatedKey:record.encapsulatedKey)
        return try TVPairing.decode(recipient.open(record.ciphertext))
    }

    let folder: URL
    private let name = "TVPairing.v1"
    private let invalidFile = SetupFailure("Can’t access the saved Mac pairing. Check your Application Support folder.")
    var hasRecord: Bool { FileManager.default.fileExists(atPath:folder.appendingPathComponent(name).path) }

    // Restrict access to this user and refuse linked files or directories.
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

    func write(_ data: Data, replacing: Bool = true) throws {
        guard let dir = try directory(create:true) else { throw invalidFile }
        defer { close(dir) }
        let temp = "." + UUID().uuidString
        let fd = openat(dir, temp, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw invalidFile }
        defer { close(fd); unlinkat(dir, temp, 0) }
        let count = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        // A first save must not overwrite an existing pairing if the
        // preferences are missing or another window saved a code first.
        guard count == data.count,
              renameatx_np(dir, temp, dir, name, replacing ? 0 : UInt32(RENAME_EXCL)) == 0 else { throw invalidFile }
    }

    func read() throws -> Data? {
        guard let dir = try directory() else { return nil }
        defer { close(dir) }
        let fd = openat(dir, name, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        if fd < 0 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw invalidFile }
        defer { close(fd) }
        var attrs = stat()
        guard fstat(fd, &attrs) == 0, attrs.st_mode & S_IFMT == S_IFREG,
              attrs.st_uid == getuid(), attrs.st_mode & 0o077 == 0, (1...16384).contains(attrs.st_size),
              let data = try FileHandle(fileDescriptor:fd, closeOnDealloc:false).read(upToCount:Int(attrs.st_size)),
              data.count == attrs.st_size else { throw invalidFile }
        return data
    }

    func forget() throws {
        guard let dir = try directory() else { return }
        defer { close(dir) }
        if unlinkat(dir, name, 0) != 0 && errno != ENOENT { throw invalidFile }
    }

    func save(_ pair: TVPairing, replacing: Bool = true) throws {
        do { try write(Self.protect(pair), replacing:replacing) }
        catch let error as NSError where error.domain == NSOSStatusErrorDomain && error.code == errSecInteractionNotAllowed {
            throw SetupFailure("Mac unlock couldn’t save the TV code. Keep this Mac unlocked and try again.")
        } catch { throw SetupFailure("Mac unlock couldn’t save the TV code. You can still connect using the code on the TV.") }
    }

    func unlock() throws -> TVPairing? {
        let context = LAContext()
        context.localizedReason = "Unlock your saved LG TV passphrase in GFN Installer."
        defer { context.invalidate() }
        do {
            guard let data = try read() else { return nil }
            return try Self.unprotect(data, context:context)
        } catch let error as LAError where [.userCancel, .systemCancel, .appCancel].contains(error.code) {
            throw PairingAccess.cancelled
        } catch {
            throw SetupFailure("Mac unlock couldn’t open this pairing. Try again or choose Enter code to connect with the TV passphrase.")
        }
    }
}
