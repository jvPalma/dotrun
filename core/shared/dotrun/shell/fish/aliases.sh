#!/usr/bin/env fish
# DotRun Aliases - Fish Integration
# This file is auto-generated. Do not edit manually.

# Function to load aliases from a file
function _load_aliases_from_file
    set -l file $argv[1]
    set -l names
    set -l bodies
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
            set -l fields (string match -r -- '^\s*alias\s+([^\s=]+)=(["\x27])((?:\\\\.|(?!\2).)*)\2[ \t]*(?:#.*)?$' "$line")
            if set -q fields[4]
                set -a names "$fields[2]"
                set -a bodies "$fields[4]"
            end
        end <"$file"
    end

    set -q names[1]; or return 0
    # Fish can print alias syntax errors outside the loader's redirection.
    set -l fish_path (status fish-path)
    set -l syntax_check 'function __dr_alias_check; %s $argv; end\n'
    printf "$syntax_check" $bodies | "$fish_path" -n 2>/dev/null
    set -l batch_status $status
    set -l index 1
    for body in $bodies
        if test "$batch_status" -eq 0; or printf "$syntax_check" "$body" | "$fish_path" -n 2>/dev/null
            alias -- "$names[$index]=$body"
        end
        set index (math "$index + 1")
    end
end

# Load user aliases from ~/.config/dotrun/aliases/
# Supports both flat structure (NN-category.aliases) and nested (NN-category/NN-name.aliases)
# Files are loaded in alphabetical order (sorted by full path)
if test -d "$HOME/.config/dotrun/aliases"
    for alias_file in (find "$HOME/.config/dotrun/aliases" -name "*.aliases" -type f 2>/dev/null | sort)
        _load_aliases_from_file "$alias_file"
    end
end
