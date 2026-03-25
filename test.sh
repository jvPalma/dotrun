#!/usr/bin/env bash
set -euo pipefail

# DotRun Test Runner
# Discovers and runs all .bats test files

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Check for bats
if ! command -v bats &>/dev/null; then
    echo "Error: bats (Bash Automated Testing System) is not installed" >&2
    echo "Install: https://bats-core.readthedocs.io/en/stable/installation.html" >&2
    exit 1
fi

# Find all .bats files
mapfile -t test_files < <(find "$SCRIPT_DIR/core" -name "*.bats" -type f 2>/dev/null | sort)

if [[ ${#test_files[@]} -eq 0 ]]; then
    echo "No test files found"
    exit 0
fi

echo "Found ${#test_files[@]} test file(s):"
for f in "${test_files[@]}"; do
    echo "  ${f#"$SCRIPT_DIR"/}"
done
echo

# Run bats with all test files
bats "${test_files[@]}" "$@"
