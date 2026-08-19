# Make bare `claude` refuse, so you don't silently fall back to the default config.
# Append to ~/.zshrc or ~/.bashrc.
claude() {
  echo "claude: use a profile — cca <profile> [args]   (cca ls to list)" >&2
  echo "        deliberate override: command claude ..." >&2
  return 1
}
