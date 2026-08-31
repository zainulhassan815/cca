#!/usr/bin/env pwsh
# cca — run Claude Code under named account profiles.  PowerShell port.
# Each profile is its own CLAUDE_CONFIG_DIR, so each holds its own login.
# https://github.com/zainulhassan815/cca
[CmdletBinding()]
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'
$VERSION = '0.1.0'

$root = if ($env:CCA_HOME) { $env:CCA_HOME } else { Join-Path $HOME '.claude-profiles' }
$defaultCfg = if ($env:CLAUDE_DEFAULT_CONFIG) { $env:CLAUDE_DEFAULT_CONFIG } else { Join-Path $HOME '.claude' }

# $IsWindows is absent on Windows PowerShell 5.1, where it is always Windows
$onWindows = if (Test-Path variable:IsWindows) { $IsWindows } else { $true }

function Die([string]$msg, [int]$code = 1) {
  [Console]::Error.WriteLine("cca: $msg"); exit $code
}

# ---------------------------------------------------------------- links ----
# Windows symlinks need Developer Mode or elevation; junctions do not, and cca
# only ever links directories.
$linkKind = if ($onWindows) { 'Junction' } else { 'SymbolicLink' }

function Test-Link([string]$p) {
  $i = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
  return [bool]($i -and $i.LinkType)
}
function Get-LinkTarget([string]$p) {
  $t = (Get-Item -LiteralPath $p -Force).Target
  if ($t -is [array]) { $t[0] } else { $t }
}
function Remove-Entry([string]$p) {
  if (-not (Test-Path -LiteralPath $p)) { return }
  if (Test-Link $p) {
    # delete the reparse point only — Remove-Item -Recurse on a link has
    # historically walked into the target, which here is the shared history
    [System.IO.Directory]::Delete($p, $false)
  } else {
    Remove-Item -LiteralPath $p -Recurse -Force
  }
}
function New-Link([string]$path, [string]$target) {
  Remove-Entry $path
  $parent = Split-Path -Parent $path
  if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
  New-Item -ItemType $linkKind -Path $path -Target $target -Force | Out-Null
}

# ---------------------------------------------------------------- helpers --
function Get-Acct([string]$dir) {
  # the login lives in .claude.json, a dotfile — -Force or it is invisible
  if (-not (Test-Path -LiteralPath $dir)) { return '-' }
  foreach ($f in Get-ChildItem -LiteralPath $dir -Filter *.json -File -Force -ErrorAction SilentlyContinue) {
    try { $d = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json } catch { continue }
    $a = $d.PSObject.Properties['oauthAccount']
    if ($a -and $a.Value -and $a.Value.PSObject.Properties['emailAddress'] -and $a.Value.emailAddress) {
      return [string]$a.Value.emailAddress
    }
  }
  return '-'
}

function Get-Slug([string]$p) { $p -replace '[\\/:.]', '-' }

function Get-Sessions([string]$dir) {
  # -Recurse walks the tree but does not descend into links, and shared
  # projects are links, so their targets are counted separately
  if (-not (Test-Path -LiteralPath $dir)) { return 0 }
  $seen = [System.Collections.Generic.HashSet[string]]::new()
  $n = 0
  $stack = [System.Collections.Stack]::new()
  $stack.Push($dir)
  while ($stack.Count) {
    $d = $stack.Pop()
    try { $real = (Resolve-Path -LiteralPath $d).Path } catch { continue }
    if (-not $seen.Add($real)) { continue }          # a link back up must not loop
    $n += @(Get-ChildItem -LiteralPath $real -Filter *.jsonl -File -Force -ErrorAction SilentlyContinue).Count
    foreach ($sub in Get-ChildItem -LiteralPath $real -Directory -Force -ErrorAction SilentlyContinue) {
      $stack.Push($sub.FullName)      # Resolve-Path above follows links for us
    }
  }
  return $n
}

function Get-Profiles {
  if (-not (Test-Path -LiteralPath $root)) { return @() }
  Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -ne '_shared' -and -not $_.Name.StartsWith('.') } |
    ForEach-Object { $_.Name }
}

