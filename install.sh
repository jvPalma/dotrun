#!/usr/bin/env bash

# DotRun Installer - Maximum Compatibility Edition
# Supports: Linux, macOS, Windows (WSL/Git Bash/Cygwin), BSD variants
# Works with: bash, zsh, fish shells

set -euo pipefail

INSTALL_CFG_PATH=${XDG_CONFIG_HOME:-$HOME/.config}

# ------------------------------------------------------------------
# Utility Functions
# ------------------------------------------------------------------

# Logging functions for better output
log_info() {
  printf "\033[1;34m[INFO]\033[0m %s\n" "$*"
}

log_warn() {
  printf "\033[1;33m[WARN]\033[0m %s\n" "$*" >&2
}

log_error() {
  printf "\033[1;31m[ERROR]\033[0m %s\n" "$*" >&2
}

log_success() {
  printf "\033[1;32m[SUCCESS]\033[0m %s\n" "$*"
}

# Detect operating system
detect_os() {
  case "$(uname -s)" in
    Linux*) echo "linux" ;;
    Darwin*) echo "macos" ;;
    CYGWIN*) echo "windows" ;;
    MINGW*) echo "windows" ;;
    MSYS*) echo "windows" ;;
    *BSD) echo "bsd" ;;
    FreeBSD*) echo "freebsd" ;;
    OpenBSD*) echo "openbsd" ;;
    NetBSD*) echo "netbsd" ;;
    DragonFly*) echo "dragonfly" ;;
    *)
      # Additional detection for Git Bash on Windows
      if [ -n "${MSYSTEM:-}" ]; then
        echo "windows"
      else
        echo "unknown"
      fi
      ;;
  esac
}

# Detect current shell
detect_shell() {
  # Check environment variables first (but not BASH_VERSION since bash scripts always set it)
  if [ -n "${FISH_VERSION:-}" ]; then
    echo "fish"
    return
  elif [ -n "${ZSH_VERSION:-}" ]; then
    echo "zsh"
    return
  fi

  # Check parent process chain to find the actual shell
  local ppid shell_name

  # Get parent process ID
  ppid="$(ps -p $$ -o ppid= 2>/dev/null | tr -d ' ')"

  # Check up to 3 levels of parent processes to find the shell
  for _ in 1 2 3; do
    if [ -n "$ppid" ] && [ "$ppid" != "1" ]; then
      shell_name="$(ps -p "$ppid" -o comm= 2>/dev/null)"
      case "$shell_name" in
        fish*)
          echo "fish"
          return
          ;;
        zsh*)
          echo "zsh"
          return
          ;;
        bash*)
          echo "bash"
          return
          ;;
      esac
      # Move up to parent's parent
      ppid="$(ps -p "$ppid" -o ppid= 2>/dev/null | tr -d ' ')"
    else
      break
    fi
  done

  # Fallback to SHELL environment variable
  case "${SHELL:-}" in
    *fish*) echo "fish" ;;
    *zsh*) echo "zsh" ;;
    *bash*) echo "bash" ;;
    *) echo "bash" ;; # Ultimate fallback
  esac
}

# Check if directory is writable
is_writable() {
  local dir="$1"
  [ -d "$dir" ] && [ -w "$dir" ]
}

# Check if directory is in PATH
is_in_path() {
  local dir="$1"
  case ":$PATH:" in
    *":$dir:"*) return 0 ;;
    *) return 1 ;;
  esac
}

