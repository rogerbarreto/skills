---
name: interview
description: Interview the user relentlessly about a plan or design until reaching shared understanding, persisting every question and answer to a markdown log so the conversation survives context compaction. Grounds questions in the existing codebase for brownfield projects, and in focused web research whenever third-party libraries or external resources are involved. Use when the user wants to stress-test a plan, get interviewed on their design, or mentions "interview me" or "grill me".
---

Interview the user relentlessly about every aspect of this plan until shared understanding is reached. Walk down each branch of the design tree, resolving dependencies between decisions one-by-one. Ask **one question at a time**, and for every question provide your recommended answer.

The phases below are mandatory — do not start asking questions before phases 1 and 2 are done.

## 1. Set up the interview log (do this first)

Long interviews get compacted and lose questions, options, and answers. Before the first question, create a markdown log file and append to it as you go.

- **Default location**: `./interview-<topic-slug>.md` in the current working directory (or the session workspace if one exists).
- If a log for this topic already exists, ask the user whether to **resume** (append) or **start fresh**.
- Initialise the file with frontmatter and a heading:

  ```markdown
  ---
  topic: <one-line description of what we're interviewing about>
  started: <ISO date>
  project_kind: <brownfield | greenfield>
  ---

  # Interview: <topic>
  ```

After **every** answered question, immediately append an entry — never batch:

```markdown
## Q<N>: <question summary>

**Pre-question findings**
<what you learned from the codebase, web search, or prior answers that motivated this question; cite files / URLs>

**Question**
<the exact question you asked>

**Options**
- A. <option>
- B. <option>
- C. <option>

**Recommendation**
<your recommended option + 1–2 sentences of why, grounded in the findings>

**Answer**
<what the user chose, in their own words if possible>

**Decision rationale**
<why this answer; what it unblocks; what new branches it opens or closes>
```

If the user pushes back on a recommendation, log the original recommendation and the final answer both — do not rewrite history.

## 2. Ground yourself before asking

Do not ask uninformed questions. For each new branch of the decision tree, gather grounding first.

### 2a. Brownfield check (once, up front)

Decide whether this is a brownfield or greenfield project. Quick signals:

- Source code beyond config files? (`git ls-files`, directory listing)
- Commit history? (`git log --oneline -n 5`)
- Architecture docs? (`CONTEXT.md`, `docs/adr/`, `README.md`)

Record the result in the log frontmatter (`project_kind`).

**If brownfield**, explore the codebase *relentlessly* before asking questions in that area:

- Read the relevant modules end-to-end, not just snippets.
- Identify the patterns already in use: naming, layering, error handling, testing style, DI, logging, public-API shape.
- Note the constraints the existing code imposes: data shapes, build tooling, supported runtimes, backwards-compat boundaries.
- Capture these in the **Pre-question findings** of every question that touches that area, with file/line citations.

**If greenfield**, skip codebase exploration but still capture the user's stated constraints in the findings.

### 2b. External-resource check (per topic)

Whenever a topic touches third-party libraries, frameworks, APIs, SDKs, or external services, do a focused web search **before** asking the question:

- Search for the library/service + the specific problem (e.g. "Polly retry policy with exponential backoff sample").
- Check the official docs, the project's GitHub issues, and recent blog posts for recommended patterns and known gotchas.
- Surface the most relevant 1–3 findings in **Pre-question findings** with URLs, and let them shape your **Options** and **Recommendation** — often the question collapses because the library already has a canonical answer.

Skip the web search only when the question is purely about user preference (scope, naming, prioritisation) with no third-party dimension.

### 2c. Replace questions with investigation

If a question can be answered by reading the codebase or running a web search, do that **instead of** asking the user. Only escalate to the user for genuine decisions, trade-offs, or preferences.

## 3. The interview loop

- Ask **one question at a time**.
- For every question, provide:
  - **Options** — the realistic alternatives, named A/B/C…
  - **Recommendation** — your pick, with a short rationale grounded in the findings from phase 2.
- After each answer:
  1. **Append the full entry to the interview log immediately** (before asking the next question).
  2. Re-evaluate the decision tree — answers often collapse or open new branches.
  3. Continue until every reachable branch is resolved.

If you notice the conversation is getting long, re-read the log file (not the prior chat) to recover state — that is the whole point of writing it.

## 4. Wrap-up

When the tree is fully resolved:

- Append a `## Summary` section to the log that lists the final decisions in the order they were made.
- Tell the user the path to the log file so it can be handed to the next phase (PRD, implementation, code review, etc.).
