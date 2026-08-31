# Install cca on Windows.
#   irm https://raw.githubusercontent.com/zainulhassan815/cca/main/install.ps1 | iex
#
# Piping to iex is deliberate: the script is never written to disk, so it carries no
# mark of the web and needs no Unblock-File.
$ErrorActionPreference = 'Stop'

$repo = if ($env:CCA_REPO) { $env:CCA_REPO } else { 'zainulhassan815/cca' }
$ref  = if ($env:CCA_REF)  { $env:CCA_REF }  else { 'main' }
$url  = if ($env:CCA_URL)  { $env:CCA_URL }  else { "https://raw.githubusercontent.com/$repo/$ref/cca.ps1" }
$dir  = if ($env:CCA_INSTALL_DIR) { $env:CCA_INSTALL_DIR } else { Join-Path $HOME 'bin' }
$dest = Join-Path $dir 'cca.ps1'

function Say($m) { Write-Host $m }
function Die($m) { Write-Host "install: $m" -ForegroundColor Red; exit 1 }

if ($PSVersionTable.PSVersion.Major -lt 5) { Die "PowerShell 5.1 or newer is required" }

# Invoke-RestMethod returns a string; writing it ourselves means no mark of the web,
# so the installed file runs without Unblock-File.
try { $body = Invoke-RestMethod -Uri $url -UseBasicParsing } catch { Die "download failed: $url" }
# check the shebang line, the way install.sh does. Matching on the header prose
# would pass on the README, which quotes it.
$firstLine = ("$body" -split "`r?`n")[0]
if ($firstLine.Trim() -ne '#!/usr/bin/env pwsh') {
  Die "downloaded file does not look like cca.ps1"
}

New-Item -ItemType Directory -Path $dir -Force | Out-Null
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("cca-" + [guid]::NewGuid().ToString('N') + ".ps1")
Set-Content -LiteralPath $tmp -Value $body -Encoding UTF8

# self-test before installing, exactly like install.sh.  Judged on output, not
# $LASTEXITCODE: a .ps1 that returns without calling exit leaves that variable
# holding whatever the last native command set, so a passing check reads as a failure.
$out = (& $tmp check 2>&1) -join "`n"
if ($out.Trim() -ne 'ok') {
  Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
  if ("$out" -match 'execution of scripts is disabled|UnauthorizedAccess') {
    Say ''
    Say 'PowerShell is refusing to run local scripts, so cca cannot start either.'
    Say 'Allow your own scripts (this affects your account only), then re-run:'
    Say ''
    Say '    Set-ExecutionPolicy -Scope CurrentUser RemoteSigned'
    Say ''
    exit 1
  }
  Die "self-test failed; not installing`n$out"
}
Move-Item -LiteralPath $tmp -Destination $dest -Force

# PowerShell does not resolve a bare `cca` to a .ps1 on PATH, so a profile function is
# what makes the name work. Idempotent, and it never rewrites a cca you already defined.
$fn = 'function cca { & "' + $dest + '" @args }'
$have = if (Test-Path -LiteralPath $PROFILE) { Get-Content -LiteralPath $PROFILE -Raw } else { '' }
$added = $false
if ($have -notmatch '(?m)^\s*function\s+cca\s*\{') {
  if (-not (Test-Path -LiteralPath $PROFILE)) { New-Item -ItemType File -Path $PROFILE -Force | Out-Null }
  Add-Content -LiteralPath $PROFILE -Value $fn
  $added = $true
}

Say "installed $(& $dest --version) -> $dest"
if ($added) {
  Say "added 'cca' to your PowerShell profile ($PROFILE)"
  Say ''
  Say 'Open a new terminal (or run  . $PROFILE  ) and then:'
} elseif ($have -notmatch [regex]::Escape($dest)) {
  Say ''
  Say "note: your profile already defines a 'cca' function pointing somewhere else."
  Say "      left it alone — call this one as $dest"
} else {
  Say ''
  Say 'Open a new terminal, then:'
}
Say ''
Say '    cca new work  ;  cca work        # then log in inside the profile'
Say ''
