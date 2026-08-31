# Install cca on Windows.
#   irm https://raw.githubusercontent.com/zainulhassan815/cca/main/install.ps1 | iex
#
# Piping to iex is deliberate: the script is never written to disk, so it carries no
# mark of the web and needs no Unblock-File.
#
# Everything runs inside one script block and nothing calls `exit`, because `exit` in
# an iex'd script closes the caller's terminal — a failed download must not cost you
# your shell.
& {
  $ErrorActionPreference = 'Stop'

  $repo = if ($env:CCA_REPO) { $env:CCA_REPO } else { 'zainulhassan815/cca' }
  $ref  = if ($env:CCA_REF)  { $env:CCA_REF }  else { 'main' }
  $url  = if ($env:CCA_URL)  { $env:CCA_URL }  else { "https://raw.githubusercontent.com/$repo/$ref/cca.ps1" }
  $dir  = if ($env:CCA_INSTALL_DIR) { $env:CCA_INSTALL_DIR } else { Join-Path $HOME 'bin' }
  $dest = Join-Path $dir 'cca.ps1'

  # Write-Output, not Write-Host: Write-Host bypasses the output stream, so its
  # messages cannot be captured or logged by whoever runs this.
  function Say($m) { Write-Output $m }
  function Die($m) { throw $m }

  try {
    if ($PSVersionTable.PSVersion.Major -lt 5) { Die 'PowerShell 5.1 or newer is required' }

    # Invoke-RestMethod returns a string; writing it ourselves means the installed file
    # carries no mark of the web, so it runs without Unblock-File.
    try { $body = Invoke-RestMethod -Uri $url -UseBasicParsing } catch { Die "download failed: $url" }

    # check the shebang line, the way install.sh does. Matching on the header prose
    # would pass on the README, which quotes it.
    $first = ("$body" -split "`r?`n")[0]
    if ($first.Trim() -ne '#!/usr/bin/env pwsh') { Die 'downloaded file does not look like cca.ps1' }

    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('cca-' + [guid]::NewGuid().ToString('N') + '.ps1')
    Set-Content -LiteralPath $tmp -Value $body -Encoding UTF8

    # self-test before installing, like install.sh. Judged on output, not
    # $LASTEXITCODE: a .ps1 that returns without calling exit never sets that, so a
    # passing check would read as a failure.
    $out = (& $tmp check 2>&1) -join "`n"
    if ($out.Trim() -ne 'ok') {
      Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
      if ($out -match 'execution of scripts is disabled|UnauthorizedAccess') {
        Die ("PowerShell is refusing to run local scripts, so cca could not start either.`n" +
             "  Allow your own scripts (your account only), then run this again:`n`n" +
             "      Set-ExecutionPolicy -Scope CurrentUser RemoteSigned")
      }
      Die "self-test failed; not installing`n$out"
    }
    Move-Item -LiteralPath $tmp -Destination $dest -Force
    Say "installed $(& $dest --version) -> $dest"

    # PowerShell does not resolve a bare `cca` to a .ps1 on PATH, so a function is what
    # makes the name work. Two places: the profile, for every future terminal, and this
    # session right now — iex runs in your shell, so there is no reason to make you open
    # a new terminal before the thing you just installed works.
    $have = if (Test-Path -LiteralPath $PROFILE) { Get-Content -LiteralPath $PROFILE -Raw } else { '' }
    if ($null -eq $have) { $have = '' }
    $mine  = $have -match [regex]::Escape($dest)
    $other = ($have -match '(?m)^\s*function\s+cca\s*\{') -and -not $mine

    if ($other) {
      Say ''
      Say "note: your profile already defines a 'cca' function pointing somewhere else."
      Say "      left it alone — call this one as $dest"
    } else {
      if (-not $mine) {
        if (-not (Test-Path -LiteralPath $PROFILE)) { New-Item -ItemType File -Path $PROFILE -Force | Out-Null }
        Add-Content -LiteralPath $PROFILE -Value ('function cca { & "' + $dest + '" @args }')
        Say "added 'cca' to your profile  ($PROFILE)"
      } else {
        Say "your profile already has 'cca'  ($PROFILE)"
      }
      Set-Item -Path function:global:cca -Value ([scriptblock]::Create('& "' + $dest + '" @args')) -Force
      Say ''
      Say 'Ready in this terminal. Try:'
      Say ''
      Say '    cca new work  ;  cca work        # then log in inside the profile'
      Say ''
    }
  } catch {
    Write-Host "install: $($_.Exception.Message)" -ForegroundColor Red
  }
}
