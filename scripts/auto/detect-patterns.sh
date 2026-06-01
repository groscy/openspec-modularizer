#!/usr/bin/env bash
# detect-patterns.sh — UserPromptSubmit hook for automate-repeat
# Scans the current Claude Code session transcript for repeated tool-call patterns.
# Requires: jq (preferred) or falls back to grep-based extraction.

set -euo pipefail

# --- 3.2 Resolve transcript directory (Unix path encoding) ---
# Replace each / with - to match ~/.claude/projects/<encoded-cwd>/
encoded_cwd=$(echo "$PWD" | tr '/' '-')
transcript_dir="$HOME/.claude/projects/$encoded_cwd"

[ -d "$transcript_dir" ] || exit 0

# Find most recently modified .jsonl file
jsonl_file=$(find "$transcript_dir" -maxdepth 1 -name '*.jsonl' -printf '%T@ %p\n' 2>/dev/null \
    | sort -rn | head -1 | awk '{print $2}')

# Fallback for systems without GNU find -printf (macOS)
if [ -z "$jsonl_file" ]; then
    jsonl_file=$(ls -t "$transcript_dir"/*.jsonl 2>/dev/null | head -1)
fi

[ -n "$jsonl_file" ] && [ -f "$jsonl_file" ] || exit 0

# Already-reported guard (session-scoped temp file)
session_key=$(basename "$jsonl_file" .jsonl)
reported_file="${TMPDIR:-/tmp}/automate-repeat-${session_key}.txt"
touch "$reported_file"

# --- Argument shape normalization ---
normalize_shape() {
    local s="$1"
    # Glob extensions: *.ext
    s=$(echo "$s" | sed 's/\*\.[A-Za-z0-9]*/EXT/g')
    # Absolute Unix paths: /foo/bar
    s=$(echo "$s" | sed 's|/[^[:space:]]*|PATH|g')
    # Quoted strings
    s=$(echo "$s" | sed 's/"[^"]*"/STR/g; s/'"'"'[^'"'"']*'"'"'/STR/g')
    # Numeric literals
    s=$(echo "$s" | sed 's/\b[0-9][0-9]*\b/NUM/g')
    echo "${s%"${s##*[![:space:]]}"}"  # rtrim
}

fingerprint_bash() {
    local tool="$1" arg="$2"
    local normalized verb rest
    normalized=$(normalize_shape "$arg")
    verb=$(echo "$normalized" | awk '{print $1}')
    rest=$(echo "$normalized" | cut -d' ' -f2-)
    [ "$rest" = "$normalized" ] && rest=""
    echo "${tool}:${verb}:${rest}"
}

fingerprint_edit() {
    local file_path="$1" old_str="$2" new_str="$3"
    local fp os ns
    fp=$(normalize_shape "$file_path")
    os=$(normalize_shape "$old_str")
    ns=$(normalize_shape "$new_str")
    echo "Edit:${fp}:${os}→${ns}"
}

fingerprint_other() {
    local tool="$1" arg="$2"
    local normalized
    normalized=$(normalize_shape "$arg")
    echo "${tool}:${normalized}"
}

# --- Parse tool_use entries ---
declare -A counts

if command -v jq &>/dev/null; then
    # jq-based extraction (preferred)
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        # Only process assistant messages
        msg_type=$(echo "$line" | jq -r '.type // empty' 2>/dev/null)
        [ "$msg_type" = "assistant" ] || continue

        # Extract tool_use content items
        while IFS=$'\t' read -r tool_name primary_arg; do
            [ -z "$tool_name" ] && continue

            case "$tool_name" in
                Bash|PowerShell)
                    fp=$(fingerprint_bash "$tool_name" "$primary_arg")
                    ;;
                Edit)
                    # primary_arg is "file_path\told_string\tnew_string"
                    file_p=$(echo "$primary_arg" | cut -f1)
                    old_s=$(echo "$primary_arg" | cut -f2)
                    new_s=$(echo "$primary_arg" | cut -f3)
                    fp=$(fingerprint_edit "$file_p" "$old_s" "$new_s")
                    ;;
                *)
                    fp=$(fingerprint_other "$tool_name" "$primary_arg")
                    ;;
            esac

            counts["$fp"]=$(( ${counts["$fp"]:-0} + 1 ))
        done < <(echo "$line" | jq -r '
            .message.content[]?
            | select(.type == "tool_use")
            | (
                if .name == "Bash" or .name == "PowerShell" then
                    [.name, (.input.command // "")]
                elif .name == "Edit" then
                    [.name, ((.input.file_path // "") + "\t" + (.input.old_string // "") + "\t" + (.input.new_string // ""))]
                elif .input.file_path then
                    [.name, .input.file_path]
                elif .input.pattern then
                    [.name, .input.pattern]
                else
                    [.name, ((.input | to_entries | map(select(.value | type == "string")) | first | .value) // "")]
                end
            )
            | @tsv
        ' 2>/dev/null)
    done < "$jsonl_file"
else
    # Fallback: grep-based extraction for Bash/PowerShell commands only
    while IFS= read -r cmd; do
        [ -z "$cmd" ] && continue
        # Determine tool name from surrounding context (simplified: treat all as Bash)
        tool_name="Bash"
        fp=$(fingerprint_bash "$tool_name" "$cmd")
        counts["$fp"]=$(( ${counts["$fp"]:-0} + 1 ))
    done < <(grep -o '"command":"[^"]*"' "$jsonl_file" | sed 's/"command":"//;s/"$//')
fi

# Total tool call count for early-exit check
total=0
for fp in "${!counts[@]}"; do
    total=$(( total + counts["$fp"] ))
done

# --- Early-exit when total tool calls < 6 ---
[ "$total" -ge 6 ] || exit 0

# --- Find highest-count qualifying fingerprint not yet reported ---
best_fp=""
best_count=0

for fp in "${!counts[@]}"; do
    count=${counts["$fp"]}
    if [ "$count" -ge 3 ] && [ "$count" -gt "$best_count" ]; then
        if ! grep -qxF "$fp" "$reported_file" 2>/dev/null; then
            best_fp="$fp"
            best_count="$count"
        fi
    fi
done

# --- Report and update guard file ---
if [ -n "$best_fp" ]; then
    echo "$best_fp" >> "$reported_file"
    echo "AUTOMATE_SUGGESTION: \"$best_fp\" has occurred $best_count times. Consider offering to generate a script."
fi
