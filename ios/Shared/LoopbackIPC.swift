import Foundation
import Network
import UIKit

/// Compact JSON state shared between WhisperiOS (background audio host) and WhisperKeyboard.
struct LoopbackIPCResponse: Codable {
    let phase: String
    let level: Double
    let elapsed: Double
    let sessionId: String?
    let liveText: String?
    let pendingId: String?
    let pendingText: String?
    let lastText: String?
    let flavor: String
    let error: String?
    let heartbeat: Double
}

/// Primary zero-hop IPC transport: Team-scoped private named UIPasteboard + Darwin Notifications.
/// Works on Free Apple IDs (same Team ID) without App Groups, never touches the network,
/// never modifies the user's general clipboard, and never triggers the iOS "Allow Paste" banner.
enum PrivatePasteboardIPC {
    private static let boardName = UIPasteboard.Name("com.runyourluck.whisperios.ipc.v1")

    static func writeState(_ state: LoopbackIPCResponse) {
        guard let board = UIPasteboard(name: boardName, create: true),
              let data = try? JSONEncoder().encode(state),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        board.string = json
    }

    static func readState() -> LoopbackIPCResponse? {
        guard let board = UIPasteboard(name: boardName, create: false),
              let json = board.string,
              let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(LoopbackIPCResponse.self, from: data) else {
            return nil
        }
        let age = Date().timeIntervalSince1970 - decoded.heartbeat
        let maxAge: TimeInterval = (decoded.phase == BackgroundSessionPhase.transcribing.rawValue) ? 45.0 : 8.0
        guard decoded.phase != BackgroundSessionPhase.inactive.rawValue, age <= maxAge else {
            return nil
        }
        return decoded
    }

    static func clear() {
        if let board = UIPasteboard(name: boardName, create: false) {
            board.items = []
        }
    }
}

enum LoopbackIPCConfig {
    static let port: NWEndpoint.Port = 49217
}

/// Secondary zero-hop IPC transport: strictly local 127.0.0.1 loopback TCP server inside WhisperiOS.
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
            l.stateUpdateHandler = { state in
                if case .failed(let err) = state {
                    print("[WhisperIPC] Loopback listener failed: \(err)")
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                self?.handle(connection: conn)
            }
            l.start(queue: queue)
            self.listener = l
        } catch {
            print("[WhisperIPC] Loopback listener init error: \(error)")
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

/// Secondary zero-hop IPC client over 127.0.0.1.
enum LoopbackIPCClient {
    private static let queue = DispatchQueue(label: "com.runyourluck.whisperios.loopback.client")

    static func send(_ command: String, timeout: TimeInterval = 0.25, completion: @escaping @MainActor (LoopbackIPCResponse?) -> Void) {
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
