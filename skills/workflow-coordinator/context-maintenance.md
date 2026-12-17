# Context Maintenance

Before requesting native compaction, persist only the authorised current
revision, original evidence and permission references, next action and ownership
in the existing workflow state, subject to blueprint persistence rules. Retain
the immutable baseline, accepted checkpoints, exact-source skips, pending
questions, blockers and unaccepted task status. This recoverability checkpoint
is not task acceptance or a new approval.

Missing recoverable decisions, draft proposals or evidence blocks destructive
reduction. Blueprint drafts and approved content awaiting permitted canonical
persistence remain in conversation, with exact revision, source identity and
original review and approval provenance as applicable. Defer compaction if that
exact content and provenance cannot remain recoverable without prohibited writes;
external staging, including combined documents, is not an alternative. Preserve
other draft content through accessible original sources or authorised staging
before it can be lost. Never persist an unapproved design into `plan.md`. Never
persist an unapproved blueprint into `blueprint.md`. Missing exact blueprint
content or required review or approval evidence blocks dependent work; never
reconstruct an allegedly approved revision. A summary is not a substitute for
exact content, permission or procedure provenance. Follow the already loaded
phase evidence contract for the concise maintenance record; do not create
another ledger, transcript dump or per-phase artefact family.

Respect Plan-mode restrictions and authorised staging permissions for
non-blueprint artefacts. Do not trigger reduction requiring unauthorised recovery
writes. Require valid original provenance. Automatic compaction requires an
existing safe native control for the known current session, authorised access
and observable completion. External SDK/API documentation alone does not
establish live capability. No improvised shell/API self-calls, guessed session
IDs or second session owner. To reuse capability checks, use `{{READ_FILE_TOOL}}`
to read `../_shared/subagent-dispatch.md` relative to this loaded procedure and
apply its unchanged-harness rule.

When safe and supported, request native compaction automatically. Request
acceptance is not completion. Await the native completion signal; while an
accepted native operation is pending, do not advance the dependent transition.
After confirmed completion, use `{{READ_FILE_TOOL}}` to read
`../_shared/workflow-recovery.md` relative to this loaded procedure before
continuing. Completion and measured reduction remain separate evidence.

On error or unavailable native control, preserve the checkpoint, pause the
dependent transition, explain the cause and offer native manual compaction. Do
not blindly retry, silently downgrade or claim reduction. For manual action
or explicit unreduced continuation, use
`{{READ_FILE_TOOL}}` to read `../_shared/workflow-recovery.md` relative to this
loaded procedure before continuing. Record outcome and provenance in the
existing phase entry under the phase evidence contract.

If a required installed procedure is missing or inaccessible, block the dependent
action without a checkout or memory fallback. This is not a native-control error;
eligible independent work remains subject to existing containment.
