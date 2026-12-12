import { corsHeaders, preflight, publicOrigin } from "@/lib/agent/http"
import { protectedResourceMetadata } from "@/lib/agent/oauth"

export const dynamic = "force-dynamic"

/** Tells an agent which server signs people in for Clouded's MCP address (RFC 9728). */
export function GET(request: Request) {
  return Response.json(protectedResourceMetadata(publicOrigin(request)), { headers: corsHeaders })
}

export const OPTIONS = preflight
