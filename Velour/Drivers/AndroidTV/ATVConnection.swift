import Foundation
import Network
import Security

enum ATVConnectionError: Error {
    /// TCP connected but TLS was refused — the TV doesn't know our certificate.
    case tlsRejected
    /// Nothing answered on that port.
    case unreachable
}

/// A TLS connection carrying length-prefixed protobuf messages (ports 6466 / 6467).
final class ATVConnection: @unchecked Sendable {
    var onMessage: ((ProtoMessage) -> Void)?
    var onClose: ((Error?) -> Void)?

    private(set) var serverCertificate: SecCertificate?
    private let queue = DispatchQueue(label: "app.velour.atv.connection")
    private var connection: NWConnection?
    private var frames = ProtoFrameBuffer()
    private var closed = false

    /// Opens the TLS connection, presenting our client certificate.
    func open(host: String, port: UInt16, identity: SecIdentity, timeout: TimeInterval = 6) async throws {
        let tls = NWProtocolTLS.Options()
        let opts = tls.securityProtocolOptions
        if let secIdentity = sec_identity_create(identity) {
            sec_protocol_options_set_local_identity(opts, secIdentity)
        }
        sec_protocol_options_set_min_tls_protocol_version(opts, .TLSv12)
        // The TV uses a self-signed certificate; trust is established by the pairing code instead.
        sec_protocol_options_set_verify_block(opts, { [weak self] _, trust, complete in
            let secTrust = sec_trust_copy_ref(trust).takeRetainedValue()
            if let chain = SecTrustCopyCertificateChain(secTrust) as? [SecCertificate], let leaf = chain.first {
                self?.serverCertificate = leaf
            }
            complete(true)
        }, queue)

        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = Int(timeout)
        tcp.noDelay = true
        let params = NWParameters(tls: tls, tcp: tcp)
        let conn = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: params)
        connection = conn

        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            var resumed = false
            let finish: (Result<Void, Error>) -> Void = { r in
                guard !resumed else { return }
                resumed = true
                c.resume(with: r)
            }
            conn.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    finish(.success(()))
                    self?.receive()
                case .waiting(let err):
                    finish(.failure(Self.classify(err)))
                    conn.cancel()
                case .failed(let err):
                    finish(.failure(Self.classify(err)))
                    self?.handleClose(err)
                case .cancelled:
                    finish(.failure(TVError.network("Cancelled")))
                    self?.handleClose(nil)
                default:
                    break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                if !resumed { finish(.failure(ATVConnectionError.unreachable)); conn.cancel() }
            }
        }
    }

    private static func classify(_ error: NWError) -> ATVConnectionError {
        switch error {
        case .tls: return .tlsRejected
        case .posix(let code) where code == .ECONNRESET || code == .EPIPE: return .tlsRejected
        default: return .unreachable
        }
    }

    func send(_ message: ProtoWriter) async throws {
        guard let connection, !closed else { throw TVError.notConnected }
        let data = message.framed
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { c.resume(throwing: TVError.network(error.localizedDescription)) }
                else { c.resume() }
            })
        }
    }

    func close() {
        connection?.cancel()
        connection = nil
    }

    private func receive() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                for frame in self.frames.append(data) {
                    if let msg = ProtoMessage(frame) { self.onMessage?(msg) }
                }
            }
            if isComplete || error != nil {
                self.handleClose(error)
                self.connection?.cancel()
                return
            }
            self.receive()
        }
    }

    private func handleClose(_ error: Error?) {
        guard !closed else { return }
        closed = true
        onClose?(error)
    }
}
