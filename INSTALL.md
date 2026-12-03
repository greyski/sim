# Installing SIM

These steps are written so an AI coding agent can follow them for you, or
you can run them yourself in Terminal.

## Before you start

1. **macOS 14 (Sonoma) or later.** Check with `sw_vers -productVersion`.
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
- The Buddy List fills with your past chats. They're sorted into groups and
  given screen names in the background, which takes a minute the first time.
- New chats start in `~/claude` if that folder exists, otherwise in your home
  folder.

## Updating

Run the same line again. Chats, groups and names are kept.

## Uninstalling

Drag `SIM.app` from Applications to the Trash. SIM's own data is in
`~/Library/Application Support/SIM/`; your chats themselves stay in
`~/.claude/projects/` either way.

## Building from source

Needs the Xcode Command Line Tools (`xcode-select --install`):

```sh
git clone https://github.com/greyski/sim.git
cd sim
scripts/build-app.sh        # -> build/SIM.app
open build/SIM.app
```

To work on SIM, enable the test hook once per clone with
`git config core.hooksPath scripts/hooks`; every commit then runs
`swift test`.