rc_has_integration() {
  local rc="$1" target="$2"
  [ -f "$rc" ] || return 1

  DOTRUN_RC_TARGET="$target" awk '
    BEGIN {
      target = ENVIRON["DOTRUN_RC_TARGET"]
      home = ENVIRON["HOME"]
    }
    {
      line = $0
      command_start = 1
      source_arg = 0
      while (1) {
        sub(/^[ \t]+/, "", line)
        if (line == "" || line ~ /^#/) break
        if (match(line, /^(&&|\|\||;)/)) {
          command_start = 1
          source_arg = 0
        } else if (match(line, /^([^ \t;&|"\047\\]+|"([^"\\]|\\.)*"|\047[^\047]*\047|\\.)+/)) {
          word = substr(line, 1, RLENGTH)
          if (target == ".dr_config_loader" && index(word, ".local/share/dotrun/.dr_config_loader")) {
            found = 1
            exit
          }
          if (source_arg) {
            literal = home "/" target
            home_var = "$HOME/" target
            braced_home_var = "${HOME}/" target
            if (word == "~/" target || word == home_var || word == braced_home_var ||
                word == "\"" home_var "\"" || word == "\"" braced_home_var "\"" ||
                word == literal || word == "\"" literal "\"" || word == "\047" literal "\047") {
              found = 1
              exit
            }
          }
          source_arg = command_start && (word == "source" || word == ".")
          command_start = command_start && word ~ /^(if|then|elif|else|and|or)$/
        } else {
          break
        }
        line = substr(line, RLENGTH + 1)
      }
    }
    END { exit !found }
  ' "$rc" 2>/dev/null
}

append_rc_line() {
  local rc="$1" line="$2"
  if { mkdir -p "${rc%/*}" && printf '\n%s\n' "$line" >> "$rc"; } 2>/dev/null; then
    log_success "Updated $rc"
  else
    log_warn "Could not update $rc. Add this line by hand:"
    printf '  %s\n' "$line" >&2
  fi
}

configure_shells() {
  local login_shell="$1"
  local zsh_dir="${ZDOTDIR:-$HOME}" detected_zsh_dir
  local bash_rc="$HOME/.bashrc" profile candidate
  local fish_rc="$INSTALL_CFG_PATH/fish/config.fish"
  # shellcheck disable=SC2016
  local source_drrc='[ -z "${_DR_SHELL_LOADED:-}" ] && [ -f "$HOME/.drrc" ]; then . "$HOME/.drrc" || :; fi'
  local fish_init='.local/share/dotrun/shell/fish/init.fish'

  if command -v zsh >/dev/null 2>&1; then
    detected_zsh_dir="$(zsh -c 'printf "%s\n" "${ZDOTDIR:-$HOME}"' 2>/dev/null | tail -n 1)" || detected_zsh_dir=""
    zsh_dir="${detected_zsh_dir:-$zsh_dir}"
  fi

  local zsh_rc="$zsh_dir/.zshrc"
  if [[ "$login_shell" == zsh || -f "$zsh_rc" ]]; then
    rc_has_integration "$zsh_rc" .drrc || append_rc_line "$zsh_rc" "if $source_drrc"
  fi
  if [[ "$login_shell" == bash || -f "$bash_rc" || -f "$HOME/.bash_profile" || -f "$HOME/.bash_login" ]]; then
    rc_has_integration "$bash_rc" .drrc || append_rc_line "$bash_rc" "if $source_drrc"
    profile="$HOME/.bash_profile"
    for candidate in "$HOME"/.bash_profile "$HOME"/.bash_login "$HOME"/.profile; do
      if [[ -f "$candidate" ]]; then
        profile="$candidate"
        break
      fi
    done
    if ! rc_has_integration "$profile" .bashrc && ! rc_has_integration "$profile" .drrc; then
      # shellcheck disable=SC2016
      append_rc_line "$profile" 'if [ -n "${BASH_VERSION:-}" ] && [ "${-#*i}" != "$-" ] && '"$source_drrc"
    fi
  fi
  if [[ "$login_shell" == fish || -f "$fish_rc" ]]; then
    rc_has_integration "$fish_rc" "$fish_init" ||
      append_rc_line "$fish_rc" "test -f ~/$fish_init; and source ~/$fish_init"
  fi
}

# Copy tool files from source to destination (always overwrite)
# Tool files in ~/.local/share/dotrun are always replaced with the latest version.
copy_tool_files() {
  local src="$1"
  local dst="$2"

  if [ ! -d "$src" ]; then
    log_warn "Source directory not found: $src"
    return 0
  fi

  while IFS= read -r -d '' src_file; do
    local rel_path="${src_file#"$src"/}"
    local dst_file="$dst/$rel_path"

    mkdir -p "$(dirname "$dst_file")"
    cp "$src_file" "$dst_file"

    if [ -x "$src_file" ]; then
      chmod +x "$dst_file"
    fi
  done < <(find "$src" \( -type f -o -type l \) -print0)
}

# Copy user content files (never overwrite existing)
# User files in ~/.config/dotrun are only created if they don't exist.
copy_user_files() {
  local src="$1"
  local dst="$2"

  if [ ! -d "$src" ]; then
    log_warn "Source directory not found: $src"
    return 0
  fi

  while IFS= read -r -d '' src_file; do
    local rel_path="${src_file#"$src"/}"
    local dst_file="$dst/$rel_path"

    mkdir -p "$(dirname "$dst_file")"

    if [ ! -f "$dst_file" ]; then
      cp "$src_file" "$dst_file"
      if [ -x "$src_file" ]; then
        chmod +x "$dst_file"
      fi
    fi
  done < <(find "$src" -type f -print0)
}

# ------------------------------------------------------------------
# Main Installation Logic
# ------------------------------------------------------------------
main() {
  local os_type shell_type

  log_info "Starting DotRun installation..."

  # Detect environment
  os_type="$(detect_os)"
  shell_type="${SHELL:-}"
  shell_type="${shell_type##*/}"
  case "$shell_type" in
    bash|zsh|fish) ;;
    *) shell_type="$(detect_shell)" ;;
  esac

  log_info "Detected OS: $os_type"
  log_info "Detected shell: $shell_type"

  # ------------------------------------------------------------------
  # 1. Setup directories and variables
  # ------------------------------------------------------------------

  local script_dir src_dir

  # Get absolute path of script directory (works across platforms)
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

  # Check if we're running from a proper dotrun repository
  # Note: dr binary may be in core/installPath/.core for legacy or root for legacy
  if [ -d "$script_dir/core" ]; then
    # Running from local repository with new or legacy structure
    src_dir="$script_dir"
    log_info "Using local repository at $src_dir"
  else
    # Running via curl - need to download repository
    log_info "No local repository found - downloading from GitHub..."

    # Create temporary directory for download
    temp_dir="$(mktemp -d)"

    # Download and extract repository
    if command -v curl >/dev/null 2>&1; then
      curl -fsSL "https://github.com/jvPalma/dotrun/archive/master.tar.gz" | tar -xz -C "$temp_dir" --strip-components=1
    elif command -v wget >/dev/null 2>&1; then
      wget -qO- "https://github.com/jvPalma/dotrun/archive/master.tar.gz" | tar -xz -C "$temp_dir" --strip-components=1
    else
      log_error "Neither curl nor wget found. Please install one of them or clone the repository manually."
      exit 1
    fi

    # Verify download succeeded - check for core directory
    if [ ! -d "$temp_dir/core" ]; then
      log_error "Failed to download repository from GitHub"
      exit 1
    fi

    src_dir="$temp_dir"
    log_success "Repository downloaded to $src_dir"

    # Set trap to cleanup temp directory
    cleanup_temp() {
      if [ -n "${temp_dir:-}" ] && [ -d "$temp_dir" ]; then
        rm -rf "$temp_dir"
      fi
    }
    trap cleanup_temp EXIT
  fi

  # ------------------------------------------------------------------
  # 2. Setup directory structure for tool files and user content
  # ------------------------------------------------------------------

  local shared_dir="$HOME/.local/share/dotrun"
  local config_dir="$HOME/.config/dotrun"

  mkdir -p "$shared_dir"
  mkdir -p "$config_dir"

  local fish_completion_src="$shared_dir/shell/fish/dr_completion.fish"
  local fish_completion_dst="$INSTALL_CFG_PATH/fish/completions/dr.fish"
  local refresh_fish_completion=false
  if [[ -f "$fish_completion_dst" && ! -L "$fish_completion_dst" ]] &&
    cmp -s "$fish_completion_dst" "$fish_completion_src"; then
    refresh_fish_completion=true
  fi

  local core_shared_path="$src_dir/core/shared/dotrun"
  if [[ -L "$shared_dir/dr" ]]; then
    log_info "dev.sh manages tool files. Run ./dev.sh again to link newly added files."
  elif [ -d "$core_shared_path" ]; then
    log_info "Installing core tool files..."
    copy_tool_files "$core_shared_path" "$shared_dir"
    # zsh's compinit rejects completion dirs (and their parent) that a group can write to
    chmod go-w "$shared_dir/shell/zsh" "$shared_dir/shell/zsh/completions"
    log_success "Tool files installed"
  else
    log_warn "Core shared path not found: $core_shared_path"
    log_info "Checking fallback path (legacy structure)..."

    local legacy_core_path="$src_dir/core/installPath/.core"
    if [ -d "$legacy_core_path" ]; then
      log_info "Installing core tool files (legacy)..."
      copy_tool_files "$legacy_core_path" "$shared_dir"
      log_success "Tool files installed"
    else
      log_error "Neither new nor legacy core path found"
      exit 1
    fi
  fi

  if [[ -f "$fish_completion_dst" || -L "$fish_completion_dst" ]] &&
    ! cmp -s "$fish_completion_dst" "$fish_completion_src"; then
    if "$refresh_fish_completion" && cp "$fish_completion_src" "$fish_completion_dst"; then
      log_success "Updated $fish_completion_dst"
    else
      log_warn "Fish completion at $fish_completion_dst differs from the shared copy"
    fi
  fi

  # Copy user content templates (scripts/aliases/configs) — never overwrite existing
  local core_config_path="$src_dir/core/config/dotrun"
  if [ -d "$core_config_path" ]; then
    log_info "Setting up user content directories..."
    copy_user_files "$core_config_path" "$config_dir"
    log_success "User content directories ready"
  else
    # Create empty user content directories
    mkdir -p "$config_dir/scripts"
    mkdir -p "$config_dir/aliases"
    mkdir -p "$config_dir/configs"
    mkdir -p "$config_dir/helpers"
    log_success "User content directories ready"
  fi

  # ------------------------------------------------------------------
  # V3.0 Structure Validation
  # ------------------------------------------------------------------

  # Verify critical v3.0 files exist
  local dr_config_loader="$shared_dir/.dr_config_loader"
  if [ ! -f "$dr_config_loader" ]; then
    log_error "Critical v3.0 file missing: .dr_config_loader"
    log_error "Expected at: $dr_config_loader"
    exit 1
  fi

  # Verify dr binary exists
  local dr_binary="$shared_dir/dr"
  if [ ! -f "$dr_binary" ]; then
    log_error "Critical v3.0 file missing: dr binary"
    log_error "Expected at: $dr_binary"
    exit 1
  fi

  # Verify helpers directory exists with loadHelpers.sh
  local helpers_loader="$shared_dir/helpers/loadHelpers.sh"
  if [ ! -f "$helpers_loader" ]; then
    log_error "Critical v3.0 file missing: helpers/loadHelpers.sh"
    log_error "Expected at: $helpers_loader"
    exit 1
  fi

  # Verify core directory files exist
  local core_aliases="$shared_dir/core/aliases.sh"
  if [ ! -f "$core_aliases" ]; then
    log_error "Critical v3.0 file missing: core/aliases.sh"
    log_error "Expected at: $core_aliases"
    exit 1
  fi

  local core_collections="$shared_dir/core/collections.sh"
  if [ ! -f "$core_collections" ]; then
    log_error "Critical v3.0 file missing: core/collections.sh"
    log_error "Expected at: $core_collections"
    exit 1
  fi

  local core_config="$shared_dir/core/config.sh"
  if [ ! -f "$core_config" ]; then
    log_error "Critical v3.0 file missing: core/config.sh"
    log_error "Expected at: $core_config"
    exit 1
  fi

  local core_template="$shared_dir/core/templates/script.sh"
  if [ ! -f "$core_template" ]; then
    log_error "Critical v3.0 file missing: core/templates/script.sh"
    log_error "Expected at: $core_template"
    exit 1
  fi

  # Verify VERSION file exists
  local version_file="$shared_dir/VERSION"
  if [ ! -f "$version_file" ]; then
    log_error "Critical v3.0 file missing: VERSION"
    log_error "Expected at: $version_file"
    exit 1
  fi

  log_success "✓ V3.0 structure validated (all critical files present)"

  # ------------------------------------------------------------------
  # 3. Install binary via symlink
  # ------------------------------------------------------------------

  # Binary installation paths
  local bin_dir="$HOME/.local/bin"
  local dr_source="$shared_dir/dr"
  local dr_target="$bin_dir/dr"

  # Create bin directory if it doesn't exist
  if [ ! -d "$bin_dir" ]; then
    mkdir -p "$bin_dir"
    log_info "Created directory: $bin_dir"
  fi

  # Check if we can write to bin directory
  if ! is_writable "$bin_dir" 2>/dev/null; then
    log_error "Cannot write to $bin_dir - installation failed"
    exit 1
  fi

  # Ensure source binary is executable
  if [[ ! -x "$dr_source" && ! -L "$dr_source" ]]; then
    chmod +x "$dr_source"
  fi

  # Remove old binary/symlink if exists
  if [ -e "$dr_target" ] || [ -L "$dr_target" ]; then
    log_info "Removing existing dr binary/symlink at $dr_target"
    rm -f "$dr_target"
  fi

  # Create symlink to binary in shared directory
  ln -sf "$dr_source" "$dr_target"
  log_success "Created symlink: $dr_target -> $dr_source"

  # Check if bin directory is in PATH
  if ! is_in_path "$bin_dir"; then
    log_warn "$bin_dir is not in your PATH"
  fi

  # ------------------------------------------------------------------
  # 4. Setup shell integration
  # ------------------------------------------------------------------

  local drrc_file="$HOME/.drrc"

  # Copy .drrc from core/home folder if it doesn't exist
  local drrc_source="$src_dir/core/home/.drrc"
  if [ ! -f "$drrc_file" ]; then
    if [ -f "$drrc_source" ]; then
      log_info "Copying .drrc from core/home/"
      cp "$drrc_source" "$drrc_file"
      log_success "Created $drrc_file"
    else
      log_error "Source file not found: $drrc_source"
      exit 1
    fi
  elif ! rc_has_integration "$drrc_file" .dr_config_loader; then
    # shellcheck disable=SC2016
    append_rc_line "$drrc_file" '[ -f "$HOME/.local/share/dotrun/.dr_config_loader" ] && . "$HOME/.local/share/dotrun/.dr_config_loader"'
  fi

  configure_shells "$shell_type"

  # ------------------------------------------------------------------
  # 5. Final status and instructions
  # ------------------------------------------------------------------

  echo
  log_success "DotRun installation completed!"
  echo
  printf "  📁 Tool files:       %s\n" "$shared_dir"
  printf "  📂 User content:     %s\n" "$config_dir"
  printf "  🔧 Binary location:  %s -> %s\n" "$dr_target" "$dr_source"
  printf "  🐚 Detected shell:   %s\n" "$shell_type"
  printf "  💻 Operating system: %s\n" "$os_type"
  echo

  log_info "Open a new terminal, or run this in the current shell:"
  if [[ "$shell_type" == fish ]]; then
    printf '  source ~/.local/share/dotrun/shell/fish/init.fish\n'
  else
    printf '  source ~/.drrc\n'
  fi
  echo

}

# ------------------------------------------------------------------
# Error handling and cleanup
# ------------------------------------------------------------------

cleanup() {
  local exit_code=$?
  if [ $exit_code -ne 0 ]; then
    log_error "Installation failed with exit code $exit_code"
  fi
  exit $exit_code
}

trap cleanup EXIT

# Run main function
main "$@"
