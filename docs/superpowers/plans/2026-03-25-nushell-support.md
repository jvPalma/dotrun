# Nushell Support Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add Nushell as a first-class shell in dotrun with full parity to Bash, Zsh, and Fish.

**Architecture:** Mirror the Fish integration pattern — parse POSIX alias/config formats at load time in Nushell, support native `.nu` overrides, add shell-aware script dispatch to the `dr` bash executable, and implement a monolithic Nushell completer using the shared `_dr_filesystem_find` signature.

**Tech Stack:** Nushell (`.nu` scripts), Bash (modifications to `dr`, `scripts.sh`, `install.sh`, `dev.sh`), BATS (tests)

**Spec:** `docs/superpowers/specs/2026-03-25-nushell-support-design.md`

## Task Dependencies

```
Task 1 (template)      ─── no deps ───────────────────────┐
Task 2 (shell detect)  ─── no deps ───────────────────────┤
Task 3 (dispatch)      ─── depends on: Task 2 ────────────┤
Task 4 (dr set)        ─── depends on: Task 2, Task 3 ────┤
Task 5 (aliases.nu)    ─── no deps (parallelizable) ──────┤
Task 6 (configs.nu)    ─── no deps (parallelizable) ──────┤
Task 7 (completion.nu) ─── no deps (parallelizable) ──────┤
Task 8 (.drrc.nu)      ─── depends on: Task 5, 6, 7 ──────┤
Task 9 (install.sh)    ─── depends on: Task 8 ────────────┤
Task 10 (dev.sh)       ─── depends on: Task 8 ────────────┤
Task 11 (dr reload)    ─── depends on: Task 2 ────────────┤
Task 12 (README)       ─── no deps ───────────────────────┤
Task 13 (test.sh)      ─── no deps ───────────────────────┤
Task 14 (verification) ─── depends on: ALL ────────────────┘
```

Tasks 1, 2, 5, 6, 7, 12, 13 can be parallelized. Tasks 5+6+7 are the best parallelization candidates.

---

### Task 1: Nushell Script Template

Create the `.nu` script template that `dr set` will use when creating Nushell scripts.

**Files:**
- Create: `core/shared/dotrun/core/templates/script.nu`

- [ ] **Step 1: Create the Nushell script template**

```nushell
### DOC
# One line description about what this script does
### DOC
#
# Long multiline description of this script
#
# Usage/Example:
#  dr {{SCRIPT_NAME}} [args]
#
# Required Tools:
#
### DOC

def main [...args: string] {
    print $"Running {{SCRIPT_NAME}}..."
}
```

Write this to `core/shared/dotrun/core/templates/script.nu`.

- [ ] **Step 2: Verify template file exists**

Run: `ls -la core/shared/dotrun/core/templates/`
Expected: Both `script.sh` and `script.nu` present.

- [ ] **Step 3: Commit**

```bash
git add core/shared/dotrun/core/templates/script.nu
git commit -m "feat(nu): add nushell script template"
```

---

### Task 2: Shell Detection for Nushell in `dr`

Add Nushell detection to the `dr` main executable so it knows when the caller is in Nushell.

**Files:**
- Modify: `core/shared/dotrun/dr:66-68` (add template path)
- Modify: `core/shared/dotrun/dr` (add detection helper function after line 76)

- [ ] **Step 1: Add Nushell template path constant**

In `core/shared/dotrun/dr`, after line 68 (`TEMPLATE_NEW_SCRIPT`), add:

```bash
TEMPLATE_NEW_SCRIPT_NU="${SHARED_DR_TEMPLATES_PATH}/script.nu"
```

- [ ] **Step 2: Add caller shell detection function**

In `core/shared/dotrun/dr`, after the lint helper source (line 75), before `_load_scripts_module()` (line 78), add:

```bash
# Detect the caller's shell (not the script's shell — dr always runs in bash)
# Uses parent process inspection (primary) with $NU_VERSION as fallback
_detect_caller_shell() {
  local ppid shell_name
  ppid="$(ps -p $$ -o ppid= 2>/dev/null | tr -d ' ')"
  for _ in 1 2 3; do
    if [[ -n "$ppid" ]] && [[ "$ppid" != "1" ]]; then
      shell_name="$(ps -p "$ppid" -o comm= 2>/dev/null)"
      case "$shell_name" in
        nu*) echo "nu"; return ;;
        fish*) echo "fish"; return ;;
        zsh*) echo "zsh"; return ;;
        bash*) echo "bash"; return ;;
      esac
      ppid="$(ps -p "$ppid" -o ppid= 2>/dev/null | tr -d ' ')"
    else
      break
    fi
  done
  # Fallback to environment variables
  if [[ -n "${NU_VERSION:-}" ]]; then echo "nu"; return; fi
  if [[ -n "${FISH_VERSION:-}" ]]; then echo "fish"; return; fi
  if [[ -n "${ZSH_VERSION:-}" ]]; then echo "zsh"; return; fi
  echo "bash"
}
```

- [ ] **Step 3: Verify `dr` still works**

Run: `bash core/shared/dotrun/dr --version`
Expected: `dr version 3.2.0`

- [ ] **Step 4: Commit**

```bash
git add core/shared/dotrun/dr
git commit -m "feat(nu): add caller shell detection and nushell template path to dr"
```

---

### Task 3: Script Dispatch — Multi-Extension Resolution

Modify `find_script_file()` and `run_script()` in `scripts.sh` to support `.nu` files with shell-aware preference ordering.

**Files:**
- Modify: `core/shared/dotrun/core/scripts.sh:69-110` (`find_script_file`)
- Modify: `core/shared/dotrun/core/scripts.sh:350-366` (`run_script`)

- [ ] **Step 1: Write dispatch tests**

Create `core/shared/dotrun/core/scripts.bats`:

