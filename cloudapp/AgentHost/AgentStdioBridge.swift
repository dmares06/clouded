import Foundation

/// Lets agents that start a local program, rather than open a URL, reach Clouded.
///
/// Such an agent runs this app with `--mcp-stdio`. Instead of opening its windows, the app then
/// passes each line the agent writes to the Clouded that is already running, and prints the reply.
enum AgentStdioBridge {
    static let flag = "--mcp-stdio"

    private static let notReachable =
        "Clouded isn't running, or Agent Access is turned off. Open Clouded on this Mac and turn on Agent Access."

    static func run() -> Never {
        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if let reply = forward(Data(trimmed.utf8)) {
                var output = reply
                output.append(Data("\n".utf8))
                FileHandle.standardOutput.write(output)
            }
        }
        exit(0)
    }

    /// Sends one message to the running app. Returns the line to print, if the message expects one.
    private static func forward(_ body: Data) -> Data? {
        // Read every time: the address and token change when the person restarts or resets Agent Access.
        guard let info = AgentConnectionInfo.load(), let url = URL(string: info.url) else {
            return MCPServer.unavailableReply(to: body, message: notReachable)
        }

        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(info.token)", forHTTPHeaderField: "Authorization")

        let finished = DispatchSemaphore(value: 0)
        var replyBody: Data?
        var statusCode: Int?
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            replyBody = data
            statusCode = (response as? HTTPURLResponse)?.statusCode
            finished.signal()
        }
        task.resume()
        finished.wait()

        switch statusCode ?? 0 {
        case 200:
            return replyBody
        case 202:
            return nil
        default:
            return MCPServer.unavailableReply(to: body, message: notReachable)
        }
    }
}
