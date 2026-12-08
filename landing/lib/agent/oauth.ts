/**
 * Sign-in for agents (OAuth 2.1, as the MCP specification asks for).
 *
 * An agent such as Claude or Codex registers itself, sends the person to the sign-in page, and
 * gets tokens back. Clouded has no accounts, so the person proves the agent is theirs by typing a
 * short pairing code that the Clouded app shows them.
 */
import { fingerprint, newId, newSecret, normalizePairingCode, pkceChallenge } from "./crypto"
import type { KeyValueStore } from "./store"
import type { TokenPair } from "./workspace"
import { lifetimes, openWithCode, openWithRefreshToken, redeemPairingCode } from "./workspace"

export interface OAuthClient {
  id: string
  name: string
  redirectUris: string[]
  createdAt: string
}

const keys = {
  client: (id: string) => `clouded:oauth:client:${id}`,
  code: (print: string) => `clouded:oauth:code:${print}`,
  rate: (name: string, who: string, window: number) => `clouded:rate:${name}:${who}:${window}`,
}

/** A client that nobody has used for this long is forgotten and has to register again. */
const clientLifetime = 180 * 24 * 60 * 60

/** An error in the shape OAuth clients expect. */
export class OAuthError extends Error {
  constructor(
    readonly code: string,
    message: string,
    readonly status = 400,
  ) {
    super(message)
  }
}

// MARK: Discovery

export function protectedResourceMetadata(origin: string) {
  return {
    resource: `${origin}/api/mcp`,
    authorization_servers: [origin],
    bearer_methods_supported: ["header"],
    resource_name: "Clouded",
  }
}

export function authorizationServerMetadata(origin: string) {
  return {
    issuer: origin,
    authorization_endpoint: `${origin}/api/oauth/authorize`,
    token_endpoint: `${origin}/api/oauth/token`,
    registration_endpoint: `${origin}/api/oauth/register`,
    response_types_supported: ["code"],
    grant_types_supported: ["authorization_code", "refresh_token"],
    code_challenge_methods_supported: ["S256"],
    token_endpoint_auth_methods_supported: ["none"],
  }
}

// MARK: Clients

const isLoopback = (url: URL) => url.protocol === "http:" && ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname)

/** Web pages over HTTPS, apps on this computer, and apps with their own address scheme. */
function isAllowedRedirect(value: string): boolean {
  let url: URL
  try {
    url = new URL(value)
  } catch {
    return false
  }
  if (url.hash) return false
  if (url.protocol === "https:") return true
  if (url.protocol === "http:") return isLoopback(url)
  return !["javascript:", "data:", "vbscript:", "file:", "blob:", "about:"].includes(url.protocol)
}

/** Whether `requested` is one of the client's addresses. An app on this computer may use any port. */
export function matchesRedirect(client: OAuthClient, requested: string): boolean {
  if (client.redirectUris.includes(requested)) return true
  let wanted: URL
  try {
    wanted = new URL(requested)
  } catch {
    return false
  }
  if (!isLoopback(wanted)) return false
  return client.redirectUris.some((registered) => {
    const known = new URL(registered)
    return isLoopback(known) && known.hostname === wanted.hostname && known.pathname === wanted.pathname && known.search === wanted.search
  })
}

/** Registers an agent (RFC 7591). Returns what the agent needs to remember. */
export async function registerClient(store: KeyValueStore, body: unknown, now: Date) {
  const input = (typeof body === "object" && body !== null ? body : {}) as Record<string, unknown>
  const redirectUris = Array.isArray(input.redirect_uris) ? input.redirect_uris : []
  if (redirectUris.length === 0 || redirectUris.length > 10 || !redirectUris.every((uri) => typeof uri === "string" && uri.length <= 500 && isAllowedRedirect(uri))) {
    throw new OAuthError("invalid_redirect_uri", "redirect_uris must list one to ten https, localhost or app addresses.")
  }
  const name = typeof input.client_name === "string" && input.client_name.trim() ? input.client_name.trim().slice(0, 80) : "An AI agent"

  const client: OAuthClient = { id: newId(), name, redirectUris: redirectUris as string[], createdAt: now.toISOString() }
  await store.set(keys.client(client.id), JSON.stringify(client), clientLifetime)
  return {
    client_id: client.id,
    client_id_issued_at: Math.floor(now.getTime() / 1000),
    client_name: client.name,
    redirect_uris: client.redirectUris,
    grant_types: ["authorization_code", "refresh_token"],
    response_types: ["code"],
    token_endpoint_auth_method: "none",
  }
}

export async function findClient(store: KeyValueStore, id: string): Promise<OAuthClient | null> {
  if (!id) return null
  const found = await store.get(keys.client(id))
  if (!found) return null
  // Clients in use stay registered.
  await store.expire(keys.client(id), clientLifetime)
  return JSON.parse(found) as OAuthClient
}

// MARK: Authorization

/** What an agent sends the person to the sign-in page with. */
export interface AuthorizationRequest {
  client: OAuthClient
  redirectUri: string
  state?: string
  codeChallenge: string
}

/**
 * Checks the sign-in page's parameters. Problems with the client or its address throw, because
 * the person must not be sent to an address that wasn't registered.
 */