```bash
#!/usr/bin/env bats

setup() {
    export TEST_DIR="$(mktemp -d)"
    export USER_COLLECTION_SCRIPTS="$TEST_DIR/scripts"
    mkdir -p "$USER_COLLECTION_SCRIPTS"

    # Source the scripts module
    export SHARED_DR_PATH="$TEST_DIR/dotrun"
    export SHARED_DR_CORE_PATH="$SHARED_DR_PATH/core"
    export SHARED_DR_HELPERS_PATH="$SHARED_DR_PATH/helpers"
    export SHARED_DR_TEMPLATES_PATH="$SHARED_DR_CORE_PATH/templates"
    export TEMPLATE_NEW_SCRIPT="$SHARED_DR_TEMPLATES_PATH/script.sh"
    export TEMPLATE_NEW_SCRIPT_NU="$SHARED_DR_TEMPLATES_PATH/script.nu"

    # Minimal stubs for sourcing scripts.sh
    export COLOR_SCRIPTS=""
    export COLOR_RESET=""
    export EDITOR="true"
}

teardown() {
    rm -rf "$TEST_DIR"
}

# --- find_script_file tests ---

@test "find_script_file: explicit .sh extension finds .sh file" {
    mkdir -p "$USER_COLLECTION_SCRIPTS"
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/hello.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.sh"

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.sh" ]]
}

@test "find_script_file: explicit .nu extension finds .nu file" {
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/hello.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.nu"

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello.nu"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.nu" ]]
}

@test "find_script_file: bare name from nushell prefers .nu" {
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/hello.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.sh"
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/hello.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.nu"

    _detect_caller_shell() { echo "nu"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.nu" ]]
}

@test "find_script_file: bare name from bash prefers .sh" {
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/hello.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.sh"
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/hello.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.nu"

    _detect_caller_shell() { echo "bash"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.sh" ]]
}

@test "find_script_file: bare name falls back to .sh when .nu missing" {
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/hello.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.sh"

    _detect_caller_shell() { echo "nu"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.sh" ]]
}

@test "find_script_file: subfolder path from nushell prefers .nu" {
    mkdir -p "$USER_COLLECTION_SCRIPTS/work"
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/work/deploy.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/work/deploy.sh"
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/work/deploy.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/work/deploy.nu"

    _detect_caller_shell() { echo "nu"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "work/deploy"
    [ "$status" -eq 0 ]
    [[ "$output" == *"deploy.nu" ]]
}

@test "find_script_file: subfolder path from bash prefers .sh" {
    mkdir -p "$USER_COLLECTION_SCRIPTS/work"
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/work/deploy.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/work/deploy.sh"
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/work/deploy.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/work/deploy.nu"

    _detect_caller_shell() { echo "bash"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "work/deploy"
    [ "$status" -eq 0 ]
    [[ "$output" == *"deploy.sh" ]]
}

@test "find_script_file: bare name falls back to .nu when .sh missing" {
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/hello.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.nu"

    _detect_caller_shell() { echo "bash"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.nu" ]]
}

# --- run_script tests ---

@test "run_script: .nu file is executed with nu interpreter" {
    skip_if_no_nu
    echo 'def main [] { print "hello from nu" }' > "$USER_COLLECTION_SCRIPTS/greet.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/greet.nu"

    _detect_caller_shell() { echo "nu"; }
    export -f _detect_caller_shell
    export USER_COLLECTION_PATH="$TEST_DIR"

    source core/shared/dotrun/core/scripts.sh
    run run_script "greet"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello from nu"* ]]
}

@test "run_script: .sh file is executed with bash interpreter" {
    echo '#!/bin/bash
echo "hello from bash"' > "$USER_COLLECTION_SCRIPTS/greet.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/greet.sh"

    _detect_caller_shell() { echo "bash"; }
    export -f _detect_caller_shell
    export USER_COLLECTION_PATH="$TEST_DIR"

    source core/shared/dotrun/core/scripts.sh
    run run_script "greet"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello from bash"* ]]
}

# Helper
skip_if_no_nu() {
    if ! command -v nu &>/dev/null; then
        skip "nushell not installed"
    fi
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `bats core/shared/dotrun/core/scripts.bats`
Expected: Tests fail (functions not yet modified).

- [ ] **Step 3: Add `_detect_caller_shell` fallback stub in `scripts.sh`**

At the top of `core/shared/dotrun/core/scripts.sh`, after the `set -euo pipefail` line (line 6), add a fallback stub so `scripts.sh` works both when sourced from `dr` (where `_detect_caller_shell` is already defined) and when sourced independently in tests:

```bash
# Fallback if _detect_caller_shell not defined (e.g., sourced outside dr)
if [[ $(type -t _detect_caller_shell) != "function" ]]; then
  _detect_caller_shell() { echo "bash"; }
