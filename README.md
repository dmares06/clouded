# Clouded

Clouded is a local-first macOS productivity app with a matching marketing site.

It combines quick capture, lightweight planning, and always-available desktop surfaces:

- Tasks with categories and due dates
- Notes for fast capture
- Projects with dedicated task lists
- A Pomodoro-style focus timer
- Brain Dump voice capture
- Calendar / Up Next integration
- Pop-out desktop widgets and a notch-style panel

## Open Source

Clouded is open source under the MIT License. You are free to use, modify, and distribute it under the terms in [LICENSE](LICENSE).

## Repository Structure

```text
cloudapp/   Native macOS app built with SwiftUI
landing/    Next.js marketing site and download pages
```

## Getting Started

### macOS app

Open `cloudapp/Cloud.xcodeproj` in Xcode and run the `Cloud` target.

### Landing site

Requirements:

- Node.js 22+
- pnpm

Install dependencies:

```bash
cd landing
pnpm install
```

Run the development server:

```bash
pnpm dev
```

Deploy to Cloudflare (apply new database migrations first, if there are any):

```bash
pnpm exec wrangler d1 migrations apply clouded --remote
pnpm run deploy
```

## AI agents

The iPhone app can connect to a personal AI agent (any agent that supports remote MCP servers,
such as Claude or Codex). In the app, open the cloud menu and choose **Connect an AI Agent**.

- **Signing in (preferred).** Add `https://<site>/api/mcp` to the agent as a custom connector.
  The agent opens Clouded's sign-in page; the person types the one-time code the app shows under
  **Show Sign-In Code**. The agent then holds tokens that refresh on their own, and it appears
  under **Connected agents**, where it can be removed.
- **Secret link.** For agents that only accept a web address, the app can create a link that
  carries its own secret. It can be replaced or turned off at any time.

The agent can read goals, tasks, projects, notes, brain dumps and upcoming calendar events, and
add or change them. A goal has a target date and a checklist of steps (tasks linked to it), so an
agent can turn "dunk a basketball" into dated steps, routines and calendar events in one go, and
the person sees the goal's progress bar fill as they check steps off.

How it fits together:

- `landing/app/api/mcp` is the MCP server; `landing/lib/agent` holds its tools, storage and the
  OAuth sign-in (`/api/oauth/*`, `/.well-known/*`). Each connection has its own encrypted copy of
  the person's items.
- `cloudapp/MobileShared/AgentSync.swift` and `cloudapp/Mobile/AgentLink.swift` keep that copy in
  step with the app. Changes an agent makes arrive the next time the app syncs, and then travel
  to the person's other devices through iCloud.
- The site runs on Cloudflare Workers and keeps agent data in a D1 database, bound as `DB` in
  `landing/wrangler.jsonc`. Without it the agent routes answer 503 in production; `pnpm dev` uses
  memory.
- The app reaches the site at `CloudedConfig.agentServerURL`. Set `CLOUDED_PUBLIC_URL` on the
  site if it is served from more than one domain, so sign-in always uses the same address.

## Contributing

Issues and pull requests are welcome. If you change behavior, docs, or public messaging, keep the app and landing site consistent.

## License

MIT
