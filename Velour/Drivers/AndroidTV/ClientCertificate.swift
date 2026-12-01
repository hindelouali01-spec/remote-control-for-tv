import Foundation
import Security
import CryptoKit

/// Android TV Remote v2 authenticates the phone with a TLS client certificate.
/// We generate a unique RSA-2048 key + self-signed X.509 certificate once per install
/// and keep both in the Keychain, where iOS can hand them to TLS as a `SecIdentity`.
final class ClientCertificate: @unchecked Sendable {
    static let shared = ClientCertificate()

    private let keyTag = Data("app.velour.atvremote.key".utf8)
    private let certLabel = "app.velour.atvremote.cert"
    private let lock = NSLock()

    struct Material {
        let identity: SecIdentity
        let certificate: SecCertificate
        let modulus: Data
        let exponent: Data
    }

    private var cached: Material?

    /// Loads the identity, creating it on first use (takes ~0.5–2 s, call off the main thread).
    func material() throws -> Material {
        lock.lock(); defer { lock.unlock() }
        if let cached { return cached }
        if let existing = loadIdentity() {
            cached = existing
            return existing
        }
        try generate()
        guard let created = loadIdentity() else {
            throw TVError.protocolError("Couldn't create the secure certificate for this TV.")
        }
        cached = created
        return created
    }

    // MARK: Load

    private func loadIdentity() -> Material? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecAttrLabel as String: certLabel,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var ref: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &ref) == errSecSuccess, let ref,
              CFGetTypeID(ref) == SecIdentityGetTypeID() else { return nil }
        let identity = ref as! SecIdentity
        var cert: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &cert) == errSecSuccess, let cert,
              let key = SecCertificateCopyKey(cert),
              let (n, e) = RSAKeyParts.from(publicKey: key) else { return nil }
        return Material(identity: identity, certificate: cert, modulus: n, exponent: e)
    }

    // MARK: Generate

    private func generate() throws {
        // Clean up any half-created items from an earlier attempt.
        SecItemDelete([kSecClass as String: kSecClassKey,
                       kSecAttrApplicationTag as String: keyTag] as [String: Any] as CFDictionary)
        SecItemDelete([kSecClass as String: kSecClassCertificate,
                       kSecAttrLabel as String: certLabel] as [String: Any] as CFDictionary)

        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: keyTag,
                kSecAttrLabel as String: certLabel,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ] as [String: Any],
        ]
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(attrs as CFDictionary, &error),
              let publicKey = SecKeyCopyPublicKey(privateKey),
              let pkcs1 = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw TVError.protocolError("Key generation failed: \(String(describing: error?.takeRetainedValue()))")
        }

        let tbs = X509.tbsCertificate(publicKeyPKCS1: pkcs1, commonName: "atvremote/Velour")
        guard let signature = SecKeyCreateSignature(privateKey, .rsaSignatureMessagePKCS1v15SHA256,
                                                    tbs as CFData, &error) as Data? else {
            throw TVError.protocolError("Certificate signing failed.")
        }
        let der = X509.certificate(tbs: tbs, signature: signature)
        guard let cert = SecCertificateCreateWithData(nil, der as CFData) else {
            throw TVError.protocolError("Certificate encoding failed.")
        }
        let status = SecItemAdd([
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: cert,
            kSecAttrLabel as String: certLabel,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ] as [String: Any] as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            throw TVError.protocolError("Couldn't store the certificate (\(status)).")
        }
    }

    /// Lets the user start over (e.g. after a factory reset of the TV).
    func reset() {
        lock.lock(); defer { lock.unlock() }
        cached = nil
        SecItemDelete([kSecClass as String: kSecClassKey,
                       kSecAttrApplicationTag as String: keyTag] as [String: Any] as CFDictionary)
        SecItemDelete([kSecClass as String: kSecClassCertificate,
                       kSecAttrLabel as String: certLabel] as [String: Any] as CFDictionary)
    }
}

// MARK: - RSA public key parts

enum RSAKeyParts {
    /// Returns (modulus, exponent) as minimal big-endian byte strings (no leading zeros).
    static func from(publicKey: SecKey) -> (Data, Data)? {
        guard let der = SecKeyCopyExternalRepresentation(publicKey, nil) as Data? else { return nil }
        return fromPKCS1(der)
    }

    /// Parses RSAPublicKey ::= SEQUENCE { modulus INTEGER, publicExponent INTEGER }
    static func fromPKCS1(_ der: Data) -> (Data, Data)? {
        var r = DERReader(der)
        guard let seq = r.read(tag: 0x30) else { return nil }
        var inner = DERReader(seq)
        guard let n = inner.read(tag: 0x02), let e = inner.read(tag: 0x02) else { return nil }
        return (stripLeadingZeros(n), stripLeadingZeros(e))
    }

    static func stripLeadingZeros(_ d: Data) -> Data {
        let bytes = [UInt8](d)
        guard let first = bytes.firstIndex(where: { $0 != 0 }) else { return Data([0]) }
        return Data(bytes[first...])
    }
}

struct DERReader {
    private let bytes: [UInt8]
    private var i = 0
    init(_ data: Data) { bytes = [UInt8](data) }

