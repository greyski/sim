# SIM (Slop Instant Messenger)

A Mac chat app for Claude Code, laid out like an old-school instant messenger:
one **Buddy List** window holds every Claude conversation you've had, and each
conversation opens in its own **IM window**.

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

## Diagnostics

SIM sends anonymous diagnostic events so problems on other Macs can be found
and fixed: launches, how many chats it found, update steps, failures to start
a chat, and connection status. Each carries the SIM version, the macOS version
and a random id for that copy of SIM. It never sends messages, prompts, file
names, your name or your account. Turn it off with **SIM > Share Diagnostics**.
The receiving end is in [events/](events/README.md).

## Build

Needs Swift 6.2 or later (Xcode 26, or its Command Line Tools via
`xcode-select --install`). The app it builds runs on macOS 14 and later.

```sh
scripts/build-app.sh      # -> build/SIM.app (ad-hoc signed; universal with full Xcode)
scripts/package.sh        # -> build/SIM.zip, the file attached to each release
scripts/release.sh NOTES  # package, tag, GitHub release, check the download, TestFlight if the iPhone app changed
scripts/testflight.sh     # upload the iPhone app to TestFlight (needs an App Store Connect API key)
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
