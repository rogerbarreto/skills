---
name: copilot-fix-session
description: Repair a GitHub Copilot CLI session whose `events.jsonl` has an orphan `tool_use` block, which manifests as `CAPIError: 400 ... messages.<n>: tool_use ids were found without tool_result blocks immediately after: <toolCallId>`. Triggered by phrases like "fix copilot session", "copilot-fix-session <id>", "session is broken", "tool_use ids were found without tool_result", or pasting the CAPIError verbatim. Bundled PowerShell script splices three synthetic events (`tool.execution_complete` + text-only `assistant.message` + `assistant.turn_end`) immediately after the orphan `tool.execution_start` to make the rebuilt message stream Anthropic-valid. Refuses to patch when more than one orphan is found.
---

# copilot-fix-session

Repair a GitHub Copilot CLI session whose journal has an orphan `tool_use`.

## Symptom

Every new turn in `copilot --resume <session-id>` fails immediately with:

```
✗ Execution failed: CAPIError: 400 {"type":"error","error":{
  "type":"invalid_request_error",
  "message":"messages.<N>: `tool_use` ids were found without `tool_result`
   blocks immediately after: <toolCallId>. Each `tool_use` block must have a
   corresponding `tool_result` block in the next message."
}}
```

The `<session-id>` is printed at the bottom of the user's terminal. The
`<toolCallId>` (e.g. `toolu_vrtx_014Mwueb3xQqMY1NpDLy99AP`) is inside the
error.

## Root cause

In `~/.copilot/session-state/<session-id>/events.jsonl` there is a
`tool.execution_start` event whose `toolCallId` has **no matching**
`tool.execution_complete` later in the file. This happens when the user
hits Ctrl+C while a tool is in flight. The journal records the abort but
never closes the open `tool_use`.

Conversation compaction hides the orphan from the rebuilt message stream
for a while, which is why the session may have worked for hours or days
before suddenly failing. Once compaction stops trimming the orphan, every
turn fails with the same CAPIError.

## When to use

Trigger this skill when **any** of these are true:

- User pastes a `CAPIError: 400 ... tool_use ids were found without tool_result` error.
- User says "fix copilot session", "copilot-fix-session", "my session is broken", "every new turn fails".
- The phrase `tool_use ids were found without tool_result` appears in a transcript.

If invoked as `copilot-fix-session <session-id>`, treat the argument as the
target session id and skip straight to the diagnostic + fix steps.

## Procedure

### 1. Identify the session

If the session id is not already known, look for it in the failing terminal,
or list candidates with:

```powershell
Get-ChildItem "$env:USERPROFILE\.copilot\session-state" -Directory |
  Sort-Object LastWriteTime -Descending | Select-Object -First 5 Name, LastWriteTime
```

### 2. Run the diagnostic (always dry-run first)

```powershell
& "$PSScriptRoot\..\skills\copilot-fix-session\scripts\Repair-CopilotSession.ps1" `
  -SessionId <session-id> -DryRun
```

Or, when invoking the bundled script directly from this skill folder:

```powershell
./scripts/Repair-CopilotSession.ps1 -SessionId <session-id> -DryRun
```

The dry-run prints the orphan count and the planned splice. Decide based on
the count:

| Orphans | Action |
|---|---|
| 0 | This skill does not apply. Inspect `session.error` events at end of `events.jsonl` for a different cause. |
| 1 | **Auto-patch with the script.** This is the normal case. |
| ≥ 2 | **STOP. Tell the user.** See "Why multiple orphans = manual" below. |

### 3. Apply the patch

Make sure no `copilot.exe` process holds the session (close any open
`copilot --resume <session-id>` terminal first). Then:

```powershell
./scripts/Repair-CopilotSession.ps1 -SessionId <session-id>
```

The script:

- Backs up `events.jsonl` to `events.jsonl.bak.<timestamp>` by default.
- Refuses to write if a live `copilot.exe` PID matches `inuse.<pid>.lock`
  in the session directory (override with `-Force`).
- Writes UTF-8 **without BOM**, LF line endings (matches journal format).
- Refuses to patch if more than one orphan is found.

### 4. Verify and resume

Re-run the dry-run to confirm zero orphans, then resume the session in a
**fresh terminal**:

```powershell
copilot --resume <session-id>
```

## Why three synthetic events, not just one

In Anthropic's wire format `tool.execution_complete` becomes a **user-role**
`tool_result` block. The next message must be **assistant**. If only the
`tool.execution_complete` is inserted, the message builder produces

```
assistant(tool_use)  →  user(tool_result)  →  user(<next user message>)
```

— two consecutive user messages, which Anthropic also rejects.

Empirical confirmation in any healthy `events.jsonl`: the pattern
`tool.execution_complete → user.message` (modulo `hook.*` events) has
**zero** occurrences. Every healthy turn goes:

```
tool.execution_complete  →  assistant.message (text, toolRequests:[])  →  assistant.turn_end  →  user.message
```

So the patch needs all three events.

## Why multiple orphans = manual

If older orphans survived to today, they were almost certainly hidden by
compaction in earlier replay windows, OR the model wrote replacement content
in subsequent turns. Auto-inserting fake results for them now risks
conflicting with whatever already exists. Older orphans need a human to
review and decide.

## What NOT to touch

- **Do not** edit `session.db`. The patch is journal-only; the rebuilt
  conversation is what matters to the API.
- **Do not** delete the orphan `tool.execution_start` line. Removing events
  changes message indices and may misalign other state.
- **Do not** auto-resume the session inside the same terminal where the fix
  ran. A stale `inuse.<pid>.lock` from the process that was just killed may
  still be present. Open a fresh terminal.

## Manual diagnostic (no script)

If you cannot run the script for any reason:

```powershell
$f = "$env:USERPROFILE\.copilot\session-state\<sid>\events.jsonl"
$lines = [System.IO.File]::ReadAllLines($f)
$starts = @{}; $completes = @{}
for ($i=0; $i -lt $lines.Length; $i++) {
  $l = $lines[$i]
  if ($l -like '*"type":"tool.execution_start"*'    -and $l -match '"toolCallId":"([^"]+)"') { $starts[$Matches[1]] = $i }
  if ($l -like '*"type":"tool.execution_complete"*' -and $l -match '"toolCallId":"([^"]+)"') { $completes[$Matches[1]] = $i }
}
$starts.GetEnumerator() | Where-Object { -not $completes.ContainsKey($_.Key) } |
  ForEach-Object { "orphan line $($_.Value): $($_.Key)" }
```

## Platform note

The bundled script is PowerShell-only (Windows is the primary target for the
Copilot CLI desktop installs). On macOS or Linux a port would do the same
three-event splice; the journal format is identical across platforms.
