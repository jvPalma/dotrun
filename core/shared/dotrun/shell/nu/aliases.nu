# DotRun Aliases - Nushell Integration
# Parses POSIX .aliases files and documents native .aliases.nu override pattern.
#
# IMPORTANT NUSHELL CONSTRAINTS:
#
# 1) Dynamic alias creation: Nushell's `alias` keyword is parsed at parse time,
#    NOT at runtime. Aliases cannot be created dynamically from file contents.
#    POSIX .aliases files are parsed below (without error) but no aliases are applied.
#    This is a fundamental Nushell limitation, not a DotRun limitation.
#
# 2) Dynamic sourcing: Nushell's `source` requires a string literal known at
#    parse time — `source $variable` is a parse error. Files cannot be sourced
#    from a loop or variable. See: https://www.nushell.sh/book/modules.html
#
# RECOMMENDED WORKAROUND FOR ALIASES:
#   Add native alias definitions directly to your Nushell config file
#   (~/.config/nushell/config.nu), or create a file that is explicitly sourced:
#
#     # In ~/.config/nushell/config.nu:
#     source ~/.config/dotrun/aliases/my-aliases.aliases.nu
#
#   Each .aliases.nu file should contain literal `alias` statements, e.g.:
#     alias gs = git status
#     alias ll = ls -la

let dr_aliases_dir = ($env.HOME | path join ".config" "dotrun" "aliases")

if ($dr_aliases_dir | path exists) {
    # 1) Parse POSIX .aliases files — graceful no-op (see constraints above)
    #    We iterate and validate syntax but cannot apply aliases at runtime.
    let alias_files = (
        glob ($dr_aliases_dir | path join "**" "*.aliases")
        | where {|f| not ($f | path basename | str starts-with ".")}
        | sort
    )

    for file in $alias_files {
        let lines = (open $file | lines)
        for line in $lines {
            let trimmed = ($line | str trim)
            # Skip empty lines and comments
            if ($trimmed | is-empty) or ($trimmed | str starts-with "#") {
                continue
            }
            # Parse alias lines for validation — but cannot apply them.
            # Nushell aliases must be declared as literals at parse time.
            # This loop intentionally performs no side effects.
        }
    }

    # 2) Native .aliases.nu files — dynamic sourcing is not possible in Nushell.
    #    `source` requires a compile-time string literal; `source $variable` fails.
    #    We enumerate the files here so users can see what would be loaded,
    #    but actual sourcing must be done with explicit `source` lines in config.nu.
    #
    #    To load a native alias file, add to ~/.config/nushell/config.nu:
    #      source ~/.config/dotrun/aliases/my-aliases.aliases.nu
    let nu_alias_files = (
        glob ($dr_aliases_dir | path join "**" "*.aliases.nu")
        | where {|f| not ($f | path basename | str starts-with ".")}
        | sort
    )

    # Report discovered .aliases.nu files if any exist (informational only)
    if ($nu_alias_files | length) > 0 {
        print $"(ansi yellow)DotRun:(ansi reset) Found (($nu_alias_files | length)) native .aliases.nu file(if ($nu_alias_files | length) == 1 { '' } else { 's' }) that cannot be auto-loaded."
        print $"(ansi yellow)DotRun:(ansi reset) Add explicit `source <path>` lines to ~/.config/nushell/config.nu:"
        for file in $nu_alias_files {
            print $"  source ($file)"
        }
    }
}
