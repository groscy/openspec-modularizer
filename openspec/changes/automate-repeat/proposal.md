## Why

Every time Claude performs a task manually that could have been a shell script, it burns tokens that add up across a session. This change introduces a skill that detects repeated tool-call patterns, identifies the scriptable shape, and offers to generate a reusable script — converting future repetitions from token-cost operations into zero-cost script invocations.

## What Changes

- New skill file at `skills/automate-repeat.md` with subcommands `detect`, `generate`, and `init`
- `init` subcommand registers a `UserPromptSubmit` hook (`scripts/auto/detect-patterns.ps1` / `.sh`) in `.claude/settings.json` and patches awareness into other skills in `skills/`
- `detect-patterns` hook script: parses the current session JSONL transcript, fingerprints tool calls, and injects an `AUTOMATE_SUGGESTION` message when a pattern crosses the 3-occurrence threshold
- Script generation path: one LLM call produces a parameterized script saved to `scripts/auto/<pattern-name>.<ext>`, chosen based on available runtimes on the host
- No LLM tokens consumed during detection — pure shell script on every prompt

## Capabilities

### New Capabilities

- `pattern-detection`: Session-scoped JSONL transcript scanning that fingerprints tool calls and counts recurrences without LLM involvement
- `script-generation`: On-demand generation of a parameterized script from a detected pattern, in the best available host language
- `skill-init`: Subcommand that wires the detection hook into `.claude/settings.json` and makes sibling skills in `skills/` aware of the automate-repeat skill

### Modified Capabilities

## Impact

- Adds `skills/automate-repeat.md` — new skill definition file
- Adds `scripts/auto/detect-patterns.ps1` (Windows) and `scripts/auto/detect-patterns.sh` (Unix) — hook scripts run on every prompt
- Modifies `.claude/settings.json` — appends a `UserPromptSubmit` hook entry (only after `init` is run)
- May patch other files under `skills/` — `init` appends awareness text to sibling skill definitions
- No changes to existing application code; purely additive
