/** The sign-in page an agent sends the person to: they type the pairing code from the Clouded app. */
import type { AuthorizationRequest } from "./oauth"

const escapeHtml = (value: string) =>
  value.replace(/[&<>"']/g, (character) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[character] ?? character)

const pageHeaders = {
  "Content-Type": "text/html; charset=utf-8",
  "Cache-Control": "no-store",
  // The page must never be shown inside another site's frame, where a click could be tricked out of someone.
  "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'",
  "X-Frame-Options": "DENY",
  "Referrer-Policy": "no-referrer",
}

const styles = `
  :root { color-scheme: light dark; }
  body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 24px; box-sizing: border-box;
         font: 16px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", system-ui, sans-serif;
         background: #e0f0ff; color: #121826; }
  main { width: 100%; max-width: 400px; background: #f8faff; border-radius: 16px; padding: 28px; box-sizing: border-box;
         box-shadow: 0 3px 16px rgba(79, 195, 247, .25); }
  h1 { font-size: 22px; margin: 0 0 8px; }
  p { margin: 0 0 16px; color: #4d5c75; }
  strong { color: #121826; }
  label { display: block; font-weight: 600; margin-bottom: 6px; }
  input { width: 100%; box-sizing: border-box; padding: 12px; border: 1px solid #c7e1f7; border-radius: 10px;
          font: 600 22px/1.2 ui-monospace, Menlo, monospace; letter-spacing: 3px; text-align: center; text-transform: uppercase;
          background: #fff; color: #121826; }
  .error { color: #c62828; font-weight: 600; }
  .actions { display: flex; gap: 12px; margin-top: 20px; }
  button { flex: 1; padding: 12px; border-radius: 10px; border: 1px solid #c7e1f7; font: inherit; font-weight: 600; cursor: pointer;
           background: #fff; color: #121826; }
  button.primary { background: #0288d1; border-color: #0288d1; color: #fff; }
  ol { margin: 0 0 16px; padding-left: 20px; color: #4d5c75; }
  @media (prefers-color-scheme: dark) {
    body { background: #0b1220; color: #eef3fa; } main { background: #172033; box-shadow: none; }
    p, ol { color: #a3b3cb; } strong { color: #eef3fa; }
    input, button { background: #1c2740; border-color: #2f4163; color: #eef3fa; }
    button.primary { background: #4fb6f0; border-color: #4fb6f0; color: #0b1220; } .error { color: #ff7b7b; }
  }
`

const page = (title: string, body: string, status: number) =>
  new Response(
    `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">` +
      `<meta name="robots" content="noindex"><title>${escapeHtml(title)}</title><style>${styles}</style></head><body><main>${body}</main></body></html>`,
    { status, headers: pageHeaders },
  )

/** Where the agent takes the person after signing in, in words they can check. */
function destination(redirectUri: string): string {
  const url = new URL(redirectUri)
  if (url.protocol === "https:") return url.host
  if (url.protocol === "http:") return "an app on this computer"
  return `the ${url.protocol.replace(":", "")} app`
}

/** The form. `params` are the agent's original parameters, carried through the form unchanged. */
export function signInPage(request: AuthorizationRequest, params: URLSearchParams, error?: string, status = 200): Response {
  const hidden = [...params.entries()]
    .filter(([name]) => name !== "pairing_code" && name !== "decision")
    .map(([name, value]) => `<input type="hidden" name="${escapeHtml(name)}" value="${escapeHtml(value)}">`)
    .join("")
  const body = `
    <h1>Connect to Clouded</h1>
    <p><strong>${escapeHtml(request.client.name)}</strong> wants to read and update your goals, tasks, projects, notes,
       brain dumps and calendar in Clouded. You'll return to <strong>${escapeHtml(destination(request.redirectUri))}</strong>.</p>
    <ol>
      <li>Open Clouded on your iPhone.</li>
      <li>Tap the cloud menu, then <strong>AI Agents</strong>.</li>
      <li>Tap <strong>Show Sign-In Code</strong> and type the code here.</li>
    </ol>
    <form method="post" autocomplete="off">
      ${hidden}
      <label for="pairing_code">Sign-in code</label>
      <input id="pairing_code" name="pairing_code" inputmode="text" autocapitalize="characters" spellcheck="false"
             maxlength="12" placeholder="XXXX-XXXX" autofocus>
      ${error ? `<p class="error" role="alert">${escapeHtml(error)}</p>` : ""}
      <div class="actions">
        <button type="submit" name="decision" value="deny" formnovalidate>Cancel</button>
        <button type="submit" name="decision" value="allow" class="primary">Connect</button>
      </div>
    </form>
    <p style="margin-top:16px;font-size:14px">Only continue if you started this from your own agent. You can remove an agent in Clouded at any time.</p>`
  return page("Connect to Clouded", body, status)
}

/** Shown when the person can't safely be sent back to the agent. */
export function problemPage(message: string, status = 400): Response {
  return page("Clouded", `<h1>This link can't be used</h1><p>${escapeHtml(message)}</p>`, status)
}
