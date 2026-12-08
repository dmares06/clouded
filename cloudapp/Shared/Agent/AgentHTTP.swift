import Foundation

/// The small part of HTTP the agent server needs: one request in, one response out, then the connection closes.

struct AgentHTTPRequest: Equatable {
    /// Upper case, e.g. `POST`.
    let method: String
    /// The path without any query string.
    let path: String
    /// Header names in lower case.
    let headers: [String: String]
    let body: Data
}

struct AgentHTTPResponse: Equatable {
    let status: Int
    let headers: [String: String]
    let body: Data

    static func text(_ status: Int, _ message: String, headers: [String: String] = [:]) -> AgentHTTPResponse {
        var headers = headers
        headers["Content-Type"] = "text/plain; charset=utf-8"
        return AgentHTTPResponse(status: status, headers: headers, body: Data(message.utf8))
    }

    /// The bytes to put on the wire.
    func serialized() -> Data {
        var lines = ["HTTP/1.1 \(status) \(Self.reason(for: status))"]
        for name in headers.keys.sorted() {
            lines.append("\(name): \(headers[name] ?? "")")
        }
        lines.append("Content-Length: \(body.count)")
        lines.append("Connection: close")
        var data = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        data.append(body)
        return data
    }

    private static func reason(for status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 202: return "Accepted"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 411: return "Length Required"
        case 413: return "Content Too Large"
        case 431: return "Request Header Fields Too Large"
        default: return "Error"
        }
    }
}

enum AgentHTTPParser {
    static let maxHeaderBytes = 64 * 1024
    static let maxBodyBytes = 4 * 1024 * 1024

    enum Outcome: Equatable {
        /// More bytes are needed.
        case incomplete
        /// The request can't be served; send this and close.
        case rejected(AgentHTTPResponse)
        case request(AgentHTTPRequest)
    }

    /// Reads a request from everything received so far on a connection.
    static func parse(_ received: Data) -> Outcome {
        // A fresh copy, so its indices start at zero.
        let buffer = Data(received)
        guard let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            return buffer.count > maxHeaderBytes ? .rejected(.text(431, "The request headers are too large.")) : .incomplete
        }

        let head = String(decoding: buffer.subdata(in: 0..<headerEnd.lowerBound), as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count == 3 else {
            return .rejected(.text(400, "The request line is malformed."))
        }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }

        guard headers["transfer-encoding"] == nil else {
            return .rejected(.text(411, "Send the body with a Content-Length."))
        }
        guard let length = Int(headers["content-length"] ?? "0"), length >= 0 else {
            return .rejected(.text(400, "The Content-Length is malformed."))
        }
        guard length <= maxBodyBytes else {
            return .rejected(.text(413, "The request is too large."))
        }

        let bodyStart = headerEnd.upperBound
        guard buffer.count - bodyStart >= length else { return .incomplete }

        let target = String(requestLine[1])
        let path = target.components(separatedBy: "?")[0]
        return .request(AgentHTTPRequest(
            method: requestLine[0].uppercased(),
            path: path,
            headers: headers,
            body: buffer.subdata(in: bodyStart..<(bodyStart + length))
        ))
    }
}

/// Decides what each request gets: who may talk to the server, and where the agent's message goes.
struct AgentHTTPRouter {
    static let path = "/mcp"

    let token: String
    /// Answers an MCP message. `nil` means it needed no answer.
    let handleMessage: (Data) -> Data?

    func respond(to request: AgentHTTPRequest) -> AgentHTTPResponse {
        // A web page in the person's browser must never reach this server.
        if let origin = request.headers["origin"], !Self.isLocalOrigin(origin) {
            return .text(403, "Requests from web pages are not allowed.")
        }

        let offered: String?
        if request.path == Self.path || request.path == Self.path + "/" {
            offered = Self.bearerToken(in: request.headers["authorization"])
        } else if request.path.hasPrefix(Self.path + "/") {
            // The token can also be the last part of the address, for agents that can't send a header.
            offered = String(request.path.dropFirst(Self.path.count + 1))
        } else {
            return .text(404, "Not found. The agent endpoint is \(Self.path).")
        }

        guard let offered, AgentAccessToken.matches(offered, token) else {
            return .text(401, "A valid Clouded access token is required.", headers: ["WWW-Authenticate": "Bearer"])
        }
        guard request.method == "POST" else {
            return .text(405, "Send MCP messages with POST.", headers: ["Allow": "POST"])
        }
        guard let reply = handleMessage(request.body) else {
            return AgentHTTPResponse(status: 202, headers: [:], body: Data())
        }
        return AgentHTTPResponse(status: 200, headers: ["Content-Type": "application/json"], body: reply)
    }

    private static func bearerToken(in header: String?) -> String? {
        guard let header else { return nil }
        let parts = header.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count == 2, parts[0].lowercased() == "bearer" else { return nil }
        return String(parts[1])
    }

    private static func isLocalOrigin(_ origin: String) -> Bool {
        guard let host = URLComponents(string: origin)?.host?.lowercased() else { return false }
        return ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)
    }
}

/// The secret an agent presents to prove the person let it in.
enum AgentAccessToken {
    /// A new random token: 64 hex characters.
    static func generate() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<32)
            .map { _ in String(format: "%02x", UInt8.random(in: UInt8.min...UInt8.max, using: &generator)) }
            .joined()
    }

    /// Compares without stopping at the first difference, so timing reveals nothing about the token.
    static func matches(_ offered: String, _ expected: String) -> Bool {
        let offeredBytes = Array(offered.utf8)
        let expectedBytes = Array(expected.utf8)
        guard !expectedBytes.isEmpty, offeredBytes.count == expectedBytes.count else { return false }
        var difference: UInt8 = 0
        for index in expectedBytes.indices {
            difference |= offeredBytes[index] ^ expectedBytes[index]
        }
        return difference == 0
    }
}

/// Where the agent server is listening and the token it expects. The Mac app writes this file while
/// the server runs; the app's own `--mcp-stdio` mode reads it to find the server.
struct AgentConnectionInfo: Codable, Equatable {
    let url: String
    let token: String

    static func fileURL(directory: URL = StorageLocation.dataDirectory()) -> URL {
        directory.appendingPathComponent("agent-connection.json")
    }

    static func load(directory: URL = StorageLocation.dataDirectory()) -> AgentConnectionInfo? {
        guard let data = try? Data(contentsOf: fileURL(directory: directory)) else { return nil }
        return try? JSONDecoder().decode(AgentConnectionInfo.self, from: data)
    }

    /// Saves the file so that only the person's own account can read it.
    func save(directory: URL = StorageLocation.dataDirectory()) throws {
        let url = Self.fileURL(directory: directory)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func remove(directory: URL = StorageLocation.dataDirectory()) {
        try? FileManager.default.removeItem(at: fileURL(directory: directory))
    }
}
