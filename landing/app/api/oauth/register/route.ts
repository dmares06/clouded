import { callerAddress, corsHeaders, preflight, withStore } from "@/lib/agent/http"
import { OAuthError, registerClient, withinLimit } from "@/lib/agent/oauth"

export const dynamic = "force-dynamic"

const reply = (body: unknown, status: number) =>
  Response.json(body, { status, headers: { "Cache-Control": "no-store", ...corsHeaders } })

/** An agent registers itself before sending anyone to sign in. */
export async function POST(request: Request) {
  return withStore(async (store) => {
    const now = new Date()
    if (!(await withinLimit(store, "register", callerAddress(request), 30, 60 * 60, now))) {
      return reply({ error: "temporarily_unavailable", error_description: "Too many registrations from this network." }, 429)
    }
    try {
      return reply(await registerClient(store, await request.json().catch(() => null), now), 201)
    } catch (error) {
      if (error instanceof OAuthError) return reply({ error: error.code, error_description: error.message }, error.status)
      throw error
    }
  })
}

export const OPTIONS = preflight
