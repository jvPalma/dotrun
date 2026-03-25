#!/usr/bin/env bash
# shellcheck disable=SC2155
# DotRun Scripts Management System
# File-based workflow: manage executable shell scripts

set -euo pipefail

# Fallback if _detect_caller_shell not defined (e.g., sourced outside dr)
if [[ $(type -t _detect_caller_shell) != "function" ]]; then
  _detect_caller_shell() { echo "bash"; }
fi

# Input validation
validate_script_name() {
  local name="$1"
  if [[ -z "$name" ]]; then
    echo "Error: Script name cannot be empty" >&2
    return 1
  fi
  if [[ "$name" =~ [^a-zA-Z0-9_/.-] ]]; then
    echo "Error: Script name contains invalid characters. Use only alphanumeric, underscore, dash, dot, and forward slash." >&2
    return 1
  fi
}

# Check if required directories exist and are writable
scripts_check_prerequisites() {
  if [[ ! -d "$USER_COLLECTION_SCRIPTS" ]] && ! mkdir -p "$USER_COLLECTION_SCRIPTS" 2>/dev/null; then
    echo "Error: Cannot create or access USER_COLLECTION_SCRIPTS: $USER_COLLECTION_SCRIPTS" >&2
    exit 1
  fi
}

# List scripts in tree format (delegates to unified helper)
# list_scripts show_docs scope
#   show_docs: 0 = names only, 1 = include docs
#   scope:     optional sub-folder (e.g. "code/")
list_scripts() {
  local _helper_path
  _helper_path="$(dirname "${BASH_SOURCE[0]}")/../helpers/list_feature_files_tree.sh"

  if [[ -f "$_helper_path" ]]; then
    # shellcheck disable=SC1090
    source "$_helper_path"
    list_feature_files_tree "scripts" "$1" "$2"
  else
    echo "Error: List helper not found at $_helper_path" >&2
    return 1
  fi
}

# Create script skeleton
# Determines file extension from name (.nu or .sh) or caller shell
create_script_skeleton() {
  local name="$1"
  local ext file template

  # Determine extension and template
  case "$name" in
    *.nu)
      ext=".nu"
      template="$TEMPLATE_NEW_SCRIPT_NU"
      name="${name%.nu}"
      ;;
    *.sh)
      ext=".sh"
      template="$TEMPLATE_NEW_SCRIPT"
      name="${name%.sh}"
      ;;
    *)
      local caller_shell
      caller_shell="$(_detect_caller_shell)"
      if [[ "$caller_shell" == "nu" ]]; then
        ext=".nu"
        template="$TEMPLATE_NEW_SCRIPT_NU"
      else
        ext=".sh"
        template="$TEMPLATE_NEW_SCRIPT"
      fi
      ;;
  esac

  file="$USER_COLLECTION_SCRIPTS/${name}${ext}"
  mkdir -p "$(dirname "$file")"

  local script_basename
  script_basename="$(basename "$name")"

  if [[ ! -f "$template" ]]; then
    echo "Error: Template file not found at $template" >&2
    echo "Please run the installer to set up DotRun properly." >&2
    return 1
  fi

  sed "s/{{SCRIPT_NAME}}/$script_basename/g" "$template" > "$file"
  chmod +x "$file"
}

