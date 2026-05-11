<#
.SYNOPSIS
  Repair a Copilot CLI session whose events.jsonl has an orphan tool_use.

.DESCRIPTION
  Symptom (from `copilot --resume <id>` or any new turn):

    CAPIError: 400 messages.<n>: `tool_use` ids were found without
    `tool_result` blocks immediately after: <toolCallId>

  Root cause: an in-flight tool was aborted (Ctrl+C) between
  `tool.execution_start` and `tool.execution_complete`. The journal contains
  the orphan tool_use with no matching tool_result. Conversation compaction
  hides the orphan for a while; once the orphan re-enters the replay window
  every API call fails.

  This script inserts THREE synthetic events immediately after the orphan's
  `tool.execution_start` to make the rebuilt message stream valid:

    1. tool.execution_complete (success=false)  -> closes tool_use/tool_result
    2. assistant.message (text-only, toolRequests:[])
    3. assistant.turn_end                        -> next user.message starts a clean turn

  Why all three: the message builder converts `tool.execution_complete` to a
  user-role tool_result block. If no assistant turn closes the tool_result,
  the next `user.message` becomes a second consecutive user message, which
  Anthropic also rejects.

  Targeting: only the LAST orphan is repaired automatically. If multiple
  orphans exist, the script REFUSES to patch and lists them. Older orphans
  imply prior compaction recovery and need human review (faking results
  could conflict with what the model already wrote in subsequent turns).

.PARAMETER SessionId
  Session id (the folder under ~/.copilot/session-state/).

.PARAMETER EventsPath
  Direct path to an events.jsonl file. Overrides -SessionId.

.PARAMETER DryRun
  Detect orphans and print the planned splice. Do not write.

.PARAMETER Backup
  Copy events.jsonl to events.jsonl.bak.<timestamp> before writing.
  Default: $true.

.PARAMETER Force
  Skip the "no copilot.exe holds this session" safety check.

.EXAMPLE
  Repair-CopilotSession.ps1 -SessionId 70196e57-5e94-4e36-9bac-13c928729c1e -DryRun

.EXAMPLE
  Repair-CopilotSession.ps1 -SessionId 70196e57-5e94-4e36-9bac-13c928729c1e
