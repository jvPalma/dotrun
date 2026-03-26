#!/usr/bin/env bash
# Generate Nushell-compatible aliases from POSIX .aliases files.
# Bash is the source of truth — this translates simple aliases to Nushell syntax.
# Complex aliases (pipes, &&, subshells) are skipped with a comment.
#
# Output: ~/.cache/dotrun/aliases.nu
# Called by: .drrc.nu at source time

set -euo pipefail

cache_dir="${HOME}/.cache/dotrun"
mkdir -p "$cache_dir"
out="${cache_dir}/aliases.nu"
aliases_dir="${HOME}/.config/dotrun/aliases"

{
  echo "# Auto-generated from DotRun .aliases files — do not edit"
  echo "# Regenerated each time ~/.drrc.nu is sourced"

  if [[ -d "$aliases_dir" ]]; then
    while IFS= read -r file; do
      echo ""
      echo "# Source: $file"
      while IFS= read -r line; do
        # Trim leading whitespace
        trimmed="${line#"${line%%[![:space:]]*}"}"
        # Skip comments and empty lines
        [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
        # Only process alias lines
        [[ "$trimmed" != alias\ * ]] && continue

        # Extract name and value: alias name='value' or alias name="value"
        name="${trimmed#alias }"
        name="${name%%=*}"
        value="${trimmed#*=}"
        # Strip surrounding quotes (single or double)
        value="${value#\'}"
        value="${value%\'}"
        value="${value#\"}"
        value="${value%\"}"

        # Skip complex bash-specific syntax that won't work in Nushell
        case "$value" in
          *\|* | *'&&'* | *'||'* | *'$('* | *'`'*)
            echo "# SKIPPED (complex bash syntax): alias $name = $value"
            ;;
          *'$'*)
            # Contains bash variable references — wrap in bash -c to preserve semantics
            # Escape double quotes in the value for the wrapping
            escaped_value="${value//\"/\\\"}"
            echo "alias $name = bash -c \"$escaped_value\""
            ;;
          *)
            echo "alias $name = $value"
            ;;
        esac
      done < "$file"
    done < <(find "$aliases_dir" -name "*.aliases" -type f 2>/dev/null | sort)
  fi
} > "$out"