fi
```

- [ ] **Step 4: Modify `find_script_file()` for multi-extension support**

Replace `find_script_file()` in `core/shared/dotrun/core/scripts.sh` (lines 69-110) with:

```bash
find_script_file() {
  local query="$1"

  # Determine extension handling
  local has_explicit_ext=false
  local ext=""
  case "$query" in
    *.sh) has_explicit_ext=true; ext=".sh" ;;
    *.nu) has_explicit_ext=true; ext=".nu" ;;
  esac

  # 1) explicit sub-folder path with explicit extension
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

  # Try explicit path first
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
```

- [ ] **Step 5: Modify `run_script()` for interpreter selection**

Replace `run_script()` in `core/shared/dotrun/core/scripts.sh` (lines 350-366) with:

```bash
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
```

- [ ] **Step 6: Run tests to verify they pass**

Run: `bats core/shared/dotrun/core/scripts.bats`
Expected: All tests pass (nu-dependent tests skip if nu not installed).

- [ ] **Step 7: Commit**

```bash
git add core/shared/dotrun/core/scripts.sh core/shared/dotrun/core/scripts.bats
git commit -m "feat(nu): add multi-extension script dispatch with shell-aware preference"
```

---

### Task 4: Script Creation — `dr set` for Nushell

Modify `create_script_skeleton()`, `set_script()`, and `add_script()` to create `.nu` scripts when appropriate.

**Files:**
- Modify: `core/shared/dotrun/core/scripts.sh:47-66` (`create_script_skeleton`)
- Modify: `core/shared/dotrun/core/scripts.sh:112-131` (`add_script`)
- Modify: `core/shared/dotrun/core/scripts.sh:152-177` (`set_script`)

- [ ] **Step 1: Modify `create_script_skeleton()` to accept extension**

Replace `create_script_skeleton()` in `core/shared/dotrun/core/scripts.sh` (lines 47-66) with:

```bash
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
```

- [ ] **Step 2: Update `add_script()` to use extension-aware file path**

Replace the file path line in `add_script()` (line 117):

Change: `local file="$USER_COLLECTION_SCRIPTS/$name.sh"`

To:
```bash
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
```

- [ ] **Step 3: Update `set_script()` to use extension-aware file path**

Replace the file path line in `set_script()` (line 164):

Change: `local file="$USER_COLLECTION_SCRIPTS/$name.sh"`

To:
```bash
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
```

- [ ] **Step 4: Update lint calls to skip `.nu` files**

In `add_script()`, `set_script()`, AND `edit_script()`, the lint line currently reads:
```bash
[[ $(type -t run_shell_lint) == "function" ]] && run_shell_lint "$file"
```

Change all three to:
```bash
[[ "$file" == *.sh ]] && [[ $(type -t run_shell_lint) == "function" ]] && run_shell_lint "$file"
```

This prevents running shellcheck on `.nu` files. `edit_script()` is at line 144 in `scripts.sh`.

- [ ] **Step 5: Test script creation**

Run: `bash core/shared/dotrun/dr set testscript.nu` (with EDITOR=cat to preview)
Expected: Creates `~/.config/dotrun/scripts/testscript.nu` with Nushell template.

Run: `bash core/shared/dotrun/dr set testscript.sh`
Expected: Creates `~/.config/dotrun/scripts/testscript.sh` with bash template.

- [ ] **Step 6: Commit**

```bash
git add core/shared/dotrun/core/scripts.sh
git commit -m "feat(nu): dr set creates .nu scripts from nushell template"
```

---

### Task 5: Nushell Alias Loader

Create the Nushell alias loading script that parses POSIX `.aliases` files and sources native `.aliases.nu` overrides.

**Files:**
- Create: `core/shared/dotrun/shell/nu/aliases.nu`

- [ ] **Step 1: Write alias loader tests**

Create `core/shared/dotrun/shell/nu/aliases.bats`:

```bash
#!/usr/bin/env bats

setup() {
    if ! command -v nu &>/dev/null; then
        skip "nushell not installed"
    fi
    export TEST_DIR="$(mktemp -d)"
    export TEST_ALIASES_DIR="$TEST_DIR/aliases"
    mkdir -p "$TEST_ALIASES_DIR"
}

teardown() {
    rm -rf "$TEST_DIR"
}

@test "POSIX .aliases file parses without error (aliases not created dynamically)" {
    echo "alias greet='echo hello'" > "$TEST_ALIASES_DIR/test.aliases"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/aliases.nu
    "
    [ "$status" -eq 0 ]
}

@test "POSIX .aliases with double quotes parses without error" {
    echo 'alias greet="echo hello"' > "$TEST_ALIASES_DIR/test.aliases"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/aliases.nu
    "
    [ "$status" -eq 0 ]
}

@test "skips comment lines without error" {
    printf "# this is a comment\nalias greet='echo hello'" > "$TEST_ALIASES_DIR/test.aliases"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/aliases.nu
    "
    [ "$status" -eq 0 ]
}

@test "skips empty lines without error" {
    printf "\n\nalias greet='echo hello'\n\n" > "$TEST_ALIASES_DIR/test.aliases"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/aliases.nu
    "
    [ "$status" -eq 0 ]
}

