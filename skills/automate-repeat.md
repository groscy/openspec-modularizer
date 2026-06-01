---
name: automate-repeat
description: Detects repeated tool-call patterns in the session transcript and offers to generate reusable scripts. Subcommands: detect, generate, init.
dependencies:
  unix: jq (preferred) or bash built-ins; falls back to grep-based extraction when jq is absent
---

# automate-repeat

Watches the session transcript for repeated tool-call shapes and converts them into reusable shell scripts — turning future repetitions from token-cost operations into zero-cost script invocations.

## Subcommands

Invoke as `/automate-repeat <subcommand>`. Arguments after the subcommand name are passed through.

---

## AUTOMATE_SUGGESTION Protocol

When you see a line matching this pattern injected into the prompt context (via the UserPromptSubmit hook):

```
AUTOMATE_SUGGESTION: "<fingerprint>" has occurred <N> times. Consider offering to generate a script.
```

**Before answering the user's main question**, lead with the automation offer:

1. Parse the fingerprint (e.g., `Bash:mv:EXT EXT`) to describe the detected pattern in plain English.
2. Retrieve all matching tool-call examples from the transcript context (the actual commands that produced this fingerprint).
3. Show the examples and count.
4. State the output file path: `scripts/auto/<kebab-fingerprint>.<ext>` (use the runtime probe below to pick `<ext>`).
5. Ask: "Want me to generate this script?"
6. **If yes**: execute the `generate` flow below.
7. **If no**: acknowledge and answer the original question without generating anything.

---

## Subcommand: detect

Manually trigger pattern detection and display current patterns.

**Steps:**

1. Run the detect-patterns script for the current OS:
   - Windows: `powershell -NonInteractive -File scripts/auto/detect-patterns.ps1`
   - Unix: `bash scripts/auto/detect-patterns.sh`
2. If the script is not installed, read the transcript inline (see `init` to install).
3. Display all fingerprints with count ≥ 2, sorted by count descending.
4. Highlight any that have crossed the automation threshold (≥ 3).

---

## Subcommand: generate

Generate a parameterized script for a detected pattern.

### Runtime probe sequence

Probe in priority order — select the **first available** runtime:

1. **PowerShell** — check `where.exe pwsh` or `where.exe powershell` (Windows) / `which pwsh` (Unix). Extension: `.ps1`.
2. **bash/sh** — check `which bash` (Unix only). Extension: `.sh`.
3. **Python 3** — check `which python3` or `which python`. Extension: `.py`.
4. **Node.js** — check `which node`. Extension: `.js`.

### Script generation steps

1. Identify the fingerprint and collect all matching example arguments from the transcript.
2. Derive the script name: convert fingerprint to kebab-case by lowercasing and replacing `:` and spaces with `-`, collapsing multiple hyphens.
   - Example: `Bash:mv:EXT EXT` → `bash-mv-ext`
3. Output path: `scripts/auto/<script-name>.<ext>`
4. Ensure `scripts/auto/` directory exists (create it if absent before writing).
5. Generate the script using one LLM call with this context:
   - The fingerprint
   - All matched example arguments (the actual raw values, not normalized)
   - The selected runtime
   - Instruction: produce a parameterized script with named parameters derived from the example values, a usage comment at the top, and the same operation the examples perform.
6. Write the script to the output path.
7. Confirm the path to the user.

### Generation prompt template

```
Generate a <runtime> script that automates the following repeated operation.

Pattern fingerprint: <fingerprint>
Selected runtime: <runtime>
Output file: scripts/auto/<script-name>.<ext>

Matched examples:
<list all matched raw arguments, one per line>

Requirements:
- Accept the varying parts as named parameters with sensible names derived from the examples.
- Include a usage comment or help text at the top.
- Implement the same operation the examples perform.
- Be concise — no extra error handling beyond what the examples would need.
```

---

## Subcommand: init

Wire the detection hook into the project and make sibling skills aware.

### Steps

**1. Detect OS**

Run `$env:OS` in PowerShell. If it contains "Windows" (or if running on Windows), use the Windows path. Otherwise use Unix.

Alternatively: run `uname` — if it exits with output, use Unix; if the command is not found, use Windows.

**2. Create `scripts/auto/` directory**

If `scripts/auto/` does not exist at the project root, create it.

**3. Create the hook script**

- **Windows**: write `scripts/auto/detect-patterns.ps1` (content is the PowerShell detection script).
- **Unix**: write `scripts/auto/detect-patterns.sh` then run `chmod +x scripts/auto/detect-patterns.sh`.

If the script already exists, skip creation and note it in the summary.

**4. Register in `.claude/settings.json`**

Read `.claude/settings.json` (create it with `{}` if it does not exist). Merge the following hook entry under `hooks.UserPromptSubmit`:

```json
{
  "hooks": [
    {
      "type": "command",
      "command": "powershell -NonInteractive -File scripts/auto/detect-patterns.ps1"
    }
  ]
}
```

(Use `bash scripts/auto/detect-patterns.sh` as the command on Unix.)

Guard against duplicate registration: if any existing `UserPromptSubmit` hook entry's command already contains `detect-patterns`, print "Hook already registered." and skip the write.

Preserve all existing hooks — do not overwrite or remove them.

**5. Patch sibling skills**

Glob `skills/*.md`. For each file that is NOT `automate-repeat.md`:
- Check if the file already contains `<!-- automate-repeat-awareness -->`.
- If absent, append the awareness block (see §Awareness Block below).
- If present, skip and note it in the summary.

**6. Print summary**

```
automate-repeat init complete
─────────────────────────────
Hook script:    created  |  scripts/auto/detect-patterns.ps1
settings.json:  updated  |  UserPromptSubmit hook added
Sibling skills: patched  |  skills/some-skill.md
                skipped  |  skills/already-patched.md (already had awareness block)
```

---

## Awareness Block

This block is appended by `init` to sibling skill files. It is delimited by HTML comment markers so the guard check and future removal are unambiguous.

```
---
<!-- automate-repeat-awareness -->
When you notice the user performing a task that is structurally similar to something Claude has done earlier in the session, you MAY note that the automate-repeat skill could suggest a script. Do not suggest automation yourself — defer to the automate-repeat hook which runs automatically.
<!-- /automate-repeat-awareness -->
```

The awareness block instructs sibling skills to **defer** to automate-repeat rather than suggesting automation independently. This prevents duplicate offers and ensures the hook (which has full transcript context) makes the suggestion at the right moment.
