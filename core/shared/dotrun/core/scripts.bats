#!/usr/bin/env bats

setup() {
    export TEST_DIR="$(mktemp -d)"
    export USER_COLLECTION_SCRIPTS="$TEST_DIR/scripts"
    export USER_COLLECTION_PATH="$TEST_DIR"
    export USER_COLLECTION_HELPERS="$TEST_DIR/helpers"
    mkdir -p "$USER_COLLECTION_SCRIPTS"

    # Stubs for sourcing scripts.sh
    export SHARED_DR_PATH="$TEST_DIR/dotrun"
    export SHARED_DR_CORE_PATH="$SHARED_DR_PATH/core"
    export SHARED_DR_HELPERS_PATH="$SHARED_DR_PATH/helpers"
    export SHARED_DR_TEMPLATES_PATH="$SHARED_DR_CORE_PATH/templates"
    export TEMPLATE_NEW_SCRIPT="$SHARED_DR_TEMPLATES_PATH/script.sh"
    export COLOR_SCRIPTS=""
    export COLOR_RESET=""
    export EDITOR="true"

    source core/shared/dotrun/core/scripts.sh
}

teardown() {
    rm -rf "$TEST_DIR"
}

# --- _validate_script_file ---

@test "_validate_script_file: accepts executable file" {
    echo '#!/bin/bash' > "$TEST_DIR/good.sh"
    chmod +x "$TEST_DIR/good.sh"
    run _validate_script_file "$TEST_DIR/good.sh"
    [ "$status" -eq 0 ]
}

@test "_validate_script_file: rejects non-executable file" {
    echo '#!/bin/bash' > "$TEST_DIR/noexec.sh"
    chmod -x "$TEST_DIR/noexec.sh"
    run _validate_script_file "$TEST_DIR/noexec.sh"
    [ "$status" -eq 1 ]
    [[ "$output" == *"not executable"* ]]
}

@test "_validate_script_file: rejects broken symlink" {
    # Create a valid target, make symlink, then remove target to break it
    echo '#!/bin/bash' > "$TEST_DIR/will_delete.sh"
    chmod +x "$TEST_DIR/will_delete.sh"
    ln -s "$TEST_DIR/will_delete.sh" "$TEST_DIR/broken.sh"
    rm "$TEST_DIR/will_delete.sh"
    run _validate_script_file "$TEST_DIR/broken.sh"
    [ "$status" -eq 1 ]
}

@test "_validate_script_file: accepts valid symlink" {
    echo '#!/bin/bash' > "$TEST_DIR/target.sh"
    chmod +x "$TEST_DIR/target.sh"
    ln -s "$TEST_DIR/target.sh" "$TEST_DIR/link.sh"
    run _validate_script_file "$TEST_DIR/link.sh"
    [ "$status" -eq 0 ]
}

# --- find_script_file ---

@test "find_script_file: finds script by exact subfolder path" {
    mkdir -p "$USER_COLLECTION_SCRIPTS/work"
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/work/deploy.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/work/deploy.sh"
    run find_script_file "work/deploy"
    [ "$status" -eq 0 ]
    [[ "$output" == *"work/deploy.sh" ]]
}

@test "find_script_file: finds script by basename fallback" {
    mkdir -p "$USER_COLLECTION_SCRIPTS/nested"
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/nested/hello.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/nested/hello.sh"
    run find_script_file "hello"
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello.sh" ]]
}

@test "find_script_file: finds script at root level" {
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/greet.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/greet.sh"
    run find_script_file "greet"
    [ "$status" -eq 0 ]
    [[ "$output" == *"greet.sh" ]]
}

@test "find_script_file: returns nothing for missing script" {
    run find_script_file "nonexistent"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "find_script_file: rejects non-executable via subfolder path" {
    mkdir -p "$USER_COLLECTION_SCRIPTS/work"
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/work/locked.sh"
    chmod -x "$USER_COLLECTION_SCRIPTS/work/locked.sh"
    run find_script_file "work/locked"
    [ "$status" -eq 1 ]
    [[ "$output" == *"not executable"* ]]
}

@test "find_script_file: rejects non-executable via basename fallback" {
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/locked.sh"
    chmod -x "$USER_COLLECTION_SCRIPTS/locked.sh"
    run find_script_file "locked"
    [ "$status" -eq 1 ]
    [[ "$output" == *"not executable"* ]]
}

@test "find_script_file: skips hidden directories" {
    mkdir -p "$USER_COLLECTION_SCRIPTS/.hidden"
    echo '#!/bin/bash' > "$USER_COLLECTION_SCRIPTS/.hidden/secret.sh"
    chmod +x "$USER_COLLECTION_SCRIPTS/.hidden/secret.sh"
    run find_script_file "secret"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

# --- validate_script_name ---

@test "validate_script_name: accepts valid name" {
    run validate_script_name "my-script"
    [ "$status" -eq 0 ]
}

@test "validate_script_name: accepts name with slashes" {
    run validate_script_name "work/deploy"
    [ "$status" -eq 0 ]
}

@test "validate_script_name: rejects empty name" {
    run validate_script_name ""
    [ "$status" -eq 1 ]
    [[ "$output" == *"cannot be empty"* ]]
}

@test "validate_script_name: rejects special characters" {
    run validate_script_name "my script"
    [ "$status" -eq 1 ]
    [[ "$output" == *"invalid characters"* ]]
}
