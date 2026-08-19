#!/bin/bash
# Show the active cca profile in the Claude Code status line.
#   settings.json: {"statusLine":{"type":"command","command":"bash ~/path/to/statusline.sh"}}
input=$(cat)
cwd=$(printf '%s' "$input" | jq -r '.workspace.current_dir')
model=$(printf '%s' "$input" | jq -r '.model.display_name')

profile=$(basename "${CLAUDE_CONFIG_DIR:-}" 2>/dev/null)
case "$profile" in ""|.claude) profile="default" ;; esac

C_PROF="\033[1;38;5;114m"; C_DIR="\033[1;38;5;218m"; C_MODEL="\033[1;38;5;159m"
RESET="\033[0m"; SEP=" \033[2m|\033[0m "
printf "%b\n" "${C_PROF}${profile}${RESET}${SEP}${C_DIR}$(basename "$cwd")${RESET}${SEP}${C_MODEL}${model}${RESET}"
