#!/usr/bin/env bash
# End-to-end smoke tests for tk. Runs in a throwaway TK_HOME.  Usage: tests/run.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TK="$ROOT/bin/tk"
export TK_HOME; TK_HOME="$(mktemp -d)"
export NO_COLOR=1
trap 'rm -rf "$TK_HOME"' EXIT
pass=0; fail=0
t() { # t "<name>" <cmd...>
  local name="$1"; shift
  if out="$("$@" 2>&1)"; then pass=$((pass+1)); printf 'ok   %s\n' "$name"
  else fail=$((fail+1)); printf 'FAIL %s\n%s\n' "$name" "$out" | sed 's/^/     /'; fi
}
has() { grep -q -- "$1" "$2"; }

t "init with examples"        "$TK" init --examples
t "examples listed"           bash -c "'$TK' list --names | grep -qx git-sweep"
t "new tool"                  "$TK" new hello -d "Say hello" -w "greeting someone" -t demo -c 'echo hello'
t "run tool with args"        bash -c "[ \"\$('$TK' run hello world)\" = 'hello world' ]"
t "--help reads header"       bash -c "'$TK' run hello --help | grep -q 'Say hello'"
t "duplicate refused"         bash -c "! '$TK' new hello 2>/dev/null"
t "invalid name refused"      bash -c "! '$TK' new Bad_Name 2>/dev/null"
t "alias add"                 "$TK" alias add ll 'ls -la'
t "alias import from stdin"   bash -c "printf '%s\n' \"alias gs='git status -sb'\" \"alias it='echo \\\"it'\\\\''s\\\"'\" 'alias g.=git' 'alias up=\"echo up\"  # c' | '$TK' alias import - -t shell"
t "alias quote unescape"      bash -c "[ \"\$('$TK' run it)\" = \"it's\" ]"
t "alias name slugified"      "$TK" info g
t "double-quoted alias"       bash -c "[ \"\$('$TK' run up x)\" = 'up x' ]"
t "import tag applied"        bash -c "'$TK' list --tag shell --names | grep -qx gs"
t "workflow create"           "$TK" workflow greet2 hello "hello again" -d "Greet twice" -w "testing"
t "workflow requires"         has '# @requires: hello' "$TK_HOME/tools/greet2.sh"
t "workflow runs"             bash -c "[ \"\$('$TK' run greet2 2>/dev/null)\" = \"\$(printf 'hello\nhello again')\" ]"
t "workflow --from"           bash -c "[ \"\$('$TK' run greet2 --from 2 2>/dev/null)\" = 'hello again' ]"
t "workflow --dry-run"        bash -c "[ -z \"\$('$TK' run greet2 --dry-run 2>/dev/null)\" ]"
t "tag edit"                  "$TK" tag hello +x -demo
t "tag result"                bash -c "[ \"\$('$TK' tag hello)\" = x ]"
t "json list"                 bash -c "'$TK' list --json | python3 -c 'import json,sys; assert len(json.load(sys.stdin))>5'"
printf '#!/bin/bash\necho adopted "$@"\n' >"$TK_HOME/old-script.sh"
t "adopt script"              "$TK" adopt "$TK_HOME/old-script.sh" -d "Legacy script" -w "legacy"
t "adopted runs"              bash -c "[ \"\$('$TK' run old-script 1)\" = 'adopted 1' ]"
t "skill new w/ members"      "$TK" skill new greetings greet2 tag:shell -d "Greeting and shell shortcuts. Use when testing."
t "skill reserved name"       bash -c "! '$TK' skill new my-claude-tools 2>/dev/null"
t "skill resolves deps"       bash -c "'$TK' skill show greetings | grep -q '^    hello '"
t "skill build --zip"         "$TK" skill build greetings --zip
S="$TK_HOME/dist/skills/greetings"
t "SKILL.md frontmatter"      bash -c "head -3 '$S/SKILL.md' | grep -q '^name: greetings$'"
t "scripts bundled (+dep)"    test -x "$S/scripts/hello.sh" -a -x "$S/scripts/greet2.sh" -a -x "$S/scripts/gs.sh"
t "bundled workflow runs"     bash -c "cd '$S' && [ \"\$(bash scripts/greet2.sh 2>/dev/null | head -1)\" = hello ]"
t "zip created"               test -f "$TK_HOME/dist/skills/greetings.zip"
t "notes comment stripped"    bash -c "! grep -q '<!--' '$S/SKILL.md'"
t "auto description"          bash -c "'$TK' skill from extract --zip && grep -q 'description: \"CLI utilities: extract' '$TK_HOME/dist/skills/extract/SKILL.md'"
t "skill remove member"       "$TK" skill remove greetings tag:shell
t "skill install"             "$TK" skill install greetings --dest "$TK_HOME/installed"
t "installed SKILL.md"        test -f "$TK_HOME/installed/greetings/SKILL.md"
t "example skill builds"      "$TK" skill build git-hygiene
t "mv updates membership"     bash -c "'$TK' mv greet2 greet-twice && grep -qx greet-twice '$TK_HOME/skills/greetings/members'"
t "link to PATH dir"          "$TK" link --dest "$TK_HOME/bin"
t "linked workflow runs"      bash -c "[ \"\$('$TK_HOME/bin/greet-twice' 2>/dev/null | head -1)\" = hello ]"
t "extend command"            bash -c "'$TK' extend stats && '$TK' stats a 2>&1 | grep -q 'called with: a'"
t "doctor passes"             "$TK" doctor
t "rm tool"                   "$TK" rm ll -y
printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
