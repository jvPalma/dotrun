# Nushell Support Design Spec

**Date:** 2026-03-25
**Status:** Approved
**Goal:** Add Nushell as a first-class shell in dotrun, matching Fish/Bash/Zsh parity.

## Overview

DotRun currently supports Bash, Zsh, and Fish. This design adds Nushell support across all integration layers: shell bootstrap, alias/config loading, script dispatch, completions, installation, and testing.

Nushell is fundamentally different from POSIX shells — it's strictly typed and data-centric. This means it can't source bash files, requires its own syntax for aliases/env vars, and uses a structured completion system. The approach mirrors the Fish integration pattern: parse POSIX formats at load time, with native Nushell files as an opt-in override.

## File Structure

### New Files

```
core/shared/dotrun/shell/nu/
├── aliases.nu              # Parses .aliases files + loads native .aliases.nu
├── aliases.bats            # Tests for aliases.nu
├── configs.nu              # Parses .config files + loads native .config.nu
├── configs.bats            # Tests for configs.nu
├── dr_completion.nu        # Completion with _dr_filesystem_find pattern
├── dr_completion.bats      # Tests for completion
└── README.md               # Nushell integration docs, patterns, limitations

core/home/.drrc.nu          # Template for ~/.drrc.nu (copied by install.sh, symlinked by dev.sh)

test.sh                     # Root script that finds and runs all .bats files
```

### Modified Files

- `install.sh` — Add Nushell detection, write `source ~/.drrc.nu` to Nushell config
- `dev.sh` — Symlink `shell/nu/` files during dev setup
- `core/shared/dotrun/dr` — Add `.nu` script dispatch logic
- `core/shared/dotrun/core/scripts.sh` — Add `.nu` template and script discovery
- `core/shared/dotrun/core/scripts.bats` — Dispatch logic tests

### Test Helpers

```
core/shared/dotrun/helpers/
├── ...existing files...
└── test_helpers.bash       # Shared BATS setup (added when needed)
```

## Bootstrap Flow

Unlike Bash/Zsh/Fish, Nushell cannot source bash files. There is no `.dr_config_loader` intermediary. `~/.drrc.nu` serves both roles (`.drrc` + `.dr_config_loader`).

1. Shell starts → sources `~/.config/nushell/config.nu`
2. `config.nu` → sources `~/.drrc.nu`
3. `~/.drrc.nu` → sets `$env.DR_CONFIG`, `$env.DR_LOAD_HELPERS`, sources:
   - `configs.nu` (configs first, matching other shells)
   - `aliases.nu` (aliases second)
   - `dr_completion.nu` (completions last)

## Alias & Config Loading

### POSIX File Parsing (Backward Compatibility)

`aliases.nu` parses existing `.aliases` files line-by-line (Fish model):

- Input: `alias name='command'` or `alias name="command"` (both quote styles)
- Output: Nushell `alias name = command`
- Skips comments and empty lines, strips surrounding quotes (single and double)

`configs.nu` parses existing `.config` files:

- Input: `export KEY="value"`
- Output: `$env.KEY = "value"`
- Skips comments and empty lines, strips quotes

### Native Nushell Files (Opt-in Override)

After loading POSIX files, native counterparts are loaded if present:

- `myaliases.aliases.nu` → sourced directly, takes precedence over parsed `myaliases.aliases`
- `myconfig.config.nu` → sourced directly, takes precedence over parsed `myconfig.config`

### Load Order

1. Find all `.config` files in `~/.config/dotrun/configs/`, sorted alphabetically, parse each
2. Find all `.config.nu` files, sorted alphabetically, source each (overrides)
3. Find all `.aliases` files in `~/.config/dotrun/aliases/`, sorted alphabetically, parse each
4. Find all `.aliases.nu` files, sorted alphabetically, source each (overrides)

### Limitation

Complex aliases using bash-specific syntax (pipes, subshells, `&&` chains) may not translate cleanly via parsing. Native `.nu` files are the escape hatch for those cases.

### Directionality

POSIX format (`.aliases`, `.config`) is the lingua franca — any shell can parse it. Translation is one-directional: simple POSIX format → all shells. Native formats (`.nu`, `.fish`) are intentionally shell-specific. No bidirectional parsing.

## Script Dispatch

### Resolution Logic

When `dr` receives a script name, it resolves which file to execute:

| Invocation | From Nushell | From Bash/Zsh/Fish |
|---|---|---|
| `dr myscript` | Try `myscript.nu` first, fall back to `myscript.sh` | Try `myscript.sh` first, fall back to `myscript.nu` |
| `dr myscript.nu` | Run `myscript.nu` with `nu` | Run `myscript.nu` with `nu` |
| `dr myscript.sh` | Run `myscript.sh` with `bash` | Run `myscript.sh` with `bash` |

Shell detection uses parent process inspection (matching the existing `detect_shell()` pattern in `install.sh`), with `$NU_VERSION` environment variable as a fallback. When `dr` is invoked from Nushell, `$NU_VERSION` is inherited by the child bash process, but process-tree inspection is the primary signal to avoid false positives from manually-set environment variables or nested shell sessions.

### Interpreter Selection

- `.sh` files → `bash "$script_path" "$@"`
- `.nu` files → `nu "$script_path" "$@"`

### Script Creation (`dr set`)

- `dr set myscript` from Nushell → creates `myscript.nu` with Nushell template
- `dr set myscript` from Bash → creates `myscript.sh` with bash template (existing behavior)
- `dr set myscript.nu` → creates `.nu` regardless of current shell
- `dr set myscript.sh` → creates `.sh` regardless of current shell

### Nushell Script Template

```nushell
### DOC
# Brief description
### DOC
#
# Extended docs
#
### DOC

def main [...args: string] {
    # Script logic
}
```

