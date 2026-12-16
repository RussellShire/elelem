## Meaningful Assertions

Assertions protect approved requirements, public contracts, or existing
supported behaviour. Apply this ordered generic audit after checking applicable
instructions:

1. Classify each test or parameterised case as scaffolding,
   implementation-detail, duplicate, timing-dependent, or none of these. A
   wrong-layer category exists only when applicable project rules define it.
2. For a category candidate, the category guard permits removal only when a
   retained survivor detects the named defect or the auditor states that no
   defect can be caught, unless applicable project rules relax the guard. A
   blocked category guard does not prevent a later removal decision.
3. Remove when the auditor cannot name a production defect that the test or
   case can detect. This is not a claim that no defect exists. Also remove a
   duplicate when one retained survivor detects a defect shared with the
   source, even if other defects detected by the source are not preserved.
4. If neither removal condition applies, MERGE when a small assertion from the
   source can be added to a KEEP survivor and protects a named production
   defect. Otherwise KEEP.

Return exactly one KEEP, REMOVE, or MERGE decision for each case, with its
category, rationale, and supporting evidence. Apply precedence in this order:
higher-priority instructions, this canonical rule, applicable project rules,
then generic categories. Applicable project rules may override generic
categories to the extent this canonical rule allows, but they cannot override
higher-priority instructions or this canonical rule. Never delete a test file
or its last test. MERGE and removal survivors must be stable, retained, and
non-cyclic. Treat parameterised cases independently when their inputs or
outcomes differ, and include older tests in every task-touched test file.

Use the shared test-pruning procedure as a separate final task after cumulative
final reviewer `PASS`, not during ordinary implementation or task review. Build
one final live inventory across the union of actually touched test files from
all tasks, including reviewer corrections, reverted edits and rename mappings.
Ordinary workers report paths, not whole-file inventories. Preserve the
immutable workflow baseline and task baselines. The procedure governs evidence,
application, recovery and targeted invalidation; only actual pruning edits need
bounded independent delta review, then final verification follows the last edit.
This lifecycle wording does not change value decisions above.
This section is the sole canonical value rule. Auditor prompts receive this
section verbatim; they must not substitute
or paraphrase it.

### Test and case boundaries

A case is a separately exercised scenario or input-result combination. Treat
parameterised cases independently when their inputs or outcomes differ. Three
harnesses checking two independent requirements produce six decision units,
even when one aggregate PASS is printed.

Test setup, expected-data and expected-inventory construction, fixture copying,
polling, and helper mechanics do not create cases by themselves. An assertion
helper checking independently driven product targets must preserve their case
identities. Loops and printed PASS-line counts do not determine case count. Bound
distinct non-loop parent assertions separately, without double-counting
parameterised children.

