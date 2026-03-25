#!/usr/bin/env bats

setup() {
    if ! command -v nu &>/dev/null; then
        skip "nushell not installed"
    fi
    export TEST_DIR="$(mktemp -d)"
    export TEST_ALIASES_DIR="$TEST_DIR/.config/dotrun/aliases"
    mkdir -p "$TEST_ALIASES_DIR"
}

teardown() {
    rm -rf "$TEST_DIR"
}

@test "POSIX .aliases file parses without error" {
    echo "alias greet='echo hello'" > "$TEST_ALIASES_DIR/test.aliases"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/aliases.nu
    "
    [ "$status" -eq 0 ]
}

@test "POSIX .aliases with double quotes parses without error" {
    echo 'alias greet="echo hello"' > "$TEST_ALIASES_DIR/test.aliases"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/aliases.nu
    "
    [ "$status" -eq 0 ]
}

@test "skips comment lines without error" {
    printf "# this is a comment\nalias greet='echo hello'" > "$TEST_ALIASES_DIR/test.aliases"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/aliases.nu
    "
    [ "$status" -eq 0 ]
}

@test "skips empty lines without error" {
    printf "\n\nalias greet='echo hello'\n\n" > "$TEST_ALIASES_DIR/test.aliases"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/aliases.nu
    "
    [ "$status" -eq 0 ]
}

@test "handles missing aliases directory gracefully" {
    run nu -c "
        \$env.HOME = '$(mktemp -d)'
        source core/shared/dotrun/shell/nu/aliases.nu
    "
    [ "$status" -eq 0 ]
}
