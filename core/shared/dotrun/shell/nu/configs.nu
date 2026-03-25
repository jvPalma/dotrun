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
                # Set environment variable dynamically
                load-env {($key): $value}
            }
        }
    }

    # 2) Source native .config.nu overrides
    # Note: Nushell source requires string literals — dynamic sourcing not possible.
    # If .config.nu files found, print guidance for the user.
    let nu_config_files = (glob ($dr_configs_dir | path join "**" "*.config.nu")
        | where {|f| not ($f | path basename | str starts-with ".")}
        | sort)

    if not ($nu_config_files | is-empty) {
        for file in $nu_config_files {
            print $"(ansi yellow)DotRun:(ansi reset) Found native config '($file)'. Add to your config.nu: source ($file)"
        }
    }
}
