# Agent backends

SIM is a chat UI around agent command-line tools. Today it drives Claude Code; the goal
is Claude plus ChatGPT's Codex, the one ACP agent whose features match Claude's nearly
one for one (checked against each agent's ACP `initialize` reply in Dec 2026; Gemini, Grok
and Copilot lack most of them, so they're out for now). Codex runs through ACP, the Agent Client
Protocol (JSON-RPC over the agent's stdio). This is the plan for getting there without
changing how SIM behaves for Claude.

## Rules

- **A chat's agent never changes.** It's chosen when the chat starts (New IM asks which
  agent) and recorded with the chat for good. Model choices are that agent's models.
  New chats SIM starts on its own (a split offer) use the parent chat's agent.
- **No feature is lost.** Where an agent lacks something SIM relies on, SIM emulates it
  rather than hiding it. Only data that exists solely inside a vendor's service (like
  Claude's usage limits) can be missing.
- **Behind-the-scenes calls use the chat's own agent** (titles, screen names, triage,
  side answers, summaries), as one-off sessions that never show up as chats.
- **Your chats are always yours.** Signing out of an agent, or of every agent, never hides
  chats; chats whose agent isn't signed in (or installed) open read-only with a note
  saying how to continue. Starting a new chat needs at least one signed-in agent.

## What is agent-specific today

The UI, `ChatLine`, the phone and the Wire protocol are already neutral. The agent
coupling sits in six places:

1. `AgentLink.Event.assistant([String: Any])` hands raw CLI JSON to `Chat`.
2. Raw control requests go out from `Chat` (`request`, `set_model`) and `ConnectionStore`.
3. `Chat.content` builds Anthropic image blocks.
4. The Buddy List is the CLI's own session folder layout (`SessionIndex`, `Paths.agentHome`).
5. "Open elsewhere" reads the CLI's live-session registry (`AppState`).
6. Side helpers (titles, screen names, triage, summaries) call the CLI with fixed model names.

Plus whole features with no equivalent in other agents: usage limits, MCP management,
Remote Control, sign-in, side answers, project-memory summaries, mid-reply messages.

## Design

- **SIMCore**: `BackendID`, `AgentCapability` (resume, history, models, liveModelSwitch,
  steer, interrupt, backgroundTasks, usageLimits, mcp, auth, remoteControl, sideAnswers,
  summaries, liveElsewhere, images) and `BackendInfo` (id, name, models, capabilities),
  so the phone can gate features per buddy.
- **Mac**: `protocol AgentBackend` (id, name, capabilities, models, model labels,
  `makeSession`, `history`, optional `registry`, `auth`, `connections`, `helper`,
  `sideHelper`, `memory`, spinner verbs). `protocol AgentSession` (start, send
  `AgentInput`, interrupt, stop, rename, setModel, enableRemoteControl, connection
  toggles) emits `AgentEvent`s carrying neutral `AgentItem`s (user, agent text, tool
  step, thought). SIM's own line building (paragraphs, handoff and triage markers) runs
  once on those items for every backend.
- **History and registry**: `HistoryStore` (scan, load, delete, last model) and
  `LiveRegistry`. Each `Buddy` records its `backend`; missing means Claude.
- **Registry of backends**: `Backends.all`, the default backend, and the helper backend
  used for titles and triage. Each agent has a buddy icon, drawn as a one-color silhouette
  beside its chats and in the New IM picker: spades for Claude, clubs for Codex (diamonds and hearts stay free for any agent that later matches their features). Agents
  are listed in code and offered once their CLI is installed.
- **Gating**: the Mac hides what a chat's backend can't do (Connect and `/mcp`, the
  Remote Control note, usage bars, Sign Off, model pickers, delete with summary, side
  answers). The Wire adds optional `Buddy.backend`/`caps`, `Settings.backends` and
  `newChat(…, backend:)`; nil means "everything", so older Macs and phones keep working.

## Emulating what an agent lacks

| SIM feature | Claude today | Any other agent |
|---|---|---|
| Titles, screen names, triage | One-off `claude -p` call | One-off session on the chat's agent, discarded; never listed |
| Side answers mid-reply | Forks the session | One-off session given the transcript SIM holds |
| Messages mid-reply | Sent straight in | Queued until the turn ends, or cancel and resend (triage decides, as now) |
| Resume a saved chat | `--resume` | `session/load` when offered, else a new session primed with SIM's copy of the history |
| Summaries for Delete and Merge | Claude's project memory | The agent's own context file where it has one, else SIM's memory folder, given to new sessions |
| MCP connections | Claude's own MCP commands | SIM keeps the server list and passes it to each session (ACP `mcpServers`) |
| Open elsewhere | Claude's live-session registry | Not needed: SIM owns these sessions |
| Phone access | SIM's relay (Claude Remote Control is extra) | SIM's relay |
| Usage bars | Claude reports limits | Shown only when the agent reports them |

## ACP

`initialize` capabilities become the backend's capabilities; `session/new`, `session/load`,
`session/prompt` and `session/cancel` map onto the session API; `tool_call` maps onto tool
steps directly. SIM must emulate: history listing (its own index per agent), resume when
`loadSession` isn't offered (a summary brief), mid-reply messages (queue until the turn
ends), the system prompt (prepended to the first prompt), and streaming (buffer chunks
into whole messages). Permission requests are auto-approved at first, matching how Claude
runs, and could later become choice cards.

Claude keeps its native stream-json path: usage limits, Remote Control, MCP management,
background tasks, mid-reply messages, side answers and the system prompt all depend on it.
The Claude ACP adapter is useful as a debug-only conformance check for the ACP backend.

## Migration (each commit keeps every test and snapshot unchanged)

1. Agent events carry neutral items, not CLI JSON.
2. A typed session API; no raw control requests outside the Claude link.
3. Claude history and live registry behind `HistoryStore` and `LiveRegistry`; `Buddy.backend`.
4. `AgentBackend` and the `Backends` registry; Claude files move to `Backends/Claude/`;
   helpers run on the chat's own agent.
5. Each backend declares its capabilities and sign-in; the Wire carries each buddy's agent,
   whether it's signed in, and the agent list (New IM on the phone picks one when more than
   one is signed in); signed-out agents leave chats readable. The emulated paths themselves
   (queued mid-reply messages, transcript-primed side answers and resume) land with the ACP
   backend in steps 7 and 8, where there is an agent to exercise them.
6. ACP JSON-RPC connection.
7. ACP session and SIM-owned history.
8. Codex backend (`codex-acp`, ChatGPT sign-in); New IM picks the agent.