function Test-Links([string]$dir) {
  $m = Join-Path $dir '.cca-shared'
  if (-not (Test-Path -LiteralPath $m)) { return $true }
  $bad = @()
  foreach ($e in Get-Content -LiteralPath $m) {
    if (-not $e) { continue }
    $p = Join-Path $dir $e
    if (-not (Test-Link $p))        { $bad += "  $e — no longer a link; this profile has diverged" }
    elseif (-not (Test-Path $p))    { $bad += "  $e — dangling link" }
  }
  if ($bad) {
    [Console]::Error.WriteLine("shared layout broken in $(Split-Path -Leaf $dir):`n" + ($bad -join "`n"))
    return $false
  }
  return $true
}

function Copy-Into([string]$src, [string]$dst) {
  # contents, never nested; never overwrite a file that is newer at the destination
  if (-not (Test-Path -LiteralPath $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
  $srcFull = (Resolve-Path -LiteralPath $src).Path
  foreach ($f in Get-ChildItem -LiteralPath $srcFull -Recurse -File -Force -ErrorAction SilentlyContinue) {
    $rel = $f.FullName.Substring($srcFull.Length).TrimStart('\', '/')
    $to = Join-Path $dst $rel
    $toDir = Split-Path -Parent $to
    if ($toDir -and -not (Test-Path -LiteralPath $toDir)) { New-Item -ItemType Directory -Path $toDir -Force | Out-Null }
    $there = Get-Item -LiteralPath $to -Force -ErrorAction SilentlyContinue
    if ($there -and $there.LastWriteTimeUtc -ge $f.LastWriteTimeUtc) { continue }
    Copy-Item -LiteralPath $f.FullName -Destination $to -Force
  }
}

function Get-LinksFile {
  $s = Join-Path $root '_shared'
  if (-not (Test-Path -LiteralPath $s)) { New-Item -ItemType Directory -Path $s -Force | Out-Null }
  Join-Path $s 'links'
}

function Add-SharedMark([string]$dir, [string]$entry) {
  $m = Join-Path $dir '.cca-shared'
  $have = if (Test-Path -LiteralPath $m) { @(Get-Content -LiteralPath $m) } else { @() }
  if ($have -notcontains $entry) { Add-Content -LiteralPath $m -Value $entry }
}

function Move-IntoShared([string]$real, [string]$shared) {
  if (Test-Path -LiteralPath $shared) {
    Copy-Into $real $shared
    Remove-Item -LiteralPath $real -Recurse -Force
  } else {
    $parent = Split-Path -Parent $shared
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    Move-Item -LiteralPath $real -Destination $shared
  }
}

function Sync-Group([string[]]$names) {
  foreach ($p in $names) {
    $d = Join-Path $root $p
    if (-not (Test-Path -LiteralPath $d)) { [Console]::Error.WriteLine("  skip (missing): $p"); continue }
    $pr = Join-Path $d 'projects'
    if (-not (Test-Path -LiteralPath $pr)) { New-Item -ItemType Directory -Path $pr -Force | Out-Null }
    foreach ($pd in Get-ChildItem -LiteralPath $pr -Directory -Force -ErrorAction SilentlyContinue) {
      if (Test-Link $pd.FullName) { continue }
      Move-IntoShared $pd.FullName (Join-Path (Join-Path $root '_shared/projects') $pd.Name)
    }
    foreach ($c in 'commands', 'skills', 'plugins') {
      $cp = Join-Path $d $c
      if ((Test-Path -LiteralPath $cp) -and -not (Test-Link $cp)) {
        Move-IntoShared $cp (Join-Path (Join-Path $root '_shared') $c)
      }
    }
  }
  foreach ($p in $names) {
    $d = Join-Path $root $p
    if (-not (Test-Path -LiteralPath $d)) { continue }
    $sp = Join-Path $root '_shared/projects'
    if (Test-Path -LiteralPath $sp) {
      foreach ($sd in Get-ChildItem -LiteralPath $sp -Directory -Force -ErrorAction SilentlyContinue) {
        New-Link (Join-Path (Join-Path $d 'projects') $sd.Name) $sd.FullName
        Add-SharedMark $d "projects/$($sd.Name)"
      }
    }
    foreach ($c in 'commands', 'skills', 'plugins') {
      $s = Join-Path (Join-Path $root '_shared') $c
      if (Test-Path -LiteralPath $s) { New-Link (Join-Path $d $c) $s; Add-SharedMark $d $c }
    }
  }
}

function Resolve-Slug([string]$p) {
  $r = Resolve-Path -LiteralPath $p -ErrorAction SilentlyContinue
  if ($r) { Get-Slug $r.Path } else { $p }
}

# ------------------------------------------------------------------ main ---
$argv = @($Rest)
$cmd = if ($argv.Count) { $argv[0] } else { 'ls' }
$a1 = if ($argv.Count -gt 1) { $argv[1] } else { $null }
$a2 = if ($argv.Count -gt 2) { $argv[2] } else { $null }

switch -CaseSensitive ($cmd) {

  'ls' {
    if (-not (Test-Path -LiteralPath $root)) { 'no profiles yet — cca new <name>'; exit 0 }
    foreach ($p in Get-Profiles) {
      $d = Join-Path $root $p
      '{0,-16} {1,-30} {2} sessions' -f $p, (Get-Acct $d), (Get-Sessions $d)
    }
  }

  'new' {
    if (-not $a1) { Die 'usage: cca new <profile>' 2 }
    if ($a1 -eq '_shared') { Die '_shared is reserved' }
    New-Item -ItemType Directory -Path (Join-Path $root $a1) -Force | Out-Null
    "created $(Join-Path $root $a1) — run 'cca $a1' and log in with the account you want it to hold"
  }

  'rm' {
    if (-not $a1) { Die 'usage: cca rm <profile> [--force]' 2 }
    $d = Join-Path $root $a1
    if (-not (Test-Path -LiteralPath $d)) { Die "no such profile: $a1" 2 }
    $n = Get-Sessions $d
    if ($n -gt 0 -and $a2 -ne '--force') { Die "$a1 holds $n session logs — use --force if you mean it" }
    Remove-Item -LiteralPath $d -Recurse -Force
    "removed $a1"
  }

  'add' {
    if (-not $a2) { Die 'usage: cca add <profile> <dir|slug|--all>' 2 }
    $d = Join-Path $root $a1
    if (-not (Test-Path -LiteralPath $d)) { Die "no such profile: $a1" 2 }
    $src = Join-Path $defaultCfg 'projects'
    if (-not (Test-Path -LiteralPath $src)) { Die "no default config at $src" }
    $list = if ($a2 -eq '--all') {
      Get-ChildItem -LiteralPath $src -Directory -Force | ForEach-Object { $_.Name }
    } else { @(Resolve-Slug $a2) }
    foreach ($s in $list) {
      $from = Join-Path $src $s
      if (-not (Test-Path -LiteralPath $from)) { [Console]::Error.WriteLine("  skip (no history): $s"); continue }
      $to = Join-Path (Join-Path $d 'projects') $s
      Copy-Into $from $to
      "$a1 <- $s ($(Get-Sessions $to) sessions)"
    }
  }

  'share' {
    if (-not $a2) { Die 'usage: cca share <dir|slug> <profile> <profile>...' 2 }
    $s = Resolve-Slug $a1
    $targets = $argv[2..($argv.Count - 1)]
    $sp = Join-Path $root '_shared/projects'
    if (-not (Test-Path -LiteralPath $sp)) { New-Item -ItemType Directory -Path $sp -Force | Out-Null }
    $sh = Join-Path $sp $s
    if (-not (Test-Path -LiteralPath $sh)) {
      foreach ($p in $targets) {
        $mine = Join-Path (Join-Path (Join-Path $root $p) 'projects') $s
        if ((Test-Path -LiteralPath $mine) -and -not (Test-Link $mine)) { Move-Item -LiteralPath $mine -Destination $sh; break }
      }
    }
    if (-not (Test-Path -LiteralPath $sh)) { Die "no copy of $s found in any of those profiles — 'cca add' it first" }
    foreach ($p in $targets) {
      $d = Join-Path $root $p
      if (-not (Test-Path -LiteralPath $d)) { Die "no such profile: $p" 2 }
      New-Link (Join-Path (Join-Path $d 'projects') $s) $sh
      Add-SharedMark $d "projects/$s"
      "$p -> shared $s"
    }
  }

  'link' {
    if (-not $a2) { Die 'usage: cca link <profile> <profile>...' 2 }
    $names = $argv[1..($argv.Count - 1)]
    foreach ($p in $names) { if (-not (Test-Path -LiteralPath (Join-Path $root $p))) { Die "no such profile: $p" 2 } }
    $f = Get-LinksFile
    $line = $names -join ' '
    $have = if (Test-Path -LiteralPath $f) { @(Get-Content -LiteralPath $f) } else { @() }
    if ($have -notcontains $line) { Add-Content -LiteralPath $f -Value $line }
    Sync-Group $names
    "linked: $line  ($(Get-Sessions (Join-Path $root $names[0])) sessions shared)"
  }

  'sync' {
    $f = Get-LinksFile
    if (-not (Test-Path -LiteralPath $f) -or -not (Get-Content -LiteralPath $f)) {
      'no linked profiles — cca link <a> <b>'; exit 0
    }
    foreach ($grp in Get-Content -LiteralPath $f) {
      if (-not $grp.Trim()) { continue }
      Sync-Group ($grp -split '\s+' | Where-Object { $_ })
      "synced: $grp"
    }
  }

  'unlink' {
    if (-not $a1) { Die 'usage: cca unlink <profile>' 2 }
    $f = Get-LinksFile
    if (-not (Test-Path -LiteralPath $f)) { Die 'nothing linked' }
    $keep = foreach ($grp in Get-Content -LiteralPath $f) {
      $m = @($grp -split '\s+' | Where-Object { $_ -and $_ -ne $a1 })
      if ($m.Count -gt 1) { $m -join ' ' }          # a group of one is not a group
    }
    Set-Content -LiteralPath $f -Value ($keep -join "`n")
    "unlinked $a1 — its links still point at _shared; 'cca detach $a1' to make private copies"
  }

  'detach' {
    if (-not $a1) { Die 'usage: cca detach <profile>' 2 }
    $d = Join-Path $root $a1
    if (-not (Test-Path -LiteralPath $d)) { Die "no such profile: $a1" 2 }
    $m = Join-Path $d '.cca-shared'
    $n = 0
    if (Test-Path -LiteralPath $m) {
      foreach ($e in Get-Content -LiteralPath $m) {
        if (-not $e) { continue }
        $p = Join-Path $d $e
        if (Test-Link $p) {
          $t = Get-LinkTarget $p
          Remove-Entry $p
          Copy-Into $t $p
          $n++
        }
      }
      Remove-Item -LiteralPath $m -Force
    }
    "detached $a1 — $n entries are now private copies"
  }

  'doctor' {
    $rc = 0
    foreach ($p in @(if ($a1) { $a1 } else { Get-Profiles })) {
      if (Test-Links (Join-Path $root $p)) { "  ok    $p" } else { $rc = 1 }
    }
    exit $rc
  }

  'check' {
    $t = Join-Path ([System.IO.Path]::GetTempPath()) ("cca-check-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path (Join-Path $t 'p') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $t 'p/.claude.json') -Value '{"oauthAccount":{"emailAddress":"x@y.z"}}'
    if ((Get-Acct (Join-Path $t 'p')) -ne 'x@y.z') { Die 'account not read from profile (a dotfile needs -Force)' }
    if ((Get-Acct $t) -ne '-') { Die 'empty dir should report -' }
    if ((Get-Slug '/Users/z/Code/app') -ne '-Users-z-Code-app') { Die 'slug' }
    if ((Get-Slug '/Users/z/a/.wt/b') -ne '-Users-z-a--wt-b') { Die 'dotted slug' }
    if ((Get-Slug 'C:\Users\z\Code\app') -ne 'C--Users-z-Code-app') { Die 'windows slug' }
    New-Item -ItemType Directory -Path (Join-Path $t 'src/sub') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $t 'src/sub/f.jsonl') -Value 'hi'
    Copy-Into (Join-Path $t 'src') (Join-Path $t 'dst')
    if (-not (Test-Path -LiteralPath (Join-Path $t 'dst/sub/f.jsonl'))) { Die 'copy_into did not copy contents' }
    if (Test-Path -LiteralPath (Join-Path $t 'dst/src')) { Die 'copy_into nested instead of merging' }
    # a newer file at the destination must survive a re-copy
    Set-Content -LiteralPath (Join-Path $t 'dst/sub/f.jsonl') -Value 'newer'
    Copy-Into (Join-Path $t 'src') (Join-Path $t 'dst')
    if ((Get-Content -LiteralPath (Join-Path $t 'dst/sub/f.jsonl') -Raw).Trim() -ne 'newer') { Die 'copy_into clobbered a newer file' }
    # counting must follow links: a shared project IS a link, so a profile
    # made entirely of them must not report zero
    New-Item -ItemType Directory -Path (Join-Path $t 'only') -Force | Out-Null
    New-Link (Join-Path $t 'only/p') (Join-Path $t 'src')
    if (-not (Test-Link (Join-Path $t 'only/p'))) { Die 'link not created' }
    if ((Get-Sessions (Join-Path $t 'only')) -ne 1) { Die 'sessions did not count through a link' }
    # a link must be removable without taking its target with it
    Remove-Entry (Join-Path $t 'only/p')
    if (-not (Test-Path -LiteralPath (Join-Path $t 'src/sub/f.jsonl'))) { Die 'removing a link destroyed its target' }
    # and a link pointing back up must not loop forever
    New-Link (Join-Path $t 'only/loop') $t
    if ((Get-Sessions (Join-Path $t 'only')) -lt 1) { Die 'a link back up broke counting' }
    Remove-Entry (Join-Path $t 'only/loop')
    Remove-Item -LiteralPath $t -Recurse -Force
    'ok'
  }

  { $_ -in '-v', '--version' } { "cca $VERSION" }

  { $_ -in '-h', '--help', 'help' } {
    @'
cca — run Claude Code under named account profiles

  cca                             list profiles, accounts, session counts
  cca <profile> [claude args...]  launch Claude Code on that profile
  cca new <profile>               create one (then log in inside it)
  cca rm <profile> [--force]      delete one (refuses if it holds sessions)
  cca add <profile> <dir|slug|--all>   import history from ~/.claude
  cca link <profile> <profile>...      share everything between profiles
  cca sync                             re-share anything new in linked profiles
  cca unlink <profile>                 stop including it in future syncs
  cca detach <profile>                 turn its shared links into private copies
  cca share <dir|slug> <profile>...    share a single project instead
  cca doctor [profile]            verify shared links are intact
  cca check                       self-test

env: CCA_HOME (default ~/.claude-profiles), CLAUDE_DEFAULT_CONFIG (default ~/.claude)
'@
  }

  default {
    if ($cmd -eq '_shared') { Die '_shared is the shared store, not a profile' 2 }
    $d = Join-Path $root $cmd
    if (-not (Test-Path -LiteralPath $d)) { Die "no such profile: $cmd (try: cca ls)" 2 }
    if (-not (Test-Links $d)) { exit 1 }
    [Console]::Error.WriteLine("claude · profile=$cmd · account=$(Get-Acct $d)")
    $env:CLAUDE_CONFIG_DIR = $d
    $pass = if ($argv.Count -gt 1) { $argv[1..($argv.Count - 1)] } else { @() }
    & claude @pass
    exit $LASTEXITCODE
  }
}
