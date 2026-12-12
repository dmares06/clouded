import { bearerToken, callerAddress, json, problem, withStore } from "@/lib/agent/http"
import { withinLimit } from "@/lib/agent/oauth"
import { createConnection, openWorkspace } from "@/lib/agent/workspace"

export const dynamic = "force-dynamic"

/** The phone asks for a new connection. Agents are added to it afterwards, by sign-in or with a link. */
export async function POST(request: Request) {
  return withStore(async (store) => {
    const now = new Date()
    if (!(await withinLimit(store, "connect", callerAddress(request), 10, 60 * 60, now))) {
      return problem(429, "Too many new connections from this network. Try again in an hour.")
    }
    const body = (await request.json().catch(() => ({}))) as { timeZone?: unknown }
    const timeZone = typeof body.timeZone === "string" ? body.timeZone : undefined
    return json(await createConnection(store, now, timeZone), 201)
  })
}

/** The phone disconnects: every agent loses access and everything stored for the connection is erased. */
export async function DELETE(request: Request) {
  return withStore(async (store) => {
    const workspace = await openWorkspace(store, bearerToken(request), "device")
    if (!workspace) return problem(401, "Unknown connection.")
    await workspace.destroy()
    return json({ deleted: true })
  })
}
