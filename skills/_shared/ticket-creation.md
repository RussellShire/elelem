# Ticket Creation

## Epic Design Embedding

When a design is broken into multiple tickets, there **MUST** be an epic or parent ticket, and the epic body **MUST** contain the full approved design under a `## Design` heading. The design section is the bridge between the brainstorming session and every future implementation session that picks up a child ticket.

The epic body **MUST** include, at minimum:

- The architecture and key components
- The interfaces and data flow
- Technical decisions and the trade-offs behind them
- The error handling approach
- The testing strategy
- Anything else that emerged from the design conversation and affects how the children should be built

## Epic Body Limits

The complete rendered Epic body includes its goal, full approved design, approval and revision or external-specification provenance, and tickets index. When the target's body limit is known before creating the Epic, validate that complete rendered body. If it is too large, stop before creating and ask the user for an authorised alternative. Do not evade a limit with additional headings, truncation, splitting the design, or an external-only design reference.

If the limit is discovered through rejection of the initial Epic creation, or its outcome is uncertain, stop. Do not retry with a changed or shortened body. Do not create children under a missing or incomplete Epic. Report the exact failed operation and current partial state.

After child creation, render and check the complete Epic body with actual references before back-fill when the limit is known. If it exceeds the limit, preserve the created tickets, do not attempt the update, and report the partial state for the user to resolve. An Epic body update may be attempted at most once. If the update is rejected or its outcome is uncertain, do not repeat that body write; preserve created tickets and report the exact failed operation and current partial state. A child-creation failure retains the existing partial-state back-fill requirement only if no earlier body write was rejected or uncertain and either the complete updated body is known to fit or no limit is known and one update attempt remains safe. If safe back-fill is not possible, stop and report rather than risk a repeated write.

## Creation and Decomposition

Map design elements to ticket tiers as follows:

| Design element | Ticket tier |
|---|---|
| Overall goal and full approved design | Epic |
| Coherent named theme grouping related Tasks | Story, only when the D2 rule below is satisfied |
| Independent component | Task |
| Cross-cutting concern such as authentication, logging or configuration | Task |
| Integration between components | Task, dependent on component Tasks |

Introduce Stories only when all of these D2 conditions hold:

1. The design contains at least 2 coherent named themes.
2. At least 2 themes each decompose into at least 2 Tasks.
3. The total Task count is at least 4.

A single-theme Epic always stays flat, even when its Task count exceeds 6. A
single-Story Epic is forbidden. Before drafting Stories, confirm the grouping
creates at least 2 Stories; otherwise keep the Epic flat. For each Story,
include a one-sentence grouping rationale under a `### Story: <name>` heading
inside the Epic's `## Design` section. If one theme needs more than 6 Tasks,
ask the user whether to split the Epic rather than add a vestigial Story.

The Epic is created first and contains `## Goal`, the complete approved design
under `## Design`, its approval and revision or external-specification
provenance, and a `## Tickets` index. The Epic design is the durable source of
truth and must include architecture, components, interfaces, data flow,
decisions and trade-offs, error handling, testing, and other design-conversation
outcomes. Stories contain only an action-oriented title, one-sentence theme,
Epic parent and child Task references. Tasks contain an action-oriented title,
description of relevant design decisions and constraints, three to five
acceptance-criteria bullets, parent and other Task dependencies, and work-type
labels plus the tier marker where labels are used. Stories must not contain a
`## Design` heading or design content.

For Markdown fallback, use one permanent file per Epic. Its `## Goal`,
`## Design`, provenance and `## Tickets` sections follow the same Epic contract.
Heading levels are the tier markers: `##` Epic, `###` Story and `####` Task.
Nest Story rationale headings under the Epic's `## Design`, and put Story theme
and Tasks under `## Tickets`. Without Stories, put `#### Task:` entries directly
under `## Tickets`. The Task heading level remains `####` in either shape.

If Linear rejects the nested Epic-Story-Task shape, attach Tasks directly to the Epic
and apply the `story:<slug>` grouping label defined by the shared tier markers.

## Ticket Sizing

Each ticket **MUST** be sized appropriately for its tier:

- **Epic**: no acceptance criteria. The body **MUST** contain `## Design`.
- **Story**: no acceptance criteria. A Story's "done" state is **computed** from child Task status and **MUST NOT** be authored. Reviewers **MUST NOT** look for an AC block on a Story. A Story **MUST** contain between 2 and 6 child Tasks. If a Story would need more than 6 Tasks, split the Story or escalate to the user before creation.
- **Task**: each Task **MUST** be achievable in a single focused session. Acceptance criteria **MUST** fit in three to five bullet points. If you cannot describe the acceptance criteria in that budget, the Task is too large and **MUST** be split before creation.

## Validation

- A Story containing fewer than 2 or more than 6 child Tasks. The decomposition step **MUST** split or escalate before creation.
- A single-Story epic (one Story wrapping every Task). This is forbidden because a single Story adds a grouping layer with no sibling. The D2 rule in "Creation and Decomposition" prevents this; if it occurs, treat as a creation-time error.

## Ordering

The implementation order of tickets follows the sequencing rule in `../../rules/common/workflow.md`: foundations and dependencies first, features next, integration after dependencies, polish last. When Stories are present, order Stories first by dependency, then Tasks within each Story by dependency. You **MUST NOT** reorder tickets to make progress look faster or to avoid a harder ticket.

### GitHub Relationship Degradation

For GitHub MCP creation, put matching textual parent references in Story and Task bodies when creating them, then try the native Epic-to-Story relationship and the native Story-to-Task relationship in that order. If Task-to-Story is explicitly rejected, preserve the successful Epic-to-Story relationship. Give the Task no native parent; its existing body reference is `Part of #<story>, Epic: #<epic>`. Do not also make the Task a native child of the Epic, because that conflicts with its textual Story parent. When a native relationship succeeds, its immediate parent must match the body's `Part of #...` reference.

If Epic-to-Story is explicitly rejected, create Stories and Tasks as labelled siblings of the Epic with textual parent references throughout and no native parent relationships for that hierarchy. A Story body refers to `Part of #<epic>`; a Task under a Story refers to `Part of #<story>, Epic: #<epic>`; a flat Task refers to `Part of #<epic>`. A rejected flat Epic-to-Task relationship uses the same textual Epic reference. Tier labels remain mandatory in every degradation.

For a flat Epic and Tasks, include `Part of #<epic>` in each Task body at creation and attempt each Epic-to-Task relationship at most once. If a flat Epic-to-Task relationship is explicitly rejected, give that Task no native parent. Continue only with other independent ticket operations whose outcomes are certain; do not retry the rejected edge.

Only an explicit rejection is a rejected relationship. If a relationship operation has an uncertain outcome, stop further ticket creation and relationship writes and report the exact operation and partial state. Do not retry an uncertain operation, retry a rejected edge, reparent a successfully linked child, or delete a successful link.