### Listing (`dr -L`)

Shows both `.sh` and `.nu` scripts with extensions visible so users can distinguish formats.

## Completion System

**File:** `core/shared/dotrun/shell/nu/dr_completion.nu`

Uses a monolithic custom completer that receives the full command context and branches on the current namespace. Nushell's `extern` completion only fires for the first positional argument, so namespace-aware completion (`dr -s <TAB>` vs `dr -a <TAB>`) requires inspecting the context string within a single completer function:

```nushell
# Monolithic completer that inspects context for namespace-aware completions
def "nu-complete dr" [context: string, position: int] {
    let words = ($context | str trim | split row " ")

    # Detect namespace from flags
    if ("-s" in $words) or ("scripts" in $words) {
        dr-filesystem-find "scripts" "file" "single"
    } else if ("-a" in $words) or ("aliases" in $words) {
        dr-filesystem-find "aliases" "file" "single"
    } else if ("-c" in $words) or ("config" in $words) {
        dr-filesystem-find "configs" "file" "single"
    } else if ("-col" in $words) or ("collections" in $words) {
        # Return collection subcommands
        ["add", "list", "list:details", "remove", "set", "sync", "update"]
        | each {|cmd| {value: $cmd, description: ""} }
    } else {
        # Root: folders + scripts
        dr-filesystem-find "scripts" "directory" "single"
        | append (dr-filesystem-find "scripts" "file" "single")
    }
}

extern "dr" [
    ...args: string@"nu-complete dr"
    --help(-h)
]
```

This approach mirrors how Fish uses condition predicates to branch completion logic, adapted to Nushell's single-completer model. The `context` string contains the full command line typed so far, allowing the completer to detect which namespace the user is in and return appropriate results.

### Filesystem Finder

Implements `dr-filesystem-find` with the shared signature `(context, type, depth, subcontext?, pattern?)`:

- `context`: `scripts` | `aliases` | `configs` — maps to base directory and file extension (including `.nu`)
- `type`: `file` | `directory` — determines search filter
- `depth`: `single` | `all` — controls depth (single level vs recursive)
- `subcontext`: optional relative path for hierarchical folder navigation
- `pattern`: optional case-insensitive substring match

Returns records with `value` and `description` fields (Nushell's native completion format).

### Behavior

- Hidden directory pruning (`.*` directories skipped)
- Folders first (A-Z), then files (A-Z)
- Per-item emoji descriptions (📁 Folder, 🚀 Script, 📝 Alias, ⚙️ Config)

### Completion Contexts

| Input | Completions |
|---|---|
| `dr <TAB>` | Folders + scripts (no namespace flags) |
| `dr -s <TAB>` / `dr scripts <TAB>` | Script folders + files (`.sh` and `.nu`) |
| `dr -a <TAB>` / `dr aliases <TAB>` | Alias folders + files |
| `dr -c <TAB>` / `dr config <TAB>` | Config folders + files |
| `dr -col <TAB>` | Collection subcommands (add, list, list:details, remove, set, sync, update) |

Recursive search and hierarchical folder navigation supported.

## Installation

### `install.sh` Changes

- Detect Nushell: check for `nu` binary in PATH
- Copy `shell/nu/` files to `~/.local/share/dotrun/shell/nu/`
- Install `~/.drrc.nu`
- Append `source ~/.drrc.nu` to `~/.config/nushell/config.nu` (create if needed)

### `dev.sh` Changes

- Symlink individual files in `shell/nu/` (file-by-file, matching the bash/zsh/fish pattern — not whole-directory)
- Symlink `~/.drrc.nu` to `core/home/.drrc.nu` for live editing during development
- Clean stale symlinks in `shell/nu/` before creating new ones (matching existing pattern at dev.sh lines 153-156)

### `install.sh` — `.drrc.nu` Handling

`core/home/.drrc.nu` is the source template. During installation, `install.sh` copies it to `~/.drrc.nu` (matching how `.drrc` is handled for other shells). During development, `dev.sh` creates a symlink instead so edits take effect immediately.

### `dr reload`

Not natively supported from Nushell — a child bash process cannot modify the parent Nushell environment. Prints instructions: "Run `source ~/.drrc.nu` to reload".

## Testing

### Framework

BATS (Bash Automated Testing System).

### Test Files

Per-module `.bats` files alongside source:

- `core/shared/dotrun/shell/nu/aliases.bats` — alias parsing, native override
- `core/shared/dotrun/shell/nu/configs.bats` — config parsing, native override
- `core/shared/dotrun/shell/nu/dr_completion.bats` — completion output, sorting, pruning
- `core/shared/dotrun/core/scripts.bats` — dispatch logic (shell preference, explicit extension, fallback)

### Pattern

Each `.bats` file is self-contained with inline `setup()` that skips if Nushell isn't installed:

```bash
setup() {
    if ! command -v nu &>/dev/null; then
        skip "nushell not installed"
    fi
    # Create temp workspace...
}
```

### Test Runner

Root `test.sh` discovers and runs all `.bats` files in the project.

### Shared Helpers

`core/shared/dotrun/helpers/test_helpers.bash` — added when duplication across test files warrants extraction.

## Not In Scope

- **Structured JSON output** (`--output json`) — separate future PR
- **Bidirectional `.nu` parsing** for other shells — POSIX format is the lingua franca
- **Native `dr reload`** in Nushell — prints instructions instead
- **Nushell transpiler** for complex bash scripts — users write native `.nu` scripts

## Documentation

`core/shared/dotrun/shell/nu/README.md` covers:

- How Nushell integration works (bootstrap, aliases, configs, completions)
- Differences from Bash/Zsh/Fish integration
- How to write native `.nu` aliases/configs/scripts
- Known limitations (complex alias parsing, `dr reload`)
- How to test
