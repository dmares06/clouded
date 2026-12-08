import { problemPage, signInPage } from "@/lib/agent/authorize-page"
import { callerAddress } from "@/lib/agent/http"
import { approve, denied, OAuthError, parseAuthorizationRequest, withinLimit } from "@/lib/agent/oauth"
import type { KeyValueStore } from "@/lib/agent/store"
import { getStore, StoreNotConfigured } from "@/lib/agent/store"

export const dynamic = "force-dynamic"

/** Runs `handler` with the store, showing a page instead of JSON when something is wrong. */
async function withPage(handler: (store: KeyValueStore) => Promise<Response>): Promise<Response> {
  try {
    return await handler(getStore())
  } catch (error) {
    if (error instanceof StoreNotConfigured) return problemPage("Agent access isn't set up on this server yet.", 503)
    if (error instanceof OAuthError) return problemPage(error.message, error.status)
    throw error
  }
}

/** An agent sent the person here to sign in. */
export async function GET(request: Request) {
  return withPage(async (store) => {
    const params = new URL(request.url).searchParams
    return signInPage(await parseAuthorizationRequest(store, params), params)
  })
}

/** The person typed their code and chose Connect or Cancel. */
export async function POST(request: Request) {
  return withPage(async (store) => {
    const form = new URLSearchParams(await request.text())
    const authorization = await parseAuthorizationRequest(store, form)
    if (form.get("decision") !== "allow") return Response.redirect(denied(authorization), 303)

    // Codes are short, so guesses from one network are capped.
    if (!(await withinLimit(store, "pair", callerAddress(request), 10, 10 * 60, new Date()))) {
      return signInPage(authorization, form, "Too many tries. Wait ten minutes, then get a new code in Clouded.", 429)
    }
    const back = await approve(store, authorization, form.get("pairing_code") ?? "")
    if (!back) {
      return signInPage(authorization, form, "That code isn't right or has expired. Get a new one in Clouded and try again.", 400)
    }
    return Response.redirect(back, 303)
  })
}
