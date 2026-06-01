## ADDED Requirements

### Requirement: Host runtime detection
The skill SHALL probe the host environment for available scripting runtimes before generating a script. The priority order SHALL be:
1. PowerShell (`pwsh` or `powershell`) — checked first on all platforms
2. bash/sh — checked on Unix-like platforms
3. Python 3 (`python3` or `python`)
4. Node.js (`node`)

The first available runtime in priority order SHALL be selected for script generation.

#### Scenario: Windows host with only PowerShell available
- **WHEN** `where.exe pwsh` or `where.exe powershell` succeeds on a Windows host
- **THEN** the selected runtime is PowerShell and the output file extension is `.ps1`

#### Scenario: Linux host with bash
- **WHEN** `which bash` succeeds on a Linux/Mac host
- **THEN** the selected runtime is bash and the output file extension is `.sh`

#### Scenario: Python available after bash check fails
- **WHEN** bash is not found but `which python3` succeeds
- **THEN** the selected runtime is Python and the output file extension is `.py`

### Requirement: Parameterized script generation
When the user accepts the automation offer, the skill SHALL generate a script that:
1. Accepts the varying arguments from the matched tool calls as named parameters
2. Implements the same operation as the repeated tool calls
3. Includes a usage comment or help text at the top
4. Is saved to `scripts/auto/<pattern-name>.<ext>` relative to the project root

The pattern name SHALL be derived from the fingerprint by converting it to kebab-case (e.g., `Bash:mv:EXT EXT` → `bash-mv-ext`).

#### Scenario: Rename pattern generates parameterized PowerShell script
- **WHEN** the accepted fingerprint is `Bash:mv:EXT EXT` with examples `mv *.txt *.md` and `mv *.log *.bak`
- **THEN** `scripts/auto/bash-mv-ext.ps1` is created with parameters `$FromExt` and `$ToExt`

#### Scenario: Script saved to correct path
- **WHEN** a script is generated for pattern `Edit:PATH:STR→STR`
- **THEN** the file is created at `<project-root>/scripts/auto/edit-path-str.ps1` (or appropriate extension)

#### Scenario: scripts/auto/ directory created if absent
- **WHEN** `scripts/auto/` does not exist at generation time
- **THEN** the directory is created before writing the script file

### Requirement: Generation uses existing tool call examples as context
The script generation LLM call SHALL include the actual tool call arguments from all matched occurrences as examples, so the generated script reflects the real operation rather than an abstract interpretation of the fingerprint.

#### Scenario: Examples inform parameter naming
- **WHEN** the matched calls are `mv *.txt *.md`, `mv *.log *.bak`, `mv *.csv *.tsv`
- **THEN** the generated script uses parameter names that reflect file extension transformation (e.g., `$SourceExt`, `$TargetExt`) rather than generic names like `$Arg1`

### Requirement: User confirmation before generation
The skill SHALL NOT generate a script without explicit user confirmation. Claude SHALL present the detected pattern, show the matched examples, name the output file, and ask "Want me to generate this script?" before proceeding.

#### Scenario: User declines generation
- **WHEN** Claude presents the offer and the user says "no" or "not now"
- **THEN** no script file is created and Claude proceeds to answer the original question

#### Scenario: User accepts generation
- **WHEN** Claude presents the offer and the user says "yes"
- **THEN** Claude generates and saves the script, then confirms the output path to the user