export async function parseAuthorizationRequest(store: KeyValueStore, params: URLSearchParams): Promise<AuthorizationRequest> {
  const client = await findClient(store, params.get("client_id") ?? "")
  if (!client) throw new OAuthError("invalid_client", "This agent isn't registered with Clouded. Try connecting it again.")
  const redirectUri = params.get("redirect_uri") ?? (client.redirectUris.length === 1 ? client.redirectUris[0] : "")
  if (!matchesRedirect(client, redirectUri)) {
    throw new OAuthError("invalid_request", "The agent asked to be sent to an address it didn't register.")
  }
  if (params.get("response_type") !== "code") throw new OAuthError("unsupported_response_type", "Only the code flow is supported.")
  const codeChallenge = params.get("code_challenge") ?? ""
  if (!/^[A-Za-z0-9_-]{43}$/.test(codeChallenge) || (params.get("code_challenge_method") ?? "plain") !== "S256") {
    throw new OAuthError("invalid_request", "The agent must use PKCE with the S256 method.")
  }
  return { client, redirectUri, state: params.get("state") ?? undefined, codeChallenge }
}

interface StoredCode {
  sealed: { id: string; key: string }
  clientId: string
  clientName: string
  redirectUri: string
  codeChallenge: string
}

/**
 * The person typed a pairing code and approved. Returns the address to send them back to, or
 * `null` when the pairing code is wrong, used or too old.
 */
export async function approve(store: KeyValueStore, request: AuthorizationRequest, typedCode: string): Promise<string | null> {
  const workspace = await redeemPairingCode(store, normalizePairingCode(typedCode))
  if (!workspace) return null

  const code = newSecret("clc")
  const stored: StoredCode = {
    sealed: await workspace.sealedKey(code),
    clientId: request.client.id,
    clientName: request.client.name,
    redirectUri: request.redirectUri,
    codeChallenge: request.codeChallenge,
  }
  await store.set(keys.code(await fingerprint(code)), JSON.stringify(stored), lifetimes.authorizationCode)
  return redirectWith(request, { code })
}

/** The address to send the person back to when they say no. */
export function denied(request: AuthorizationRequest): string {
  return redirectWith(request, { error: "access_denied", error_description: "The person didn't approve the connection." })
}

function redirectWith(request: AuthorizationRequest, params: Record<string, string>): string {
  const url = new URL(request.redirectUri)
  for (const [name, value] of Object.entries(params)) url.searchParams.set(name, value)
  if (request.state !== undefined) url.searchParams.set("state", request.state)
  return url.toString()
}

// MARK: Tokens

const tokenResponse = (tokens: TokenPair) => ({
  access_token: tokens.accessToken,
  token_type: "Bearer",
  expires_in: tokens.expiresIn,
  refresh_token: tokens.refreshToken,
})

/** Answers the token endpoint: trades an authorization code or a refresh token for tokens. */
export async function exchangeToken(store: KeyValueStore, form: URLSearchParams, now: Date) {
  const grantType = form.get("grant_type")
  if (grantType === "authorization_code") return tokenResponse(await redeemCode(store, form, now))
  if (grantType === "refresh_token") return tokenResponse(await refresh(store, form))
  throw new OAuthError("unsupported_grant_type", "Use authorization_code or refresh_token.")
}

async function redeemCode(store: KeyValueStore, form: URLSearchParams, now: Date): Promise<TokenPair> {
  const code = form.get("code") ?? ""
  const key = keys.code(await fingerprint(code))
  const found = code ? await store.get(key) : null
  if (!found) throw new OAuthError("invalid_grant", "The authorization code is wrong, used or expired.")
  // A code works once, whether or not the rest checks out.
  await store.del([key])

  const stored = JSON.parse(found) as StoredCode
  const redirectUri = form.get("redirect_uri")
  if (form.get("client_id") !== stored.clientId || (redirectUri !== null && redirectUri !== stored.redirectUri)) {
    throw new OAuthError("invalid_grant", "The authorization code was issued to a different agent.")
  }
  if ((await pkceChallenge(form.get("code_verifier") ?? "")) !== stored.codeChallenge) {
    throw new OAuthError("invalid_grant", "The PKCE verifier doesn't match.")
  }
  const workspace = await openWithCode(store, stored.sealed, code)
  if (!workspace) throw new OAuthError("invalid_grant", "The connection no longer exists.")
  return workspace.createGrant(stored.clientId, stored.clientName, now)
}

async function refresh(store: KeyValueStore, form: URLSearchParams): Promise<TokenPair> {
  const opened = await openWithRefreshToken(store, form.get("refresh_token") ?? "")
  const clientId = form.get("client_id")
  if (!opened || (clientId !== null && clientId !== opened.clientId)) {
    throw new OAuthError("invalid_grant", "The refresh token is wrong, expired or was withdrawn.")
  }
  const tokens = await opened.workspace.renewGrant(opened.grantId)
  if (!tokens) throw new OAuthError("invalid_grant", "The person removed this agent.")
  return tokens
}

// MARK: Rate limits

/**
 * Counts one more attempt and says whether it is still within the limit.
 * @param who What to count by, normally the caller's address.
 */
export async function withinLimit(store: KeyValueStore, name: string, who: string, limit: number, windowSeconds: number, now: Date): Promise<boolean> {
  const key = keys.rate(name, who, Math.floor(now.getTime() / 1000 / windowSeconds))
  const attempts = await store.incrby(key, 1)
  if (attempts === 1) await store.expire(key, windowSeconds * 2)
  return attempts <= limit
}
