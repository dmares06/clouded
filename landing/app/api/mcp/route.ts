import { bearerToken, postOnly, serveMcp, withStore } from "@/lib/agent/http"

export const dynamic = "force-dynamic"

/** For agents that send the secret as a bearer token instead of in the address. */
export async function POST(request: Request) {
  return withStore((store) => serveMcp(store, bearerToken(request), request))
}

export const GET = postOnly
export const DELETE = postOnly
