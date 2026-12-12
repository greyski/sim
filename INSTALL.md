# Installing SIM

These steps are written so an AI coding agent can follow them for you, or
you can run them yourself in Terminal.

## Before you start

1. **macOS 14 (Sonoma) or later**, on an Apple silicon or Intel Mac. Check
   with `sw_vers -productVersion`.
2. **Claude Code installed.** `claude --version` should print a version. If
   `claude` isn't found, install it from https://claude.com/claude-code
   first. SIM also looks in `~/.local/bin`, `/opt/homebrew/bin` and
   `/usr/local/bin`, so a standard install works even when the shell profile
   doesn't list it. Signing in can wait: SIM has its own Sign On window.

No Xcode or developer tools are needed.

## Install

Run this one line in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/greyski/sim/main/install.sh | bash
```

It downloads the latest SIM from this repository's releases, puts it in
`/Applications` (or `~/Applications` if that folder isn't writable) and opens
it. SIM isn't notarized by Apple; downloading it this way, rather than
through a browser, avoids macOS's "can't be opened" warning.

To keep it in the Dock: right-click its Dock icon > Options > Keep in Dock.

## First launch

- If Claude Code isn't signed in, SIM shows a **Sign On** window. Sign On
  finishes in the browser.
- The Buddy List fills with your past chats. They're given screen names in
  the background, which takes a minute the first time.
- New chats start in `~/claude` if that folder exists, otherwise in your home
  folder.
- **Phone:** every chat you open in SIM appears in the Claude app on your
  iPhone (Code tab), signed in to the same Claude account. If the Buddy List
  says "Chats aren't reaching your phone", click **Set Up…**, confirm in the
  Terminal window that opens, close it, then click **Try Again**.

## Coming from Claude in a terminal

If you've been using Claude Code in a terminal (Terminal, Ghostty or
similar), there's nothing to copy. SIM runs the same Claude Code, so it
shares everything that setup has:

- **Past chats** are in the Buddy List, ready to pick up where they left off.
- **Memory, instructions (`CLAUDE.md`), settings and connections** are the
  same files, so SIM's chats know what the terminal chats knew.
- **A chat still open in a terminal** shows a note in its SIM window. Click
  **Move Here** to close it in the terminal and carry on in SIM; it waits
  until that chat has finished what it's doing. Or just quit it in the
  terminal yourself.

Like Claude Code's bypass mode (`--dangerously-skip-permissions`), SIM's
chats don't stop to ask permission before running commands or editing files.

## Updating

SIM checks for a new version when it opens and once a day. When one is out,
the Buddy List shows it: click **Update** and SIM restarts on the new version,
with your open chats reopened. You can also use Setup > Check for Updates…,
or run the install line again. Chats, groups and names are kept.

## Uninstalling

Drag `SIM.app` from Applications to the Trash. SIM's own data is in
`~/Library/Application Support/SIM/`; your chats themselves stay in
`~/.claude/projects/` either way.

## Building from source

Needs Swift 6.2 or later (Xcode 26 or its Command Line Tools, `xcode-select --install`):

```sh
git clone https://github.com/greyski/sim.git
cd sim
scripts/build-app.sh        # -> build/SIM.app
open build/SIM.app
```

To work on SIM, enable the test hook once per clone with
`git config core.hooksPath scripts/hooks`; every commit then runs
`swift test`.
