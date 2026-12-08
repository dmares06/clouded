import Foundation

typealias JSONObject = [String: JSONValue]

/// A problem the agent can act on: a missing field, an unknown id. The message is sent back to it as is.
struct AgentToolError: Error, Equatable, LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}

/// One input a tool accepts, described as JSON Schema.
struct AgentToolParameter {
    let name: String
    let schema: JSONValue
    let isRequired: Bool

    static func text(_ name: String, _ description: String, required: Bool = false) -> AgentToolParameter {
        AgentToolParameter(name: name, schema: schema("string", description), isRequired: required)
    }

    /// Text that can also be sent as `null` to clear the field.
    static func clearableText(_ name: String, _ description: String) -> AgentToolParameter {
        let schema: JSONObject = [
            "type": .array([.string("string"), .string("null")]),
            "description": .string(description),
        ]
        return AgentToolParameter(name: name, schema: .object(schema), isRequired: false)
    }

    static func flag(_ name: String, _ description: String) -> AgentToolParameter {
        AgentToolParameter(name: name, schema: schema("boolean", description), isRequired: false)
    }

    static func number(_ name: String, _ description: String) -> AgentToolParameter {
        AgentToolParameter(name: name, schema: schema("integer", description), isRequired: false)
    }

    static func choice(_ name: String, _ description: String, _ options: [String]) -> AgentToolParameter {
        let schema: JSONObject = [
            "type": .string("string"),
            "description": .string(description),
            "enum": .array(options.map { JSONValue.string($0) }),
        ]
        return AgentToolParameter(name: name, schema: .object(schema), isRequired: false)
    }

    static func textList(_ name: String, _ description: String) -> AgentToolParameter {
        let items: JSONObject = ["type": .string("string")]
        let schema: JSONObject = [
            "type": .string("array"),
            "description": .string(description),
            "items": .object(items),
        ]
        return AgentToolParameter(name: name, schema: .object(schema), isRequired: false)
    }

    private static func schema(_ type: String, _ description: String) -> JSONValue {
        let schema: JSONObject = ["type": .string(type), "description": .string(description)]
        return .object(schema)
    }
}

/// Something an agent can do in Clouded.
struct AgentTool {
    let name: String
    let title: String
    let description: String
    let parameters: [AgentToolParameter]
    /// `false` for tools that only read. Tools that change data are hidden while access is read-only.
    let changesData: Bool
    /// `true` for tools that remove something the person wrote.
    let isDestructive: Bool
    let run: (AgentToolbox) -> (AgentArguments) throws -> JSONValue

    init(
        _ name: String,
        title: String,
        _ description: String,
        parameters: [AgentToolParameter] = [],
        changesData: Bool = false,
        isDestructive: Bool = false,
        run: @escaping (AgentToolbox) -> (AgentArguments) throws -> JSONValue
    ) {
        self.name = name
        self.title = title
        self.description = description
        self.parameters = parameters
        self.changesData = changesData
        self.isDestructive = isDestructive
        self.run = run
    }

    /// The tool as listed to an agent over MCP.
    var definition: JSONValue {
        var properties = JSONObject()
        for parameter in parameters {
            properties[parameter.name] = parameter.schema
        }
        var inputSchema: JSONObject = ["type": .string("object"), "properties": .object(properties)]
        let required = parameters.filter(\.isRequired).map { JSONValue.string($0.name) }
        if !required.isEmpty {
            inputSchema["required"] = .array(required)
        }

        let annotations: JSONObject = [
            "title": .string(title),
            "readOnlyHint": .bool(!changesData),
            "destructiveHint": .bool(isDestructive),
            "openWorldHint": .bool(false),
        ]
        let definition: JSONObject = [
            "name": .string(name),
            "title": .string(title),
            "description": .string(description),
            "inputSchema": .object(inputSchema),
            "annotations": .object(annotations),
        ]
        return .object(definition)
    }
}

/// The arguments an agent sent with a tool call, read with the checks every tool needs.
struct AgentArguments {
    let values: JSONObject

    /// `true` when the agent sent the key at all, even as `null`.
    func has(_ key: String) -> Bool {
        values[key] != nil
    }

    /// Trimmed text, or `nil` when the key is missing, `null` or blank.
    func string(_ key: String) throws -> String? {
        guard let value = values[key], !value.isNull else { return nil }
        guard let text = value.stringValue else {
            throw AgentToolError("\"\(key)\" must be text.")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func requiredString(_ key: String) throws -> String {
        guard let text = try string(key) else {
            throw AgentToolError("\"\(key)\" is required.")
        }
        return text
    }

    func bool(_ key: String) throws -> Bool? {
        guard let value = values[key], !value.isNull else { return nil }
        guard let flag = value.boolValue else {
            throw AgentToolError("\"\(key)\" must be true or false.")
        }
        return flag
    }

    func int(_ key: String) throws -> Int? {
        guard let value = values[key], !value.isNull else { return nil }
        guard let number = value.intValue else {
            throw AgentToolError("\"\(key)\" must be a whole number.")
        }
        return number
    }

    func uuid(_ key: String) throws -> UUID {
        let text = try requiredString(key)
        guard let id = UUID(uuidString: text) else {
            throw AgentToolError("\"\(key)\" is not a valid id. Use an id returned by one of the list tools.")
        }
        return id
    }

    func strings(_ key: String) throws -> [String] {
        guard let value = values[key], !value.isNull else { return [] }
        guard let items = value.arrayValue else {
            throw AgentToolError("\"\(key)\" must be a list of text.")
        }
        var result: [String] = []
        for item in items {
            guard let text = item.stringValue else {
                throw AgentToolError("\"\(key)\" must be a list of text.")
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                result.append(trimmed)
            }
        }
        return result
    }

    func choice(_ key: String, _ options: [String]) throws -> String? {
        guard let text = try string(key) else { return nil }
        guard options.contains(text) else {
            throw AgentToolError("\"\(key)\" must be one of: \(options.joined(separator: ", ")).")
        }
        return text
    }

    /// A day or a moment, or `nil` when the key is missing, `null` or blank.
    func date(_ key: String, calendar: Calendar) throws -> AgentDate.Parsed? {
        guard let text = try string(key) else { return nil }
        guard let parsed = AgentDate.parse(text, calendar: calendar) else {
            throw AgentToolError(
                "\"\(key)\" is not a date Clouded can read. Use 2026-12-10 for a day or 2026-12-10T15:00 for a time."
            )
        }
        return parsed
    }
}

// MARK: - Calendar

/// A calendar event as agents see it.
struct AgentCalendarEvent: Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let location: String?
    let calendarName: String?
}

/// A calendar event an agent asked to add.
struct AgentCalendarRequest: Equatable {
    let title: String
    let start: Date
    /// For an all-day event, any moment on its last day.
    let end: Date
    let isAllDay: Bool
    let location: String?
    let notes: String?
}

/// The device calendar, as far as agents can use it. Errors are thrown as `AgentToolError`.
protocol AgentCalendar: AnyObject {
    func agentEvents(from start: Date, to end: Date) throws -> [AgentCalendarEvent]
    func agentCreateEvent(_ request: AgentCalendarRequest) throws -> AgentCalendarEvent
}
