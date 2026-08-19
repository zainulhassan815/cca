# cca

Run Claude Code under named account profiles.

Claude Code holds one login at a time. Logging into another account replaces the
last one, everywhere — so if you work across a work account and a personal one,
you are switching back and forth, and whichever account you happened to be logged
into is the one that gets billed.

`cca` gives each account its own `CLAUDE_CONFIG_DIR`. Separate config dir means a
separate stored credential, so profiles do not overwrite each other and you can run
two accounts side by side in different terminals.

```
$ cca
work        you@company.com        412 sessions
personal    you@gmail.com           38 sessions

$ cca work            # launches Claude Code as you@company.com
$ cca personal        # different terminal, at the same time, as you@gmail.com
```

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/zainulhassan815/cca/main/install.sh | sh
```

Or, if you would rather read it first — and you should, it is 40 lines:

```sh
curl -fsSL https://raw.githubusercontent.com/zainulhassan815/cca/main/install.sh -o install.sh
less install.sh && sh install.sh
```

Or skip the installer entirely; `cca` is a single self-contained script:

```sh
curl -fsSL https://raw.githubusercontent.com/zainulhassan815/cca/main/cca -o ~/.local/bin/cca
chmod +x ~/.local/bin/cca
```

The installer picks the first of `~/.local/bin` or `~/bin` already on your `PATH`,
falling back to `~/.local/bin`; override with `CCA_INSTALL_DIR`. It runs `cca check`
before installing and refuses if the self-test fails.

Requires `python3` (reads account info from JSON) and `curl`. Uses `rsync` when
present, `tar` otherwise.

**Update:** re-run the same command. **Uninstall:** `rm $(command -v cca)` — your
profiles in `~/.claude-profiles` are left alone.

## Use

```sh
cca new work                  # create a profile
cca work                      # launch it; log in with the account it should hold
cca                           # list profiles, accounts, session counts
```

Your existing history lives in `~/.claude` and is not touched. Copy what you want
into a profile:

```sh
cca add work ~/Code/some-project    # one project's sessions
cca add work --all                  # everything
```

## Sharing history between two accounts

Two accounts, one body of work — two logins for the same job, say. Put the project
in a shared store and link it into both profiles, so either account resumes the same
sessions and reads the same memory:

```sh
cca share ~/Code/some-project work work-alt
cca doctor                          # verify the links are still intact
```

Sessions write to their own UUID-named files, so both profiles can run at once.
The one real race is memory: if two live sessions rewrite `MEMORY.md` at the same
moment, last writer wins. Rare, and cheap to redo — but it is a real edge, not a
theoretical one.

Anything you do **not** share stays fully isolated: separate history, separate
memory, separate MCP auth.

## What lives where

| Per profile | Shared if you link it |
|---|---|
| `.claude.json` (account identity, MCP servers) | `projects/<slug>` (sessions + memory) |
| `history.jsonl` (prompt recall) | `commands/`, `skills/`, `plugins/` |
| the stored credential | |

`.claude.json` can't be shared — it carries the account, and sharing it collapses the
profiles back into one. `history.jsonl` is one append-log across all projects; two
processes appending concurrently can interleave records, so it stays per profile.

## Extras

Optional, not installed for you — see [`extras/`](extras/):

- **`statusline.sh`** — puts the active profile in your status line, so the account
  in use is visible the whole session rather than just at launch.
- **`guard.sh`** — makes bare `claude` refuse, so you can't fall back to the default
  config out of habit. `command claude` still works when you mean it.

## Notes

- Credentials are keyed by config-dir path. Renaming a profile directory orphans its
  login — make a new profile and log in again instead.
- `cca` never writes to `~/.claude`. It only ever copies out of it.
- macOS and Linux. Nothing here touches the keychain directly.

## License

MIT
