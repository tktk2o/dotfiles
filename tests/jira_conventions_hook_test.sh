#!/bin/bash
# Invariant: jira-conventions.sh nudges (never denies) before a jira write,
# also for subagents, and stays silent without the local doc.

set -u

HOOK="claude/hooks/jira-conventions.sh"
SETTINGS="claude/settings.json"
fail=0

home="$(mktemp -d)"
mkdir -p "$home/.claude/local"
: >"$home/.claude/local/jira.md"
bare_home="$(mktemp -d)"

run_hook() {
    local h="$1" json="$2"
    printf '%s' "$json" | HOME="$h" XDG_STATE_HOME="$h/state" bash "$HOOK"
}

bash_json() {
    jq -cn --arg c "$2" --arg s "$1" '{session_id:$s,tool_name:"Bash",tool_input:{command:$c}}'
}

expect_ctx() {
    local label="$1" out="$2"
    if printf '%s' "$out" | jq -e '.hookSpecificOutput.additionalContext | length > 0' >/dev/null 2>&1 &&
        ! printf '%s' "$out" | jq -e '.hookSpecificOutput.permissionDecision' >/dev/null 2>&1; then
        echo "OK: $label"
    else
        echo "FAIL: $label (out='$out')"
        fail=1
    fi
}

expect_silent() {
    local label="$1" out="$2"
    if [ -z "$out" ]; then
        echo "OK: $label"
    else
        echo "FAIL: $label (out='$out')"
        fail=1
    fi
}

expect_ctx "jira create nudges" "$(run_hook "$home" "$(bash_json s1 'jira create -p X -s Task')")"
expect_ctx "jira create nudges every time" "$(run_hook "$home" "$(bash_json s1 'jira create -p X -s Task')")"
expect_ctx "rtk-prefixed jira create nudges" "$(run_hook "$home" "$(bash_json s1 'rtk jira create -p X')")"
expect_ctx "jira create after && nudges" "$(run_hook "$home" "$(bash_json s1 'echo hi && jira create -p X')")"

expect_ctx "first jira edit nudges" "$(run_hook "$home" "$(bash_json s2 'jira edit K-1 --fix-version v')")"
expect_silent "second jira edit in same session is silent" "$(run_hook "$home" "$(bash_json s2 'jira edit K-1 --fix-version v')")"

expect_ctx "jira edit with agent_id nudges" "$(run_hook "$home" "$(jq -cn '{session_id:"s3",agent_id:"a1",tool_name:"Bash",tool_input:{command:"jira edit K-1"}}')")"
expect_ctx "main thread edit is independent of the agent's" "$(run_hook "$home" "$(bash_json s3 'jira edit K-1')")"

expect_silent "jira get is silent" "$(run_hook "$home" "$(bash_json s4 'jira get K-1')")"
expect_silent "jira comment add is silent" "$(run_hook "$home" "$(bash_json s4 'jira comment add K-1 hi')")"
expect_silent "ls is silent" "$(run_hook "$home" "$(bash_json s4 'ls')")"
expect_silent "non-Bash tool is silent" "$(run_hook "$home" "$(jq -cn '{session_id:"s4",tool_name:"Read",tool_input:{command:"jira create"}}')")"
expect_silent "missing jira.md is silent" "$(run_hook "$bare_home" "$(bash_json s5 'jira create -p X')")"

if jq -e '.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[] | select(.type == "command") | .command' "$SETTINGS" 2>/dev/null | grep -q 'jira-conventions.sh'; then
    echo "OK: $SETTINGS wires jira-conventions.sh into hooks.PreToolUse"
else
    echo "FAIL: $SETTINGS does not wire jira-conventions.sh"
    fail=1
fi

exit "$fail"
