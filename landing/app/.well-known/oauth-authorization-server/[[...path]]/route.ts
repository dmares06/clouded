import { corsHeaders, preflight, publicOrigin } from "@/lib/agent/http"
import { authorizationServerMetadata } from "@/lib/agent/oauth"

export const dynamic = "force-dynamic"

/** Tells an agent where to register, send the person to sign in, and get tokens (RFC 8414). */
export function GET(request: Request) {
  return Response.json(authorizationServerMetadata(publicOrigin(request)), { headers: corsHeaders })
}

export const OPTIONS = preflight
