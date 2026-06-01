## ADDED Requirements

### Requirement: Session transcript location
The skill SHALL locate the current session's JSONL transcript by finding the most recently modified `.jsonl` file under `~/.claude/projects/<encoded-cwd>/`, where `<encoded-cwd>` is the current working directory path with path separators replaced by `-` and colons removed (e.g., `C:\Users\x\project` → `C--Users-x-project`).

#### Scenario: Transcript found for current session
- **WHEN** the detect-patterns script runs in a project directory with an active session
- **THEN** it locates exactly one `.jsonl` file matching the most recent modification timestamp in the encoded project directory

#### Scenario: No transcript exists yet
- **WHEN** the detect-patterns script runs before any tool calls have been made
- **THEN** it exits silently with no output and exit code 0

### Requirement: Tool call extraction
The skill SHALL parse `tool_use` entries from the JSONL transcript by reading lines where `message.content` contains objects with `"type":"tool_use"`, extracting the `name` field and the primary string argument from `input`.

#### Scenario: Bash tool call extracted
- **WHEN** an assistant message contains a `tool_use` entry with `name: "Bash"` and `input.command: "mv *.txt *.md"`
- **THEN** the extractor yields the pair `("Bash", "mv *.txt *.md")`

#### Scenario: Non-tool-call lines skipped
- **WHEN** a JSONL line is a user message, metadata entry, or assistant text block
- **THEN** the extractor produces no output for that line

### Requirement: Argument shape fingerprinting
The skill SHALL normalize tool call arguments into a shape fingerprint by:
1. Replacing file extensions (`*.ext`, `.ext`) with the token `EXT`
2. Replacing absolute and relative file paths with `PATH`
3. Replacing quoted string literals with `STR`
4. Replacing numeric literals with `NUM`
5. Retaining the base command verb (first token of a Bash command)

The fingerprint format SHALL be `<tool-name>:<base-verb>:<normalized-shape>`.

#### Scenario: Two extension-rename commands yield same fingerprint
- **WHEN** the transcript contains `Bash("mv *.txt *.md")` and `Bash("mv *.log *.bak")`
- **THEN** both produce fingerprint `Bash:mv:EXT EXT`

#### Scenario: Different base verbs produce different fingerprints
- **WHEN** the transcript contains `Bash("mv *.txt *.md")` and `Bash("cp *.txt /backup/")`
- **THEN** they produce `Bash:mv:EXT EXT` and `Bash:cp:EXT PATH` respectively

#### Scenario: Edit tool call fingerprinted
- **WHEN** the transcript contains `Edit(file_path="/src/foo.ts", old_string="import X", new_string="import {X}")`
- **THEN** the fingerprint is `Edit:PATH:STR→STR`

### Requirement: Threshold detection and suggestion injection
The skill SHALL count occurrences of each fingerprint within the current session transcript. When any fingerprint reaches a count of 3 or more, and that threshold has not already been reported in a prior hook run during the same session, the script SHALL print a suggestion message to stdout in the format:

```
AUTOMATE_SUGGESTION: "<fingerprint>" has occurred <count> times. Consider offering to generate a script.
```

Only the highest-count qualifying fingerprint SHALL be reported per hook invocation.

#### Scenario: Third occurrence triggers output
- **WHEN** fingerprint `Bash:mv:EXT EXT` appears 3 times in the transcript
- **THEN** the script prints `AUTOMATE_SUGGESTION: "Bash:mv:EXT EXT" has occurred 3 times. Consider offering to generate a script.`

#### Scenario: Second occurrence produces no output
- **WHEN** fingerprint `Bash:mv:EXT EXT` appears exactly 2 times
- **THEN** the script produces no stdout output

#### Scenario: Already-reported pattern not re-reported
- **WHEN** a fingerprint was reported in a previous hook invocation this session and still has count >= 3
- **THEN** the script produces no stdout output for that fingerprint (avoiding repeated interruptions)

### Requirement: Early-exit optimization
The script SHALL skip all processing and exit silently when the total number of `tool_use` entries in the transcript is fewer than 6, since it is mathematically impossible for any fingerprint to have reached the threshold of 3.

#### Scenario: Sparse transcript skipped
- **WHEN** the transcript contains 4 tool calls total
- **THEN** the script exits immediately with no output
