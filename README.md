# SIM (Slop Instant Messenger)

A Mac chat app for Claude Code, laid out like an old-school instant messenger:
one **Buddy List** window holds every Claude conversation you've had, and each
conversation opens in its own **IM window**.

- **Buddy List.** Every saved Claude Code session is a "buddy". Buddies in an
  open chat show as "online". Group them yourself if you like (Group > New
  Group…, then drag a buddy in or right-click > Move to), and fold several
  chats on one topic into a single buddy with Group > Merge Chats….
- **IM windows.** Open as many as you like. Each chat gets its own color, a
  screen name Claude picks from the topic, and a buddy icon to match (pick
  your own from its profile any time). Return sends; Shift-Return adds a
  line; the paperclip attaches files and images. The stop button interrupts
  Claude, and your next message picks the chat back up.
- **Questions as buttons.** When Claude needs you to choose, the options show
  up as buttons you can click.
- **Merge Chats** (Group > Merge Chats…) folds several chats on one topic
  into the buddy you keep: the others are summarized into its conversation,
  then moved to the Trash.
- **On your phone.** Every open chat shows up in the Claude app's Code tab
  (Remote Control), under its screen name. Messages you send from the phone
  appear in the SIM window too.
- **SIM for iPhone (optional, build it yourself).** The `ios/` folder holds
  a companion app with the same Buddy List, chats, buttons and models. Build
  it with Xcode and XcodeGen (`cd ios && xcodegen generate`, then run the
  SIMPhone scheme on your phone with your own team), click **Pair** in the
  Mac's Buddy List and scan the code. It works over your home Wi-Fi; to reach
  the Mac from elsewhere, host the small relay in `relay/` (see its README).
- **Split off a new goal.** When a message starts something unrelated, the
  buddy offers to move it into a fresh chat with a short brief.
- **Chats from the terminal.** Sessions you started in a terminal are in the
  Buddy List as well. One that's still open there can be moved into SIM with
  Move Here.
- **Right-click a buddy** to rename it or delete it. Delete saves a short
  summary of the chat to that project's Claude memory, then moves the
  transcript to the Trash. Delete Permanently skips both.
- **Buddies can talk to each other.** Each chat's session is named after its
  screen name, so you can tell one buddy to send something to another by
  name ("hand this bug to ChatWizard_Ghost") while both chats are open.
- **Connections** (the Connect button, or send `/mcp` in a chat) shows the
  MCP connections every chat shares, such as Claude in Chrome and your
  claude.ai connectors. Turn one off or on for all chats, reconnect one that
  dropped, sign in, or add and remove servers. Chats start with Claude in
  Chrome turned on.
- **Models.** SIM > Model picks the model new chats use (Default leaves
  Claude Code's own choice). Click a buddy's icon, or the model label under
  it, to give that chat its own; a running chat switches without losing the
  conversation.
- **Classic Mode** (View > Classic Mode, Shift-Cmd-K) switches to a
  turn-of-the-millennium look with a formatting toolbar.
- **Sign On.** If Claude Code isn't signed in, SIM shows a Sign On window
  that signs in through the browser.

SIM runs the `claude` CLI you already have installed (`claude -p` in
stream-json mode, with permissions bypassed, like `claude
--dangerously-skip-permissions`). It uses your own Claude plan, and its chats
are the same transcripts `claude --resume` sees.

## Requirements

- macOS 14 Sonoma or later, on Apple silicon or Intel.
- Claude Code installed (`claude --version` works in Terminal) and a Claude
  account. Phone access needs Remote Control on that account.

## Install

In Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/greyski/sim/main/install.sh | bash
```

SIM updates itself: when a new version is out, the Buddy List offers an
Update button (or run the same line again). Details, uninstalling and building from source
are in [INSTALL.md](INSTALL.md).

## Build

Needs Swift 6.2 or later (Xcode 26, or its Command Line Tools via
`xcode-select --install`). The app it builds runs on macOS 14 and later.

```sh
scripts/build-app.sh      # -> build/SIM.app (ad-hoc signed; universal with full Xcode)
scripts/package.sh        # -> build/SIM.zip, the file attached to each release
swift test                # logic and snapshot tests
SIM_LIVE=1 swift test --filter LiveCLITests   # also talks to the real CLI
```

Run `git config core.hooksPath scripts/hooks` once so every commit runs the
tests. After an intended visual change, re-record the reference images with
`SNAPSHOT_RECORD=1 swift test --filter SnapshotTests`.

Debug log: `~/Library/Logs/SIM.log`. SIM's own data (titles, groups, screen
names, colors) lives in `~/Library/Application Support/SIM/`. SIM never
edits Claude's transcripts; the CLI itself records each chat's screen name
as its session name.

## Credits

Buddy icons are from [Blobmoji](https://github.com/C1710/blobmoji), based on Noto Emoji, used under the Apache License 2.0 (see `assets/buddy-icons/LICENSE` and `NOTICE`; SIM resizes them to 96×96).
