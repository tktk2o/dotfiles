#!/bin/bash
# Nudges (never denies) before a `jira create` / `jira edit` so the machine-local
# conventions doc gets read first. Unlike scan-budget.sh this also fires for
# subagents: they are the ones that actually type these commands.
set -u

doc="$HOME/.claude/local/jira.md"
[ -f "$doc" ] || exit 0

input=$(cat)

tool=$(printf '%s' "$input" | jq -r '.tool_name // empty' 2>/dev/null)
[ "$tool" = "Bash" ] || exit 0

cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)
case "$cmd" in *jira*) ;; *) exit 0 ;; esac

strip_prefix() {
    local seg="$1"
    seg="${seg#"${seg%%[![:space:]]*}"}"
    while true; do
        case "$seg" in
            rtk\ *) seg="${seg#rtk }" ;;
            sudo\ *) seg="${seg#sudo }" ;;
            [A-Za-z_][A-Za-z0-9_]*=*\ *) seg="${seg#*=*[[:space:]]}" ;;
            *) break ;;
        esac
        seg="${seg#"${seg%%[![:space:]]*}"}"
    done
    printf '%s' "$seg"
}

# prints "create" or "edit" for the strongest jira write found; create wins
jira_write_kind() {
    local seg first second kind=""
    while IFS= read -r seg; do
        seg=$(strip_prefix "$seg")
        read -r first second _ <<<"$seg"
        [ "$first" = "jira" ] || continue
        case "$second" in
            create)
                printf 'create'
                return 0
                ;;
            edit) kind="edit" ;;
        esac
    done <<<"$(printf '%s' "$1" | tr '|&;' '\n')"
    printf '%s' "$kind"
}

kind=$(jira_write_kind "$cmd")
[ -n "$kind" ] || exit 0

if [ "$kind" = "edit" ]; then
    session_id=$(printf '%s' "$input" | jq -r '.session_id // "unknown"' 2>/dev/null)
    agent_id=$(printf '%s' "$input" | jq -r '.agent_id // "main"' 2>/dev/null)

    state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/claude/jira-conventions"
    mkdir -p "$state_dir" 2>/dev/null
    find "$state_dir" -type f -mtime +2 -delete 2>/dev/null

    # session_id / agent_id come from untrusted JSON; keep them inside state_dir
    seen_file="$state_dir/$(printf '%s__%s' "$session_id" "$agent_id" | tr -c 'A-Za-z0-9._-' '_')"
    [ -e "$seen_file" ] && exit 0
    : >"$seen_file"
fi

jq -cn --arg ctx "Before writing to JIRA, read ~/.claude/local/jira.md. If you have not read it yet, read it now, then check that this command did not omit any field that document requires (fix version, team, assignee, sprint, parent, or whatever it lists), and fill any gap right after with \`jira edit\`. When you delegate JIRA work to a subagent, put the path of that document in its prompt." \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", additionalContext: $ctx}}'

exit 0