#>
[CmdletBinding(DefaultParameterSetName = 'BySession')]
param(
    [Parameter(Mandatory, ParameterSetName = 'BySession')]
    [string]$SessionId,

    [Parameter(Mandatory, ParameterSetName = 'ByPath')]
    [string]$EventsPath,

    [switch]$DryRun,
    [bool]$Backup = $true,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

if ($PSCmdlet.ParameterSetName -eq 'BySession') {
    $sessionDir = Join-Path $env:USERPROFILE ".copilot\session-state\$SessionId"
    $EventsPath = Join-Path $sessionDir 'events.jsonl'
} else {
    $sessionDir = Split-Path -Parent $EventsPath
}

if (-not (Test-Path $EventsPath)) {
    throw "events.jsonl not found at: $EventsPath"
}

# Safety: refuse to patch a session that a copilot.exe currently holds.
$lockFiles = Get-ChildItem -Path $sessionDir -Filter 'inuse.*.lock' -ErrorAction SilentlyContinue
if ($lockFiles -and -not $Force) {
    foreach ($lock in $lockFiles) {
        if ($lock.Name -match 'inuse\.(\d+)\.lock') {
            $lockPid = [int]$Matches[1]
            $proc = Get-Process -Id $lockPid -ErrorAction SilentlyContinue
            if ($proc) {
                throw "Session is locked by copilot.exe PID $lockPid ($($proc.StartTime)). Close that copilot process first, or pass -Force."
            }
        }
    }
    Write-Warning "Stale lock file(s) present but no live process. Continuing."
}

Write-Host "Reading $EventsPath ..." -ForegroundColor Cyan
$lines = [System.IO.File]::ReadAllLines($EventsPath)
Write-Host "Lines: $($lines.Length)"

# Detect orphans: tool.execution_start with no later tool.execution_complete for the same toolCallId.
# Order matters; we want the LAST orphan.
$starts = [System.Collections.Generic.List[object]]::new()
$completed = New-Object 'System.Collections.Generic.HashSet[string]'

for ($i = 0; $i -lt $lines.Length; $i++) {
    $l = $lines[$i]
    if ($l -like '*"type":"tool.execution_start"*' -and $l -match '"toolCallId":"([^"]+)"') {
        [void]$starts.Add([pscustomobject]@{ Line = $i; Id = $Matches[1] })
    }
    if ($l -like '*"type":"tool.execution_complete"*' -and $l -match '"toolCallId":"([^"]+)"') {
        [void]$completed.Add($Matches[1])
    }
}

$orphans = $starts | Where-Object { -not $completed.Contains($_.Id) }
Write-Host "Orphan count: $($orphans.Count)"
foreach ($o in $orphans) { Write-Host "  line $($o.Line): $($o.Id)" }

if ($orphans.Count -eq 0) {
    Write-Host "No orphans. Nothing to do." -ForegroundColor Green
    return
}

if ($orphans.Count -gt 1) {
    throw @"
Multiple orphans found ($($orphans.Count)). Refusing to auto-patch.

Older orphans normally would have caused the same CAPIError 400 long ago, so
their existence here means earlier turns either tolerated them through
compaction OR the model wrote replacement content in subsequent turns. Faking
results for them now risks conflicting with that content.

Inspect each orphan manually. If safe, repair them one at a time using
-EventsPath to a stripped copy.
"@
}

$orphan = $orphans[0]
$startLine = $orphan.Line
$toolCallId = $orphan.Id

# Locate enclosing assistant.turn_start (for turnId) and assistant.message (for interactionId).
$turnStart = $null
$assistantMessage = $null
for ($i = $startLine - 1; $i -ge 0; $i--) {
    $l = $lines[$i]
    if (-not $assistantMessage -and $l -like '*"type":"assistant.message"*' -and $l -like "*$toolCallId*") {
        $assistantMessage = $l | ConvertFrom-Json
    }
    if ($l -like '*"type":"assistant.turn_start"*') {
        $turnStart = $l | ConvertFrom-Json
        break
    }
}
if (-not $turnStart) { throw "Could not find enclosing assistant.turn_start above line $startLine." }
if (-not $assistantMessage) { throw "Could not find enclosing assistant.message containing $toolCallId above line $startLine." }

$startEvent = $lines[$startLine] | ConvertFrom-Json
$baseTs = [DateTime]::Parse($startEvent.timestamp).ToUniversalTime()
$ts1 = $baseTs.AddMilliseconds(1).ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
$ts2 = $baseTs.AddMilliseconds(2).ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
$ts3 = $baseTs.AddMilliseconds(3).ToString("yyyy-MM-ddTHH:mm:ss.fffZ")

$g1 = [guid]::NewGuid().ToString()
$g2 = [guid]::NewGuid().ToString()
$g3 = [guid]::NewGuid().ToString()
$g4 = [guid]::NewGuid().ToString()

$ev1 = [ordered]@{
    type = 'tool.execution_complete'
    data = [ordered]@{
        toolCallId = $toolCallId
        success    = $false
        result     = [ordered]@{
            content         = 'Aborted by user before completion.'
            detailedContent = 'Synthetic tool_result inserted by Repair-CopilotSession to repair orphaned tool_use.'
        }
        toolTelemetry = [ordered]@{}
    }
    id        = $g1
    timestamp = $ts1
    parentId  = $startEvent.id
}
$ev2 = [ordered]@{
    type = 'assistant.message'
    data = [ordered]@{
        messageId     = $g2
        content       = '(synthetic closure) tool call was aborted; awaiting next instruction.'
        toolRequests  = @()
        interactionId = $assistantMessage.data.interactionId
    }
    id        = $g3
    timestamp = $ts2
    parentId  = $g1
}
$ev3 = [ordered]@{
    type = 'assistant.turn_end'
    data = [ordered]@{ turnId = $turnStart.data.turnId }
    id        = $g4
    timestamp = $ts3
    parentId  = $g3
}

$j1 = $ev1 | ConvertTo-Json -Depth 10 -Compress
$j2 = $ev2 | ConvertTo-Json -Depth 10 -Compress
$j3 = $ev3 | ConvertTo-Json -Depth 10 -Compress

Write-Host "`nPlanned splice after line ${startLine}:" -ForegroundColor Yellow
Write-Host $j1
Write-Host $j2
Write-Host $j3

if ($DryRun) {
    Write-Host "`n-DryRun: not written." -ForegroundColor Yellow
    return
}

if ($Backup) {
    $bak = "$EventsPath.bak.$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Copy-Item -Path $EventsPath -Destination $bak
    Write-Host "Backup: $bak" -ForegroundColor Cyan
}

$new = New-Object 'System.Collections.Generic.List[string]'
for ($i = 0; $i -le $startLine; $i++) { [void]$new.Add($lines[$i]) }
[void]$new.Add($j1); [void]$new.Add($j2); [void]$new.Add($j3)
for ($i = $startLine + 1; $i -lt $lines.Length; $i++) { [void]$new.Add($lines[$i]) }

$content = ($new -join "`n") + "`n"
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[System.IO.File]::WriteAllText($EventsPath, $content, $utf8NoBom)

Write-Host "Patched. New line count: $($new.Count) (was $($lines.Length))." -ForegroundColor Green
Write-Host "Resume the session with: copilot --resume <SessionId>" -ForegroundColor Cyan
