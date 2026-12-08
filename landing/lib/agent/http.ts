/** Shared pieces of the agent routes: reading the caller's secret and turning failures into responses. */
import { handleMcp } from "./mcp"
import type { KeyValueStore } from "./store"
import { getStore, StoreNotConfigured } from "./store"
import { openWorkspace } from "./workspace"

export const json = (body: unknown, status = 200) =>
  Response.json(body, { status, headers: { "Cache-Control": "no-store" } })

export const problem = (status: number, message: string, headers: Record<string, string> = {}) =>
  Response.json({ error: message }, { status, headers: { "Cache-Control": "no-store", ...headers } })

export function bearerToken(request: Request): string {
  const [scheme, token] = (request.headers.get("authorization") ?? "").trim().split(/\s+/)
  return scheme?.toLowerCase() === "bearer" && token ? token : ""
}

/** Runs a route with the store, answering 503 when the server has no database yet. */
export async function withStore(handler: (store: KeyValueStore) => Promise<Response>): Promise<Response> {
  let store: KeyValueStore
  try {
    store = getStore()
  } catch (error) {
    if (error instanceof StoreNotConfigured) return problem(503, error.message)
    throw error
  }
  return handler(store)
}

/** Answers an MCP request from an agent holding `secret`. */
export async function serveMcp(store: KeyValueStore, secret: string, request: Request, now: Date = new Date()): Promise<Response> {
  const workspace = await openWorkspace(store, secret, "agent")
  if (!workspace) {
    return problem(401, "This Clouded agent link isn't valid. The person can create a new one in Clouded on their phone.", {
      "WWW-Authenticate": "Bearer",
    })
  }
  const reply = await handleMcp(workspace, await request.text(), now)
  await workspace.saveMeta({ lastAgentAt: now.toISOString() })
  return reply === null ? new Response(null, { status: 202 }) : json(reply)
}

export const postOnly = () => problem(405, "Send MCP messages with POST.", { Allow: "POST" })
