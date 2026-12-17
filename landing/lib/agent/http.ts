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

/** The site's public address, for links that agents and phones are given. */
export function publicOrigin(request: Request): string {
  return process.env.CLOUDED_PUBLIC_URL?.replace(/\/$/, "") ?? new URL(request.url).origin
}

/** Lets agents that run in a browser call these routes. No cookies are involved, so any origin may. */
export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type, Mcp-Protocol-Version, Mcp-Session-Id",
  "Access-Control-Max-Age": "86400",
}

export const preflight = () => new Response(null, { status: 204, headers: corsHeaders })

/** Who is calling, for rate limits. Cloudflare sets this header itself, so callers can't fake it. */
export function callerAddress(request: Request): string {
  return request.headers.get("cf-connecting-ip")?.trim() || "unknown"
}

/**
 * Answers an MCP request from an agent holding `secret`.
 * @param signIn `true` on the address agents sign in to, so a refusal tells them how to.
 */
export async function serveMcp(store: KeyValueStore, secret: string, request: Request, signIn = false, now: Date = new Date()): Promise<Response> {
  const workspace = await openWorkspace(store, secret, "agent")
  if (!workspace) {
    const challenge = signIn
      ? `Bearer resource_metadata="${publicOrigin(request)}/.well-known/oauth-protected-resource"`
      : "Bearer"
    return problem(401, "Clouded doesn't recognise this agent. The person can connect it again from Clouded on their phone.", {
      "WWW-Authenticate": challenge,
      ...(signIn ? corsHeaders : {}),
    })
  }
  const reply = await handleMcp(workspace, await request.text(), now)
  const headers = signIn ? corsHeaders : {}
  if (reply === null) return new Response(null, { status: 202, headers })
  return Response.json(reply, { headers: { "Cache-Control": "no-store", ...headers } })
}

export const postOnly = () => problem(405, "Send MCP messages with POST.", { Allow: "POST" })
