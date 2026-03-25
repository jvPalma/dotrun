#!/usr/bin/env bats

setup() {
    export TEST_DIR="$(mktemp -d)"
    export USER_COLLECTION_SCRIPTS="$TEST_DIR/scripts"
    mkdir -p "$USER_COLLECTION_SCRIPTS"

    # Stubs for sourcing scripts.sh
    export SHARED_DR_PATH="$TEST_DIR/dotrun"
    export SHARED_DR_CORE_PATH="$SHARED_DR_PATH/core"
    export SHARED_DR_HELPERS_PATH="$SHARED_DR_PATH/helpers"
    export SHARED_DR_TEMPLATES_PATH="$SHARED_DR_CORE_PATH/templates"
    export TEMPLATE_NEW_SCRIPT="$SHARED_DR_TEMPLATES_PATH/script.sh"
    export TEMPLATE_NEW_SCRIPT_NU="$SHARED_DR_TEMPLATES_PATH/script.nu"
    export COLOR_SCRIPTS=""
    export COLOR_RESET=""
    export EDITOR="true"
}

teardown() {
    rm -rf "$TEST_DIR"
}

skip_if_no_nu() {
    if ! command -v nu &>/dev/null; then
        skip "nushell not installed"
    fi
}

@test "find_script_file: explicit .sh extension finds .sh file" {
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/hello.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.sh"

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.sh" ]]
}

@test "find_script_file: explicit .nu extension finds .nu file" {
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/hello.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.nu"

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello.nu"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.nu" ]]
}

@test "find_script_file: bare name from nushell prefers .nu" {
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/hello.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.sh"
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/hello.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.nu"

    _detect_caller_shell() { echo "nu"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.nu" ]]
}

@test "find_script_file: bare name from bash prefers .sh" {
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/hello.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.sh"
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/hello.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.nu"

    _detect_caller_shell() { echo "bash"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.sh" ]]
}

@test "find_script_file: subfolder path from nushell prefers .nu" {
    mkdir -p "$USER_COLLECTION_SCRIPTS/work"
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/work/deploy.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/work/deploy.sh"
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/work/deploy.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/work/deploy.nu"

    _detect_caller_shell() { echo "nu"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "work/deploy"
    [ "$status" -eq 0 ]
    [[ "$output" == *"deploy.nu" ]]
}

@test "find_script_file: subfolder path from bash prefers .sh" {
    mkdir -p "$USER_COLLECTION_SCRIPTS/work"
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/work/deploy.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/work/deploy.sh"
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/work/deploy.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/work/deploy.nu"

    _detect_caller_shell() { echo "bash"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "work/deploy"
    [ "$status" -eq 0 ]
    [[ "$output" == *"deploy.sh" ]]
}

@test "find_script_file: bare name falls back to .sh when .nu missing" {
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/hello.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.sh"

    _detect_caller_shell() { echo "nu"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.sh" ]]
}

@test "find_script_file: bare name falls back to .nu when .sh missing" {
    echo 'def main [] {}' > "$USER_COLLECTION_SCRIPTS/hello.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/hello.nu"

    _detect_caller_shell() { echo "bash"; }
    export -f _detect_caller_shell

    source core/shared/dotrun/core/scripts.sh
    run find_script_file "hello"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.nu" ]]
}

@test "run_script: .sh file is executed with bash" {
    echo '#!/bin/bash
echo "hello from bash"' > "$USER_COLLECTION_SCRIPTS/greet.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/greet.sh"

    _detect_caller_shell() { echo "bash"; }
    export -f _detect_caller_shell
    export USER_COLLECTION_PATH="$TEST_DIR"

    source core/shared/dotrun/core/scripts.sh
    run run_script "greet"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello from bash"* ]]
}

@test "run_script: .nu file is executed with nu interpreter" {
    skip_if_no_nu
    echo 'def main [] { print "hello from nu" }' > "$USER_COLLECTION_SCRIPTS/greet.nu"
    chmod +x "$USER_COLLECTION_SCRIPTS/greet.nu"

    _detect_caller_shell() { echo "nu"; }
    export -f _detect_caller_shell
    export USER_COLLECTION_PATH="$TEST_DIR"

    source core/shared/dotrun/core/scripts.sh
    run run_script "greet"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello from nu"* ]]
}
