# Workflow Recovery

On cross-session or interrupted continuation, validate existing state and
evidence. Before retrying interrupted work that may have caused an external side
effect, determine from available evidence whether the side effect occurred. If
its outcome is unknown or repeating would be unsafe, pause and surface the
uncertainty rather than duplicate the action.

After confirmed compaction, reload only relevant current state and validate
ownership, revision, approval and evidence, including original provenance and
baseline plus ordered accepted checkpoints. Reuse still-valid work and continue
at the next required action without repeating satisfied phases or routine prompts.
Preserve all workflow gates.

Manual recovery requires observable completion where available and normal state
validation. If reduction cannot be established, preserve the checkpoint, label
it unverified and require explicit authorisation for unreduced continuation.
That permission does not skip other gates.
Before unreduced continuation, validate ownership, revision, approval,
baseline, checkpoints and evidence.
An accepted native operation still pending cannot advance, even with permission
for unreduced continuation.

On resume, compare current contents with the original baseline plus checkpoints.
Check changes from running or returned but not yet accepted tasks separately
against their allowed writes and recorded starting contents. Such changes are
not automatically accepted just because a task returned. Preserve user changes
and pre-existing dirty paths. If a changed path cannot safely be attributed to
an accepted task, user change, or recorded baseline, stop and ask rather than
overwriting, accepting, or discarding it.

On selection resume, use `{{READ_FILE_TOOL}}` to read `./task-briefs.md` relative
to this loaded procedure and load its nested selection record.
Validate applicable consent and fresh route checks for historical pins,
including fallback records; a legacy pin is not evidence of consent. Preserve
the pin when checks show the route and constraints are unchanged. Material
target, variant, required-effort, selector-route or task-scope drift pauses only
the affected work for renewed preflight and authorisation.

If a required installed procedure is missing or inaccessible, block the
affected action without a checkout or memory fallback.
