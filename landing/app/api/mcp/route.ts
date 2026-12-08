import { bearerToken, corsHeaders, postOnly, preflight, problem, serveMcp, withStore } from "@/lib/agent/http"

export const dynamic = "force-dynamic"

/**
 * The address agents that sign in are given. They send the token they got from signing in;
 * without one the reply tells them where to sign in.
 */
export async function POST(request: Request) {
  const response = await withStore((store) => serveMcp(store, bearerToken(request), request, true))
  return response
}

export const OPTIONS = preflight
export const GET = () => problem(405, "Send MCP messages with POST.", { Allow: "POST", ...corsHeaders })
export const DELETE = postOnly
