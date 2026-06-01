## Context

Claude Code sessions accumulate tool calls in a JSONL transcript at `~/.claude/projects/<project-hash>/<session-id>.jsonl`. Each assistant turn emits structured `tool_use` entries with a `name` and `input` object. This structure is machine-readable without any LLM involvement.

The goal is a skill that watches this transcript passively, recognizes when the same *shape* of operation recurs three times, and offers to convert it into a reusable shell script — eliminating future token spend on that task entirely.

No hooks are pre-registered on install. The `init` subcommand is the explicit opt-in step that wires everything up.

## Goals / Non-Goals

**Goals:**
- Zero-LLM-cost detection: transcript scanning runs entirely in PowerShell/bash
- One-LLM-call script generation: only fires when the user accepts the offer
- Cross-platform: PowerShell on Windows, bash on Linux/Mac, with Python/Node as fallback
- Skill ecosystem integration: `init` patches sibling skills in `skills/` to be aware of this one
- Self-contained in project: all files live under `skills/` and `scripts/auto/`

**Non-Goals:**
- Cross-session memory (strictly within one terminal invocation)
- Semantic/NLP analysis of prompt text (only tool calls are fingerprinted)
- Auto-running generated scripts (user always runs them manually)
- Detecting patterns that span multiple different tool types (e.g., a workflow that uses Read then Edit then Bash)

## Decisions

### D1: Fingerprint tool calls, not prompt text

Tool calls are structured JSON with a consistent schema. User prompts are freeform natural language — matching them reliably requires an LLM call, which defeats the token-saving goal. Fingerprinting `tool_use` entries with regex is deterministic, cheap, and precise enough to catch the patterns that matter (repeated file operations, repeated shell commands, repeated edits of the same shape).

**Alternative considered**: Embed user prompts and cluster by cosine similarity. Rejected: requires a model call on every turn.

### D2: UserPromptSubmit hook, not Stop hook

`UserPromptSubmit` fires before Claude processes the incoming message. The hook output is injected into the prompt context, so Claude sees the `AUTOMATE_SUGGESTION` marker *in the same turn* it would normally answer the user's request — and can lead its response with the automation offer.

A `Stop` hook fires after Claude responds, making the suggestion appear one turn later with no connection to what triggered it.

**Alternative considered**: Stop hook. Rejected: one-turn delay degrades UX.

### D3: Argument shape normalization via regex

The fingerprint for a Bash tool call is: `<base-command>:<arg-shape>`, where arg-shape replaces specific values with typed tokens:
- File extensions → `EXT`
- File paths → `PATH`
- Quoted strings → `STR`
- Numbers → `NUM`

Example: `mv *.txt *.md` and `mv *.log *.bak` both normalize to `bash:mv:EXT→EXT`.

This keeps the false-positive rate low while catching genuinely parameterized repetitions.

**Alternative considered**: Full command string similarity (Levenshtein distance). Rejected: slower, more complex, and less interpretable.

### D4: skills/ directory for the skill definition

The skill file lives at `skills/automate-repeat.md` rather than `.claude/commands/` (global) or `.claude/skills/` (framework-managed). This keeps it project-local, version-controlled alongside the codebase, and consistent with the project's convention of housing skills in `skills/`.

### D5: init is explicit, not automatic

The hook registration and sibling skill patching happen only when the user runs `/automate-repeat init`. This avoids surprising changes to `settings.json` and other skill files on install. It also makes the setup reversible and auditable.

## Risks / Trade-offs

- **False positives on common commands** → Mitigation: normalize aggressively (strip paths, extensions, quoted args); require the *varying* argument to differ across occurrences (same shape + same command = not a pattern, just repetition).
- **Hook overhead on large transcripts** → Mitigation: skip processing if transcript has fewer than 6 tool calls (can't hit threshold); early-exit as soon as first qualifying pattern is found.
- **skills/ patching breaks sibling skills** → Mitigation: appended section is clearly delimited with a header comment; `init` checks for the header before patching (idempotent); easy to manually remove.
- **Session ID not available in hook env** → Mitigation: hook resolves current session by finding the most recently modified `.jsonl` in the project's transcript directory, using the project path derived from `$PWD`.

## Open Questions

- Should the generated script also be offered as a Claude Code hook (so it auto-runs on matching prompts in future sessions), or just as a standalone file the user invokes manually?
- Should `init` create a `scripts/auto/` directory README explaining the generated scripts, or keep it silent?
