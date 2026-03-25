#!/usr/bin/env bats

setup() {
    if ! command -v nu &>/dev/null; then
        skip "nushell not installed"
    fi
    export TEST_DIR="$(mktemp -d)"
    export TEST_CONFIGS_DIR="$TEST_DIR/.config/dotrun/configs"
    mkdir -p "$TEST_CONFIGS_DIR"
}

teardown() {
    rm -rf "$TEST_DIR"
}

@test "parses export KEY=value with double quotes" {
    echo 'export MY_VAR="hello"' > "$TEST_CONFIGS_DIR/test.config"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/configs.nu
        print \$env.MY_VAR
    "
    [ "$status" -eq 0 ]
    [ "$output" = "hello" ]
}

@test "parses export KEY=value with single quotes" {
    echo "export MY_VAR='hello'" > "$TEST_CONFIGS_DIR/test.config"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/configs.nu
        print \$env.MY_VAR
    "
    [ "$status" -eq 0 ]
    [ "$output" = "hello" ]
}

@test "parses unquoted export KEY=value" {
    echo "export MY_VAR=hello" > "$TEST_CONFIGS_DIR/test.config"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/configs.nu
        print \$env.MY_VAR
    "
    [ "$status" -eq 0 ]
    [ "$output" = "hello" ]
}

@test "skips comments and empty lines" {
    printf "# comment\n\nexport MY_VAR=hello\n" > "$TEST_CONFIGS_DIR/test.config"
    run nu -c "
        \$env.HOME = '$TEST_DIR'
        source core/shared/dotrun/shell/nu/configs.nu
        print \$env.MY_VAR
    "
    [ "$status" -eq 0 ]
    [ "$output" = "hello" ]
}

@test "handles missing configs directory gracefully" {
    run nu -c "
        \$env.HOME = '$(mktemp -d)'
        source core/shared/dotrun/shell/nu/configs.nu
    "
    [ "$status" -eq 0 ]
}
