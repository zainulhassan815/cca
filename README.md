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

### macOS and Linux

```sh
curl -fsSL https://raw.githubusercontent.com/zainulhassan815/cca/main/install.sh | sh
```

Or, if you would rather read it first — and you should, it is 40 lines:

```sh
curl -fsSL https://raw.githubusercontent.com/zainulhassan815/cca/main/install.sh -o install.sh
less install.sh && sh install.sh
```

Or skip the installer entirely; both are single self-contained scripts:

```sh
curl -fsSL https://raw.githubusercontent.com/zainulhassan815/cca/main/cca -o ~/.local/bin/cca
curl -fsSL https://raw.githubusercontent.com/zainulhassan815/cca/main/cca-dash -o ~/.local/bin/cca-dash
chmod +x ~/.local/bin/cca ~/.local/bin/cca-dash
```

The installer picks the first of `~/.local/bin` or `~/bin` already on your `PATH`,
falling back to `~/.local/bin`; override with `CCA_INSTALL_DIR`. It runs `cca check`
before installing and refuses if the self-test fails. It installs `cca-dash` too, and
carries on without it if that download or its self-test fails.

Requires `python3` (reads account info from JSON) and `curl`. Uses `rsync` when
present, `tar` otherwise.

**Update:** re-run the same command. **Uninstall:** `rm $(command -v cca) $(command -v
cca-dash)` — your profiles in `~/.claude-profiles` are left alone.

### Windows

```powershell
irm https://raw.githubusercontent.com/zainulhassan815/cca/main/install.ps1 | iex
```

`cca` works immediately, in the terminal you ran that in. That is the whole install.

Or read it first — and you should, it is 87 lines. A file saved to disk *does* carry
the mark of the web, so this path needs the `Unblock-File` the one-liner avoids:

```powershell
irm https://raw.githubusercontent.com/zainulhassan815/cca/main/install.ps1 -OutFile install.ps1
notepad install.ps1
Unblock-File install.ps1 ; ./install.ps1
```

It downloads `cca.ps1` to `~\bin`, runs `cca check` and refuses to install if the
self-test fails, then defines a one-line `cca` function — in your PowerShell profile for
future terminals, and in the current session so you do not have to open a new one.
PowerShell will not resolve a bare `cca` to a `.ps1` on `PATH`, so that function is what
makes the name work. It leaves an existing `cca` of your own alone, and re-running it
does not duplicate anything. Override the location with `CCA_INSTALL_DIR`.

Nothing in it calls `exit`, so a failed download costs you a message rather than your
terminal.

Piping to `iex` is deliberate: nothing is written to disk, so there is no mark of the
web and no `Unblock-File` step. If PowerShell says *"running scripts is disabled on
this system"*, your execution policy is `Restricted` and no local script can run; the
installer tells you the same one-line fix:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

Requires PowerShell 7 (`winget install Microsoft.PowerShell`). Windows PowerShell 5.1
ships with Windows and should work, but is untested.

