/**
 * Speaks the Model Context Protocol (MCP), the standard personal agents use to find and call
 * tools. Each JSON-RPC message from an agent becomes a reply; nothing is kept between requests.
 */
import { instructions, toolDefinition, ToolError, tools } from "./tools"
import type { Workspace } from "./workspace"

/** Protocol revisions this server can speak, newest first. */
export const supportedVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

const errorCodes = { parse: -32700, invalidRequest: -32600, methodNotFound: -32601, invalidParams: -32602 }

type Json = Record<string, unknown>

const result = (id: unknown, value: unknown): Json => ({ jsonrpc: "2.0", id, result: value })
const failure = (id: unknown, code: number, message: string): Json => ({ jsonrpc: "2.0", id, error: { code, message } })

const isObject = (value: unknown): value is Json => typeof value === "object" && value !== null && !Array.isArray(value)

/** Answers one message or a batch. Returns `null` when nothing is owed, as for notifications. */
export async function handleMcp(workspace: Workspace, body: string, now: Date = new Date()): Promise<unknown | null> {
  let message: unknown
  try {
    message = JSON.parse(body)
  } catch {
    return failure(null, errorCodes.parse, "The message is not valid JSON.")
  }

  if (Array.isArray(message)) {
    if (message.length === 0) return failure(null, errorCodes.invalidRequest, "The batch is empty.")
    const replies: Json[] = []
    for (const entry of message) {
      const reply = await answer(workspace, entry, now)
      if (reply) replies.push(reply)
    }
    return replies.length > 0 ? replies : null
  }
  return answer(workspace, message, now)
}

async function answer(workspace: Workspace, message: unknown, now: Date): Promise<Json | null> {
  if (!isObject(message)) return failure(null, errorCodes.invalidRequest, "A message must be a JSON object.")
  // A message without a method is the agent answering us; one without an id is a notification.
  // Neither gets a reply.
  if (typeof message.method !== "string" || !("id" in message)) return null
  const id = message.id
  const params = isObject(message.params) ? message.params : {}

  switch (message.method) {
    case "initialize": {
      const requested = typeof params.protocolVersion === "string" ? params.protocolVersion : ""
      return result(id, {
        protocolVersion: supportedVersions.includes(requested) ? requested : supportedVersions[0],
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: "clouded", title: "Clouded", version: "1.0.0" },
        instructions,
      })
    }
    case "ping":
      return result(id, {})
    case "tools/list":
      return result(id, { tools: availableTools(workspace).map(toolDefinition) })
    case "tools/call":
      return callTool(workspace, id, params, now)
    default:
      return failure(id, errorCodes.methodNotFound, `Clouded doesn't support "${message.method}".`)
  }
}

function availableTools(workspace: Workspace) {
  return tools.filter((tool) => workspace.meta.allowsChanges || !tool.changesData)
}

const toolResult = (id: unknown, text: string, isError: boolean) => result(id, { content: [{ type: "text", text }], isError })

async function callTool(workspace: Workspace, id: unknown, params: Json, now: Date): Promise<Json> {
  if (typeof params.name !== "string") return failure(id, errorCodes.invalidParams, 'A tool call needs a "name".')
  const tool = tools.find((candidate) => candidate.name === params.name)
  if (!tool) return failure(id, errorCodes.invalidParams, `Clouded has no tool named "${params.name}".`)
  if (tool.changesData && !workspace.meta.allowsChanges) {
    return toolResult(id, "Clouded is set to read-only for agents. The person can allow changes in Clouded on their phone.", true)
  }

  try {
    await workspace.load()
    const extras = await workspace.extras()
    const requestsBefore = extras.eventRequests
    const value = await tool.run({ workspace, extras, now }, isObject(params.arguments) ? params.arguments : {})
    await workspace.commit()
    if (extras.eventRequests !== requestsBefore) await workspace.saveExtras(extras)
    return toolResult(id, JSON.stringify(value), false)
  } catch (error) {
    if (error instanceof ToolError) return toolResult(id, error.message, true)
    throw error
  }
}