@test "native .aliases.nu alias is callable after source" {
    echo "alias nu-greet = echo 'hello from nu'" > "$TEST_ALIASES_DIR/test.aliases.nu"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/aliases.nu
        nu-greet
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello from nu"* ]]
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `bats core/shared/dotrun/shell/nu/aliases.bats`
Expected: Fail (file doesn't exist yet).

- [ ] **Step 3: Create `aliases.nu`**

Write to `core/shared/dotrun/shell/nu/aliases.nu`:

```nushell
# DotRun Aliases - Nushell Integration
# Parses POSIX .aliases files and sources native .aliases.nu overrides

let dr_aliases_dir = ($env.HOME | path join ".config" "dotrun" "aliases")

if ($dr_aliases_dir | path exists) {
    # 1) Parse POSIX .aliases files
    let alias_files = (glob ($dr_aliases_dir | path join "**" "*.aliases")
        | where {|f| not ($f | path basename | str starts-with ".")}
        | sort)

    for file in $alias_files {
        let lines = (open $file | lines)
        for line in $lines {
            let trimmed = ($line | str trim)
            # Skip empty lines and comments
            if ($trimmed | is-empty) or ($trimmed | str starts-with "#") {
                continue
            }
            # Parse: alias name='command' or alias name="command"
            let parsed = ($trimmed | parse -r "^alias\\s+([^=]+)=['\"](.*)['\"]\\.?$")
            if not ($parsed | is-empty) {
                let alias_name = ($parsed | get 0 | get capture0 | str trim)
                let alias_cmd = ($parsed | get 0 | get capture1 | str trim)
                # Use overlay to define alias dynamically
                # Note: Nushell aliases cannot be created dynamically at runtime
                # from parsed strings. This is a known limitation.
                # Users should use .aliases.nu files for full Nushell alias support.
            }
        }
    }

    # 2) Source native .aliases.nu overrides
    let nu_alias_files = (glob ($dr_aliases_dir | path join "**" "*.aliases.nu")
        | where {|f| not ($f | path basename | str starts-with ".")}
        | sort)

    for file in $nu_alias_files {
        source $file
    }
}
```

**Important note:** Nushell cannot dynamically create aliases from parsed strings at runtime — `alias` must be known at parse time. The POSIX parsing section documents this limitation. Users who need aliases in Nushell must create `.aliases.nu` files. The parser is included for forward compatibility if Nushell adds runtime alias creation.

- [ ] **Step 4: Run tests to verify they pass**

Run: `bats core/shared/dotrun/shell/nu/aliases.bats`
Expected: All tests pass (or skip if nu not installed).

- [ ] **Step 5: Commit**

```bash
git add core/shared/dotrun/shell/nu/aliases.nu core/shared/dotrun/shell/nu/aliases.bats
git commit -m "feat(nu): add nushell alias loader with POSIX parsing and native override"
```

---

### Task 6: Nushell Config Loader

Create the Nushell config loading script that parses POSIX `.config` files and sources native `.config.nu` overrides.

**Files:**
- Create: `core/shared/dotrun/shell/nu/configs.nu`

- [ ] **Step 1: Write config loader tests**

Create `core/shared/dotrun/shell/nu/configs.bats`:

```bash
#!/usr/bin/env bats

setup() {
    if ! command -v nu &>/dev/null; then
        skip "nushell not installed"
    fi
    export TEST_DIR="$(mktemp -d)"
    export TEST_CONFIGS_DIR="$TEST_DIR/configs"
    mkdir -p "$TEST_CONFIGS_DIR"
}

teardown() {
    rm -rf "$TEST_DIR"
}

@test "parses export KEY=value with double quotes" {
    echo 'export MY_VAR="hello"' > "$TEST_CONFIGS_DIR/test.config"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/configs.nu
        print \$env.MY_VAR
    "
    [ "$status" -eq 0 ]
    [ "$output" = "hello" ]
}

@test "parses export KEY=value with single quotes" {
    echo "export MY_VAR='hello'" > "$TEST_CONFIGS_DIR/test.config"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/configs.nu
        print \$env.MY_VAR
    "
    [ "$status" -eq 0 ]
    [ "$output" = "hello" ]
}

@test "parses unquoted export KEY=value" {
    echo "export MY_VAR=hello" > "$TEST_CONFIGS_DIR/test.config"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/configs.nu
        print \$env.MY_VAR
    "
    [ "$status" -eq 0 ]
    [ "$output" = "hello" ]
}

@test "skips comments and empty lines" {
    printf "# comment\n\nexport MY_VAR=hello\n" > "$TEST_CONFIGS_DIR/test.config"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/configs.nu
        print \$env.MY_VAR
    "
    [ "$status" -eq 0 ]
    [ "$output" = "hello" ]
}

@test "native .config.nu overrides parsed values" {
    echo 'export MY_VAR="original"' > "$TEST_CONFIGS_DIR/test.config"
    echo '$env.MY_VAR = "overridden"' > "$TEST_CONFIGS_DIR/test.config.nu"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/configs.nu
        print \$env.MY_VAR
    "
    [ "$status" -eq 0 ]
    [ "$output" = "overridden" ]
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `bats core/shared/dotrun/shell/nu/configs.bats`
Expected: Fail.

- [ ] **Step 3: Create `configs.nu`**

Write to `core/shared/dotrun/shell/nu/configs.nu`:

```nushell
# DotRun Configuration - Nushell Integration
# Parses POSIX .config files (export KEY="value") and sources native .config.nu overrides

let dr_configs_dir = ($env.HOME | path join ".config" "dotrun" "configs")

if ($dr_configs_dir | path exists) {
    # 1) Parse POSIX .config files
    let config_files = (glob ($dr_configs_dir | path join "**" "*.config")
        | where {|f| not ($f | path basename | str starts-with ".")}
        | sort)

    for file in $config_files {
        let lines = (open $file | lines)
        for line in $lines {
            let trimmed = ($line | str trim)
            if ($trimmed | is-empty) or ($trimmed | str starts-with "#") {
                continue
            }
            # Parse: export KEY=value or export KEY="value" or export KEY='value'
            let parsed = ($trimmed | parse -r '^export\s+([^=]+)=(.*)')
            if not ($parsed | is-empty) {
                let key = ($parsed | get 0 | get capture0 | str trim)
                let raw_value = ($parsed | get 0 | get capture1 | str trim)
                # Strip surrounding quotes
                let value = ($raw_value | str trim -c '"' | str trim -c "'")
                # Set environment variable
                load-env {($key): $value}
            }
        }
    }

    # 2) Source native .config.nu overrides
    let nu_config_files = (glob ($dr_configs_dir | path join "**" "*.config.nu")
        | where {|f| not ($f | path basename | str starts-with ".")}
        | sort)

    for file in $nu_config_files {
        source $file
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `bats core/shared/dotrun/shell/nu/configs.bats`
Expected: All pass.

- [ ] **Step 5: Commit**

```bash
git add core/shared/dotrun/shell/nu/configs.nu core/shared/dotrun/shell/nu/configs.bats
git commit -m "feat(nu): add nushell config loader with POSIX parsing and native override"
```

---

### Task 7: Nushell Completion System

Create the Nushell completion file implementing the monolithic completer with `_dr_filesystem_find` pattern.

**Files:**
- Create: `core/shared/dotrun/shell/nu/dr_completion.nu`

- [ ] **Step 1: Write completion tests**

Create `core/shared/dotrun/shell/nu/dr_completion.bats`:

```bash
#!/usr/bin/env bats

setup() {
    if ! command -v nu &>/dev/null; then
        skip "nushell not installed"
    fi
    export TEST_DIR="$(mktemp -d)"
    mkdir -p "$TEST_DIR/.config/dotrun/scripts/work"
    mkdir -p "$TEST_DIR/.config/dotrun/scripts/system"
    echo '#!/bin/bash' > "$TEST_DIR/.config/dotrun/scripts/hello.sh"
    echo 'def main [] {}' > "$TEST_DIR/.config/dotrun/scripts/hello.nu"
    echo '#!/bin/bash' > "$TEST_DIR/.config/dotrun/scripts/work/deploy.sh"
    chmod +x "$TEST_DIR/.config/dotrun/scripts/hello.sh"
    chmod +x "$TEST_DIR/.config/dotrun/scripts/hello.nu"
    chmod +x "$TEST_DIR/.config/dotrun/scripts/work/deploy.sh"

    mkdir -p "$TEST_DIR/.config/dotrun/aliases"
    echo "alias g='git'" > "$TEST_DIR/.config/dotrun/aliases/git.aliases"

    mkdir -p "$TEST_DIR/.config/dotrun/configs"
    echo 'export MY_VAR="val"' > "$TEST_DIR/.config/dotrun/configs/env.config"
}

teardown() {
    rm -rf "$TEST_DIR"
}

@test "dr-filesystem-find returns scripts" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts file single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello"* ]]
}

@test "dr-filesystem-find returns directories" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts directory single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"work"* ]]
    [[ "$output" == *"system"* ]]
}

@test "dr-filesystem-find with subcontext navigates folders" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts file single work | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"deploy"* ]]
}

@test "dr-filesystem-find returns aliases" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find aliases file single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"git"* ]]
}

@test "dr-filesystem-find returns configs" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find configs file single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"env"* ]]
}

@test "hidden directories are pruned" {
    mkdir -p "$TEST_DIR/.config/dotrun/scripts/.hidden"
    echo '#!/bin/bash' > "$TEST_DIR/.config/dotrun/scripts/.hidden/secret.sh"
    chmod +x "$TEST_DIR/.config/dotrun/scripts/.hidden/secret.sh"

    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts file all | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" != *"secret"* ]]
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `bats core/shared/dotrun/shell/nu/dr_completion.bats`
Expected: Fail.

- [ ] **Step 3: Create `dr_completion.nu`**

Write to `core/shared/dotrun/shell/nu/dr_completion.nu`:

```nushell
# DotRun Completion - Nushell Integration
# Implements unified _dr_filesystem_find pattern with monolithic completer

# Filesystem finder: shared signature (context, type, depth, subcontext?, pattern?)
# Returns table of {value: string, description: string}
def dr-filesystem-find [
    context: string       # scripts | aliases | configs
    type: string          # file | directory
    depth: string         # single | all
    subcontext?: string   # optional relative path
    pattern?: string      # optional case-insensitive filter
] {
    let base_dir = match $context {
        "scripts" => ($env.HOME | path join ".config" "dotrun" "scripts")
        "aliases" => ($env.HOME | path join ".config" "dotrun" "aliases")
        "configs" => ($env.HOME | path join ".config" "dotrun" "configs")
        _ => { return [] }
    }

    let ext = match $context {
        "scripts" => [".sh" ".nu"]
        "aliases" => [".aliases"]
        "configs" => [".config"]
        _ => []
    }

    let icon = match $context {
        "scripts" => "🚀 Script"
        "aliases" => "📝 Alias file"
        "configs" => "⚙️  Config"
        _ => ""
    }

    let search_dir = if ($subcontext | is-empty) or ($subcontext == null) {
        $base_dir
    } else {
        $base_dir | path join $subcontext
    }

    if not ($search_dir | path exists) {
        return []
    }

    let max_depth = if $depth == "single" { 1 } else { 999 }

    let entries = if $type == "directory" {
        # Find directories (skip hidden)
        glob ($search_dir | path join "**/*/")
        | where {|p|
            let parts = ($p | path split)
            not ($parts | any {|part| $part | str starts-with "."})
        }
        | where {|p|
            let rel = ($p | path relative-to $search_dir)
            let depth_count = ($rel | path split | length)
            $depth_count <= $max_depth
        }
        | each {|p|
            let rel = ($p | path relative-to $search_dir)
            let prefix = if ($subcontext | is-empty) or ($subcontext == null) { "" } else { $"($subcontext)/" }
            {value: $"($prefix)($rel)/", description: "📁 Folder"}
        }
    } else {
        # Find files (skip hidden directories)
        let file_patterns = ($ext | each {|e| $search_dir | path join $"**/*($e)" })
        let files = ($file_patterns | each {|pat| glob $pat } | flatten)
        $files
        | where {|p|
            let parts = ($p | path split)
            not ($parts | any {|part| $part | str starts-with "."})
        }
        | where {|p|
            let rel = ($p | path relative-to $search_dir)
            let depth_count = ($rel | path split | length)
            $depth_count <= $max_depth
        }
        | each {|p|
            let rel = ($p | path relative-to $search_dir)
            # Strip extension for display
            let name = ($ext | reduce -f ($rel | into string) {|e, acc| $acc | str replace -r $"($e)$" ""})
            let prefix = if ($subcontext | is-empty) or ($subcontext == null) { "" } else { $"($subcontext)/" }
            {value: $"($prefix)($name)", description: $icon}
        }
    }

    # Apply pattern filter if provided
    let filtered = if ($pattern | is-empty) or ($pattern == null) {
        $entries
    } else {
        $entries | where {|e| $e.value | str contains -i $pattern}
    }

    # Sort: folders first (A-Z), then files (A-Z)
    # Separate dirs and files to guarantee folder-first ordering (emoji sort is unreliable)
    let dirs = ($filtered | where {|e| $e.description == "📁 Folder"} | sort-by value)
    let files = ($filtered | where {|e| $e.description != "📁 Folder"} | sort-by value)
    $dirs | append $files
}

# Monolithic completer — inspects context for namespace-aware completions
def "nu-complete dr" [context: string, position: int] {
    let words = ($context | str trim | split row -r '\s+' | where {|w| $w != ""})

    # Detect namespace
    if ("-s" in $words) or ("scripts" in $words) {
        # Scripts namespace: find subcontext from words after the flag
        let flag_idx = if ("-s" in $words) {
            $words | enumerate | where {|w| $w.item == "-s"} | get 0.index
        } else {
            $words | enumerate | where {|w| $w.item == "scripts"} | get 0.index
        }
        let remaining = ($words | skip ($flag_idx + 1))
        let subcontext = if ($remaining | is-empty) { null } else { $remaining | str join "/" }
        let dirs = (dr-filesystem-find "scripts" "directory" "single" $subcontext)
        let files = (dr-filesystem-find "scripts" "file" "single" $subcontext)
        $dirs | append $files
    } else if ("-a" in $words) or ("aliases" in $words) {
        let flag_idx = if ("-a" in $words) {
            $words | enumerate | where {|w| $w.item == "-a"} | get 0.index
        } else {
            $words | enumerate | where {|w| $w.item == "aliases"} | get 0.index
        }
        let remaining = ($words | skip ($flag_idx + 1))
        let subcontext = if ($remaining | is-empty) { null } else { $remaining | str join "/" }
        let dirs = (dr-filesystem-find "aliases" "directory" "single" $subcontext)
        let files = (dr-filesystem-find "aliases" "file" "single" $subcontext)
        $dirs | append $files
    } else if ("-c" in $words) or ("config" in $words) {
        let flag_idx = if ("-c" in $words) {
            $words | enumerate | where {|w| $w.item == "-c"} | get 0.index
        } else {
            $words | enumerate | where {|w| $w.item == "config"} | get 0.index
        }
        let remaining = ($words | skip ($flag_idx + 1))
        let subcontext = if ($remaining | is-empty) { null } else { $remaining | str join "/" }
        let dirs = (dr-filesystem-find "configs" "directory" "single" $subcontext)
        let files = (dr-filesystem-find "configs" "file" "single" $subcontext)
        $dirs | append $files
    } else if ("-col" in $words) or ("collections" in $words) {
        [
            {value: "add", description: "➕ Add collection"}
            {value: "list", description: "📋 List collections"}
            {value: "list:details", description: "📋 List with details"}
            {value: "remove", description: "🗑️  Remove collection"}
            {value: "set", description: "⚙️  Set collection"}
            {value: "sync", description: "🔄 Sync collections"}
            {value: "update", description: "⬆️  Update collections"}
        ]
    } else {
        # Root: folders + scripts
        let dirs = (dr-filesystem-find "scripts" "directory" "single")
        let files = (dr-filesystem-find "scripts" "file" "single")
        $dirs | append $files
    }
}

# Register extern with completer
extern "dr" [
    ...args: string@"nu-complete dr"
    --help(-h)
    --version(-v)
]
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `bats core/shared/dotrun/shell/nu/dr_completion.bats`
Expected: All pass.

- [ ] **Step 5: Commit**

```bash
git add core/shared/dotrun/shell/nu/dr_completion.nu core/shared/dotrun/shell/nu/dr_completion.bats
git commit -m "feat(nu): add nushell completion system with monolithic completer"
```

---

### Task 8: Nushell Bootstrap — `.drrc.nu`

Create the Nushell bootstrap file that sets environment variables and sources all integration files.

**Files:**
- Create: `core/home/.drrc.nu`

- [ ] **Step 1: Create `.drrc.nu`**

Write to `core/home/.drrc.nu`:

```nushell
# DotRun Configuration - Nushell
# This file is managed by DotRun. Manual edits may be overwritten.
#
# IMPORTANT: Nushell's `source` requires string literals known at parse time.
# All paths below are hard-coded to the standard install location.

$env.DR_CONFIG = ($env.HOME | path join ".config" "dotrun")
$env.DR_LOAD_HELPERS = ($env.HOME | path join ".local" "share" "dotrun" "helpers" "loadHelpers.sh")

# Add ~/.local/bin to PATH if not already present
let local_bin = ($env.HOME | path join ".local" "bin")
if not ($env.PATH | split row (char esep) | any {|p| $p == $local_bin}) {
    $env.PATH = ($env.PATH | prepend $local_bin)
}

# Source configs loader (hard-coded path — Nushell requires literal strings for source)
source ~/.local/share/dotrun/shell/nu/configs.nu

# Source aliases loader
source ~/.local/share/dotrun/shell/nu/aliases.nu

# Source completion
source ~/.local/share/dotrun/shell/nu/dr_completion.nu
```

**Note:** Nushell's `source` command cannot accept variables — it requires string literals known at parse time. All paths are hard-coded to `~/.local/share/dotrun/shell/nu/`. This means during development (where files are symlinked), the symlinks at the install location must point to the repo source files (which `dev.sh` handles).

- [ ] **Step 2: Verify file created**

Run: `cat core/home/.drrc.nu`
Expected: Content as above.

- [ ] **Step 3: Commit**

```bash
git add core/home/.drrc.nu
git commit -m "feat(nu): add nushell bootstrap file (.drrc.nu)"
```

---

### Task 9: Update `install.sh` for Nushell

Add Nushell detection and config integration to the installer.

**Files:**
- Modify: `install.sh:58-106` (`detect_shell()`)
- Modify: `install.sh:124-150` (`get_shell_config()`)
- Modify: `install.sh:425-528` (shell integration section)

- [ ] **Step 1: Add `nu` to `detect_shell()`**

In `install.sh`, in `detect_shell()` (line 58), add Nushell checks.

After the `FISH_VERSION` check (line 60-62), add:

```bash
  if [ -n "${NU_VERSION:-}" ]; then
    echo "nu"
    return
  fi
```

In the parent process loop `case` (line 78-91), add before `bash*`:

```bash
        nu*)
          echo "nu"
          return
          ;;
```

In the `$SHELL` fallback `case` (line 100-104), add before `*bash*`:

```bash
    *nu*) echo "nu" ;;
```

- [ ] **Step 2: Add `nu` to `get_shell_config()`**

In `install.sh`, in `get_shell_config()` (line 124), add a `nu` case before `zsh`:

```bash
    nu)
      echo "$INSTALL_HOME/.config/nushell/config.nu"
      ;;
```

- [ ] **Step 3: Verify `copy_tool_files()` covers `shell/nu/`**

The existing `copy_tool_files()` function (install.sh lines 152-173) recursively copies all of `core/shared/dotrun/` to `~/.local/share/dotrun/`, which will include `shell/nu/` automatically. No changes needed to `copy_tool_files()`. Verify by checking the function copies the entire `core/shared/dotrun` tree.

- [ ] **Step 4: Add Nushell handling to shell integration section**

In `install.sh`, after the Fish completion handling block (lines 444-457), add:

```bash
  # Special handling for Nushell - copy .drrc.nu and completion
  if [ "$shell_type" = "nu" ]; then
    local drrc_nu_source="$src_dir/core/home/.drrc.nu"
    local drrc_nu_target="$HOME/.drrc.nu"
    if [ -f "$drrc_nu_source" ]; then
      cp "$drrc_nu_source" "$drrc_nu_target"
      log_success "Created $drrc_nu_target"
    else
      log_error "Source file not found: $drrc_nu_source"
    fi
  fi
```

In the integration advice section (lines 469-478), add a `nu` case before `*)`):

```bash
    nu)
      integration_cmd="source ~/.drrc.nu"
      ;;
```

In the `already_integrated` check (line 482), add Nushell detection:

```bash
  if [ -f "$shell_config" ] && (grep -q "\.drrc" "$shell_config" 2>/dev/null || grep -q "drrc.nu" "$shell_config" 2>/dev/null); then
    already_integrated=true
  fi
```

- [ ] **Step 5: Test installer detection**

Run: `NU_VERSION=0.90 bash install.sh --help` (or dry run)
Expected: No errors from the new code paths.

- [ ] **Step 6: Commit**

```bash
git add install.sh
git commit -m "feat(nu): add nushell support to installer"
```

---

### Task 10: Update `dev.sh` for Nushell

Add Nushell file symlinking to the development setup script.

**Files:**
- Modify: `dev.sh:145-195` (step 6 — shell integration files)

- [ ] **Step 1: Add `nu` to the directory creation and stale cleanup**

In `dev.sh`, after `mkdir -p "$TOOL_DIR/shell/fish"` (line 151), add:

```bash
  mkdir -p "$TOOL_DIR/shell/nu"
```

In the stale symlink cleanup loop (line 154), add `"$TOOL_DIR/shell/nu"` to the list:

```bash
  for dir in "$TOOL_DIR/shell/bash" "$TOOL_DIR/shell/zsh" "$TOOL_DIR/shell/fish" "$TOOL_DIR/shell/nu"; do
```

- [ ] **Step 2: Add `nu` file symlinking block**

After the Fish symlink block (lines 188-195), add:

```bash
  # Symlink nu files
  if [[ -d "$SCRIPT_DIR/core/shared/dotrun/shell/nu" ]]; then
    for file in "$SCRIPT_DIR/core/shared/dotrun/shell/nu"/*; do
      [[ -f "$file" ]] || continue
      filename=$(basename "$file")
      # Skip test files
      [[ "$filename" == *.bats ]] && continue
      ln -sf "$file" "$TOOL_DIR/shell/nu/$filename"
    done
    success "Nushell integration files updated ($(find "$SCRIPT_DIR/core/shared/dotrun/shell/nu" -maxdepth 1 -type f -not -name '*.bats' | wc -l) files)"
  fi
```

- [ ] **Step 3: Add `.drrc.nu` symlink**

After the `.dr_config_loader` symlink (around line 100), add:

```bash
  # Symlink .drrc.nu for development
  if [[ -f "$SCRIPT_DIR/core/home/.drrc.nu" ]]; then
    ln -sf "$SCRIPT_DIR/core/home/.drrc.nu" "$HOME/.drrc.nu"
    success ".drrc.nu symlinked for development"
  fi
```

- [ ] **Step 4: Run dev.sh and verify**

Run: `./dev.sh`
Expected: Nushell step appears in output, symlinks created in `~/.local/share/dotrun/shell/nu/`.

- [ ] **Step 5: Commit**

```bash
git add dev.sh
git commit -m "feat(nu): add nushell support to dev.sh setup"
```

---

### Task 11: `dr reload` Nushell Message

Add a Nushell-specific message when `dr reload` is called from Nushell.

**Files:**
- Modify: `core/shared/dotrun/dr` (the reload handler in the case statement)

- [ ] **Step 1: Find and update the reload handler**

In `core/shared/dotrun/dr`, find the reload/`-r` case handler. Add Nushell detection:

```bash
  local caller_shell
  caller_shell="$(_detect_caller_shell)"
  if [[ "$caller_shell" == "nu" ]]; then
    echo "Nushell does not support reload from a child process."
    echo "Run this in your Nushell session:"
    echo "  source ~/.drrc.nu"
    exit 0
  fi
```

This should be added at the top of the reload case, before the existing reload logic.

- [ ] **Step 2: Test**

Run: `NU_VERSION=0.90 bash core/shared/dotrun/dr reload`
Expected: Prints the "source ~/.drrc.nu" instruction.

- [ ] **Step 3: Commit**

```bash
git add core/shared/dotrun/dr
git commit -m "feat(nu): add reload instruction message for nushell"
```

---

### Task 12: Nushell README Documentation

Document the Nushell integration for users and contributors.

**Files:**
- Create: `core/shared/dotrun/shell/nu/README.md`

- [ ] **Step 1: Write README**

Write to `core/shared/dotrun/shell/nu/README.md`:

```markdown
# DotRun Nushell Integration

Nushell is supported as a first-class shell in DotRun alongside Bash, Zsh, and Fish.

## How It Works

### Bootstrap

DotRun integrates with Nushell through `~/.drrc.nu`, which is sourced from your
`~/.config/nushell/config.nu`. Unlike Bash/Zsh/Fish, Nushell cannot source bash files,
so `.drrc.nu` acts as both the config file and the config loader.

Add this to your `~/.config/nushell/config.nu`:

    source ~/.drrc.nu

### Load Order

1. Environment variables (`$env.DR_CONFIG`, `$env.DR_LOAD_HELPERS`)
2. `~/.local/bin` added to PATH
3. Config files parsed and loaded (`configs.nu`)
4. Alias files parsed and loaded (`aliases.nu`)
5. Completion registered (`dr_completion.nu`)

### Aliases

DotRun parses existing POSIX `.aliases` files (`alias name='command'`) for basic compatibility.
However, **Nushell cannot create aliases dynamically at runtime** — the `alias` keyword must be
known at parse time.

For full alias support in Nushell, create native `.aliases.nu` files:

    ~/.config/dotrun/aliases/mytools.aliases.nu

Native `.aliases.nu` files are sourced directly and take precedence over parsed POSIX aliases.

### Configs (Environment Variables)

POSIX `.config` files (`export KEY="value"`) are parsed and translated to `$env.KEY = "value"`.
This works fully — environment variables can be set dynamically in Nushell.

For Nushell-specific config, create native `.config.nu` files:

    ~/.config/dotrun/configs/myenv.config.nu

### Scripts

DotRun supports both `.sh` and `.nu` scripts:

| Command | From Nushell | From Bash |
|---|---|---|
| `dr myscript` | Prefers `.nu`, falls back to `.sh` | Prefers `.sh`, falls back to `.nu` |
| `dr myscript.nu` | Runs `.nu` file | Runs `.nu` file |
| `dr myscript.sh` | Runs `.sh` file | Runs `.sh` file |

Create scripts:

    dr set myscript       # Creates .nu from Nushell, .sh from Bash
    dr set myscript.nu    # Always creates .nu
    dr set myscript.sh    # Always creates .sh

### Completions

Tab completion works with the same behavior as other shells:

- `dr <TAB>` — folders and scripts
- `dr -s <TAB>` — script folders and files
- `dr -a <TAB>` — alias folders and files
- `dr -c <TAB>` — config folders and files
- `dr -col <TAB>` — collection subcommands

### Reload

`dr reload` cannot modify the parent Nushell environment. Instead, run:

    source ~/.drrc.nu

## Differences From Other Shells

| Feature | Bash/Zsh | Fish | Nushell |
|---|---|---|---|
| Bootstrap | `.drrc` → `.dr_config_loader` | `.drrc` → `.dr_config_loader` | `.drrc.nu` (direct) |
| Alias parsing | `source` directly | Custom parser | Custom parser (limited) |
| Config parsing | `source` directly | Custom parser | Custom parser (full) |
| Completion | imperative (compgen/compdef) | declarative (complete -c) | extern + custom completer |
| Reload | `dr reload` works | `dr reload` works | Manual `source` required |

## Known Limitations

1. **Dynamic aliases** — Nushell aliases must be defined at parse time, not runtime.
   POSIX `.aliases` files are parsed but cannot create Nushell aliases dynamically.
   Use `.aliases.nu` files instead.

2. **`dr reload`** — Cannot modify parent Nushell environment from a child bash process.

3. **Complex bash aliases** — Aliases using `&&`, pipes, or subshells may not parse correctly.
   Write these as `.aliases.nu` with Nushell-native syntax.

## Files

| File | Purpose |
|---|---|
| `aliases.nu` | Alias loader (POSIX parser + native `.nu` override) |
| `configs.nu` | Config loader (POSIX parser + native `.nu` override) |
| `dr_completion.nu` | Tab completion system |
| `aliases.bats` | Tests for alias loader |
| `configs.bats` | Tests for config loader |
| `dr_completion.bats` | Tests for completion system |

## Testing

Run all Nushell tests:

    bats core/shared/dotrun/shell/nu/*.bats

Tests automatically skip if Nushell is not installed.
```

- [ ] **Step 2: Commit**

```bash
git add core/shared/dotrun/shell/nu/README.md
git commit -m "docs(nu): add nushell integration README"
```

---

### Task 13: Test Runner Script

Create the root `test.sh` that discovers and runs all `.bats` files.

**Files:**
- Create: `test.sh`

- [ ] **Step 1: Create `test.sh`**

Write to `test.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail

# DotRun Test Runner
# Discovers and runs all .bats test files

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Check for bats
if ! command -v bats &>/dev/null; then
    echo "Error: bats (Bash Automated Testing System) is not installed" >&2
    echo "Install: https://bats-core.readthedocs.io/en/stable/installation.html" >&2
    exit 1
fi

# Find all .bats files
mapfile -t test_files < <(find "$SCRIPT_DIR/core" -name "*.bats" -type f 2>/dev/null | sort)

if [[ ${#test_files[@]} -eq 0 ]]; then
    echo "No test files found"
    exit 0
fi

echo "Found ${#test_files[@]} test file(s):"
for f in "${test_files[@]}"; do
    echo "  ${f#"$SCRIPT_DIR"/}"
done
echo

# Run bats with all test files
bats "${test_files[@]}" "$@"
```

- [ ] **Step 2: Make executable**

Run: `chmod +x test.sh`

- [ ] **Step 3: Run it**

Run: `./test.sh`
Expected: Discovers and runs all `.bats` files. Tests pass (or skip if nu not installed).

- [ ] **Step 4: Commit**

```bash
git add test.sh
git commit -m "feat: add root test runner script"
```

---

### Task 14: Integration Verification

End-to-end verification that the full Nushell integration works.

**Files:**
- No new files — verification only

- [ ] **Step 1: Run full test suite**

Run: `./test.sh`
Expected: All tests pass.

- [ ] **Step 2: Run dev setup**

Run: `./dev.sh`
Expected: Nushell files appear in output, symlinks created.

- [ ] **Step 3: Verify script dispatch**

Create a test script and verify dispatch:

```bash
# Create both formats
echo '#!/bin/bash
echo "bash version"' > ~/.config/dotrun/scripts/testdispatch.sh
chmod +x ~/.config/dotrun/scripts/testdispatch.sh

echo 'def main [] { print "nu version" }' > ~/.config/dotrun/scripts/testdispatch.nu
chmod +x ~/.config/dotrun/scripts/testdispatch.nu

# Test explicit extensions
bash core/shared/dotrun/dr testdispatch.sh
# Expected: "bash version"

bash core/shared/dotrun/dr testdispatch.nu
# Expected: "nu version" (if nu installed)

# Test shell preference (simulating nushell caller)
NU_VERSION=0.90 bash core/shared/dotrun/dr testdispatch
# Expected: "nu version" (if nu installed)

# Cleanup
rm ~/.config/dotrun/scripts/testdispatch.sh ~/.config/dotrun/scripts/testdispatch.nu
```

- [ ] **Step 4: Verify shellcheck passes**

Run: `shellcheck core/shared/dotrun/dr`
Run: `shellcheck core/shared/dotrun/core/scripts.sh`
Expected: No new warnings.

- [ ] **Step 5: Final commit (if any fixes needed)**

```bash
git add -A
git commit -m "fix: address integration verification findings"
```

Only if fixes were required.
