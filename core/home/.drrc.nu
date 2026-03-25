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
