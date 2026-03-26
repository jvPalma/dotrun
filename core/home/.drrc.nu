# DotRun Configuration - Nushell
# This file is managed by DotRun. Manual edits may be overwritten.
#
# DESIGN: Bash is the single source of truth. We source the real .drrc through
# bash and capture the resulting environment variables (DR_CONFIG, DR_LOAD_HELPERS,
# PATH, and all user configs). Only completion needs a native Nushell implementation.

# Capture environment from the bash .drrc (the actual source of truth)
# This runs .drrc in bash and captures all env var changes.
def capture-foreign-env [
    --shell (-s): string = /bin/bash
    --arguments (-a): list<string> = []
] {
    let script_contents = $in;
    let env_out = with-env { SCRIPT_TO_SOURCE: $script_contents } {
        ^$shell ...$arguments -c `
        env -0 -u _ -u _AST_FEATURES -u SHLVL
        printf '<ENV_CAPTURE_EVAL_FENCE>'
        eval "$SCRIPT_TO_SOURCE"
        printf '<ENV_CAPTURE_EVAL_FENCE>'
        env -0 -u _ -u _AST_FEATURES -u SHLVL`
    }
    | split row '<ENV_CAPTURE_EVAL_FENCE>'
    | {
        before: ($in | first | str trim | split row (char --integer 0))
        after: ($in | last | str trim | split row (char --integer 0))
    }

    # Use null-delimited entries for both before/after, and regex to split
    # only on the first '=' (handles values containing '=' correctly)
    $env_out.after
    | where { |line| $line not-in $env_out.before }
    | parse --regex '^(?P<key>[^=]+)=(?P<value>[\s\S]*)$'
    | transpose --header-row --as-record
    | if $in == [] { {} } else { $in }
}

let drrc_path = ($env.HOME | path join ".drrc")
if ($drrc_path | path exists) {
    let captured = (open $drrc_path | capture-foreign-env -s /bin/bash)
    if not ($captured | is-empty) {
        load-env $captured
    }
}

# Generate Nushell aliases from POSIX .aliases files (bash is source of truth).
# Runs a bash script that parses alias files and writes Nushell-compatible syntax
# to ~/.cache/dotrun/aliases.nu. Simple aliases translate directly;
# complex aliases (pipes, &&, subshells) are skipped with a comment.
^bash ~/.local/share/dotrun/shell/nu/generate_aliases.sh

# Source the generated aliases (Nushell requires literal for source)
source ~/.cache/dotrun/aliases.nu

# Source native Nushell completion (must be Nushell-native for tab-complete UX)
source ~/.local/share/dotrun/shell/nu/dr_completion.nu
