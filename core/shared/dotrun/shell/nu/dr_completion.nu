# DotRun Completion - Nushell Integration
# Implements unified dr-filesystem-find pattern with monolithic completer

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

    let search_dir = if ($subcontext == null) or ($subcontext | is-empty) {
        $base_dir
    } else {
        $base_dir | path join $subcontext
    }

    if not ($search_dir | path exists) {
        return []
    }

    let prefix = if ($subcontext == null) or ($subcontext | is-empty) {
        ""
    } else {
        $"($subcontext)/"
    }

    let entries = if $type == "directory" {
        # Find directories, skip hidden — use ls for single depth, glob for all
        if $depth == "single" {
            ls $search_dir
            | where type == "dir"
            | get name
            | where {|p|
                let basename = ($p | path basename)
                not ($basename | str starts-with ".")
            }
            | each {|p|
                let basename = ($p | path basename)
                {value: $"($prefix)($basename)/", description: "📁 Folder"}
            }
        } else {
            # glob **/ includes the base dir itself; skip it and hidden dirs
            glob ($search_dir | path join "**/")
            | where {|p| $p != $search_dir}
            | where {|p|
                let rel = ($p | path relative-to $search_dir | into string)
                let parts = ($rel | str replace -ra "/$" "" | path split)
                not ($parts | any {|part| $part | str starts-with "."})
            }
            | each {|p|
                let rel = ($p | path relative-to $search_dir | into string | str replace -ra "/$" "")
                {value: $"($prefix)($rel)/", description: "📁 Folder"}
            }
        }
    } else {
        # Find files matching extensions, skip hidden directories
        let max_depth = if $depth == "single" { 1 } else { 999 }

        let files = ($ext | each {|e| glob ($search_dir | path join $"**/*($e)")} | flatten)

        let filtered = ($files | where {|p|
            let rel = ($p | path relative-to $search_dir | into string)
            let parts = ($rel | path split)
            let depth_ok = ($parts | length) <= $max_depth
            let no_hidden = not ($parts | any {|part| $part | str starts-with "."})
            $depth_ok and $no_hidden
        })

        # Strip extension, deduplicate (same name with .sh and .nu), build records
        $filtered
        | each {|p|
            let rel = ($p | path relative-to $search_dir | into string)
            $ext | reduce -f $rel {|e, acc| $acc | str replace -r $"\\($e)$" ""}
        }
        | uniq
        | each {|name|
            {value: $"($prefix)($name)", description: $icon}
        }
    }

    # Apply pattern filter if provided
    let filtered_entries = if ($pattern == null) or ($pattern | is-empty) {
        $entries
    } else {
        $entries | where {|e| $e.value | str downcase | str contains ($pattern | str downcase)}
    }

    # Sort: folders first (A-Z), then files (A-Z)
    let dirs = ($filtered_entries | where {|e| $e.description == "📁 Folder"} | sort-by value)
    let files_sorted = ($filtered_entries | where {|e| $e.description != "📁 Folder"} | sort-by value)
    $dirs | append $files_sorted
}

# Monolithic completer — inspects context for namespace-aware completions
def "nu-complete dr" [context: string, position: int] {
    let words = ($context | str trim | split row -r '\s+' | where {|w| not ($w | is-empty)})

    # Detect namespace and extract subcontext (folder tokens after namespace flag)
    if ("-s" in $words) or ("scripts" in $words) {
        let flag = if "-s" in $words { "-s" } else { "scripts" }
        let flag_idx = ($words | enumerate | where {|w| $w.item == $flag} | get 0.index)
        let remaining = ($words | skip ($flag_idx + 1))
        # Last token being typed is partial — only complete folder path tokens before it
        let subcontext = if ($remaining | length) <= 1 {
            null
        } else {
            $remaining | slice 0..(($remaining | length) - 2) | str join "/"
        }
        let dirs = (dr-filesystem-find "scripts" "directory" "single" $subcontext)
        let files = (dr-filesystem-find "scripts" "file" "single" $subcontext)
        $dirs | append $files
    } else if ("-a" in $words) or ("aliases" in $words) {
        let flag = if "-a" in $words { "-a" } else { "aliases" }
        let flag_idx = ($words | enumerate | where {|w| $w.item == $flag} | get 0.index)
        let remaining = ($words | skip ($flag_idx + 1))
        let subcontext = if ($remaining | length) <= 1 {
            null
        } else {
            $remaining | slice 0..(($remaining | length) - 2) | str join "/"
        }
        let dirs = (dr-filesystem-find "aliases" "directory" "single" $subcontext)
        let files = (dr-filesystem-find "aliases" "file" "single" $subcontext)
        $dirs | append $files
    } else if ("-c" in $words) or ("config" in $words) {
        let flag = if "-c" in $words { "-c" } else { "config" }
        let flag_idx = ($words | enumerate | where {|w| $w.item == $flag} | get 0.index)
        let remaining = ($words | skip ($flag_idx + 1))
        let subcontext = if ($remaining | length) <= 1 {
            null
        } else {
            $remaining | slice 0..(($remaining | length) - 2) | str join "/"
        }
        let dirs = (dr-filesystem-find "configs" "directory" "single" $subcontext)
        let files = (dr-filesystem-find "configs" "file" "single" $subcontext)
        $dirs | append $files
    } else if ("-col" in $words) or ("collections" in $words) {
        [
            {value: "add",          description: "➕ Add collection"}
            {value: "list",         description: "📋 List collections"}
            {value: "list:details", description: "📋 List with details"}
            {value: "remove",       description: "🗑️  Remove collection"}
            {value: "set",          description: "⚙️  Set collection"}
            {value: "sync",         description: "🔄 Sync collections"}
            {value: "update",       description: "⬆️  Update collections"}
        ]
    } else {
        # Root: folders + scripts only (no namespace flags), matching zsh/fish behavior
        let dirs = (dr-filesystem-find "scripts" "directory" "single")
        let files = (dr-filesystem-find "scripts" "file" "single")
        $dirs | append $files
    }
}

# Register extern with completer
# Nushell uses `extern` to provide completions for external commands.
# The completer receives the full command-line context string and cursor position.
extern "dr" [
    ...args: string@"nu-complete dr"
    --help(-h)
    --version(-v)
]
