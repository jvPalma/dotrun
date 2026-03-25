#!/usr/bin/env bats

setup() {
    if ! command -v nu &>/dev/null; then
        skip "nushell not installed"
    fi
    export TEST_DIR="$(mktemp -d)"
    mkdir -p "$TEST_DIR/.config/dotrun/scripts/work"
    mkdir -p "$TEST_DIR/.config/dotrun/scripts/system"
    echo '#!/bin/bash' > "$TEST_DIR/.config/dotrun/scripts/hello.sh"
    echo 'def main [] {}' > "$TEST_DIR/.config/dotrun/scripts/hello.nu"
    echo '#!/bin/bash' > "$TEST_DIR/.config/dotrun/scripts/work/deploy.sh"
    chmod +x "$TEST_DIR/.config/dotrun/scripts/hello.sh"
    chmod +x "$TEST_DIR/.config/dotrun/scripts/hello.nu"
    chmod +x "$TEST_DIR/.config/dotrun/scripts/work/deploy.sh"

    mkdir -p "$TEST_DIR/.config/dotrun/aliases"
    echo "alias g='git'" > "$TEST_DIR/.config/dotrun/aliases/git.aliases"

    mkdir -p "$TEST_DIR/.config/dotrun/configs"
    echo 'export MY_VAR="val"' > "$TEST_DIR/.config/dotrun/configs/env.config"
}

teardown() {
    rm -rf "$TEST_DIR"
}

@test "dr-filesystem-find returns scripts" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts file single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello"* ]]
}

@test "dr-filesystem-find deduplicates .sh and .nu with same name" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts file single | to json
    "
    [ "$status" -eq 0 ]
    # hello.sh and hello.nu should produce exactly one "hello" entry
    count=$(echo "$output" | grep -o '"hello"' | wc -l)
    [ "$count" -eq 1 ]
}

@test "dr-filesystem-find returns directories" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts directory single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"work"* ]]
    [[ "$output" == *"system"* ]]
}

@test "dr-filesystem-find directory entries have trailing slash" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts directory single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"work/"* ]]
}

@test "dr-filesystem-find with subcontext navigates folders" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts file single work | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"deploy"* ]]
}

@test "dr-filesystem-find returns aliases" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find aliases file single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"git"* ]]
}

@test "dr-filesystem-find returns configs" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find configs file single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"env"* ]]
}

@test "hidden directories are pruned" {
    mkdir -p "$TEST_DIR/.config/dotrun/scripts/.hidden"
    echo '#!/bin/bash' > "$TEST_DIR/.config/dotrun/scripts/.hidden/secret.sh"
    chmod +x "$TEST_DIR/.config/dotrun/scripts/.hidden/secret.sh"

    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts file all | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" != *"secret"* ]]
}

@test "hidden directories not returned in directory listing" {
    mkdir -p "$TEST_DIR/.config/dotrun/scripts/.hidden"

    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts directory single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" != *".hidden"* ]]
}

@test "folders sort before files in combined results" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        let dirs = (dr-filesystem-find scripts directory single)
        let files = (dr-filesystem-find scripts file single)
        let combined = (\$dirs | append \$files)
        \$combined | first | get description
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"Folder"* ]]
}

@test "missing directory returns empty list" {
    run nu -c "
        \$env.HOME = '$(mktemp -d)'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts file single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == "[]" ]]
}

@test "script entries have correct description" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts file single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"Script"* ]]
}

@test "alias entries have correct description" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find aliases file single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"Alias"* ]]
}

@test "config entries have correct description" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find configs file single | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"Config"* ]]
}

@test "depth all returns nested scripts" {
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/dr_completion.nu
        dr-filesystem-find scripts file all | to json
    "
    [ "$status" -eq 0 ]
    [[ "$output" == *"deploy"* ]]
    [[ "$output" == *"hello"* ]]
}

@test "source parses without error" {
    run nu -c "
        source core/shared/dotrun/shell/nu/dr_completion.nu
    "
    [ "$status" -eq 0 ]
}
