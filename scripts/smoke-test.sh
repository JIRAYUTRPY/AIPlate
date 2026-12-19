#!/bin/sh
# Runs the parsers against Tests/Fixtures and checks every provider is read correctly.
set -eu
cd "$(dirname "$0")/.."
BIN="${1:-.build/debug/ClaudeSessions}"
F="$PWD/Tests/Fixtures"
export CLAUDE_CONFIG_DIR="$F/claude" CODEX_HOME="$F/codex" GEMINI_DIR="$F/gemini"

out="$("$BIN" --dump)"
echo "$out"
fail=0
check() { echo "$out" | grep -q "$1" || { echo "✗ missing: $1"; fail=1; }; }
check "parsed 3 files"
check "claude | 11111111 | fixture-claude | u:1 a:1 | claude-opus-5-5 | main | /tmp/demo"
check "codex | 22222222 | fixture-codex: write tests | u:1 a:1 | gpt-5-codex | feature/x | /tmp/demo"
check "gemini | 33333333 | fixture-gemini: explain main.go | u:1 a:1 | gemini-2.5-pro"

t="$("$BIN" --dump 11111111-1111-4111-8111-111111111111)"
echo "$t" | grep -q 'tool(name: "Bash", summary: "ls -la"' || { echo "✗ claude transcript"; fail=1; }
t="$("$BIN" --dump 22222222-2222-4222-8222-222222222222)"
echo "$t" | grep -q '→ 13 chars' || { echo "✗ codex tool output"; fail=1; }
t="$("$BIN" --dump 33333333-3333-4333-8333-333333333333)"
echo "$t" | grep -q 'ReadFile' || { echo "✗ gemini tool call"; fail=1; }

[ "$fail" = 0 ] && echo "✓ smoke test passed"
exit "$fail"
