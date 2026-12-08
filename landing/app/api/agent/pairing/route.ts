import { bearerToken, json, problem, publicOrigin, withStore } from "@/lib/agent/http"
import { storedDate } from "@/lib/agent/time"
import { lifetimes, openWorkspace } from "@/lib/agent/workspace"

export const dynamic = "force-dynamic"

/** The phone asks for a pairing code to show the person, who types it on the agent's sign-in page. */
export async function POST(request: Request) {
  return withStore(async (store) => {
    const workspace = await openWorkspace(store, bearerToken(request), "device")
    if (!workspace) return problem(401, "Unknown connection.")
    const code = await workspace.createPairingCode()
    return json(
      {
        code,
        expiresAt: storedDate(new Date(Date.now() + lifetimes.pairingCode * 1000)),
        // The address the person adds to their agent.
        serverUrl: `${publicOrigin(request)}/api/mcp`,
      },
      201,
    )
  })
}
