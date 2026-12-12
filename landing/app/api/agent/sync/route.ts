import { bearerToken, json, problem, withStore } from "@/lib/agent/http"
import { openWorkspace, parseSyncRequest } from "@/lib/agent/workspace"

export const dynamic = "force-dynamic"

/** The phone uploads what changed and downloads what agents changed. */
export async function POST(request: Request) {
  return withStore(async (store) => {
    const workspace = await openWorkspace(store, bearerToken(request), "device")
    if (!workspace) return problem(401, "Unknown connection.")

    const parsed = parseSyncRequest(await request.json().catch(() => null))
    if (typeof parsed === "string") return problem(400, parsed)
    return json(await workspace.sync(parsed, new Date()))
  })
}
