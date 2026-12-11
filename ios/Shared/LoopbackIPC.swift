import Foundation
import Network

/// Compact JSON payload returned by WhisperiOS's loopback-only IPC server (127.0.0.1)
/// to WhisperKeyboard. Strictly local kernel loopback — zero network/internet traffic,
/// works offline in Airplane Mode, and requires NO paid Apple Developer App Group entitlement.
struct LoopbackIPCResponse: Codable {
    let phase: String
    let level: Double
    let elapsed: Double
    let pendingText: String?
    let lastText: String?
    let flavor: String
    let error: String?
}

enum LoopbackIPCConfig {
    static let port: NWEndpoint.Port = 49217
}

/// Runs inside WhisperiOS while the background audio session is armed.
/// Binds strictly to 127.0.0.1 (IPv4 loopback) so it is unreachable from Wi-Fi or cellular.
final class LoopbackIPCServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.runyourluck.whisperios.loopback.server")
    private var listener: NWListener?
    private let handler: @Sendable (String, @escaping @Sendable (LoopbackIPCResponse) -> Void) -> Void

    init(handler: @escaping @Sendable (String, @escaping @Sendable (LoopbackIPCResponse) -> Void) -> Void) {
        self.handler = handler
    }

    func start() {
        stop()
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host.ipv4(.loopback),
            port: LoopbackIPCConfig.port
        )

        do {
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] conn in
                self?.handle(connection: conn)
            }
            l.start(queue: queue)
            self.listener = l
        } catch {
            // Listener failed to bind; host remains functional for in-app recording.
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256) { [weak self] data, _, _, error in
            guard let self, error == nil, let data,
                  let raw = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            let cmd = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            self.handler(cmd) { response in
                guard var encoded = try? JSONEncoder().encode(response) else {
                    connection.cancel()
                    return
                }
                encoded.append(0x0A)
                connection.send(content: encoded, completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
    }
}

/// Runs inside WhisperKeyboard while active on screen to send commands ("status", "start",
/// "stop", "cancel", "consume") to the backgrounded WhisperiOS app over 127.0.0.1.
enum LoopbackIPCClient {
    private static let queue = DispatchQueue(label: "com.runyourluck.whisperios.loopback.client")

    static func send(_ command: String, timeout: TimeInterval = 0.35, completion: @escaping @MainActor (LoopbackIPCResponse?) -> Void) {
        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host.ipv4(.loopback),
            port: LoopbackIPCConfig.port
        )
        let connection = NWConnection(to: endpoint, using: .tcp)
        let completionGate = OnceGate()

        let finish: @Sendable (LoopbackIPCResponse?) -> Void = { resp in
            guard completionGate.claim() else { return }
            connection.cancel()
            Task { @MainActor in
                completion(resp)
            }
        }

        queue.asyncAfter(deadline: .now() + timeout) {
            finish(nil)
        }

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let payload = Data((command + "\n").utf8)
                connection.send(content: payload, completion: .contentProcessed { sendErr in
                    if sendErr != nil {
                        finish(nil)
                        return
                    }
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, recvErr in
                        guard recvErr == nil, let data,
                              let decoded = try? JSONDecoder().decode(LoopbackIPCResponse.self, from: data) else {
                            finish(nil)
                            return
                        }
                        finish(decoded)
                    }
                })
            case .failed, .cancelled:
                finish(nil)
            default:
                break
            }
        }

        connection.start(queue: queue)
    }
}

private final class OnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}
