## ADDED Requirements

### Requirement: Hook script creation
When `init` is run, the skill SHALL create the appropriate detect-patterns script for the host OS:
- Windows: `scripts/auto/detect-patterns.ps1`
- Linux/Mac: `scripts/auto/detect-patterns.sh` (with execute permission set)

The script SHALL implement all behavior described in the `pattern-detection` spec.

#### Scenario: Init on Windows creates PowerShell hook script
- **WHEN** `/automate-repeat init` is run on a Windows host
- **THEN** `scripts/auto/detect-patterns.ps1` is created in the project root

#### Scenario: Init on Linux creates bash hook script with execute permission
- **WHEN** `/automate-repeat init` is run on a Linux or Mac host
- **THEN** `scripts/auto/detect-patterns.sh` is created and `chmod +x` is applied to it

### Requirement: UserPromptSubmit hook registration
The skill SHALL register the detect-patterns script as a `UserPromptSubmit` hook in `.claude/settings.json`. If a `hooks` key does not exist, it SHALL be created. If a `UserPromptSubmit` array does not exist under `hooks`, it SHALL be created. The hook entry SHALL use the `type: "command"` format.

The skill SHALL NOT overwrite or remove any existing hooks in the file.

#### Scenario: settings.json has no existing hooks
- **WHEN** `.claude/settings.json` exists with no `hooks` key and `init` is run
- **THEN** a `hooks.UserPromptSubmit` array is added containing one entry pointing to detect-patterns

#### Scenario: settings.json already has other hooks
- **WHEN** `.claude/settings.json` already has a `hooks.Stop` entry and `init` is run
- **THEN** the `Stop` entry is preserved and `UserPromptSubmit` is added alongside it

#### Scenario: automate-repeat hook already registered
- **WHEN** `.claude/settings.json` already contains a UserPromptSubmit hook pointing to detect-patterns
- **THEN** `init` exits with a message "Hook already registered." and makes no changes

### Requirement: Sibling skill awareness patching
The skill SHALL scan `skills/` for all `.md` files (excluding `automate-repeat.md` itself), and append the following section to each file that does not already contain it:

```
---
<!-- automate-repeat-awareness -->
When you notice the user performing a task that is structurally similar to something Claude has done earlier in the session, you MAY note that the automate-repeat skill could suggest a script. Do not suggest automation yourself — defer to the automate-repeat hook which runs automatically.
<!-- /automate-repeat-awareness -->
```

#### Scenario: Sibling skill gets awareness section
- **WHEN** `skills/some-skill.md` exists and does not contain the awareness marker
- **THEN** `init` appends the awareness block to `skills/some-skill.md`

#### Scenario: Patching is idempotent
- **WHEN** `init` is run a second time on a skill that was already patched
- **THEN** the awareness block is NOT appended again (presence of `<!-- automate-repeat-awareness -->` is the guard)

#### Scenario: No sibling skills present
- **WHEN** `skills/` contains only `automate-repeat.md`
- **THEN** `init` completes successfully with a note that no sibling skills were found to patch

### Requirement: Init summary output
After completing all setup steps, `init` SHALL print a summary listing:
- Whether the hook script was created or already existed
- Whether `settings.json` was updated or already configured
- Which skill files were patched (by name) and which were skipped

#### Scenario: Full init on a fresh project
- **WHEN** `init` runs on a project with no prior setup and two sibling skills
- **THEN** output lists: hook script created, settings.json updated, two skill files patched
