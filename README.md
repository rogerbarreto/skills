# Roger's Skills

A small, growing collection of agent skills I use in real engineering work.

These skills follow the open [agent skills specification](https://agentskills.io) and install into any compatible
coding agent (GitHub Copilot, Claude Code, Codex, Cursor, OpenCode, Gemini CLI, and ~50 more) using the
[`skills`](https://www.npmjs.com/package/skills) CLI.

## Quickstart

Install all skills from this repo into the agents you have on your machine:

```bash
npx skills@latest add rogerbarreto/skills
```

The CLI auto-detects which agents you have installed and asks which skills to install where.

### Useful variants

```bash
# List skills in this repo without installing anything
npx skills add rogerbarreto/skills --list

# Install one specific skill
npx skills add rogerbarreto/skills --skill interview

# Install to a specific agent (e.g. GitHub Copilot)
npx skills add rogerbarreto/skills --agent github-copilot

# Install everywhere, no prompts
npx skills add rogerbarreto/skills --all
```

### Where skills get installed

The CLI installs to the path each agent expects. A few common ones:

| Agent          | `--agent`         | Project path        | Global path (`-g`)             |
| -------------- | ----------------- | ------------------- | ------------------------------ |
| GitHub Copilot | `github-copilot`  | `.agents/skills/`   | `~/.copilot/skills/`           |
| Claude Code    | `claude-code`     | `.claude/skills/`   | `~/.claude/skills/`            |
| Codex          | `codex`           | `.agents/skills/`   | `~/.codex/skills/`             |
| Cursor         | `cursor`          | `.agents/skills/`   | `~/.cursor/skills/`            |
| OpenCode       | `opencode`        | `.agents/skills/`   | `~/.config/opencode/skills/`   |

See the full list in the [`skills` CLI docs](https://github.com/vercel-labs/skills#supported-agents).

## Available skills

| Skill                                          | Description                                                                                       |
| ---------------------------------------------- | ------------------------------------------------------------------------------------------------- |
| [`interview`](./skills/interview/SKILL.md)     | Get relentlessly interviewed about a plan or design until every branch of the decision tree is resolved. Persists every Q&A to a markdown log to survive context compaction, grounds questions in the existing codebase for brownfield projects, and web-searches third-party libs and external services before asking. |
| [`copilot-fix-session`](./skills/copilot-fix-session/SKILL.md) | Repair a GitHub Copilot CLI session whose `events.jsonl` has an orphan `tool_use` (the `CAPIError: 400 ... tool_use ids were found without tool_result blocks` error after Ctrl+C during tool execution). Bundled PowerShell script splices three synthetic events to make the rebuilt message stream Anthropic-valid; refuses to patch when more than one orphan is found. |

## Adding a new skill

1. Create a folder under `skills/<skill-name>/`.
2. Add a `SKILL.md` with YAML frontmatter:

   ```markdown
   ---
   name: my-skill
   description: One-line description of what it does and when to use it.
   ---

   Body of the skill — the instructions the agent should follow when this skill is activated.
   ```

3. Add the skill path to [`.claude-plugin/plugin.json`](./.claude-plugin/plugin.json) so the Claude Code plugin
   marketplace picks it up.
4. Add a row to the **Available skills** table above.

## Local development

To test changes to a skill locally without publishing, symlink the repo's skills into your agent's global skills
directory:

```powershell
# Defaults to ~/.copilot/skills (GitHub Copilot)
./scripts/link-skills.ps1

# Or pick a different agent directory
./scripts/link-skills.ps1 -Destination "$HOME/.claude/skills"
```

After linking, edits to `SKILL.md` files in this repo are picked up immediately by the agent.

## License

[MIT](./LICENSE)
