#Requires -Version 5.1
<#
.SYNOPSIS
  Scans the current Claude Code session transcript for repeated tool-call patterns.
  Emits an AUTOMATE_SUGGESTION message when a pattern reaches the threshold.
  Designed to run as a UserPromptSubmit hook.
#>
param()

Set-StrictMode -Off
$ErrorActionPreference = 'SilentlyContinue'

# --- 2.1 Resolve transcript directory ---
# Encode $PWD to match ~/.claude/projects/<encoded-cwd>/ naming:
# Replace both : and \ with - (e.g. C:\Users\x\p → C--Users-x-p)
$encodedCwd = $PWD.Path -replace '[:\\]', '-'
$transcriptDir = Join-Path $HOME ".claude\projects\$encodedCwd"

if (-not (Test-Path $transcriptDir)) { exit 0 }

# --- 2.2 Find most recently modified .jsonl ---
$jsonlFile = Get-ChildItem -Path $transcriptDir -Filter '*.jsonl' |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if (-not $jsonlFile) { exit 0 }

# --- 2.7 Already-reported guard (session-scoped temp file) ---
$sessionKey = $jsonlFile.BaseName
$reportedFile = Join-Path $env:TEMP "automate-repeat-$sessionKey.txt"
$reported = @{}
if (Test-Path $reportedFile) {
    foreach ($fp in (Get-Content $reportedFile)) {
        if ($fp) { $reported[$fp] = $true }
    }
}

# --- 2.2 Parse tool_use entries ---
$toolCalls = [System.Collections.Generic.List[hashtable]]::new()
$lines = Get-Content -Path $jsonlFile.FullName

foreach ($line in $lines) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    try {
        $entry = $line | ConvertFrom-Json
    } catch { continue }

    if ($null -eq $entry -or $entry.type -ne 'assistant') { continue }

    $content = $entry.message.content
    if ($null -eq $content) { continue }

    foreach ($item in $content) {
        if ($item.type -ne 'tool_use') { continue }

        $toolName = [string]$item.name
        $inp = $item.input
        if ($null -eq $inp) { continue }

        # Extract primary string argument by tool type
        $primaryArg = ''
        switch ($toolName) {
            { $_ -in 'Bash', 'PowerShell' } {
                if ($inp.command) { $primaryArg = [string]$inp.command }
            }
            'Edit' {
                # Combine file_path, old_string, new_string for richer fingerprint
                $fp_  = if ($inp.file_path)  { [string]$inp.file_path  } else { '' }
                $old_ = if ($inp.old_string) { [string]$inp.old_string } else { '' }
                $new_ = if ($inp.new_string) { [string]$inp.new_string } else { '' }
                $primaryArg = "${fp_}|${old_}|${new_}"
            }
            default {
                if ($inp.file_path) { $primaryArg = [string]$inp.file_path }
                elseif ($inp.pattern) { $primaryArg = [string]$inp.pattern }
                else {
                    # First string property fallback
                    $props = $inp | Get-Member -MemberType NoteProperty
                    foreach ($prop in $props) {
                        $val = $inp.($prop.Name)
                        if ($val -is [string] -and $val) { $primaryArg = $val; break }
                    }
                }
            }
        }

        if ($primaryArg) {
            $toolCalls.Add(@{ Name = $toolName; Arg = $primaryArg })
        }
    }
}

# --- 2.4 Early-exit when total tool calls < 6 ---
if ($toolCalls.Count -lt 6) { exit 0 }

# --- 2.3 Argument shape normalization and fingerprinting ---
function Get-Fingerprint {
    param([string]$ToolName, [string]$Arg)

    if ($ToolName -eq 'Edit') {
        # Format: "file_path|old_string|new_string"
        $parts = $Arg -split '\|', 3
        $filePart = Normalize-Shape $parts[0]
        $oldPart  = Normalize-Shape (if ($parts.Count -gt 1) { $parts[1] } else { '' })
        $newPart  = Normalize-Shape (if ($parts.Count -gt 2) { $parts[2] } else { '' })
        return "Edit:${filePart}:${oldPart}→${newPart}"
    }

    $normalized = Normalize-Shape $Arg

    if ($ToolName -in 'Bash', 'PowerShell') {
        $tokens = ($normalized -split '\s+', 2)
        $verb = $tokens[0]
        $rest = if ($tokens.Count -gt 1) { $tokens[1] } else { '' }
        return "${ToolName}:${verb}:${rest}"
    }

    return "${ToolName}:${normalized}"
}

function Normalize-Shape {
    param([string]$s)

    # File glob extensions: *.ext
    $s = $s -replace '\*\.[A-Za-z0-9]+', 'EXT'
    # Standalone .ext tokens (e.g. .ps1 .md)
    $s = $s -replace '(?<=\s|^)\.[A-Za-z0-9]+(?=\s|$)', 'EXT'
    # Windows absolute paths: C:\... or C:/...
    $s = $s -replace '[A-Za-z]:[/\\][^\s]*', 'PATH'
    # Unix absolute paths: /foo/bar
    $s = $s -replace '(?<![:\w])/[^\s]+', 'PATH'
    # Relative paths: ./foo or ../foo
    $s = $s -replace '\.\.[/\\][^\s]*', 'PATH'
    $s = $s -replace '\./[^\s]+', 'PATH'
    # Quoted strings (double or single)
    $s = $s -replace '"[^"]*"', 'STR'
    $s = $s -replace "'[^']*'", 'STR'
    # Numeric literals
    $s = $s -replace '\b\d+\b', 'NUM'

    return $s.Trim()
}

# --- Count fingerprints ---
$counts = @{}
foreach ($call in $toolCalls) {
    $fp = Get-Fingerprint -ToolName $call.Name -Arg $call.Arg
    if (-not $counts.ContainsKey($fp)) { $counts[$fp] = 0 }
    $counts[$fp]++
}

# --- 2.6 Find highest-count qualifying fingerprint not yet reported ---
$bestFp    = $null
$bestCount = 0

foreach ($fp in $counts.Keys) {
    $count = $counts[$fp]
    if ($count -ge 3 -and $count -gt $bestCount -and -not $reported.ContainsKey($fp)) {
        $bestFp    = $fp
        $bestCount = $count
    }
}

# --- 2.5 / 2.6 Report and update guard file ---
if ($bestFp) {
    Add-Content -Path $reportedFile -Value $bestFp -Encoding UTF8
    Write-Output "AUTOMATE_SUGGESTION: `"$bestFp`" has occurred $bestCount times. Consider offering to generate a script."
}
