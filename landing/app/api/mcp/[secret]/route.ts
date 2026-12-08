import { postOnly, serveMcp, withStore } from "@/lib/agent/http"

export const dynamic = "force-dynamic"

/** The address a person gives their agent. The last part of it is the agent's secret. */
export async function POST(request: Request, context: { params: Promise<{ secret: string }> }) {
  const { secret } = await context.params
  return withStore((store) => serveMcp(store, secret, request))
}

export const GET = postOnly
export const DELETE = postOnly
