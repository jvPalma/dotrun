#!/usr/bin/env bash
# Help message for: dr -r / dr reload

shell="${SHELL:-}"
parent_shell="$(ps -p "$PPID" -o comm= 2>/dev/null)" || parent_shell=""
case "${parent_shell##*/}" in
  bash|zsh|fish) shell="$parent_shell" ;;
esac
printf 'Nothing was reloaded. In your current shell, run:\n' >&2
case "${shell##*/}" in
  fish) printf '  source ~/.local/share/dotrun/shell/fish/init.fish\n' >&2 ;;
  *) printf '  source ~/.drrc\n' >&2 ;;
esac
exit 1
