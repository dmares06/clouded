import Foundation
import Network

/// Accepts agent connections on this Mac only. It listens on 127.0.0.1, so nothing on the
/// network can reach it, and hands each request to the router. Everything runs on the main queue.
final class AgentHTTPServer {
    enum State: Equatable {
        case running
        case failed(String)
    }

    /// Called on the main queue when the server starts listening or fails to.
    var onStateChange: ((State) -> Void)?

    private let router: AgentHTTPRouter
    private var listener: NWListener?

    init(router: AgentHTTPRouter) {
        self.router = router
    }

    func start(port: UInt16) {
        stop()
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else {
            onStateChange?(.failed("Port \(port) can't be used."))
            return
        }

        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: endpointPort)
        parameters.allowLocalEndpointReuse = true
        parameters.acceptLocalOnly = true

        do {
            let listener = try NWListener(using: parameters)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, self.listener === listener else { return }
                switch state {
                case .ready:
                    self.onStateChange?(.running)
                case .failed(let error), .waiting(let error):
                    self.onStateChange?(.failed(error.localizedDescription))
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.serve(connection)
            }
            self.listener = listener
            listener.start(queue: .main)
        } catch {
            onStateChange?(.failed(error.localizedDescription))
        }
    }

    func stop() {
        let stopping = listener
        listener = nil
        stopping?.cancel()
    }

    // MARK: Connections

    private func serve(_ connection: NWConnection) {
        connection.start(queue: .main)
        receive(on: connection, received: Data())
    }

    private func receive(on connection: NWConnection, received: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var buffer = received
            if let data {
                buffer.append(data)
            }

            switch AgentHTTPParser.parse(buffer) {
            case .request(let request):
                self.send(self.router.respond(to: request), on: connection)
            case .rejected(let response):
                self.send(response, on: connection)
            case .incomplete:
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    self.receive(on: connection, received: buffer)
                }
            }
        }
    }

    private func send(_ response: AgentHTTPResponse, on connection: NWConnection) {
        connection.send(content: response.serialized(), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
