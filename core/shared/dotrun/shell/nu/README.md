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

Native `.aliases.nu` files must be sourced explicitly in your `config.nu` since Nushell's
`source` command requires string literals.

### Configs (Environment Variables)

POSIX `.config` files (`export KEY="value"`) are parsed and translated to `$env.KEY = "value"`.
This works fully — environment variables can be set dynamically in Nushell via `load-env`.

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
| Bootstrap | `.drrc` -> `.dr_config_loader` | `.drrc` -> `.dr_config_loader` | `.drrc.nu` (direct) |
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

4. **Dynamic `source`** — Nushell requires string literals for `source`. Native `.aliases.nu`
   and `.config.nu` files must be sourced explicitly in your `config.nu`.

## Files

| File | Purpose |
|---|---|
| `aliases.nu` | Alias loader (POSIX parser + native `.nu` guidance) |
| `configs.nu` | Config loader (POSIX parser + native `.nu` guidance) |
| `dr_completion.nu` | Tab completion system |
| `aliases.bats` | Tests for alias loader |
| `configs.bats` | Tests for config loader |
| `dr_completion.bats` | Tests for completion system |

## Testing

Run all Nushell tests:

    bats core/shared/dotrun/shell/nu/*.bats

Tests automatically skip if Nushell is not installed.