**Update:** re-run the one-liner. **Uninstall:** delete `~\bin\cca.ps1` and the `cca`
line from `$PROFILE`; your profiles in `~\.claude-profiles` are left alone.
See [Windows differences](#windows-differences) for what changes.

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

## Picking the account by directory

Typing the profile name every time is how the wrong account gets billed. Write down
once which directories belong to which profile, in `~/.claude-profiles/rules`:

```
# <directory>        <profile> [another profile...]
~/Code/client        work
~/Code/client-b      work work-alt
*                    personal
```

`cca auto` launches whatever the rules give the current directory. The longest matching
directory wins; `*` catches everything else. A git worktree is matched as its main
repo, so a task checked out somewhere else entirely — the way Orca, `claude --worktree`
or any worktree manager lays them out — still lands on the right account.

When a line lists more than one profile, the first is used. Switch it from anywhere
inside that directory, and it stays switched until you switch back:

```sh
cca use work-alt                    # claude here now runs as work-alt
cca use work                        # and back
```

Two ways to make this the default:

- **Your shell:** `claude() { cca auto "$@"; }` in `~/.zshrc` or `~/.bashrc`. Bare
  `claude` now picks the account; `cca <profile>` still forces one, and
  `command claude` still runs Claude with no profile.
- **Tools that launch Claude themselves** (an IDE, Orca's chat tabs): point their
  Claude command at a two-line script —

  ```sh
  #!/bin/sh
  exec "$HOME/bin/cca" auto "$@"
  ```

A `CLAUDE_CONFIG_DIR` already in the environment wins over the rules, so a shell
inside a profile stays on it. Agent-team teammates inherit the lead's profile.

**Orca:** Orca switches its own `claude` wrapper off when you define one, and with it
the hooks that drive its tab status. `cca` passes those on (the plugin Orca names in
`ORCA_CLAUDE_HOOK_PLUGIN_DIR`), so status keeps working. Leave Orca's own account
picker unselected; `cca auto` ignores a config dir Orca injected for it. Orca's
*Claude Agent Teams* launcher (`orca claude-teams`) starts Claude by itself and is not
routed — Claude's own teams with `teammateMode: tmux` are.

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

## cca-dash — the session dashboard

Claude Code keeps every session, but gives you no way to see them: which threads are
still live, which are finished, and — when a long session gets handed off to a fresh
one — which of the two is the newest. `cca-dash` reads those logs and serves a small
dashboard on localhost.

```sh
cca-dash                 # scan, serve, open the browser
cca-dash --port=8787     # a specific port (the default walks up if one is busy)
cca-dash --no-open       # serve without opening a browser
cca-dash --redact        # replace every prompt, reply and path with filler
cca-dash --json          # the same scan on stdout, build your own view
cca-dash check           # self-test
```

`--redact` is for screenshots and demos: titles you did not write, prompts, replies,
transcripts and paths are all replaced with filler of about the same length, so the
layout still looks real. `check` asserts that nothing real survives it.

**Seeing what a session is**

- **Every account in one list.** All profiles plus plain `~/.claude`. A session shared
  by `cca link` appears once, tagged with every profile holding it, each account its
  own colour.
- **Where you left off**, not what you last typed — the card shows Claude's closing
  line, which is the part that tells you whether the work is finished.
- **Peek** at the last few exchanges inline (`p`), so you can judge a thread without
  opening a terminal for it.
- **Read the whole transcript** in its own page (`t`) — the conversation, prose only,
  with code blocks intact and tool calls counted rather than replayed. This is where
  the handoff you asked Claude to write actually lives; opening it here costs no
  window and does not touch the session. A rail of just your prompts navigates a long
  one, and every message has a **Copy**, so a handoff goes straight into the next
  session.
- **Rename** anything (`r`). Claude's auto-title is written early and often ages badly;
  yours wins, and blanking it restores Claude's.
- **Weight.** Sessions past ~2.5 MB carry a size chip — a rough proxy for how close
  they are to a full context window, so you can decide to start fresh before you
  invest ten minutes in resuming.

**Getting back to work**

- **Resume in one click.** Opens a new terminal window running
  `cca <profile> --resume <id>` in that session's own directory — the two things that
  go wrong when you do it by hand. Falls back to copying the command, and warns before
  opening a second window onto a session that is already open — sessions get an **open**
  badge when a `claude` process is running in their directory, which catches the window
  you left open days ago and forgot.
- **Chains.** Hit *Continues from…* on the newer session, then *This one* on the older.
  The thread collapses to a single card showing the newest; expanding it lays the
  whole handoff out as a timeline — newest first, each step numbered, each with the
  line it ended on and its own Resume / Transcript / Unlink.
- **Suggested chains.** Claude Code records no link between a session and the one it
  was handed off from, so `cca-dash` reads the evidence one leaves: the same checkout,
  the new session starting just after the old one stopped, and an opening prompt that
  echoes the old one's subject. Checkout means the git repo, resolved through
  worktrees — a handoff out of `.worktrees/x` into the main tree is one thread of work
  and matching on directory alone would never see it. It offers the link; you confirm
  or dismiss it.
- **Buckets.** Select sessions (checkbox, or `x`) and group them under a name —
  *Monday morning*, *the payments bug*. A bucket pins to the top with **Resume all**,
  which opens every session in it, each in its own window at its own directory. A
  thread lives in one place: its bucket if it has one, the time sections otherwise.
- **Done**, one at a time or **Archive all** on the whole Older section. Everything
  destructive offers an Undo.

**Finding things**

- **Search** titles, prompts and replies across all accounts, plus `is:live`,
  `is:done`, `is:linked`, `project:name`, `@profile`. A search always opens the
  sections holding its results.
- **Keyboard.** `j`/`k` move, `↵` resume, `p` peek, `r` rename, `l` link, `x` select,
  `t` transcript, `d` done, `e` expand, `u` undo, `/` search, `esc` clear.

It works without `cca` — a plain `~/.claude` install gets everything but the profile
grouping.

It binds `127.0.0.1` only, never writes to Claude Code's files, and does not hand the
browser anything it has no use for — sessions are addressed by id, so the log's path
never reaches the page. The one file it
writes is its own `dashboard.json`: your buckets, the chains you drew, the titles you
wrote, and what you marked done.

## Windows differences

Installing is under [Install](#windows). Two things differ from the shell version, both
forced by the platform:

- **Sharing uses directory junctions, not symlinks.** A Windows symlink needs Developer
  Mode or an elevated prompt; a junction needs neither, and `cca` only ever links
  directories. `doctor` and `detach` understand them the same way.
- **`cca-dash` is not ported.** It runs on Windows — it is stdlib Python — but Resume
  cannot open a terminal and the open-window badge cannot see processes, so two of its
  three good parts are missing. Use it under WSL, or not at all.

Everything else is identical: `new`, `ls`, `add`, `link`, `sync`, `share`, `doctor`,
`detach`, `unlink`, `rm`, and launching a profile all behave the same and write the
same files, so a `~/.claude-profiles` tree is readable by either version.
`auto` and `use` (directory rules) are not ported yet.

Tested against PowerShell 7.4.6.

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
- macOS and Linux for `cca` and `cca-dash`; Windows via
  [`cca.ps1`](#windows-differences). Nothing here touches the keychain directly.

## License

MIT
