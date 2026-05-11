#Requires -Version 5.1
<#
.SYNOPSIS
    Symlinks every skill in this repo into an agent's skills directory for local development.

.DESCRIPTION
    Symlinks every skill in this repo into an agent's skills directory for local development.
    For every SKILL.md found under .\skills (excluding node_modules, .deprecated, and
    .in-progress), creates a junction / symlink at <Destination>\<skill-name> pointing
    at the skill folder in this repo. After linking, edits to the SKILL.md files are
    picked up immediately by the agent.

.PARAMETER Destination
    The agent's global skills directory. Defaults to ~/.copilot/skills (GitHub Copilot).
    Examples for other agents:
      ~/.claude/skills          (Claude Code)
      ~/.codex/skills           (Codex)
      ~/.cursor/skills          (Cursor)
      ~/.config/opencode/skills (OpenCode)

.PARAMETER Force
    Overwrite existing entries (whether real directories or stale links) without prompting.

.EXAMPLE
    ./scripts/link-skills.ps1

.EXAMPLE
    ./scripts/link-skills.ps1 -Destination "$HOME/.claude/skills" -Force

.NOTES
    On Windows, creating directory symlinks requires either Developer Mode to be enabled
    or running as Administrator. If symlink creation fails, the script falls back to
    directory junctions (which work without elevation).
#>
[CmdletBinding()]
param(
    [string]$Destination = (Join-Path $HOME ".copilot/skills"),
    [switch]$Force
)

$ErrorActionPreference = "Stop"

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$skillsRoot = Join-Path $repoRoot "skills"

if (-not (Test-Path $skillsRoot)) {
    Write-Error "No skills/ directory found at $skillsRoot"
    exit 1
}

# Bail out if Destination is itself a link back into this repo, to avoid recursive
# pollution.
if (Test-Path $Destination) {
    $destItem = Get-Item -LiteralPath $Destination -Force
    if ($destItem.LinkType) {
        $resolved = (Resolve-Path -LiteralPath $destItem.Target[0]).Path
        if ($resolved -like "$repoRoot*") {
            Write-Error "Destination $Destination is a link into this repo ($resolved). Remove it and re-run."
            exit 1
        }
    }
}
else {
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
}

$skillFiles = Get-ChildItem -Path $skillsRoot -Recurse -Filter "SKILL.md" -File |
    Where-Object {
        $_.FullName -notmatch "[\\/](node_modules|\.deprecated|\.in-progress)[\\/]"
    }

if (-not $skillFiles) {
    Write-Warning "No SKILL.md files found under $skillsRoot"
    exit 0
}

foreach ($skillFile in $skillFiles) {
    $skillDir  = $skillFile.Directory
    $name      = $skillDir.Name
    $target    = Join-Path $Destination $name

    if (Test-Path $target) {
        $existing = Get-Item -LiteralPath $target -Force
        $isLink = [bool]$existing.LinkType
        if ($isLink -or $Force) {
            Remove-Item -LiteralPath $target -Recurse -Force
        }
        else {
            Write-Warning "Skipping $name: $target exists and is not a link (use -Force to overwrite)."
            continue
        }
    }

    try {
        New-Item -ItemType SymbolicLink -Path $target -Target $skillDir.FullName -ErrorAction Stop | Out-Null
        Write-Host "linked  $name -> $($skillDir.FullName)"
    }
    catch {
        # Fall back to a directory junction (no elevation / Developer Mode required).
        New-Item -ItemType Junction -Path $target -Target $skillDir.FullName | Out-Null
        Write-Host "junction $name -> $($skillDir.FullName)"
    }
}
