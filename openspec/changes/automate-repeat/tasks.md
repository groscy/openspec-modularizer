## 1. Skill Definition File

- [x] 1.1 Create `skills/` directory at project root if it does not exist
- [x] 1.2 Create `skills/automate-repeat.md` with skill metadata, subcommand descriptions (`detect`, `generate`, `init`), and the AUTOMATE_SUGGESTION protocol Claude must follow when it sees the injection marker

## 2. Pattern Detection Hook Script — Windows

- [x] 2.1 Create `scripts/auto/detect-patterns.ps1` that resolves the current project's transcript directory by encoding `$PWD` to the `~/.claude/projects/<hash>/` format
- [x] 2.2 Implement transcript scanning: find most recently modified `.jsonl`, parse lines for `tool_use` entries, extract `name` and primary `input` argument
- [x] 2.3 Implement argument shape normalization (replace extensions → `EXT`, paths → `PATH`, quoted strings → `STR`, numbers → `NUM`)
- [x] 2.4 Implement fingerprint counting and early-exit when total tool calls < 6
- [x] 2.5 Implement already-reported guard: write reported fingerprints to a session-scoped temp file; skip re-reporting on subsequent hook runs
- [x] 2.6 Emit `AUTOMATE_SUGGESTION` stdout message when threshold of 3 is reached for first time

## 3. Pattern Detection Hook Script — Unix

- [x] 3.1 Create `scripts/auto/detect-patterns.sh` implementing the same logic as the PowerShell script using bash + `jq` (or pure bash JSON parsing if `jq` is absent)
- [x] 3.2 Ensure the shell script handles the `~/.claude/projects/` path encoding for Unix separators
- [x] 3.3 Add note to skill definition about `jq` dependency and fallback behavior

## 4. Script Generation Logic (in skill definition)

- [x] 4.1 Document the runtime probe sequence in `skills/automate-repeat.md`: PowerShell → bash → Python → Node
- [x] 4.2 Document the script generation prompt template Claude uses when user accepts: fingerprint + all matched example arguments → parameterized script
- [x] 4.3 Document the output path convention: `scripts/auto/<kebab-fingerprint>.<ext>`
- [x] 4.4 Document the `scripts/auto/` directory creation step (create if absent before writing)

## 5. Init Subcommand

- [x] 5.1 Document `init` subcommand steps in `skills/automate-repeat.md`: detect OS, create hook script, register in `settings.json`, patch sibling skills
- [x] 5.2 Implement OS detection branch: check `$env:OS` (Windows) vs `uname` output
- [x] 5.3 Implement `settings.json` patching: read file, merge `hooks.UserPromptSubmit` entry, write back; guard against duplicate registration
- [x] 5.4 Implement sibling skill scanning: glob `skills/*.md`, skip `automate-repeat.md`, append awareness block if marker absent
- [x] 5.5 Implement init summary output listing all actions taken or skipped

## 6. Skill Ecosystem Awareness

- [x] 6.1 Write the awareness block text that `init` appends to sibling skills (delimited by `<!-- automate-repeat-awareness -->` markers)
- [x] 6.2 Verify awareness block instructs sibling skills to defer to automate-repeat rather than suggesting automation themselves

## 7. Validation

- [x] 7.1 Manually test pattern detection by running `detect-patterns.ps1` against a real session transcript that contains 3+ similar Bash calls; confirm correct output
- [x] 7.2 Manually test that running `init` on a project with no hooks produces correct `settings.json` diff
- [x] 7.3 Manually test idempotency: run `init` twice, confirm `settings.json` and skill files are not double-patched
- [x] 7.4 Manually test the full flow: trigger the hook, accept the offer, confirm script saved to `scripts/auto/`
- [x] 7.5 Verify the early-exit optimization: craft a transcript with 4 tool calls and confirm the script exits with no output