# Search script by name regardless of path
find_script_file() {
  local query="$1"

  # Determine extension handling
  local has_explicit_ext=false
  local ext=""
  case "$query" in
    *.sh) has_explicit_ext=true; ext=".sh" ;;
    *.nu) has_explicit_ext=true; ext=".nu" ;;
  esac

  # 1) explicit extension — find exactly that file
  if [[ "$has_explicit_ext" == true ]]; then
    local exact="$USER_COLLECTION_SCRIPTS/$query"
    if [[ -f "$exact" ]]; then
      _validate_script_file "$exact" && echo "$exact"
      return
    fi
    # fallback: search by basename with explicit extension
    local base
    base="$(basename "$query")"
    local found_file
    found_file=$(find "$USER_COLLECTION_SCRIPTS" -name '.*' -prune -o -type f -name "$base" -print 2>/dev/null | head -n 1)
    if [[ -n "$found_file" ]]; then
      _validate_script_file "$found_file" && echo "$found_file"
    fi
    return
  fi

  # 2) No explicit extension — shell-aware preference ordering
  local caller_shell
  caller_shell="$(_detect_caller_shell)"
  local primary_ext secondary_ext
  if [[ "$caller_shell" == "nu" ]]; then
    primary_ext=".nu"
    secondary_ext=".sh"
  else
    primary_ext=".sh"
    secondary_ext=".nu"
  fi

  # Try explicit path first (subfolder queries like "work/deploy")
  if [[ "$query" == */* ]]; then
    local primary="$USER_COLLECTION_SCRIPTS/${query}${primary_ext}"
    local secondary="$USER_COLLECTION_SCRIPTS/${query}${secondary_ext}"
    if [[ -f "$primary" ]]; then
      _validate_script_file "$primary" && echo "$primary"
      return
    elif [[ -f "$secondary" ]]; then
      _validate_script_file "$secondary" && echo "$secondary"
      return
    fi
  fi

  # Fallback: search by basename
  local base
  base="$(basename "$query")"
  local found_primary found_secondary
  found_primary=$(find "$USER_COLLECTION_SCRIPTS" -name '.*' -prune -o -type f -name "${base}${primary_ext}" -print 2>/dev/null | head -n 1)
  if [[ -n "$found_primary" ]]; then
    _validate_script_file "$found_primary" && echo "$found_primary"
    return
  fi
  found_secondary=$(find "$USER_COLLECTION_SCRIPTS" -name '.*' -prune -o -type f -name "${base}${secondary_ext}" -print 2>/dev/null | head -n 1)
  if [[ -n "$found_secondary" ]]; then
    _validate_script_file "$found_secondary" && echo "$found_secondary"
  fi
}

# Validate a script file is executable and not a broken symlink
_validate_script_file() {
  local file="$1"
  if [[ ! -x "$file" ]]; then
    echo "Error: Script '$file' is not executable" >&2
    return 1
  fi
  if [[ -L "$file" ]] && ! readlink -e "$file" >/dev/null 2>&1; then
    echo "Error: Script '$file' is a broken symlink" >&2
    return 1
  fi
  return 0
}

add_script() {
  local name="$1"
  validate_script_name "$name" || exit 1
  scripts_check_prerequisites

  local ext
  case "$name" in
    *.nu) ext=".nu"; name="${name%.nu}" ;;
    *.sh) ext=".sh"; name="${name%.sh}" ;;
    *)
      local caller_shell
      caller_shell="$(_detect_caller_shell)"
      if [[ "$caller_shell" == "nu" ]]; then ext=".nu"; else ext=".sh"; fi
      ;;
  esac
  local file="$USER_COLLECTION_SCRIPTS/${name}${ext}"
  if [[ ! -f "$file" ]]; then
    create_script_skeleton "${name}${ext}"
    echo "Created new script: $file"
  fi

  # Validate editor before using
  if [[ -z "$EDITOR" ]] || ! command -v "$EDITOR" >/dev/null 2>&1; then
    echo "Error: No valid editor found. Please set EDITOR environment variable." >&2
    exit 1
  fi

  "$EDITOR" "$file"
  [[ "$file" == *.sh ]] && [[ $(type -t run_shell_lint) == "function" ]] && run_shell_lint "$file"
}

edit_script() {
  local file
  file=$(find_script_file "$1")
  if [[ -n "$file" ]]; then
    # Validate editor before using
    if [[ -z "$EDITOR" ]] || ! command -v "$EDITOR" >/dev/null 2>&1; then
      echo "Error: No valid editor found. Please set EDITOR environment variable." >&2
      exit 1
    fi

    "$EDITOR" "$file"
    [[ "$file" == *.sh ]] && [[ $(type -t run_shell_lint) == "function" ]] && run_shell_lint "$file"
  else
    echo "Error: Script '$1' not found" >&2
    echo "Use 'dr -l' to list available scripts" >&2
    exit 1
  fi
}

# Set script (idempotent - creates if missing, edits if exists)
set_script() {
  local name="$1"
  validate_script_name "$name" || exit 1
  scripts_check_prerequisites

  # Validate editor before using
  if [[ -z "$EDITOR" ]] || ! command -v "$EDITOR" >/dev/null 2>&1; then
    echo "Error: No valid editor found. Please set EDITOR environment variable." >&2
    exit 1
  fi

  local ext
  case "$name" in
    *.nu) ext=".nu"; name="${name%.nu}" ;;
    *.sh) ext=".sh"; name="${name%.sh}" ;;
    *)
      local caller_shell
      caller_shell="$(_detect_caller_shell)"
      if [[ "$caller_shell" == "nu" ]]; then ext=".nu"; else ext=".sh"; fi
      ;;
  esac
  local file="$USER_COLLECTION_SCRIPTS/${name}${ext}"

  # If file doesn't exist, create skeleton
  if [[ ! -f "$file" ]]; then
    create_script_skeleton "${name}${ext}"
    echo "Created new script: $file"
  else
    echo "Opening existing script: $file"
  fi

  # Open in editor (works for both new and existing)
  "$EDITOR" "$file"
  [[ "$file" == *.sh ]] && [[ $(type -t run_shell_lint) == "function" ]] && run_shell_lint "$file"
}

show_script_help() {
  local file
  file=$(find_script_file "$1")
  if [[ -z "$file" ]]; then
    echo "Error: Script '$1' not found" >&2
    exit 1
  fi

  # Try to extract content between SECOND and THIRD ### DOC markers
  # If no third marker exists, fallback to content between FIRST and SECOND
  local doc_content
  doc_content=$(awk '/^### DOC/ { count++; if (count == 3) exit; next } count == 2 { print }' "$file")

  # If no content found (no third marker), fallback to first-to-second
  if [[ -z "$doc_content" ]]; then
    awk '/^### DOC/ { count++; if (count == 2) exit; next } count == 1 { print }' "$file"
  else
    echo "$doc_content"
  fi
}

# Move/rename a script
move_script() {
  local source="$1"
  local destination="$2"

  # Validate inputs
  validate_script_name "$source" || exit 1
  validate_script_name "$destination" || exit 1

  # Find source script file
  local source_file
  source_file=$(find_script_file "$source")
  if [[ -z "$source_file" ]]; then
    echo "Error: Source script '$source' not found" >&2
    echo "Use 'dr -l' to list available scripts" >&2
    exit 1
  fi

  # Get relative paths
  local source_rel="${source_file#"$USER_COLLECTION_SCRIPTS"/}"
  # Detect source extension to preserve it on move
  local source_ext=".sh"
  case "$source_file" in
    *.nu) source_ext=".nu" ;;
  esac
  local source_name="$(basename "$source_rel" "$source_ext")"
  local source_dir="$(dirname "$source_rel")"

  # Construct destination paths (preserve source extension)
  local dest_ext="$source_ext"
  case "$destination" in
    *.nu) dest_ext=".nu"; destination="${destination%.nu}" ;;
    *.sh) dest_ext=".sh"; destination="${destination%.sh}" ;;
  esac
  local dest_file="$USER_COLLECTION_SCRIPTS/${destination}${dest_ext}"
  local dest_name="$(basename "$destination")"
  local dest_dir="$(dirname "$destination")"

  # Normalize directory paths
  [[ "$source_dir" == "." ]] && source_dir=""
  [[ "$dest_dir" == "." ]] && dest_dir=""

  # Check if destination already exists
  if [[ -f "$dest_file" ]]; then
    echo "Error: Destination script '$destination' already exists" >&2
    exit 1
  fi

  # Check for circular move (source and destination are the same)
  if [[ "$source_file" == "$dest_file" ]]; then
    echo "Error: Source and destination are the same" >&2
    exit 1
  fi

  # Check write permissions on destination directory
  local dest_parent_dir="$USER_COLLECTION_SCRIPTS"
  [[ -n "$dest_dir" ]] && dest_parent_dir="$USER_COLLECTION_SCRIPTS/$dest_dir"
  if [[ -d "$dest_parent_dir" ]] && [[ ! -w "$dest_parent_dir" ]]; then
    echo "Error: No write permission for destination directory: $dest_parent_dir" >&2
    exit 1
  fi

  # Create destination directories if needed
  if [[ -n "$dest_dir" ]]; then
    if ! mkdir -p "$USER_COLLECTION_SCRIPTS/$dest_dir" 2>/dev/null; then
      echo "Error: Failed to create destination directory: $USER_COLLECTION_SCRIPTS/$dest_dir" >&2
      exit 1
    fi
  fi

  # Move script file
  if ! mv "$source_file" "$dest_file" 2>/dev/null; then
    echo "Error: Failed to move script file" >&2
    exit 1
  fi
  echo "Moved script: $source -> $destination"

  # Update inline documentation in script if name changed
  if [[ "$source_name" != "$dest_name" ]]; then
    # Update script name references in DOC_TOKEN section
    local temp_script="$dest_file.tmp"
    sed "s/# $source_name -/# $dest_name -/g" "$dest_file" > "$temp_script"
    mv "$temp_script" "$dest_file"
    chmod +x "$dest_file"  # Ensure script remains executable
    echo "Updated script inline documentation"
  fi

  # Clean up empty source directories (including parent directories)
  if [[ -n "$source_dir" ]]; then
    # Clean up bin directories
    local dir_to_check="$source_dir"
    while [[ -n "$dir_to_check" ]]; do
      if [[ -d "$USER_COLLECTION_SCRIPTS/$dir_to_check" && -z "$(ls -A "$USER_COLLECTION_SCRIPTS/$dir_to_check" 2>/dev/null)" ]]; then
        rmdir "$USER_COLLECTION_SCRIPTS/$dir_to_check" 2>/dev/null && echo "Removed empty directory: bin/$dir_to_check"
      else
        break  # Directory not empty or doesn't exist, stop checking parents
      fi
      # Move to parent directory
      dir_to_check="$(dirname "$dir_to_check")"
      [[ "$dir_to_check" == "." ]] && break
    done
  fi

  echo "Successfully moved/renamed script: $source -> $destination"
  echo "Run with: dr $destination"
}

# Remove/delete a script
remove_script() {
  local name="$1"

  # Validate input
  validate_script_name "$name" || exit 1
  scripts_check_prerequisites

  # Find script file
  local script_file
  script_file=$(find_script_file "$name")
  if [[ -z "$script_file" ]]; then
    echo "Error: Script '$name' not found" >&2
    echo "Use 'dr -l' to list available scripts" >&2
    exit 1
  fi

  # Get relative paths
  local rel_path="${script_file#"$USER_COLLECTION_SCRIPTS"/}"
  local script_dir
  script_dir="$(dirname "$rel_path")"

  # Normalize directory path
  [[ "$script_dir" == "." ]] && script_dir=""

  # Display what will be removed with color
  echo -e "${COLOR_SCRIPTS}Remove script:${COLOR_RESET} $rel_path"
  read -r -p "Are you sure? [y/N] " confirm

  if [[ "$confirm" =~ ^[Yy]$ ]]; then
    rm "$script_file"
    echo -e "${COLOR_SCRIPTS}Removed script:${COLOR_RESET} $name"

    # Clean up empty directories
    if [[ -n "$script_dir" ]]; then
      local dir_to_check="$script_dir"
      while [[ -n "$dir_to_check" ]]; do
        if [[ -d "$USER_COLLECTION_SCRIPTS/$dir_to_check" && -z "$(ls -A "$USER_COLLECTION_SCRIPTS/$dir_to_check" 2>/dev/null)" ]]; then
          rmdir "$USER_COLLECTION_SCRIPTS/$dir_to_check" 2>/dev/null && echo "Removed empty directory: $dir_to_check"
        else
          break
        fi
        dir_to_check="$(dirname "$dir_to_check")"
        [[ "$dir_to_check" == "." ]] && break
      done
    fi

    echo "Successfully removed script: $name"
  else
    echo "Cancelled"
  fi
}

run_script() {
  local name="$1"
  shift
  local file
  file=$(find_script_file "$name")
  if [[ -z "$file" ]]; then
    echo "Error: Script '$name' not found" >&2
    echo "Use 'dr -l' to list available scripts" >&2
    exit 1
  fi

  # Export environment variables for scripts
  export DR_CONFIG="$USER_COLLECTION_PATH"
  export DR_LOAD_HELPERS="${HOME}/.local/share/dotrun/helpers/loadHelpers.sh"

  # Select interpreter based on file extension
  case "$file" in
    *.nu)
      if ! command -v nu >/dev/null 2>&1; then
        echo "Error: Nushell (nu) is not installed. Cannot run '$name'" >&2
        echo "Install Nushell: https://www.nushell.sh/book/installation.html" >&2
        exit 1
      fi
      nu "$file" "$@"
      ;;
    *)
      "$file" "$@"
      ;;
  esac
}
