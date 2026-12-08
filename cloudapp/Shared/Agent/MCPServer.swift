import Foundation

/// Speaks the Model Context Protocol (MCP), the standard personal agents use to find and call tools.
/// It turns each JSON-RPC message from an agent into a reply; how the messages travel is up to the host.
final class MCPServer {
    /// Protocol revisions this server can speak, newest first.
    static let supportedVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    private enum ErrorCode {
        static let parseError = -32700
        static let invalidRequest = -32600
        static let methodNotFound = -32601
        static let invalidParams = -32602
        static let unavailable = -32000
    }

    private let toolbox: AgentToolbox
    private let appVersion: String

    init(toolbox: AgentToolbox, appVersion: String = "1.0") {
        self.toolbox = toolbox
        self.appVersion = appVersion
    }

    /// Answers one message, or a batch of them. Returns `nil` when nothing is owed, as for notifications.
    func handle(_ body: Data) -> Data? {
        guard let message = JSONValue.decode(body) else {
            return Self.errorReply(id: .null, code: ErrorCode.parseError, message: "The message is not valid JSON.").encodedData()
        }

        if let batch = message.arrayValue {
            guard !batch.isEmpty else {
                return Self.errorReply(id: .null, code: ErrorCode.invalidRequest, message: "The batch is empty.").encodedData()
            }
            let replies = batch.compactMap { reply(to: $0) }
            return replies.isEmpty ? nil : JSONValue.array(replies).encodedData()
        }
        return reply(to: message)?.encodedData()
    }

    /// The reply to send when Clouded can't be reached, or `nil` if `body` doesn't expect a reply.
    static func unavailableReply(to body: Data, message: String) -> Data? {
        guard let request = JSONValue.decode(body), request["method"] != nil, let id = request["id"] else { return nil }
        return errorReply(id: id, code: ErrorCode.unavailable, message: message).encodedData()
    }

    // MARK: Messages

    private func reply(to message: JSONValue) -> JSONValue? {
        guard message.objectValue != nil else {
            return Self.errorReply(id: .null, code: ErrorCode.invalidRequest, message: "A message must be a JSON object.")
        }
        // A message without a method is the agent answering us; one without an id is a notification.
        // Neither gets a reply.
        guard let method = message["method"]?.stringValue, let id = message["id"] else { return nil }
        let params = message["params"] ?? .object([:])

        switch method {
        case "initialize":
            return Self.resultReply(id: id, initializeResult(params))
        case "ping":
            return Self.resultReply(id: id, .object([:]))
        case "tools/list":
            var result = JSONObject()
            result["tools"] = .array(toolbox.availableTools.map(\.definition))
            return Self.resultReply(id: id, .object(result))
        case "tools/call":
            return callTool(id: id, params: params)
        default:
            return Self.errorReply(id: id, code: ErrorCode.methodNotFound, message: "Clouded doesn't support \"\(method)\".")
        }
    }

    private func initializeResult(_ params: JSONValue) -> JSONValue {
        let requested = params["protocolVersion"]?.stringValue ?? ""
        let version = Self.supportedVersions.contains(requested) ? requested : Self.supportedVersions[0]

        let tools: JSONObject = ["listChanged": .bool(false)]
        let capabilities: JSONObject = ["tools": .object(tools)]
        let serverInfo: JSONObject = [
            "name": .string("clouded"),
            "title": .string("Clouded"),
            "version": .string(appVersion),
        ]
        let result: JSONObject = [
            "protocolVersion": .string(version),
            "capabilities": .object(capabilities),
            "serverInfo": .object(serverInfo),
            "instructions": .string(AgentToolbox.instructions),
        ]
        return .object(result)
    }

    private func callTool(id: JSONValue, params: JSONValue) -> JSONValue {
        guard let name = params["name"]?.stringValue else {
            return Self.errorReply(id: id, code: ErrorCode.invalidParams, message: "A tool call needs a \"name\".")
        }
        let arguments = params["arguments"]?.objectValue ?? [:]
        guard let outcome = toolbox.call(name, arguments: arguments) else {
            return Self.errorReply(id: id, code: ErrorCode.invalidParams, message: "Clouded has no tool named \"\(name)\".")
        }

        let text: JSONObject = ["type": .string("text"), "text": .string(outcome.text)]
        let result: JSONObject = [
            "content": .array([.object(text)]),
            "isError": .bool(outcome.isError),
        ]
        return Self.resultReply(id: id, .object(result))
    }

    // MARK: Replies

    private static func resultReply(id: JSONValue, _ result: JSONValue) -> JSONValue {
        let reply: JSONObject = ["jsonrpc": .string("2.0"), "id": id, "result": result]
        return .object(reply)
    }

    private static func errorReply(id: JSONValue, code: Int, message: String) -> JSONValue {
        let error: JSONObject = ["code": .int(code), "message": .string(message)]
        let reply: JSONObject = ["jsonrpc": .string("2.0"), "id": id, "error": .object(error)]
        return .object(reply)
    }
}
