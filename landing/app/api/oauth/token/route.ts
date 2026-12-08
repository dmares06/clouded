import { corsHeaders, preflight, withStore } from "@/lib/agent/http"
import { exchangeToken, OAuthError } from "@/lib/agent/oauth"

export const dynamic = "force-dynamic"

const reply = (body: unknown, status: number) =>
  Response.json(body, { status, headers: { "Cache-Control": "no-store", Pragma: "no-cache", ...corsHeaders } })

/** An agent trades the code from the sign-in page, or its refresh token, for tokens. */
export async function POST(request: Request) {
  return withStore(async (store) => {
    try {
      const form = new URLSearchParams(await request.text())
      return reply(await exchangeToken(store, form, new Date()), 200)
    } catch (error) {
      if (error instanceof OAuthError) return reply({ error: error.code, error_description: error.message }, error.status)
      throw error
    }
  })
}

export const OPTIONS = preflight