    mutating func read(tag: UInt8) -> Data? {
        guard i < bytes.count, bytes[i] == tag else { return nil }
        i += 1
        guard i < bytes.count else { return nil }
        var len = Int(bytes[i]); i += 1
        if len & 0x80 != 0 {
            let n = len & 0x7F
            guard n <= 4, i + n <= bytes.count else { return nil }
            len = 0
            for _ in 0..<n { len = len << 8 | Int(bytes[i]); i += 1 }
        }
        guard i + len <= bytes.count else { return nil }
        defer { i += len }
        return Data(bytes[i..<i + len])
    }
}

// MARK: - Minimal X.509 v3 encoder

enum X509 {
    static func tbsCertificate(publicKeyPKCS1: Data, commonName: String,
                               notBefore: Date = Date().addingTimeInterval(-86_400),
                               years: Int = 20) -> Data {
        var serial = [UInt8](repeating: 0, count: 8)
        _ = SecRandomCopyBytes(kSecRandomDefault, serial.count, &serial)
        serial[0] &= 0x7F          // keep it positive
        serial[0] |= 0x01          // and non-zero-leading

        let name = sequence(set(sequence(oid([2, 5, 4, 3]) + utf8String(commonName))))
        let notAfter = Calendar(identifier: .gregorian).date(byAdding: .year, value: years, to: notBefore)!

        return sequence(
            tlv(0xA0, integer([2])) +                       // version v3
            integer(serial) +
            sha256WithRSA +
            name +                                          // issuer
            sequence(utcTime(notBefore) + utcTime(notAfter)) +
            name +                                          // subject (self-signed)
            sequence(sequence(oid([1, 2, 840, 113549, 1, 1, 1]) + null) + bitString(publicKeyPKCS1))
        )
    }

    static func certificate(tbs: Data, signature: Data) -> Data {
        sequence(tbs + sha256WithRSA + bitString(signature))
    }

    // DER primitives

    static var sha256WithRSA: Data { sequence(oid([1, 2, 840, 113549, 1, 1, 11]) + null) }
    static var null: Data { Data([0x05, 0x00]) }

    static func length(_ n: Int) -> Data {
        if n < 0x80 { return Data([UInt8(n)]) }
        var bytes: [UInt8] = []
        var v = n
        while v > 0 { bytes.insert(UInt8(v & 0xFF), at: 0); v >>= 8 }
        return Data([0x80 | UInt8(bytes.count)] + bytes)
    }

    static func tlv(_ tag: UInt8, _ content: Data) -> Data {
        Data([tag]) + length(content.count) + content
    }

    static func sequence(_ c: Data) -> Data { tlv(0x30, c) }
    static func set(_ c: Data) -> Data { tlv(0x31, c) }

    static func integer(_ bytes: [UInt8]) -> Data {
        var b = bytes
        while b.count > 1 && b[0] == 0 && b[1] & 0x80 == 0 { b.removeFirst() }
        if let first = b.first, first & 0x80 != 0 { b.insert(0, at: 0) }
        return tlv(0x02, Data(b))
    }

    static func bitString(_ c: Data) -> Data { tlv(0x03, Data([0x00]) + c) }
    static func utf8String(_ s: String) -> Data { tlv(0x0C, Data(s.utf8)) }

    static func oid(_ parts: [UInt]) -> Data {
        var out: [UInt8] = [UInt8(parts[0] * 40 + parts[1])]
        for p in parts.dropFirst(2) {
            var stack: [UInt8] = [UInt8(p & 0x7F)]
            var v = p >> 7
            while v > 0 { stack.insert(UInt8(v & 0x7F) | 0x80, at: 0); v >>= 7 }
            out += stack
        }
        return tlv(0x06, Data(out))
    }

    static func utcTime(_ date: Date) -> Data {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyMMddHHmmss'Z'"
        return tlv(0x17, Data(f.string(from: date).utf8))
    }
}

// MARK: - Pairing secret

enum AndroidTVPairingSecret {
    /// The 6-character hex code shown on the TV. The first byte is a checksum of the hash.
    /// Returns nil if the code can't be right (lets us reject typos before talking to the TV).
    static func compute(code: String,
                        clientModulus: Data, clientExponent: Data,
                        serverModulus: Data, serverExponent: Data) -> Data? {
        let clean = code.trimmingCharacters(in: .whitespaces).uppercased()
        guard clean.count == 6, let codeBytes = Data(hex: clean) else { return nil }
        var h = SHA256()
        h.update(data: clientModulus)
        h.update(data: clientExponent)
        h.update(data: serverModulus)
        h.update(data: serverExponent)
        h.update(data: codeBytes.dropFirst())
        let digest = Data(h.finalize())
        guard digest.first == codeBytes.first else { return nil }
        return digest
    }
}

extension Data {
    init?(hex: String) {
        guard hex.count % 2 == 0 else { return nil }
        var out = Data(capacity: hex.count / 2)
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            guard let b = UInt8(hex[idx..<next], radix: 16) else { return nil }
            out.append(b); idx = next
        }
        self = out
    }
}
