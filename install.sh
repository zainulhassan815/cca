#!/bin/sh
# Install cca.  curl -fsSL https://raw.githubusercontent.com/zainulhassan815/cca/main/install.sh | sh
set -e

REPO="${CCA_REPO:-zainulhassan815/cca}"
REF="${CCA_REF:-main}"
URL="${CCA_URL:-https://raw.githubusercontent.com/$REPO/$REF/cca}"

say() { printf '%s\n' "$1"; }
die() { printf 'install: %s\n' "$1" >&2; exit 1; }

command -v python3 >/dev/null 2>&1 || die "python3 is required (used to read account info from JSON)"
command -v curl    >/dev/null 2>&1 || die "curl is required"

# where to put it: explicit choice, else the first dir already on PATH, else ~/.local/bin
if [ -n "$CCA_INSTALL_DIR" ]; then dir="$CCA_INSTALL_DIR"
else
  dir=""
  for c in "$HOME/.local/bin" "$HOME/bin"; do
    case ":$PATH:" in *":$c:"*) dir="$c"; break ;; esac
  done
  [ -n "$dir" ] || dir="$HOME/.local/bin"
fi
mkdir -p "$dir" || die "cannot create $dir"

tmp=$(mktemp)
curl -fsSL "$URL" -o "$tmp" || die "download failed: $URL"
head -1 "$tmp" | grep -q '^#!/bin/sh' || die "downloaded file does not look like cca"
chmod +x "$tmp"
"$tmp" check >/dev/null 2>&1 || die "self-test failed; not installing"
mv "$tmp" "$dir/cca"

say "installed $("$dir/cca" --version) -> $dir/cca"

# cca-dash: the session dashboard.  Optional - a failure here is not fatal.
dash="${CCA_DASH_URL:-https://raw.githubusercontent.com/$REPO/$REF/cca-dash}"
tmp2=$(mktemp)
if curl -fsSL "$dash" -o "$tmp2" 2>/dev/null && head -1 "$tmp2" | grep -q '^#!/usr/bin/env python3'; then
  chmod +x "$tmp2"
  if "$tmp2" check >/dev/null 2>&1; then
    mv "$tmp2" "$dir/cca-dash"
    say "installed cca-dash -> $dir/cca-dash"
  fi
fi
rm -f "$tmp2"
case ":$PATH:" in
  *":$dir:"*) ;;
  *) say ""
     say "$dir is not on your PATH. Add this to your shell rc:"
     say "    export PATH=\"$dir:\$PATH\"" ;;
esac
say ""
say "next:  cca new work  &&  cca work        # then log in inside the profile"
say "       cca-dash                            # see every session, across accounts"
