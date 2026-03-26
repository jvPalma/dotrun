# DotRun Nushell Integration

Nushell is supported as a shell in DotRun alongside Bash, Zsh, and Fish.

**Design principle:** Bash is the single source of truth. Nushell integration uses
`capture-foreign-env` to run the real Bash `.drrc` through bash and capture all
resulting environment variables. Only tab completion requires native Nushell code.

## How It Works

### Bootstrap

DotRun integrates with Nushell through `~/.drrc.nu`, which is sourced from your
`~/.config/nushell/config.nu`.

Add this to your `~/.config/nushell/config.nu`:

    source ~/.drrc.nu

### Load Order

1. `.drrc.nu` runs the Bash `.drrc` via `capture-foreign-env`
2. All env vars from Bash are captured (DR_CONFIG, DR_LOAD_HELPERS, PATH, user configs)
3. `generate_aliases.sh` translates POSIX `.aliases` files to `~/.cache/dotrun/aliases.nu`
4. Generated aliases are sourced (simple aliases work; complex bash syntax is skipped)
5. Native Nushell completion is registered (`dr_completion.nu`)

### Configs (Environment Variables)

POSIX `.config` files (`export KEY="value"`) are loaded by Bash and captured automatically.
No Nushell-specific config parsing is needed.

### Aliases

Simple POSIX aliases (`alias name='cmd args'`) are automatically translated to Nushell
syntax and loaded. On each `source ~/.drrc.nu`, a bash script reads all `.aliases` files
and generates `~/.cache/dotrun/aliases.nu` which is then sourced.

**What works:**

    alias gs='git status'        → alias gs = git status
    alias ll='ls -la'            → alias ll = ls -la

**What gets skipped** (commented in the generated file):

    alias deploy='cd ~/app && make'  → # SKIPPED (complex bash syntax)

For complex aliases, define them directly in `~/.config/nushell/config.nu`:

    alias deploy = bash -c "cd ~/app && make"

### Scripts

All scripts are Bash (`.sh`). `dr` always runs scripts through bash regardless of
which shell invoked it.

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
| Bootstrap | `.drrc` → `.dr_config_loader` | `.drrc` → `.dr_config_loader` | `.drrc.nu` → `capture-foreign-env` → `.drrc` |
| Config loading | `source` directly | Custom parser | Captured from Bash |
| Alias loading | `source` directly | Custom parser | Not supported (Nushell limitation) |
| Completion | imperative (compgen/compdef) | declarative (complete -c) | extern + custom completer |
| Reload | `dr reload` works | `dr reload` works | Manual `source ~/.drrc.nu` required |

## Known Limitations

1. **Dynamic aliases** — Nushell aliases must be defined at parse time, not runtime.
   Define aliases directly in your `config.nu`.

2. **`dr reload`** — Cannot modify parent Nushell environment from a child bash process.
   Use `source ~/.drrc.nu` instead.

## Files

| File | Purpose |
|---|---|
| `~/.drrc.nu` | Bootstrap: captures Bash `.drrc` env + sources completion |
| `dr_completion.nu` | Native Nushell tab completion |
| `dr_completion.bats` | Tests for completion system |

## Testing

Run Nushell completion tests:

    bats core/shared/dotrun/shell/nu/*.bats

Tests automatically skip if Nushell is not installed.
