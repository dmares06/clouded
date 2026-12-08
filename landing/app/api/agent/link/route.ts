import { bearerToken, json, problem, publicOrigin, withStore } from "@/lib/agent/http"
import { openWorkspace } from "@/lib/agent/workspace"

export const dynamic = "force-dynamic"

/** The phone asks for a secret link, for an agent that can't sign in. Asking again replaces the link. */
export async function POST(request: Request) {
  return withStore(async (store) => {
    const workspace = await openWorkspace(store, bearerToken(request), "device")
    if (!workspace) return problem(401, "Unknown connection.")
    const secret = await workspace.createLink()
    return json({ agentUrl: `${publicOrigin(request)}/api/mcp/${secret}` }, 201)
  })
}

/** The phone turns the link off. Signed-in agents keep working. */
export async function DELETE(request: Request) {
  return withStore(async (store) => {
    const workspace = await openWorkspace(store, bearerToken(request), "device")
    if (!workspace) return problem(401, "Unknown connection.")
    await workspace.removeLink()
    return json({ deleted: true })
  })
}
