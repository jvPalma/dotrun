#!/usr/bin/env fish
# DotRun Configuration - Fish Integration
# This file is auto-generated. Do not edit manually.

# Function to load config from a file
function _load_config_from_file
    set -l file $argv[1]
    if test -f "$file"
        set -l depth 0
        while read -l line
            if string match -q -- "#*" "$line"; or test -z "$line"
                continue
            end

            # Quoted and escaped text cannot delimit a shell block.
            set -l code (string replace -ar -- '"(?:[^"\\\\]|\\\\.)*"|\x27[^\x27]*\x27|\\\\.' '_' "$line")
            set code (string replace -r -- '(^|[ \t;&|])#.*$' '' "$code")
            set -l previous_depth $depth
            for token in (string match -ar -- '(?:^|[;&|)]|\b(?:then|do|else)[ \t]+|\bfunction[ \t]+[^\s(){};]+)[ \t]*\K(?:if|case|for|while|until|fi|esac|done|[{})]|\((?![^;()]*\)))(?=[ \t;]|$)' "$code")
                switch "$token"
                    case fi esac done '}' ')'
                        if test "$depth" -gt 0
                            set depth (math "$depth - 1")
                        end
                    case '*'
                        set depth (math "$depth + 1")
                end
            end
            if test "$previous_depth" -gt 0; or test "$depth" -gt 0
                continue
            end
            set -l fields (string match -r -- '^\s*export\s+([a-zA-Z_][a-zA-Z0-9_]*)=("(?:[^"\\\\]|\\\\.)*"|\x27[^\x27]*\x27|(?:\$\{HOME\}|[^\s"\x27\\\\;&|()<>\x60*?\[\]{}!])*)(?:[ \t]+#.*)?[ \t]*$' "$line")
            set -q fields[3]; or continue
            set -l key "$fields[2]"
            # Fish initializes PATH itself; Bash configs can reset and rebuild it.
            test "$key" != PATH; or continue

            set -l value "$fields[3]"
            switch "$value"
                case "'*'"
                    set value (string replace -r -- '^\x27(.*)\x27$' '$1' "$value")
                    set -gx "$key" "$value"
                    continue
                case '"*"'
                    set value (string replace -r -- '^"(.*)"$' '$1' "$value")
                case '~*' '*:~*'
                    continue
            end

            # Consume escapes before variable references and never evaluate config text.
            set -l literal ""
            for part in (string match -ar -- '\\\\.|\$(?:HOME(?![a-zA-Z0-9_])|\{HOME\})|[^\\\\$\x60]+|.' "$value")
                switch "$part"
                    case '$HOME' '${HOME}'
                        set literal "$literal$HOME"
                    case '$' '`'
                        set -e literal
                        break
                    case '\\$' '\\`' '\\"' '\\\\'
                        set literal "$literal"(string sub -s 2 -- "$part")
                    case '*'
                        set literal "$literal$part"
                end
            end
            if set -q literal
                set -gx "$key" "$literal"
            end
        end < "$file"
    end
end

# Load user configs from ~/.config/dotrun/configs/
# Supports both flat structure (NN-category.config) and nested (NN-category/NN-name.config)
# Files are loaded in alphabetical order (sorted by full path)
if test -d "$HOME/.config/dotrun/configs"
    for config_file in (find "$HOME/.config/dotrun/configs" -name "*.config" -type f 2>/dev/null | sort)
        _load_config_from_file "$config_file"
    end
end
