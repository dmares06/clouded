import { bearerToken, json, problem, withStore } from "@/lib/agent/http"
import { createConnection, openWorkspace } from "@/lib/agent/workspace"

export const dynamic = "force-dynamic"

/** The phone asks for a new connection. The reply holds the link to give an agent. */
export async function POST(request: Request) {
  return withStore(async (store) => {
    const body = (await request.json().catch(() => ({}))) as { timeZone?: unknown }
    const timeZone = typeof body.timeZone === "string" ? body.timeZone : undefined
    const connection = await createConnection(store, new Date(), timeZone)
    const origin = process.env.CLOUDED_PUBLIC_URL?.replace(/\/$/, "") ?? new URL(request.url).origin
    return json({ ...connection, agentUrl: `${origin}/api/mcp/${connection.agentSecret}` }, 201)
  })
}

/** The phone disconnects: the link stops working and everything stored for it is erased. */
export async function DELETE(request: Request) {
  return withStore(async (store) => {
    const workspace = await openWorkspace(store, bearerToken(request), "device")
    if (!workspace) return problem(401, "Unknown connection.")
    await workspace.destroy()
    return json({ deleted: true })
  })
}
