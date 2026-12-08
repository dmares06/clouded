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

- Node.js 18+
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

Build for production:

```bash
pnpm build
```

## AI agents

The iPhone app can connect to a personal AI agent (any agent that supports remote MCP servers).
In the app, open the cloud menu, choose **Connect an AI Agent**, create a link and paste it into
the agent. The agent can then read goals, tasks, projects, notes, brain dumps and upcoming
calendar events, and add or change them: for example turn a goal into a plan of tasks and
calendar events.

How it fits together:

- `landing/app/api/mcp` is the MCP server the agent talks to; `landing/lib/agent` holds its tools
  and storage. Each connection has its own encrypted copy of the person's items.
- `cloudapp/MobileShared/AgentSync.swift` and `cloudapp/Mobile/AgentLink.swift` keep that copy in
  step with the app. Changes an agent makes arrive the next time the app syncs, and then travel
  to the person's other devices through iCloud.
- The site needs a Redis database for this: set `KV_REST_API_URL` and `KV_REST_API_TOKEN`
  (or `UPSTASH_REDIS_REST_URL` and `UPSTASH_REDIS_REST_TOKEN`). Without them the agent routes
  answer 503 in production; in development they use memory.
- The app reaches the site at `CloudedConfig.agentServerURL`.

## Contributing

Issues and pull requests are welcome. If you change behavior, docs, or public messaging, keep the app and landing site consistent.

## License

MIT
