# Tickets

**Load model**: this file is **not** always in context. It lives next to the ticket skills and is loaded on demand when `create-tickets` or `work-on-ticket` is invoked. The rules here apply to any workflow that creates tickets from an approved durable design or picks up tickets for implementation, regardless of the ticketing system in use (GitHub Issues, Jira, GitLab, Linear, or a Markdown fallback). `workflow-coordinator` owns workflow phase transitions and temporary artefacts. Ticket creation remains an explicit user-requested action, not an automatic phase side effect.

## Hierarchy Model

The hierarchy is fixed three-tier: **Epic / Story / Task**.

- **Epic**: the parent. Carries the full approved design under `## Design`. Every multi-ticket decomposition has exactly one Epic.
- **Story** (optional): groups related Tasks under a coherent named theme. Stories carry a one-sentence theme statement and a list of child Task references. They **MUST NOT** carry a `## Design` heading or any design content. Most epics do not need Stories.
- **Task**: the unit of implementation work. Carries acceptance criteria and is sized to one focused session.

There is no fourth Sub-task tier. If finer decomposition is needed inside a Task, use a checklist inside the Task body. Checklists are not tickets and are not recovered by `work-on-ticket`.

Most epics stay two-tier (Epic plus flat Tasks), and that remains the default shape.

The Epic body **MUST** also preserve the approved plan revision and approval reference, or the approved external specification reference, as provenance. Provenance does not replace the full design. Workflow plans and research files are temporary and may be removed at successful completion, so no permanent ticket may rely on a workflow artefact path as its only design copy.

## Single Source of Truth

The epic body **MUST** be the single source of truth for the design. You **MUST NOT** replace the design section with a link to an external file, a conversation transcript, a gist, a commit, or any other artefact outside the ticketing system. Links rot, external context disappears, and future sessions will open the epic and find nothing usable.

Stories **MUST NOT** carry a `## Design` heading or any design content. The epic body is the only place the design lives. A Story body that contains a `## Design` heading is a single-source-of-truth violation and is an error in both creation (rejected before the Story is created) and recovery (surfaced to the user). See "Validation" below.

## Tier Markers

Every ticket created from a design carries a tier marker so recovery does not need to inspect bodies or guess from link topology. The marker mechanism varies by system:

| System   | Tier marker mechanism                                            |
|----------|------------------------------------------------------------------|
| Jira     | Native issue type (Epic, Story, Task or Sub-task)                |
| GitHub   | Label: `tier:epic` / `tier:story` / `tier:task`                  |
| Linear   | Label: `tier:epic` / `tier:story` / `tier:task`                  |
| GitLab   | Native group Epic where available, otherwise label as for GitHub |
| Markdown | Heading level: `##` Epic, `###` Story, `####` Task               |

Tier markers are mandatory on every ticket the `create-tickets` skill produces. They are the primary discriminator used by `resolve_epic_context`.

In degraded two-tier Linear, each Task retains its `tier:task` marker and
carries a `story:<slug>` label. The slug is lowercase, hyphenated ASCII derived
from the Story theme statement. The label indexes the Story grouping retained
in the Epic design.

## Validation

The following conditions are validation errors and **MUST** be enforced by `create-tickets` (at creation time) and surfaced by `work-on-ticket` (at recovery time):

- A Story body containing a `## Design` heading. This is a single-source-of-truth violation. At creation, the skill **MUST** reject the Story before sending it to the ticketing system. At recovery, the walker **MUST** surface the violation to the user rather than reading the Story's design content.
- A Story containing fewer than 2 or more than 6 child Tasks.
- A single-Story Epic, with one Story wrapping every Task.

Surface these malformed Story shapes when observed during recovery; do not perform additional lookups to establish them.
