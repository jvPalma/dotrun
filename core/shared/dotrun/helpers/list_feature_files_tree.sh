#!/usr/bin/env bash
# shellcheck disable=SC2155,SC2034

# =============================================================================
# list_feature_files_tree - Unified tree display for DotRun features
# =============================================================================
# Displays files in a colorized tree format for any feature type.
# This is the single source of truth for tree-style listing in DotRun.
#
# Usage: list_feature_files_tree <feature> <show_docs> [scope]
#   feature:   scripts | aliases | configs
#   show_docs: 0 = names only, 1 = include documentation
#   scope:     optional sub-folder (e.g., "git/")
#
# Example:
#   list_feature_files_tree scripts 0          # List all scripts
#   list_feature_files_tree aliases 1 "cd/"    # List aliases in cd/ with docs
# =============================================================================

# Resolve script directory for sourcing constants
_LFFT_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Source constants if not already loaded
if [[ -z "${_DR_CONSTANTS_LOADED:-}" ]]; then
  # shellcheck disable=SC1091
  source "${_LFFT_SCRIPT_DIR}/constants.sh"
fi

# =============================================================================
# MAIN FUNCTION
# =============================================================================
list_feature_files_tree() {
  local feature="$1"
  local show_docs="$2"
  local scope="${3:-}"

  # Validate feature
  case "$feature" in
    scripts|aliases|configs) ;;
    *)
      echo "Error: Invalid feature '$feature'. Use: scripts, aliases, or configs" >&2
      return 1
      ;;
  esac

  # Get feature-specific values
  local base_dir
  base_dir="$(get_feature_dir "$feature")"
  local file_ext
  file_ext="$(get_feature_ext "$feature")"
  local feature_icon
  feature_icon="$(get_feature_icon "$feature")"
  local feature_color
  feature_color="$(get_feature_color "$feature")"

  local start_dir="${base_dir}/${scope%"${scope##*[!/]}"}"

  [[ ! -d "$start_dir" ]] && {
    echo "Error: No such folder: $scope" >&2
    return 1
  }

  # Check for broken symlinks (scripts only, as they're executable)
  if [[ "$feature" == "scripts" ]]; then
    if find "$start_dir" -name '.*' -prune -o -type l -exec test ! -e {} \; -print 2>/dev/null | grep -q .; then
      echo "Warning: Broken symlinks found in $start_dir" >&2
    fi
  fi

  local -A paths_by_name=() seen_dirs=() tree_dirs=() tree_files=() docs=()
  local -a doc_paths=()
  local file rel_path file_name="" dir_path parent name entry path doc_line

  while IFS= read -r -d '' file; do
    rel_path="${file#"$base_dir"/}"
    rel_path="${rel_path#"${rel_path%%[!/]*}"}"
    file_name="${rel_path##*/}"
    paths_by_name["${file_name%"$file_ext"}"]+="$rel_path"$'\n'
    if ((show_docs)) && [[ -r "$file" ]]; then
      doc_paths+=("$base_dir/$rel_path")
    fi

    parent="."
    if [[ "$rel_path" == */* ]]; then
      parent="${rel_path%/*}"
      parent="${parent%"${parent##*[!/]}"}"
    fi
    while [[ "$parent" != "." && -z "${seen_dirs[$parent]:-}" ]]; do
      seen_dirs["$parent"]=1
      paths_by_name["${parent##*/}"]+="$parent/"$'\n'
      if [[ "$parent" == */* ]]; then
        parent="${parent%/*}"
        parent="${parent%"${parent##*[!/]}"}"
      else
        parent="."
      fi
    done
  done < <(find "$start_dir" -name '.*' -prune -o -type f -name "*${file_ext}" -print0)

  if [[ -z "$file_name" ]]; then
    echo "No ${feature} files found${scope:+ in $scope}"
    return 0
  fi

  # Sort leaf names alone so parent paths and extensions cannot affect collation.
  while IFS= read -r name; do
    while IFS= read -r entry; do
      path="${entry%/}"
      dir_path="."
      if [[ "$path" == */* ]]; then
        dir_path="${path%/*}"
        dir_path="${dir_path%"${dir_path##*[!/]}"}"
      fi
      if [[ "$entry" == */ ]]; then
        tree_dirs["$dir_path"]+="$name"$'\n'
      else
        tree_files["$dir_path"]+="$name"$'\n'
      fi
    done <<< "${paths_by_name[$name]%$'\n'}"
  done < <(printf '%s\n' "${!paths_by_name[@]}" | sort)

  if ((show_docs)) && [[ -n "${doc_paths[0]:-}" ]]; then
    # A blank separator ends each file; the leading space preserves blank doc lines.
    while IFS= read -r path; do
      while IFS= read -r doc_line && [[ -n "$doc_line" ]]; do
        docs["$path"]+="${doc_line# }"$'\n'
      done
    done < <(
      printf '%s\n' "${doc_paths[@]}" | awk -v feature="$feature" '
        BEGIN {
          header = (feature == "aliases" ? "DotRun Aliases File" : "DotRun Config File")
        }
        {
          path = $0
          print path
          markers = number = 0
          while ((getline line < path) > 0) {
            if (feature == "scripts") {
              if (line ~ /^### DOC/) {
                if (++markers == 2) break
              } else if (markers == 1) {
                print " " line
              }
            } else {
              if (++number == 1 && line ~ /^#!/) continue
              if (line ~ /^#/ && line !~ /^# *$/ && line !~ header) {
                sub(/^# */, "", line)
                if (line != "") {
                  print " " line
                  break
                }
              }
              if (line ~ /^[^#]/ && split(line, f) > 0) break
            }
          }
          close(path)
          print ""
        }
      '
    )
  fi

  # Recursively print directory tree
  _print_feature_tree() {
    local current_dir="$1"
    local prefix="$2"
    local depth="${3:-0}"

    # Get color for tree symbols based on depth
    local tree_color="${TREE_COLORS[$((depth % ${#TREE_COLORS[@]}))]}"

    local -a subdirs files
    local dir_names="${tree_dirs[$current_dir]:-}"
    local file_names="${tree_files[$current_dir]:-}"
    mapfile -t subdirs <<< "${dir_names%$'\n'}"
    mapfile -t files <<< "${file_names%$'\n'}"

    # The original empty directory list contributed one slot to the connector count.
    local total_items=${#subdirs[@]}
    [[ -z "$file_names" ]] || total_items=$((total_items + ${#files[@]}))
    local item_index=0

    # Print subdirectories first
    for subdir in "${subdirs[@]}"; do
      [[ -z "$subdir" ]] && continue
      item_index=$((item_index + 1))

      local is_last=false
      [[ $item_index -eq $total_items ]] && is_last=true

      # Choose the branch character
      local branch="${tree_color}├──${COLOR_RESET} "
      local extension="${tree_color}│${COLOR_RESET}   "
      if $is_last; then
        branch="${tree_color}└──${COLOR_RESET} "
        extension="    "
      fi

      echo -e "${prefix}${branch}${COLOR_FOLDER}${FOLDER_ICON} ${subdir}${COLOR_RESET}"

      local full_path="$current_dir/$subdir"
      [[ "$current_dir" == "." ]] && full_path="$subdir"

      _print_feature_tree "$full_path" "${prefix}${extension}" $((depth + 1))
    done

    # Then print files in this directory
    local file_name doc_line
    for file_name in "${files[@]}"; do
      [[ -z "$file_name" ]] && continue
      item_index=$((item_index + 1))

      local is_last=false
      [[ $item_index -eq $total_items ]] && is_last=true

      # Choose the branch character with color
      local branch="${tree_color}├──${COLOR_RESET} "
      if $is_last; then
        branch="${tree_color}└──${COLOR_RESET} "
      fi

      echo -e "${prefix}${branch}${feature_color}${feature_icon} ${file_name}${COLOR_RESET}"

      if ((show_docs)); then
        # Find the actual file path
        local file_path="${base_dir}/${current_dir}/${file_name}${file_ext}"
        [[ "$current_dir" == "." ]] && file_path="${base_dir}/${file_name}${file_ext}"

        # Choose doc prefix based on whether this is last item
        local doc_prefix="${prefix}"
        if $is_last; then
          doc_prefix="${prefix}    "
        else
          doc_prefix="${prefix}${tree_color}│${COLOR_RESET}   "
        fi

        # Extract documentation based on feature type
        local file_docs="${docs[$file_path]:-}"
        if [[ -n "$file_docs" ]]; then
          while IFS= read -r doc_line; do
            printf '%b%s%b\n' "${doc_prefix}${COLOR_DOC}" "$doc_line" "$COLOR_RESET"
          done <<< "${file_docs%$'\n'}"
        fi
      fi
    done
  }

  _print_feature_tree "." "" 0
}

# =============================================================================
# SCRIPT EXECUTION
# =============================================================================
# If called directly (not sourced), run with provided arguments
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  list_feature_files_tree "$@"
fi
