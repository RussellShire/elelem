# Ticket Recovery

## Recovery Before Implementation

When picking up a ticket for implementation, run `resolve_epic_context` to recover durable design context before routing the work through `workflow-coordinator`. The ticket context is not a blanket approval to skip current Research or Planning: evaluate the recovered assumptions against the current repository baseline. Reuse prior approval only when the approved revision and relevant baseline remain valid. Implementation without coordinator validation of the approved design is forbidden. The coordinator owns phases, resumptions, and workflow artefact clean-up; ticket recovery must not directly bypass it.

### `resolve_epic_context` procedure

1. Fetch the ticket. Read its tier marker.
2. If the ticket's tier is **Task**, fetch its parent and read the parent's tier marker.
   - If the parent's tier is **Story**, read the Story body for the theme statement (useful context, not the design), then fetch the Story's parent. Verify the grandparent's tier is **Epic**, and extract `## Design` from the Epic body.
   - If the parent's tier is **Epic**, extract `## Design` from the Epic body. Recovery completes in one hop. This is the legacy two-tier path.
3. If the ticket's tier is **Story**, fetch its parent (which **MUST** be an Epic), extract `## Design` from the Epic, plus the Story's own theme statement.
4. If the ticket's tier is **Epic**, extract `## Design` from its own body directly.

### Parent references by system

Resolve parent references from the fetched ticket data as follows:

- **GitHub Issues**: use the native parent field first. If it is absent, read `Part of #N` and `Epic: #N` references from the body, including CLI fallback and legacy tickets. Use `Part of #N` as the immediate parent when present; `Epic: #N` is an ancestor when a Story is the parent.
- **Jira**: use the native `parent` or `epic` field.
- **Linear**: use the native `parent` field.
- **GitLab**: use native group Epic associations where available; otherwise read `Part of #N` references from the body.
- **Markdown fallback**: the parent is the nearest preceding `### Story:` heading, or the Epic file when no Story encloses the Task.

Parent lookup failures follow the unresolved-parent guard below.

### Degraded Linear Recovery

Only after Linear rejects the nested Epic-Story-Task shape, recover a degraded two-tier Task by following its parent to the Epic in one hop. Extract the Epic's `## Design` and use the Task's `story:<slug>` label to find the corresponding `### Story: <name>` grouping and recover its theme statement. Do not try to fetch a Story ticket in this shape.

### GitHub Recovery

Recovery of a Task under a Story reads the Story theme and then follows the Story's Epic reference to recover the complete Epic `## Design`.

For GitHub recovery, use the native parent field first. When it is absent, use `Part of #N` as the immediate parent reference. For a Task under a Story, recover the Story theme from that Story and follow its Epic reference; `Epic: #N` in the Task body records the ancestor and does not replace the Story parent. Extract the complete `## Design` only from the Epic.

### Termination rule

A node is treated as the Epic when **either** of the following holds:

- It carries an explicit Epic tier marker (label `tier:epic`, native Jira Epic issue type, or markdown `##` heading level for the Epic), or
- (Legacy fallback) it has **no tier marker AND its body contains a `## Design` heading AND it has no resolvable parent reference**. All three conditions are required.

The walker **MUST NOT** read or use any `## Design` heading found in a Story body. If such a heading exists, it is a single-source-of-truth violation and recovery surfaces it as an error.

### Legacy fallback boundary

The legacy fallback applies **only** when a node has no tier marker AND no further parent reference. If a no-tier-marker node has a parent, the walker **MUST** continue walking and **MUST NOT** treat the no-tier-marker node as an Epic. Reaching a node with no tier marker, no `## Design` heading, and no parent is also an error.

If a parent reference cannot be resolved (the ticket was deleted, or permission is denied), this is an error, not a fallback trigger. Surface the unresolved reference to the user.

### Hard caps and guards

- **Maximum walk depth**: 2 hops. Exceeding this is an error.
- **Cycle guard**: track visited references; a cycle indicates malformed data and is an error. With the 2-hop cap, cycles are structurally rare; the guard exists for malformed input, not for depth.
- **Ambiguity guard**: if the legacy fallback finds more than one candidate with `## Design` along the walk, surface the ambiguity to the user.
- On any failure (missing parent, no Epic found, cycle, depth exceeded, design heading in a Story body), surface the **specific reference that could not be resolved** to the user. Do not silently continue with partial context.

### Decision tree

| Node state                                          | Result                                      |
|-----------------------------------------------------|---------------------------------------------|
| Explicit Epic tier marker                           | Treat as Epic. Extract `## Design`.         |
| Explicit Story tier marker, parent resolves to Epic | Read theme statement, walk one hop to Epic. |
| Explicit Story tier marker, parent does not resolve | Error: surface unresolved parent.           |
| No tier marker, body has `## Design`, no parent     | Treat as Epic (legacy fallback).            |
| No tier marker, body has `## Design`, has parent    | Keep walking. **Do not** treat as Epic.     |
| No tier marker, no `## Design`, no parent           | Error: cannot recover design.               |
| Any node with `## Design` in a Story body           | Error: single-source-of-truth violation.    |

**Tiebreaker.** An explicit Epic tier marker always wins over a legacy-fallback `## Design` candidate. If the walk passes through a no-marker node with `## Design` and a parent (per the "keep walking" row above), and then reaches an explicit Epic marker, the explicit marker is the Epic. The intermediate `## Design` is ignored and is not treated as an ambiguity error. Ambiguity only triggers when the legacy fallback finds two or more candidates AND no explicit marker resolves the walk.

If the recovered Epic has no `## Design` section at all (for example, because the tickets were created manually or by an older workflow that predates this rule), follow the manual fallback: read whatever context is in the epic body, read sibling tickets to understand scope boundaries, present what you have to the human partner, and ask whether they can provide additional context before proceeding. You **MUST NOT** guess the design and proceed.
