#!/usr/bin/env bash
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/elelem-workflow-tests.XXXXXX")" || {
  printf '[FAIL] temporary_directory: could not create test directory\n' >&2
  exit 1
}
trap '[[ -n "${TEST_TMP:-}" ]] && rm -rf -- "$TEST_TMP"' EXIT

source "$REPO_ROOT/_install-common.sh"
source "$REPO_ROOT/install-codex.sh"

passed=0
failed=0
workflow_files=(
  "skills/workflow-coordinator/SKILL.md"
  "skills/workflow-coordinator/context-maintenance.md"
  "skills/_shared/workflow-recovery.md"
  "skills/research/SKILL.md"
  "skills/brainstorming/SKILL.md"
  "skills/work-on-ticket/SKILL.md"
  "skills/create-tickets/SKILL.md"
  "skills/detect-ticketing-system/SKILL.md"
  "skills/_shared/tickets.md"
  "skills/_shared/ticket-creation.md"
  "skills/_shared/ticket-recovery.md"
  "skills/fast-path-implementation/SKILL.md"
  "skills/_shared/worker-contract.md"
  "skills/_shared/code-review.md"
  "skills/wave-planning/SKILL.md"
  "skills/implementation-planning/SKILL.md"
  "skills/implementation-planning/blueprint-reviewer-prompt.md"
  "skills/_shared/phase-evidence.md"
  "skills/_shared/workflow-artifacts.md"
  "skills/_shared/task-briefs.md"
  "skills/_shared/subagent-dispatch.md"
  "skills/_shared/wave-readiness.md"
  "skills/_shared/test-pruning.md"
  "skills/_shared/meaningful-assertions.md"
  "skills/test-pruning/SKILL.md"
  "skills/test-driven-development/SKILL.md"
  "skills/subagent-driven-development/SKILL.md"
  "skills/subagent-driven-development/implementer-prompt.md"
  "skills/subagent-driven-development/reviewer-prompt.md"
)
skill_files=(
  "skills/test-pruning/SKILL.md"
  "skills/workflow-coordinator/SKILL.md"
  "skills/research/SKILL.md"
  "skills/wave-planning/SKILL.md"
  "skills/implementation-planning/SKILL.md"
)

_pass() {
  printf '[PASS] %s\n' "$1"
  (( passed++ )) || true
}

_fail() {
  printf '[FAIL] %s: %s\n' "$1" "$2"
  (( failed++ )) || true
}

_load_array() {
  local array_name="$1"
  local installer="$2"
  local declaration
  declaration="$(awk -v name="$array_name" 'substr($0, 1, length(name) + 2) == name "=(" {copy=1} copy {print} copy && $0 == ")" {exit}' "$installer")"
  if [[ -z "$declaration" ]]; then
    return 1
  fi
  eval "$declaration"
}

_load_function() {
  local function_name="$1"
  local installer="$2"
  local declaration
  declaration="$(awk -v name="$function_name" 'substr($0, 1, length(name) + 4) == name "() {" {copy=1} copy {print} copy && $0 == "}" {exit}' "$installer")"
  if [[ -z "$declaration" ]]; then
    return 1
  fi
  eval "$declaration"
}

_check_skill_frontmatter() {
  local file relative name frontmatter
  for relative in "${skill_files[@]}"; do
    file="$REPO_ROOT/$relative"
    name="${relative#skills/}"
    name="${name%/SKILL.md}"
    if [[ ! -f "$file" ]]; then
      continue
    fi
    frontmatter="$(sed -n '2,/^---$/p' "$file" | sed '$d')"
    if [[ "$(head -n 1 "$file")" != '---' ]] || ! awk 'NR > 1 && $0 == "---" {found=1; exit} END {exit !found}' "$file" || ! printf '%s\n' "$frontmatter" | grep -Eq "^name: ${name//\//-}$" || ! printf '%s\n' "$frontmatter" | grep -Eq '^name: [a-z0-9]+(-[a-z0-9]+)*$'; then
      _fail "skill_frontmatter_${name//\//_}" "expected YAML frontmatter with name ${name//\//-}"
    else
      _pass "skill_frontmatter_${name//\//_}"
    fi
  done
}

_copy_and_substitute_harness() {
  local harness="$1"
  local target="$2"
  local resolve_function="$3"
  local placeholders_ref="$4"
  local substitutions_ref="$5"
  local file manifest=() files=()
  local source_dir="$REPO_ROOT/skills"
  mkdir -p "$target"
  for file in "${workflow_files[@]}"; do
    if [[ ! -f "$source_dir/${file#skills/}" ]]; then
      _fail "${harness}_installer_copy_and_substitution" "source files are incomplete; cannot exercise installer helpers"
      return
    fi
    files+=("${file#skills/}")
  done
  install_files_from_dir "$source_dir" "$target" skills manifest files "$resolve_function"
  substitute_tool_names "$target" "$placeholders_ref" "$substitutions_ref"
}

test_claude_installer_copy_and_substitution() {
  local installer="$REPO_ROOT/install-claude.sh"
  SKILLS_SOURCE="$REPO_ROOT/skills"
  if ! _load_array CLAUDE_PLACEHOLDERS "$installer" || ! _load_array CLAUDE_SUBSTITUTIONS "$installer" || ! _load_function _skill_resolve_dst "$installer"; then
    _fail "claude_installer_copy_and_substitution" "could not extract installer maps or destination resolver"
    return
  fi
  _copy_and_substitute_harness claude "$TEST_TMP/claude/skills" _skill_resolve_dst CLAUDE_PLACEHOLDERS CLAUDE_SUBSTITUTIONS
}

test_opencode_installer_copy_and_substitution() {
  local installer="$REPO_ROOT/install-opencode.sh"
  SKILLS_SOURCE="$REPO_ROOT/skills"
  if ! _load_array OPENCODE_PLACEHOLDERS "$installer" || ! _load_array OPENCODE_SUBSTITUTIONS "$installer" || ! _load_function _skill_resolve_dst "$installer"; then
    _fail "opencode_installer_copy_and_substitution" "could not extract installer maps or destination resolver"
    return
  fi
  _copy_and_substitute_harness opencode "$TEST_TMP/opencode/skills" _skill_resolve_dst OPENCODE_PLACEHOLDERS OPENCODE_SUBSTITUTIONS
}

test_codex_installer_copy_and_substitution() {
  local target="$TEST_TMP/codex/skills"
  local file manifest=() files=()
  local source_dir="$REPO_ROOT/skills"
  mkdir -p "$target"
  for file in "${workflow_files[@]}"; do
    if [[ ! -f "$source_dir/${file#skills/}" ]]; then
      _fail "codex_installer_copy_and_substitution" "source files are incomplete; cannot exercise installer helpers"
      return
    fi
    files+=("${file#skills/}")
  done
  install_files_from_dir "$source_dir" "$target" .agents/skills manifest files _codex_skill_resolve_dst
  _codex_substitute_placeholders_tree "$target"
  if ! scan_no_unsubstituted_placeholders "$target"; then
    _fail "codex_installer_copy_and_substitution" "Codex installer scan found unresolved placeholders"
    return
  fi
}

test_test_pruning_contract_is_documented() {
  local file token requirement normalized missing=0
  local requirements=(
    "rules/common/testing.md|Final test pruning"
    "skills/_shared/test-pruning.md|read-only"
    "skills/_shared/test-pruning.md|canonical value rule"
    "skills/_shared/test-pruning.md|discovery-count"
    "skills/_shared/test-pruning.md|workflow.md"
    "skills/_shared/test-pruning.md|COMPLETE CURRENT MEANINGFUL ASSERTIONS SECTION VERBATIM"
    "skills/_shared/test-pruning.md|ACTUAL_TASK_DIFF_PATHS_AND_SCOPE_EVIDENCE"
    "skills/_shared/test-pruning.md|TEST_SOURCE_AND_CONTEXT"
    "skills/_shared/test-pruning.md|INPUT_PATHS_AND_CONTENT_IDENTITIES"
    "skills/_shared/test-pruning.md|ACTIVE_TASK_OWNERSHIP_AND_STABILITY_EVIDENCE"
    "skills/_shared/test-pruning.md|APPROVED_BEHAVIOUR_TO_REQUIREMENT_MAP"
    "skills/_shared/test-pruning.md|PRE_PRUNE_CHECKS_AND_DISCOVERY_COUNTS"
    "skills/_shared/test-pruning.md|POST_PRUNE_COMMAND_AND_COUNTING_METHOD"
    "skills/_shared/test-pruning.md|survivor stability"
    "skills/test-driven-development/SKILL.md|TDD-only skip"
    "skills/test-driven-development/SKILL.md|Assertions protect named behaviour"
    "skills/_shared/test-pruning.md|pre-prune"
    "skills/_shared/test-pruning.md|post-prune"
    "skills/subagent-driven-development/implementer-prompt.md|baseline"
    "skills/_shared/worker-contract.md|does not audit or prune tests"
    "skills/subagent-driven-development/implementer-prompt.md|Implementation workers sections"
    "skills/subagent-driven-development/reviewer-prompt.md|Important finding"
    "README.md|test pruning"
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement%%|*}"
    token="${requirement#*|}"
    if [[ ! -f "$REPO_ROOT/$file" ]]; then
      _fail "test_pruning_contract_${file//\//_}_${token//[^[:alnum:]]/_}" "expected $file to document $token"
      missing=1
      continue
    fi
    normalized="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Fqi "$token" <<< "$normalized"; then
      _fail "test_pruning_contract_${file//\//_}_${token//[^[:alnum:]]/_}" "expected $file to document $token"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "test_pruning_contract_is_documented"
  fi
}

test_auditor_policy_categories_and_decisions_are_explicit() {
  local testing_rules="$REPO_ROOT/skills/_shared/meaningful-assertions.md"
  local content requirement pattern missing=0
  content="$(tr '\n' ' ' < "$testing_rules" | tr -s '[:space:]' ' ')"
  local requirements=(
    'decision categories|scaffolding.{0,120}implementation-detail.{0,120}duplicate.{0,120}timing-dependent'
    'verdicts|KEEP.{0,100}REMOVE.{0,100}MERGE'
    'category-first ordering|Classify each test.{0,160}scaffolding'
    'removal without defect claim|cannot name a production defect.{0,160}(remove|REMOVE)'
    'duplicate shared defect|duplicate when one retained survivor.{0,120}defect shared'
    'merge condition|small assertion.{0,120}KEEP survivor.{0,120}MERGE'
    'project precedence|higher-priority instructions.{0,100}canonical.{0,100}project rules.{0,100}generic categories'
    'category guard continuation|category guard.{0,120}later removal'
    'category guard condition|category guard permits removal only when a retained survivor detects the named defect or the auditor states that no defect can be caught, unless applicable project rules relax the guard'
    'wrong-layer source|wrong-layer.{0,120}project rules define'
    'survivor constraints|stable.{0,80}retained.{0,80}non-cyclic'
    'last-test protection|Never delete a test file or its last test'
  )
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "auditor_policy_${requirement%%|*}" "expected canonical policy for ${requirement%%|*}"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "auditor_policy_categories_and_decisions_are_explicit"
  fi
}

test_auditor_rule_discovery_freezes_complete_harness_sources() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local content requirement pattern missing=0
  content="$(tr '\n' ' ' < "$helper" | tr -s '[:space:]' ' ')"
  local requirements=(
    'Claude active sources|Claude Code.{0,220}(active user|user-scope).{0,120}project.{0,120}globs'
    'Claude scope caveat|Claude Code.{0,220}(user-scope caveat|globs.{0,80}not honoured)'
    'OpenCode active sources|OpenCode.{0,220}configured instruction globs.{0,140}project instructions'
    'OpenCode Claude fallback|OpenCode.{0,180}Claude Code fallback when enabled'
    'Codex active sources|Codex.{0,220}(active user|user and project).{0,160}AGENTS\.md'
    'Codex selected packs|Codex.{0,220}(selected packs|managed blocks)'
    'complete empty source set|none.{0,120}complete applicable project-rule set.{0,80}empty'
    'uncertain applicability blocks|applicability.{0,120}(cannot be established|uncertain).{0,100}block'
    'frozen identity|freeze.{0,120}(source identities|identity).{0,180}dispatch.{0,120}acceptance'
    'old active instructions|older conflicting active instructions.{0,160}(installed|active)'
    'source edit is not activation|source edit alone is not activation'
  )
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "auditor_discovery_${requirement%%|*}" "expected complete source discovery for ${requirement%%|*}"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "auditor_rule_discovery_freezes_complete_harness_sources"
  fi
}

test_auditor_inventory_merge_recovery_and_dependency_invalidation() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local content requirement pattern missing=0
  content="$(tr '\n' ' ' < "$helper" | tr -s '[:space:]' ' ')"
  local requirements=(
    'initial full inventory|initial (live )?inventory.{0,160}every test.{0,120}(older|parameterised)'
    'stable input identity|stable input identities.{0,120}(test|case|production|fixture)'
    'nonzero per-file and total counts|non-zero.{0,120}(per-file.{0,120}total.{0,120}discovery|discovery counts.{0,100}per current-live file and total)'
    'executed-case trace|trace.{0,160}(each|every).{0,100}(case|invocation)'
    'three auditor decisions|KEEP.{0,80}REMOVE.{0,80}MERGE'
    'merge source and keep survivor|MERGE.{0,180}current-audit KEEP survivor'
    'merge assertion evidence|added assertion.{0,120}production line.{0,120}reachable path.{0,120}failure reason'
    'withhold unsupported merge|otherwise report and withhold'
    'accepted merged snapshot|combined authorised edits.{0,120}accepted post-prune snapshot'
    'transitive survivor invalidation|transitive.{0,160}survivor.{0,120}invalidation'
    're-audit after green|after GREEN.{0,120}re-audit'
    'removed source reassessment|removed source.{0,160}(reassess|reassessment)'
    'restore only unsupported removals|restore.{0,160}no longer supports removal'
    'scoped restoration safety|scoped recovery.{0,160}cannot apply without overwriting later work.{0,120}stop and ask'
    'recalculate actual coverage|actually applied and withheld.{0,160}coverage'
    'required coverage blocks|missing required behaviour coverage.{0,100}blocks'
  )
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "auditor_lifecycle_${requirement%%|*}" "expected audit lifecycle for ${requirement%%|*}"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "auditor_inventory_merge_recovery_and_dependency_invalidation"
  fi
}

test_removal_handoff_requires_survivors_only_when_the_criterion_does() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local content requirement pattern missing=0
  content="$(tr '\n' ' ' < "$helper" | tr -s '[:space:]' ' ')"
  local requirements=(
    'source and decision evidence always|Before assigning any removal or merge.{0,220}exact source.{0,160}decision evidence'
    'no survivor explicitly recorded|If the criterion requires no survivor, explicitly record `no survivor required`'
    'survivor evidence is criterion-dependent|Record survivor identity and evidence only when the decision criterion requires it'
    'duplicate removal survivor proof|duplicate.{0,20}REMOVE.{0,100}retained survivor.{0,120}shared defect'
    'merge survivor proof|MERGE.{0,100}current-audit `KEEP` survivor.{0,200}added assertion.{0,100}production line.{0,100}reachable path.{0,100}failure reason'
  )
  if grep -Fqi 'For removal, record the source and survivor.' <<< "$content"; then
    _fail "removal_handoff_unconditional_survivor" "removal handoff still requires a survivor unconditionally"
    missing=1
  fi
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "removal_handoff_${requirement%%|*}" "expected removal handoff to cover ${requirement%%|*}"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "removal_handoff_requires_survivors_only_when_the_criterion_does"
  fi
}

test_uncertain_survivor_handling_does_not_override_named_removal() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local content requirement pattern missing=0
  content="$(tr '\n' ' ' < "$helper" | tr -s '[:space:]' ' ')"
  local requirements=(
    'stable survivor requirements|Survivors must be real, stable, retained, and non-cyclic'
    'uncertain proof does not establish coverage|Uncertain survivor proof cannot establish retained coverage'
    'uncertain application is not applied|Uncertain safe application blocks applying a proposed removal or merge'
    'unverified coverage is not claimed|do not claim unverified coverage is preserved'
    'canonical removal criterion remains|These uncertainties do not override a REMOVE otherwise permitted by the canonical rule when the auditor cannot name a production defect'
  )
  if grep -Fqi 'Keep uncertain coverage' <<< "$content"; then
    _fail "uncertain_survivor_handling_unqualified_keep" "unqualified uncertainty handling can override the canonical removal criterion"
    missing=1
  fi
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "uncertain_survivor_${requirement%%|*}" "expected uncertainty handling for ${requirement%%|*}"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "uncertain_survivor_handling_does_not_override_named_removal"
  fi
}

test_archived_removed_sources_are_separate_from_live_execution() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local content requirement pattern missing=0
  content="$(tr '\n' ' ' < "$helper" | tr -s '[:space:]' ' ')"
  local requirements=(
    'archive separate from live|archived removed-source records.{0,100}separate from the current live inventory'
    'archived reassessment input|Archived removed-source reassessments, separate from current-live cases'
    'preserved archived source|ARCHIVED_REMOVED_SOURCE_AND_CONTEXT'
    'archived snapshot identity|ARCHIVED_PRE_REMOVAL_SNAPSHOT_IDENTITIES'
    'archived prior checks and discovery|ARCHIVED_PRIOR_CHECKS_AND_DISCOVERY_EVIDENCE'
    'archive not expected to execute now|Archived cases are not required to execute in the current live run'
    'no invented archive evidence|Do not invent or fabricate prior evidence'
    'separate archived report rows|separate report rows for current-live cases and archived reassessments'
  )
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "archived_live_inventory_${requirement%%|*}" "expected archived-source separation for ${requirement%%|*}"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "archived_removed_sources_are_separate_from_live_execution"
  fi
}

test_archived_trace_is_required_only_when_original_runner_needs_it() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local content requirement pattern missing=0
  content="$(tr '\n' ' ' < "$helper" | tr -s '[:space:]' ' ')"
  local requirements=(
    'exact archived source and context|exact preserved source and surrounding context'
    'archived snapshot always required|pre-removal snapshot identities'
    'prior checks and discovery always required|Archived removed-source reassessments.{0,250}Always require.{0,240}actual prior check and discovery evidence'
    'original runner determines trace applicability|original runner.{0,100}whether historical trace evidence was applicable'
    'indirect original runner requires trace|Require prior trace-to-case evidence.{0,100}original runner was indirect'
    'direct original runner needs no trace|when the original runner was direct.{0,160}prior check and discovery evidence is sufficient.{0,40}trace is not required'
    'complete archive evidence blocks|If any required archived evidence is missing, unstable, or inconsistent, return.{0,20}BLOCKED'
    'complete archive evidence inputs|Archived evidence is complete only when.{0,200}(snapshot identities|prior check and discovery evidence)'
    'prompt identifies trace applicability|ARCHIVED_ORIGINAL_RUNNER_AND_TRACE_APPLICABILITY'
    'prompt has conditional trace field|ARCHIVED_PRIOR_TRACE_EVIDENCE_IF_APPLICABLE'
    'report explains conditional trace|Archived reassessment rows.{0,240}actual prior check/discovery evidence.{0,220}trace applicability'
    'live green remains mandatory|fresh.{0,50}stable GREEN result with exit status zero'
    'live discovery remains nonzero|non-zero discovery counts per current-live file and total'
    'pre-green removal remains blocked|A non-zero exit status blocks removal and auditor dispatch'
  )
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "archived_trace_applicability_${requirement%%|*}" "expected archived trace handling for ${requirement%%|*}"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "archived_trace_is_required_only_when_original_runner_needs_it"
  fi
}

test_archived_evidence_has_one_dispatcher_owner_and_preserves_auditor_obligations() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local owner recovery delta auditor content requirement pattern missing=0
  local requirements=(
    'preserved source and context|exact preserved source and surrounding context'
    'pre-removal snapshot|pre-removal snapshot identities'
    'actual checks and discovery|actual prior check and discovery evidence.{0,140}commands, outputs, exit status, and discovery counts'
    'original runner applicability|original runner and whether historical trace evidence was applicable'
    'indirect runner trace|prior trace-to-case evidence when the original runner was indirect'
    'direct runner no trace|when the original runner was direct.{0,140}trace is not required'
    'archived execution separation|Archived cases are not required to execute in the current live run'
    'missing evidence blocks|missing, unstable, or inconsistent, return `BLOCKED`'
    'separate report rows|separate report rows for current-live cases and archived reassessments'
  )
  owner="$(sed -n '/^### Archived-source reassessment evidence$/,/^### Live audit decisions and coverage$/p' "$helper" | sed '$d' | tr '\n' ' ' | tr -s '[:space:]' ' ')"
  recovery="$(sed -n '/^## Evidence, invalidation, and handoff$/,/^## Bounded pruning-delta review/p' "$helper")"
  delta="$(sed -n '/^## Bounded pruning-delta review and final handoff$/,/^## Auditor prompt template/p' "$helper")"
  auditor="$(sed -n '/^## Auditor prompt template/,$p' "$helper" | tr '\n' ' ' | tr -s '[:space:]' ' ')"
  if [[ "$(grep -Ec '^### Archived-source reassessment evidence$' "$helper")" -ne 1 ]]; then
    _fail 'archived_evidence_owner_count' 'expected one authoritative archived-source dispatcher subsection'
    missing=1
  fi
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$owner"; then
      _fail "archived_evidence_owner_${requirement%%|*}" 'authoritative dispatcher subsection lacks a required archived-evidence rule'
      missing=1
    fi
  done
  if ! grep -Fq '#archived-source-reassessment-evidence' <<< "$recovery" || ! grep -Fq '#archived-source-reassessment-evidence' <<< "$delta"; then
    _fail 'archived_evidence_procedure_links' 'recovery and delta-review procedures must link to the authoritative subsection'
    missing=1
  fi
  if grep -Eiq 'exact preserved source and surrounding context|Require historical trace evidence only|actual prior check and discovery evidence for each archived source' <<< "$recovery $delta"; then
    _fail 'archived_evidence_procedures_do_not_repeat_dispatcher_rules' 'procedural sections repeat archived-evidence dispatcher requirements'
    missing=1
  fi
  if ! grep -Fq 'For every archived source require its exact preserved source and context' <<< "$auditor" ||
    ! grep -Fq 'Require historical trace-to-case evidence for an indirect original runner' <<< "$auditor" ||
    ! grep -Fq 'If any required archived input or evidence is missing, unstable, or inconsistent, return BLOCKED' <<< "$auditor" ||
    ! grep -Fq 'Return separate decisions and evidence for current-live cases and archived reassessments' <<< "$auditor";
  then
    _fail 'archived_evidence_auditor_packet_is_self_contained' 'auditor packet must retain complete archived-source obligations'
    missing=1
  fi
  (( missing == 0 )) && _pass 'archived_evidence_has_one_dispatcher_owner_and_preserves_auditor_obligations'
}

test_canonical_rule_resolution_uses_verified_active_scope() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local content requirement pattern missing=0
  content="$(tr '\n' ' ' < "$helper" | tr -s '[:space:]' ' ')"
  local requirements=(
    'active source set|Claude Code and OpenCode.{0,180}complete, verified active instruction source set and current harness instruction context'
    'different install scopes|skill and active rule may be installed in different user or project scopes'
    'active source authority|select the source using active rule applicability.{0,120}harness'
    'frozen identity validation|verify.{0,20}selected source identity.{0,120}frozen inputs'
    'ambiguous authority blocks|If the active authoritative source.{0,160}missing, inconsistent, or ambiguous, block before dispatch'
    'no adjacency or guessed path|Do not infer the active rule source from adjacency to this helper or a guessed path'
    'no uninstalled fallback|Do not guess a path or fall back to an uninstalled source'
    'Codex managed block retained|Codex.{0,100}active elelem-managed `AGENTS.md` block'
    'Codex unique testing rule entry|unique `## rules/common/testing.md` rule entry'
    'canonical section copied verbatim|complete Meaningful Assertions section verbatim'
  )
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "canonical_rule_scope_${requirement%%|*}" "expected active-rule resolution for ${requirement%%|*}"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "canonical_rule_resolution_uses_verified_active_scope"
  fi
}

test_on_demand_pruning_authority_contract() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local content requirement missing=0
  content="$(tr '\n' ' ' < "$helper" | tr -s '[:space:]' ' ')"
  local requirements=(
    'active trigger|unique .{0,30}Final test pruning'
    'sibling read|READ_FILE_TOOL.{0,180}relative.{0,100}loaded helper'
    'raw digest|SHA-256.{0,100}809ce254c1db1ee00979d1287299c71b0cb8b69dc7993343c0066e66bfb5daf2'
    'first read|first read.{0,160}(digest|hash)'
    'freeze resource|freeze.{0,160}trigger.{0,100}helper.{0,100}resource'
    'no checkout fallback|no.{0,100}(checkout|memory).{0,100}fallback'
    'block missing capability|(missing|unavailable).{0,100}(verification|hash).{0,100}block'
  )
  for requirement in "${requirements[@]}"; do
    if ! grep -Eiq "${requirement#*|}" <<< "$content"; then
      _fail "on_demand_authority_${requirement%%|*}" 'missing active source or integrity contract'
      missing=1
    fi
  done
  (( missing != 0 )) || _pass 'on_demand_pruning_authority_contract'
}

test_installed_on_demand_criteria_sources() {
  local output
  output="$(python3 - "$TEST_TMP" "$REPO_ROOT" <<'PY'
import hashlib
import shutil
import sys
from pathlib import Path

fixtures, root = map(Path, sys.argv[1:])
pin = "809ce254c1db1ee00979d1287299c71b0cb8b69dc7993343c0066e66bfb5daf2"
source = root / "skills/_shared/meaningful-assertions.md"
if not source.is_file():
    raise SystemExit("criteria source is missing")
if hashlib.sha256(source.read_bytes()).hexdigest() != pin:
    raise SystemExit("source digest differs")
rule = (root / "rules/common/testing.md").read_text()
if rule.count("## Final test pruning\n") != 1 or "## Meaningful Assertions\n" in rule:
    raise SystemExit("source trigger is missing, duplicated or mixed")
trigger_heading = "## Final test pruning\n"
trigger = rule.split(trigger_heading, 1)[1].split("\n## ", 1)[0]
trigger_bytes = (trigger_heading + trigger + "\n").encode()
trigger_pin = "fdfae5c53d187991b9163845297ab2b2749225dfc4b2784f5b80101155a3a231"
if hashlib.sha256(trigger_bytes).hexdigest() != trigger_pin:
    raise SystemExit("source trigger digest differs")

def active_rule(harness, directory):
    path = directory / ("AGENTS.md" if harness == "codex" else "rules/common/testing.md")
    active = path.read_bytes().splitlines(keepends=True)
    if harness == "codex":
        start = b"<!-- elelem:codex:start -->\n"
        end = b"<!-- elelem:codex:end -->\n"
        if active.count(start) != 1 or active.count(end) != 1 or active.index(start) >= active.index(end):
            raise ValueError("managed block")
        active = active[active.index(start) + 1:active.index(end)]
        heading = b"## rules/common/testing.md\n"
        if active.count(heading) != 1:
            raise ValueError("testing entry")
        start_index = active.index(heading) + 1
        end_index = next((index for index in range(start_index, len(active)) if active[index].startswith(b"## rules/")), len(active))
        active = active[start_index:end_index]
    return active

def validate(harness, rule_scope, helper_scope):
    active = active_rule(harness, rule_scope)
    heading = trigger_heading.encode()
    if active.count(heading) != 1 or b"## Meaningful Assertions\n" in active:
        raise ValueError("active trigger")
    start = active.index(heading)
    end = next((index for index in range(start + 1, len(active)) if active[index].startswith(b"## ")), len(active))
    actual = b"".join(active[start:end])
    if actual != trigger_bytes or hashlib.sha256(actual).hexdigest() != trigger_pin:
        raise ValueError("active trigger")
    helper = helper_scope / "skills/_shared/test-pruning.md"
    resource = helper.with_name("meaningful-assertions.md")
    if not helper.is_file() or not resource.is_file():
        raise ValueError("missing sibling")
    if hashlib.sha256(resource.read_bytes()).hexdigest() != pin:
        raise ValueError("resource digest")

reads = []
read_bytes = Path.read_bytes

def record_reads(path):
    if path.name in ("testing.md", "AGENTS.md", "meaningful-assertions.md"):
        reads.append(path)
    return read_bytes(path)

Path.read_bytes = record_reads
failures = []
for harness in ("claude", "opencode", "codex"):
    original = fixtures / harness
    helper_scope = fixtures / f"independent-{harness}-helper"
    shutil.copytree(original / "skills", helper_scope / "skills")
    relative_rule = "AGENTS.md" if harness == "codex" else "rules/common/testing.md"
    criteria_path = helper_scope / "skills/_shared/meaningful-assertions.md"
    reads.clear()
    validate(harness, original, helper_scope)
    if reads != [original / relative_rule, criteria_path]:
        failures.append(f"{harness} control: expected active rule read before one criteria read, got {reads}")
    print(f"{harness}_active_trigger_and_installed_sibling_control")
    mutations = [
        ("missing", "missing sibling"),
        ("decision", "resource digest"),
        ("mixed", "active trigger"),
        ("duplicate", "active trigger"),
        ("stale", "active trigger"),
        ("crlf", "active trigger"),
        ("similar-heading", "active trigger"),
    ]
    if harness == "codex":
        mutations.append(("in-block-decoy", "active trigger"))
    for mutation, expected in mutations:
        directory = fixtures / f"pruning-{harness}-{mutation}"
        isolated_rule = directory / "active"
        isolated_helper = directory / "helper"
        shutil.copytree(helper_scope, isolated_helper)
        active_path = isolated_rule / relative_rule
        active_path.parent.mkdir(parents=True)
        shutil.copy2(original / relative_rule, active_path)
        resource = isolated_helper / "skills/_shared/meaningful-assertions.md"
        if mutation == "missing":
            resource.unlink()
            decoy = directory / "checkout/skills/_shared/meaningful-assertions.md"
            decoy.parent.mkdir(parents=True)
            shutil.copy2(source, decoy)
        elif mutation == "decision":
            content = resource.read_bytes()
            altered = content.replace(b"Otherwise KEEP.", b"Otherwise DROP.", 1)
            if len(content) != len(altered) or content == altered or not altered.endswith(b"\n\n") or not altered.startswith(b"## Meaningful Assertions\n"):
                raise SystemExit("same-length mutation did not preserve structure")
            resource.write_bytes(altered)
        elif mutation == "crlf":
            content = active_path.read_bytes()
            raw_trigger = (trigger_heading + trigger).encode()
            active_path.write_bytes(content.replace(raw_trigger, raw_trigger.replace(b"\n", b"\r\n"), 1))
        elif mutation == "in-block-decoy":
            content = active_path.read_bytes()
            if content.count(trigger_bytes) != 1:
                raise SystemExit("decoy fixture does not have one trigger")
            lines = content.replace(trigger_bytes, b"", 1).splitlines(keepends=True)
            rule_start = lines.index(b"## rules/common/testing.md\n") + 1
            boundary = next(index for index in range(rule_start, len(lines)) if lines[index].startswith(b"## rules/") or lines[index] == b"<!-- elelem:codex:end -->\n")
            lines[boundary:boundary] = [b"## rules/elelem-language-packs.md\n", trigger_bytes]
            active_path.write_bytes(b"".join(lines))
        else:
            content = active_path.read_text()
            if mutation == "mixed":
                content = content.replace(trigger_heading, "## Meaningful Assertions\nlegacy\n\n" + trigger_heading, 1)
            elif mutation == "duplicate":
                content = content.replace(trigger_heading, trigger_heading + trigger + "\n" + trigger_heading, 1)
            elif mutation == "similar-heading":
                content = content.replace(trigger_heading, "### Final test pruning\n", 1)
            else:
                content = content.replace(trigger_heading + trigger, trigger_heading + trigger.replace("cumulative final reviewer", "earlier task reviewer"), 1)
            active_path.write_text(content)
        try:
            reads.clear()
            validate(harness, isolated_rule, isolated_helper)
        except ValueError as error:
            if str(error) != expected:
                raise SystemExit(f"{harness} {mutation}: wrong rejection {error}")
            if expected == "active trigger" and reads != [active_path]:
                failures.append(f"{harness} {mutation}: expected zero criteria reads, got {reads}")
        else:
            failures.append(f"{harness} {mutation}: mutation accepted")
            continue
        print(f"{harness}_rejects_{mutation}")
if failures:
    raise SystemExit("\n".join(failures))
PY
)" || {
    _fail 'installed_on_demand_criteria_sources' "$output"
    return
  }
  while IFS= read -r output; do
    _pass "installed_on_demand_${output}"
  done <<< "$output"
}

test_auditor_contract_is_wired_to_workers_reviewers_docs_and_scenarios() {
  local requirement file token content missing=0
  local requirements=(
    'readme category policy|README.md|timing-dependent'
    'readme merge policy|README.md|MERGE'
    'readme authority policy|README.md|active instruction sources'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement#*|}"
    file="${file%%|*}"
    token="${requirement##*|}"
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Fqi "$token" <<< "$content"; then
      _fail "auditor_wiring_${requirement%%|*}" "expected $file to document $token"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "auditor_contract_is_wired_to_workers_reviewers_docs_and_scenarios"
  fi
}

test_auditor_prompt_supplies_category_definitions_and_authority_inputs() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local content requirement pattern missing=0
  content="$(tr '\n' ' ' < "$helper" | tr -s '[:space:]' ' ')"
  local requirements=(
    'classification-only purpose|Generic category meanings.{0,120}classify observable test shape only'
    'scaffolding without crashing|Scaffolding.{0,120}renders-without-crashing'
    'scaffolding exported shape|Scaffolding.{0,160}export/module/type-shape'
    'scaffolding literal constant|Scaffolding.{0,200}literal constant'
    'scaffolding own mock|Scaffolding.{0,220}its own mock'
    'scaffolding intermediate flow|Scaffolding.{0,240}intermediate full-flow step'
    'scaffolding redundant input classes|Scaffolding.{0,220}redundant input-class cases'
    'implementation detail examples|Implementation-detail.{0,180}internal call counts.{0,80}CSS class names.{0,80}DOM structure.{0,80}child props'
    'duplicate category definition|Duplicate.{0,120}same shared production defect'
    'timing category definition|Timing-dependent.{0,180}real timers.{0,100}waitFor.{0,20}chains.{0,100}deterministic signal'
    'wrong-layer definition|Wrong-layer.{0,120}only when applicable project test rules define the category'
    'categories are not value rules|do not infer KEEP, REMOVE, or MERGE solely from a category'
    'higher-priority instructions input|Applicable higher-priority testing instructions.{0,80}verbatim'
    'higher-priority empty set condition|none.{0,20}only when the complete active higher-priority set is established empty'
    'higher-priority source block|If applicable higher-priority testing instructions are missing or ambiguous, return BLOCKED'
    'exact merge paths input|Exact permitted write paths for automatic MERGE application'
    'merge path authority input|Authority and task-scope evidence for those paths'
    'merge path blocker|If exact permitted MERGE write paths or their scope evidence are missing or ambiguous, return BLOCKED'
    'no history fallback|Do not use inherited session history to fill missing instruction or write-scope inputs'
    'merge survivor path gate|current-audit KEEP.{0,160}path exactly matches an authorised path in the supplied permitted-write-path list'
    'merge outside scope withheld|path is outside the permitted write paths.{0,100}withhold'
  )
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "auditor_prompt_${requirement%%|*}" "expected shared auditor prompt to supply ${requirement%%|*}"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "auditor_prompt_supplies_category_definitions_and_authority_inputs"
  fi
}

test_final_pruning_task_honors_scoped_pruning_audit_skips() {
  local requirement file token content missing=0
  local requirements=(
    'exact scope|exact user authorisation and the skipped file/case scope'
    'no pruning|confirm no removal or merge was applied in that scope'
    'skipped status|`SKIPPED` and unverified'
    'no audit evidence|not pruning-audit evidence'
    'no skipped audit|Do not dispatch or repeat a pruning audit for the skipped scope'
    'includes skipped-audit files|Prior task and cumulative reviews remain required for all task changes, including changes in files with skipped pruning audits'
    'skips only pruning evidence|Only skip pruning-evidence inspection for the explicitly skipped file/case scope'
    'continues unskipped checks|Continue all unskipped checks'
    'skip-record field|PRUNING_AUDIT_SKIP_RECORDS_OR_NONE'
    'explicit none|`none` when no pruning-audit skip was authorised'
    'skip source|exact source and instruction text'
    'skip file scope|skipped test-bearing file/case scope'
    'skip reason and consequence|reason and consequence'
    'absent record blocks|If the skip record is absent or incomplete, report BLOCKED'
    'no inferred skip|Do not infer an authorised skip from a missing record or audit evidence'
  )
  for requirement in "${requirements[@]}"; do
    file='skills/_shared/test-pruning.md'
    token="${requirement##*|}"
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Fqi "$token" <<< "$content"; then
      _fail "reviewer_audit_skip_${requirement%%|*}" "expected $file to document $token"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "final_pruning_task_honors_scoped_pruning_audit_skips"
  fi
}

test_final_pruning_review_accepts_runner_appropriate_pruning_evidence() {
  local file requirement token content missing=0
  local reviewer_prompts=(
    'skills/_shared/test-pruning.md'
  )
  local requirements=(
    'current live discovery counts|non-zero per-file and total discovery counts'
    'indirect runner trace requirement|For indirect runners, require trace-to-case execution evidence'
    'direct runner evidence accepted|For direct runners, accept actual check output and discovery evidence without requiring a trace'
    'post-prune counts remain checked|post-prune discovery counts must match actual applied decisions and remain non-zero per file and in total'
    'last test protection remains|No file or last test may be deleted'
    'archived evidence owner link|For archived reassessments, follow [Archived-source reassessment evidence](#archived-source-reassessment-evidence)'
    'auditor prompt retains archive source requirements|For every archived source require its exact preserved source and context'
    'auditor prompt retains conditional trace|Require historical trace-to-case evidence for an indirect original runner'
    'missing archive evidence blocks|If any required archived input or evidence is missing, unstable, or inconsistent, return BLOCKED'
  )
  for file in "${reviewer_prompts[@]}"; do
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    for requirement in "${requirements[@]}"; do
      token="${requirement#*|}"
      if ! grep -Fq "$token" <<< "$content"; then
        _fail "reviewer_runner_evidence_${file##*/}_${requirement%%|*}" "expected $file to check ${requirement%%|*}"
        missing=1
      fi
    done
  done
  if (( missing == 0 )); then
    _pass "final_pruning_review_accepts_runner_appropriate_pruning_evidence"
  fi
}

test_final_pruning_runs_once_after_cumulative_reviewer_pass() {
  local requirement file pattern content missing=0
  local requirements=(
    'executor ordering|skills/subagent-driven-development/SKILL.md|cumulative final reviewer.*PASS.*invoke.*test-pruning'
    'coordinator ordering|skills/workflow-coordinator/SKILL.md|cumulative final reviewer.*PASS.*test-pruning'
    'one final task|skills/subagent-driven-development/SKILL.md|one separate final review-phase task'
    'approval is not trigger|skills/test-pruning/SKILL.md|not user approval'
    'single detailed procedure|skills/test-pruning/SKILL.md|../_shared/test-pruning.md'
    'missing path blocker|skills/_shared/test-pruning.md|Missing or unexplained deleted paths block'
    'no unrelated scope|skills/_shared/test-pruning.md|Do not include unrelated user work'
    'workflow baseline|skills/_shared/test-pruning.md|immutable workflow baseline'
    'task baseline|skills/_shared/test-pruning.md|task-start.*baseline'
    'empty live scope|skills/_shared/test-pruning.md|NOT APPLICABLE.*empty live scope, dispatch no auditor, apply no edits and perform no delta review.*Final verification still follows'
    'rename resolution|skills/_shared/test-pruning.md|resolve rename chains to current live destinations, deduplicate destinations'
    'reverted path retained|skills/_shared/test-pruning.md|Include a touched file even when its final contents equal its baseline'
    'auditor final review input|skills/_shared/test-pruning.md|CUMULATIVE_FINAL_REVIEW_PASS_AND_REVISION_OR_SEQUENCING_AUTHORISATION'
    'bounded delta review scope|skills/_shared/test-pruning.md|Do not expand this review into another cumulative implementation review or whole-workflow pruning audit'
    'pruning skip preserves gates|skills/_shared/test-pruning.md|pruning skip authorises no pruning edits and waives neither ordinary coverage review nor final verification'
    'substantive correction boundary|skills/_shared/test-pruning.md|Substantive corrections return to the proper implementation/review boundary'
    'no-change review|skills/_shared/test-pruning.md|No-change audits need no delta review'
    'no automatic loop|skills/_shared/test-pruning.md|Do not repeat cumulative review or restart pruning by default'
    'review skip sequencing|skills/_shared/test-pruning.md|cumulative-review skip is not a passing verdict.*explicit sequencing authorisation'
    'failure blocks|skills/_shared/test-pruning.md|Failures block completion'
    'targeted recovery|skills/_shared/test-pruning.md|one scheduled final task.*targeted evidence recovery'
    'ordinary worker handoff|skills/_shared/worker-contract.md|Report touched paths, not a whole-file inventory'
    'TDD handoff|skills/test-driven-development/SKILL.md|not a whole-file test/case inventory'
    'task history state|skills/_shared/workflow-artifacts.md|touched-path history.*reverted edits.*rename mappings'
    'brief history|skills/_shared/task-briefs.md|changed paths and rename mappings'
    'canonical timing|rules/common/testing.md|separate final task after (the )?cumulative final reviewer.*PASS'
    'workflow timing|rules/common/workflow.md|final test-pruning task.*final verification'
    'skill timing|rules/common/skills-policy.md|test pruning.*cumulative reviewer.*PASS'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement#*|}"
    pattern="${file#*|}"
    file="${file%%|*}"
    content=''
    [[ -f "$REPO_ROOT/$file" ]] && content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "final_pruning_${requirement%%|*}" "expected $file to protect ${requirement%%|*}"
      missing=1
    fi
  done
  (( missing != 0 )) || _pass "final_pruning_runs_once_after_cumulative_reviewer_pass"
}

test_cumulative_review_pass_adapts_the_actual_reviewer_result() {
  local file requirement pattern content missing=0
  local files=('skills/_shared/code-review.md')
  local requirements=(
    'favourable performed review|PASS.{0,180}only.{0,180}actually performed.{0,180}cumulative review'
    'producer status and readiness|Status.{0,30}REVIEWED.{0,80}Ready to merge.{0,30}Yes'
    'severity gate|no unresolved Critical or Important findings'
    'exact current revision|exact current cumulative revision'
    'raw result retained|retain.{0,120}raw reviewer result'
    'reviewer provenance retained|reviewer provenance.{0,160}(identity|session|source)'
    'reviewed alone rejected|REVIEWED.{0,30}alone is not sufficient'
    'adverse result rejected|With fixes.{0,30}No.{0,30}BLOCKED.{0,30}SKIPPED.{0,120}never map to.{0,20}PASS'
    'stale result rejected|stale.{0,80}missing.{0,120}never map to.{0,20}PASS'
    'skip exception preserves truth|explicit sequencing authorisation.{0,180}without inventing.{0,20}PASS'
  )
  for file in "${files[@]}"; do
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    for requirement in "${requirements[@]}"; do
      pattern="${requirement#*|}"
      if ! grep -Eiq "$pattern" <<< "$content"; then
        _fail "cumulative_review_adapter_${file//\//_}_${requirement%%|*}" "expected $file to protect ${requirement%%|*}"
        missing=1
      fi
    done
  done
  for file in 'skills/subagent-driven-development/SKILL.md' 'skills/_shared/test-pruning.md'; do
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Eiq 'load and apply.{0,120}code-review.md' <<< "$content" || grep -Fq 'At this consumer boundary, map to `PASS`' <<< "$content"; then
      _fail "cumulative_review_adapter_consumer_${file//\//_}" 'consumer must load the sole shared adapter'
      missing=1
    fi
  done
  (( missing != 0 )) || _pass 'cumulative_review_pass_adapts_the_actual_reviewer_result'
}


_check_ordinary_handoff_source() {
  local file="$1" content
  content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
  if grep -Eiq 'PRUNING_AUDIT_SKIP_RECORDS_OR_NONE|For a task that touched test-bearing files, inspect the pruning evidence|Before ordinary task (review|handoff), (require|supply) (pruning evidence|a whole-file inventory)|every test and parameterised case in each test-bearing file actually changed by the task' <<< "$content"; then
    _fail "ordinary_handoff_${file//\//_}" 'ordinary handoff must not require a pruning audit or whole-file inventory'
    return 1
  fi
}

test_ordinary_handoff_sources_reject_pruning_prerequisites() {
  local file missing=0
  local files=(
    'skills/subagent-driven-development/reviewer-prompt.md'
    'skills/fast-path-implementation/SKILL.md'
    'skills/test-driven-development/SKILL.md'
    'skills/subagent-driven-development/SKILL.md'
  )
  for file in "${files[@]}"; do
    _check_ordinary_handoff_source "$file" || missing=1
  done
  (( missing != 0 )) || _pass 'ordinary_handoff_sources_reject_pruning_prerequisites'
}


test_tdd_completion_gate_is_behaviour_based() {
  local file="$REPO_ROOT/skills/test-driven-development/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if grep -Fq 'Every new function or method has a test' <<< "$content" || grep -Fq 'Edge cases and error paths covered' <<< "$content"; then
    _fail "tdd_completion_gate_is_behaviour_based" "generic function and edge-case checklist remains"
    return
  fi
  if ! grep -Eiq 'Every new (or changed )?behaviour' <<< "$content" || ! grep -Eiq 'cases?[^.]{0,120}(defined|derived|mapped)[^.]{0,120}approved behaviours' <<< "$content"; then
    _fail "tdd_completion_gate_is_behaviour_based" "expected new behaviours and behaviour-defined cases in the completion gate"
    return
  fi
  _pass "tdd_completion_gate_is_behaviour_based"
}

test_pruning_safety_gates_are_explicit() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local helper_content
  helper_content="$(tr '\n' ' ' < "$helper" | tr -s '[:space:]' ' ')"
  if ! grep -Fq 'Run the pre-prune checks for the final union against stable live inputs and record exact commands, outputs, exit codes' <<< "$helper_content"; then
    _fail "pruning_safety_gates_are_explicit" "pre-prune checks must record stable final-union commands, outputs and exit codes"
    return
  fi
  if ! grep -Eiq 'non-zero exit (status|code)' <<< "$helper_content" || ! grep -Eiq 'blocks? (any )?removal' <<< "$helper_content"; then
    _fail "pruning_safety_gates_are_explicit" "a non-zero pre-prune check must block removals"
    return
  fi
  if ! grep -Eiq 'coordinator[^.]{0,100}assigns[^.]{0,100}restoration[^.]{0,100}implementation worker' <<< "$helper_content" || ! grep -Eiq 'coordinator[^.]{0,100}(must not|does not|never)[^.]{0,80}(edit|restor|apply)' <<< "$helper_content"; then
    _fail "pruning_safety_gates_are_explicit" "restoration must be assigned to a worker, not coordinator edits"
    return
  fi
  _pass "pruning_safety_gates_are_explicit"
}

test_auditor_rule_source_is_harness_aware_and_bounded() {
  local helper="$REPO_ROOT/skills/_shared/test-pruning.md"
  local content requirement pattern missing=0
  content="$(tr '\n' ' ' < "$helper")"
  local requirements=(
    'exact section|only.{0,100}Meaningful Assertions section.{0,100}verbatim'
    'resource identity|raw bytes and SHA-256 digest'
    'unavailable authority|missing.{0,120}(verification capability|file).{0,120}block'
  )
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "auditor_rule_source_${requirement%%|*}" "expected harness-specific authoritative rule retrieval contract"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "auditor_rule_source_is_harness_aware_and_bounded"
  fi
}


test_test_pruning_helper_installs_and_skill_links_resolve() {
  local harness root skill relative target unresolved=0
  local harnesses=(claude opencode codex)
  local skills=("test-driven-development/SKILL.md" "subagent-driven-development/SKILL.md" "test-pruning/SKILL.md")
  for harness in "${harnesses[@]}"; do
    root="$TEST_TMP/$harness/skills"
    for skill in "${skills[@]}"; do
      relative="../_shared/test-pruning.md"
      if [[ ! -f "$root/$skill" ]] || ! grep -Fq "$relative" "$root/$skill" || [[ ! -f "$root/$(dirname "$skill")/$relative" ]]; then
        _fail "${harness}_test_pruning_skill_link_${skill//\//_}" "expected the installed skill link to resolve to the shared helper"
        unresolved=1
      else
        _pass "${harness}_test_pruning_skill_link_${skill//\//_}"
      fi
    done
  done
  (( unresolved == 0 ))
}

test_installed_context_procedure_links_resolve() {
  local harness root caller link missing
  local routes=(
    'workflow-coordinator/SKILL.md|./context-maintenance.md'
    'workflow-coordinator/SKILL.md|../_shared/workflow-recovery.md'
    '_shared/workflow-artifacts.md|./workflow-recovery.md'
    '_shared/workflow-artifacts.md|../workflow-coordinator/context-maintenance.md'
    'workflow-coordinator/context-maintenance.md|../_shared/workflow-recovery.md'
    'workflow-coordinator/context-maintenance.md|../_shared/subagent-dispatch.md'
    '_shared/workflow-recovery.md|./task-briefs.md'
  )
  for harness in claude opencode codex; do
    root="$TEST_TMP/$harness/skills"
    missing=0
    for route in "${routes[@]}"; do
      IFS='|' read -r caller link <<< "$route"
      if [[ ! -f "$root/$caller" ]] || ! grep -Fq "\`$link\`" "$root/$caller" ||
         [[ ! -f "$root/$(dirname "$caller")/$link" ]]; then
        _fail "${harness}_installed_context_route" "installed $caller does not resolve $link"
        missing=1
      fi
    done
    (( missing != 0 )) || _pass "${harness}_installed_context_routes"
  done
}

test_stale_workflow_lifecycle_instructions_are_absent() {
  local file stale=0
  local targets=(
    "rules/common/workflow.md"
    "rules/common/skills-policy.md"
    "skills/brainstorming/SKILL.md"
  )
  local patterns=(
    'The Brainstorming Router Is the Design Step'
    'The router enters plan mode and asks the user to pick one of four modes'
    'Before any code edit, no matter how small: brainstorming'
  )
  local index
  for file in "${targets[@]}"; do
    if [[ ! -f "$REPO_ROOT/$file" ]]; then
      continue
    fi
    for index in "${!patterns[@]}"; do
      if grep -Fq "${patterns[$index]}" "$REPO_ROOT/$file"; then
        _fail "stale_workflow_lifecycle_${index}_${file//\//_}" "obsolete lifecycle instruction remains in $file"
        stale=1
      fi
    done
  done
  if (( stale == 0 )); then
    _pass "stale_workflow_lifecycle_instructions_are_absent"
  fi
}

test_gitignore_excludes_workflow_artifacts() {
  local synthetic="$REPO_ROOT/.elelem/workflows/automated-test-probe.md"
  if git -C "$REPO_ROOT" check-ignore -q --no-index "$synthetic"; then
    _pass "gitignore_excludes_workflow_artifacts"
  else
    _fail "gitignore_excludes_workflow_artifacts" "git check-ignore did not exclude /.elelem/workflows/"
  fi
}

_is_source_reference() {
  local reference="$1"
  [[ "$reference" =~ ^(\./|\.\./)[A-Za-z0-9_./-]+\.md$ ]] && return 0
  case "$reference" in
    workflow-artifacts.md|task-briefs.md|wave-readiness.md) return 0 ;;
  esac
  return 1
}

test_new_backticked_source_references_resolve() {
  local relative file reference target unresolved=0 inspected=0
  for relative in "${workflow_files[@]}"; do
    file="$REPO_ROOT/$relative"
    [[ -f "$file" ]] || continue
    while IFS= read -r reference; do
      _is_source_reference "$reference" || continue
      (( inspected++ )) || true
      if [[ "$reference" == "./"* || "$reference" == "../"* ]]; then
        target="$(dirname "$file")/$reference"
      else
        target="$REPO_ROOT/skills/_shared/$reference"
      fi
      if [[ ! -e "$target" ]]; then
        _fail "source_reference_${relative//\//_}" "referenced source file does not exist: $reference"
        unresolved=1
      fi
    done < <(grep -Eo '`[^`]+\.md`' "$file" | sed -E 's/^`([^`]*)`$/\1/' || true)
  done
  if (( inspected == 0 )); then
    _fail "new_backticked_source_references_resolve" "no source references were available to inspect"
  elif (( unresolved == 0 )); then
    _pass "new_backticked_source_references_resolve"
  fi
}

_check_readiness_contract_reference() {
  local relative="$1"
  local test_name="$2"
  local file="$REPO_ROOT/$relative"
  local token
  local missing=0
  local tokens=(
    '../_shared/wave-readiness.md'
    'readiness review'
    'SKIPPED'
  )
  for token in "${tokens[@]}"; do
    if [[ "$token" == 'readiness review' ]]; then
      grep -Eiq 'readiness[[:space:]-]+review' "$file" && continue
    elif grep -Fq "$token" "$file"; then
      continue
    fi
    _fail "$test_name" "expected $relative to reference readiness contract token: $token"
    missing=1
  done
  if (( missing == 0 )); then
    _pass "$test_name"
  fi
}

test_parallel_agent_readiness_contract_reference() {
  _check_readiness_contract_reference "skills/dispatching-parallel-agents/SKILL.md" "parallel_agent_readiness_contract_reference"
}

test_fast_path_readiness_contract_reference() {
  local file="$REPO_ROOT/skills/fast-path-implementation/SKILL.md"
  if grep -Fq 'invoke `subagent-driven-development`' "$file" && grep -Fq '{{INVOKE_SKILL_TOOL}}' "$file"; then
    _check_readiness_contract_reference "skills/subagent-driven-development/SKILL.md" "fast_path_readiness_contract_reference"
  else
    _fail 'fast_path_readiness_contract_reference' 'fast path must invoke the standard executor'
  fi
}

test_phase_evidence_contract() {
  local relative="skills/_shared/phase-evidence.md"
  local content="" requirement pattern
  local requirements=(
    'boundary validation|entry, transitions, handover, resume, reuse and execution'
    'ordered upstream gate|validate applicable upstream phases in order'
    'scope identity|scope, revision and current assumptions'
    'procedure provenance|actual procedure provenance'
    'required outputs|outputs and required user choices'
    'invocation is insufficient|Loading a skill.*cannot establish procedural work'
    'later approval is insufficient|later review or approval cannot establish omitted procedures'
    'Research dialogue|Research:.*dialogue.*separately user-selected alternative'
    'Planning method|Planning:.*explicit method selection.*selected-mode invocation.*proposal'
    'skip provenance|exact-source user instruction.*scope, reason and consequence'
    'implement is not skip|implement.*mode switch.*not.*skip'
    'lightweight method is not skip|brainstorming-skip.*not a phase skip'
    'missing dependent inputs|Missing dependent inputs still block'
    'valid delayed recording|Record legitimate prior evidence later only with accessible provenance'
    'unsupported recovery|earliest unsupported phase'
    'no fabricated history|Do not invent history or backfill unsupported claims'
    'preserve valid work|Preserve useful findings, code, user work and genuinely valid evidence'
    'affected downstream revalidation|revalidate affected downstream reviews, approval and readiness'
    'bounded persistence|existing.*workflow.md.*no separate report'
    'not per tool call|not.*per-tool-call.*checks'
    'procedural limitation|procedural gate, not runtime enforcement'
  )
  if [[ -f "$REPO_ROOT/$relative" ]]; then
    content="$(tr '\n' ' ' < "$REPO_ROOT/$relative" | tr -s '[:space:]' ' ')"
  fi
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if grep -Eiq "$pattern" <<< "$content"; then
      _pass "phase_evidence_${requirement%%|*}"
    else
      _fail "phase_evidence_${requirement%%|*}" "expected $relative to protect this phase evidence requirement"
    fi
  done
}

test_verification_evidence_is_reused_by_input_validity() {
  local file requirement pattern content missing=0
  local requirements=(
    'skills/verification-before-completion/SKILL.md|exact execution identity|exact command and arguments.{0,100}working directory.{0,100}checked scope'
    'skills/verification-before-completion/SKILL.md|relevant input identities|source, test, configuration, dependency, fixture and generated inputs.{0,120}dirty and untracked'
    'skills/verification-before-completion/SKILL.md|environment and resource assumptions|environment and mutable resource assumptions'
    'skills/verification-before-completion/SKILL.md|captured output provenance|captured output.{0,100}exit status.{0,100}accessible provenance.{0,100}verifier identity'
    'skills/verification-before-completion/SKILL.md|turn and session do not invalidate|new message or resumed session alone does not invalidate'
    'rules/common/verification.md|affected invalidation|relevant changes invalidate affected evidence'
    'skills/verification-before-completion/SKILL.md|unrelated change preservation|demonstrably unrelated changes.{0,100}preserve'
    'skills/verification-before-completion/SKILL.md|unknown scope reruns conservatively|rerun conservatively when the dependency scope cannot be established'
    'skills/verification-before-completion/SKILL.md|honest reused evidence citation|never describe reused output as newly run'
    'skills/verification-before-completion/SKILL.md|updated skill description|validates or executes checks against current relevant inputs.{0,250}reuse status'
    'skills/verification-before-completion/SKILL.md|identify claim and check|Identify the claim and check'
    'skills/verification-before-completion/SKILL.md|locate and validate execution evidence|Locate and validate execution evidence'
    'skills/verification-before-completion/SKILL.md|run or revalidate|Run or revalidate'
    'skills/verification-before-completion/SKILL.md|read and compare|Read and compare'
    'skills/verification-before-completion/SKILL.md|cite evidence|Cite the evidence'
    'skills/verification-before-completion/SKILL.md|reuse requires input validation|relevant input identities and assumptions still match'
    'skills/verification-before-completion/SKILL.md|missing or invalid evidence runs|evidence is missing, inaccessible, incomplete.{0,100}execute'
    'skills/verification-before-completion/SKILL.md|independent evidence|worker.{0,100}self.report.{0,100}never.{0,100}independent'
    'skills/verification-before-completion/SKILL.md|RED current GREEN relation|materially equivalent test and current relevant implementation.{0,100}RED and GREEN intentionally refer to different production revisions'
    'skills/verification-before-completion/SKILL.md|safe counterfactual fallback|authorised safe.{0,120}counterfactual or equivalent regression demonstration'
    'skills/verification-before-completion/SKILL.md|unsafe fallback blocks claim|unavailable or unauthorised, block the regression coverage claim'
    'skills/verification-before-completion/SKILL.md|no universal restoration|Do not.{0,100}assume a universal (revert|restore)'
    'skills/verification-before-completion/SKILL.md|final integrated barrier|final integrated.{0,120}(settled|combined).{0,120}(writers|pruning|corrections)'
    'skills/verification-before-completion/SKILL.md|cite reuse status|cite.{0,100}(reused|reuse status)'
    'skills/verification-before-completion/RULES.md|current output may be reused|matching evidence.{0,100}revalidated and reused'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement%%|*}"
    pattern="${requirement#*|}"
    pattern="${pattern#*|}"
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "verification_validity_${file//\//_}_${requirement#*|}" "expected verification validity behaviour: $pattern"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass 'verification_evidence_is_reused_by_input_validity'
  fi
}

_check_verification_policy_for_blanket_rules() {
  local root="$1" file content pattern
  local files=(
    'rules/common/verification.md'
    'skills/verification-before-completion/SKILL.md'
    'skills/verification-before-completion/RULES.md'
    'skills/workflow-coordinator/SKILL.md'
    'skills/_shared/phase-evidence.md'
  )
  local patterns=(
    'must run it fresh in the current message'
    'ready without fresh verification evidence produced in the current message'
    'runs it fresh in the current message'
    'Execute the full command in the current message'
    'only if, in the current message'
    'ran it fresh against your latest change'
    'read the output in this message'
    'Run it again after the last change'
    'without fresh verification in this message'
    'rely on verification output from earlier in the session'
    'No reuse of earlier output'
    'the fix revert step'
    'complete the revert-and-restore cycle'
    'without having just read verification output'
  )
  for file in "${files[@]}"; do
    content="$(tr '\n' ' ' < "$root/$file" | tr -s '[:space:]' ' ')"
    for pattern in "${patterns[@]}"; do
      if grep -Fqi "$pattern" <<< "$content"; then
        return 1
      fi
    done
  done
}

test_verification_policy_rejects_blanket_rerun_and_restore_rules() {
  local entry file clause fixture missing=0 index=0
  local files=(
    'rules/common/verification.md'
    'skills/verification-before-completion/SKILL.md'
    'skills/verification-before-completion/RULES.md'
    'skills/workflow-coordinator/SKILL.md'
    'skills/_shared/phase-evidence.md'
  )
  if ! _check_verification_policy_for_blanket_rules "$REPO_ROOT"; then
    _fail 'verification_policy_rejects_blanket_rerun_and_restore_rules' 'obsolete blanket instruction remains in the live policy'
    return
  fi
  (( missing != 0 )) || _pass 'verification_policy_rejects_blanket_rerun_and_restore_rules'
}

test_phase_evidence_boundary_references() {
  local requirement file token content
  local requirements=(
    'rules/common/skills-policy.md|skills/_shared/phase-evidence.md'
    'rules/common/workflow.md|before implementation-oriented proposals'
    'skills/workflow-coordinator/SKILL.md|entry, transitions, handover, resume, reuse and execution'
    'skills/_shared/workflow-artifacts.md|./phase-evidence.md'
    'skills/research/SKILL.md|../_shared/phase-evidence.md'
    'skills/brainstorming/SKILL.md|../_shared/phase-evidence.md'
    'skills/work-on-ticket/SKILL.md|upstream gaps to the coordinator'
    'skills/subagent-driven-development/SKILL.md|upstream gaps to the coordinator'
    'README.md|procedural gate, not runtime enforcement'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement%%|*}"
    token="${requirement#*|}"
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if grep -Fqi "$token" <<< "$content"; then
      _pass "phase_evidence_boundary_${file//\//_}_${token//[^[:alnum:]]/_}"
    else
      _fail "phase_evidence_boundary_${file//\//_}_${token//[^[:alnum:]]/_}" "expected boundary contract: $token"
    fi
  done
}

test_phase_evidence_installed_links_resolve() {
  local harness root relative link
  local harnesses=(claude opencode codex)
  local files=(
    'work-on-ticket/SKILL.md' 'subagent-driven-development/SKILL.md'
  )
  for harness in "${harnesses[@]}"; do
    root="$TEST_TMP/$harness/skills"
    for relative in "${files[@]}"; do
      link='../_shared/phase-evidence.md'
      [[ "$relative" == '_shared/workflow-artifacts.md' ]] && link='./phase-evidence.md'
      if [[ -f "$root/$relative" ]] && grep -Fq "$link" "$root/$relative" && [[ -f "$root/$(dirname "$relative")/$link" ]]; then
        _pass "${harness}_phase_evidence_link_${relative//\//_}"
      else
        _fail "${harness}_phase_evidence_link_${relative//\//_}" "expected installed boundary reference to resolve to the canonical helper"
      fi
    done
  done
}

test_wave_planning_maximises_safe_static_width() {
  local file content requirement pattern missing=0
  local requirements=(
    'skills/wave-planning/SKILL.md|earliest safe wave.{0,100}verified.{0,40}capacity'
    'skills/wave-planning/SKILL.md|concrete reasons.{0,100}serialisation.{0,100}concurrency one'
    'skills/wave-planning/SKILL.md|cohesive.{0,100}multiple.{0,100}RED/GREEN cycles'
    'skills/_shared/wave-readiness.md|earliest safe wave.{0,100}verified.{0,40}capacity'
    'skills/_shared/wave-readiness.md|concrete reasons.{0,100}serialisation.{0,100}concurrency one'
    'skills/_shared/task-briefs.md|multiple.{0,100}RED/GREEN cycles'
    'skills/subagent-driven-development/SKILL.md|batch.{0,100}in-scope.{0,100}corrections.{0,100}re-review'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement%%|*}"
    pattern="${requirement#*|}"
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "wave_width_${file//\//_}" "expected safe wave-width behaviour: $pattern"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "wave_planning_maximises_safe_static_width"
  fi
}

test_final_audit_preserves_union_scope_after_reviews_and_barriers() {
  local file content requirement pattern missing=0
  local requirements=(
    'skills/_shared/test-pruning.md|implementation tasks, task reviews/checks and integration barriers.{0,100}cumulative final reviewer.{0,100}PASS'
    'skills/_shared/test-pruning.md|Audit newly touched files in full'
    'skills/_shared/test-pruning.md|Preserve unaffected decisions with stable supporting evidence'
    'skills/subagent-driven-development/reviewer-prompt.md|separate final task after the cumulative final reviewer PASS'
    'skills/fast-path-implementation/SKILL.md|invoke.{0,80}subagent-driven-development.{0,120}INVOKE_SKILL_TOOL'
    'skills/test-driven-development/SKILL.md|one final union inventory after cumulative final reviewer PASS'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement%%|*}"
    pattern="${requirement#*|}"
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "cumulative_audit_${file//\//_}" "expected cumulative audit behaviour: $pattern"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "final_audit_preserves_union_scope_after_reviews_and_barriers"
  fi
}

_check_pruning_lifecycle_source() {
  local file="$1" content
  content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
  if grep -Eiq 'audit after task reviews and wave barriers( and|,)? before final cumulative review|After the cumulative audit and all requested tasks and integration barriers are resolved, invoke|cumulative pruning audit before final cumulative review' <<< "$content"; then
    _fail "prereview_pruning_${file//\//_}" 'operative pruning instruction precedes cumulative final review'
    return 1
  fi
}

test_operative_sources_do_not_schedule_pruning_before_final_review() {
  local file missing=0
  local files=(
    'rules/common/skills-policy.md'
    'skills/subagent-driven-development/SKILL.md'
    'skills/fast-path-implementation/SKILL.md'
  )
  for file in "${files[@]}"; do
    _check_pruning_lifecycle_source "$file" || missing=1
  done
  (( missing != 0 )) || _pass 'operative_sources_do_not_schedule_pruning_before_final_review'
}



_write_expected_installed_skill() {
  perl -0777 -e '
    my @names = qw(ASK_USER_QUESTION_TOOL ENTER_PLAN_TOOL EXIT_PLAN_TOOL TASK_TRACKER_TOOL DISPATCH_AGENT_TOOL INVOKE_SKILL_TOOL READ_FILE_TOOL WRITE_FILE_TOOL EDIT_FILE_TOOL GREP_TOOL GLOB_TOOL SHELL_EXEC_TOOL MODEL_ENUMERATION);
    my %values = (
      claude => [q~AskUserQuestion~, q~EnterPlanMode~, q~ExitPlanMode~, q~TodoWrite~, q~Agent~, q~Skill~, q~Read~, q~Write~, q~Edit~, q~Grep~, q~Glob~, q~Bash~, q~reading the `model` enum on the Agent tool schema, which is the set of values the harness will accept~],
      opencode => [q~question~, q~entering plan mode (in OpenCode, plan mode is toggled by the user pressing Tab; ask the user to enter plan mode before reviewing the design)~, q~exiting plan mode (in OpenCode, the user toggles out of plan mode with Tab after approving the design; present the design and wait for explicit approval before any code edit)~, q~todowrite~, q~subagent~, q~skill~, q~read~, q~write~, q~edit~, q~grep~, q~glob~, q~shell~, q~running `opencode models` with the shell tool, which lists every available model, one per line~],
      codex => [q~request_user_input~, q~STOP and ask the user to switch to Plan mode, do not continue until in Plan mode~, q~ask the user to approve the plan and then leave plan mode~, q~update_plan task list~, q~spawn_agent~, q~/skills or $skill-name~, q~read the file~, q~write or create the file~, q~apply_patch~, q~exec_command with rg~, q~exec_command with rg --files or find~, q~exec_command~, q~running `codex debug models` with exec_command, which prints the raw model catalogue~],
    );
    my $harness = shift;
    my $substitutions = $values{$harness} or die "Unknown harness: $harness\n";
    my $content = <>;
    for my $index (0 .. $#names) {
      my $placeholder = "{{" . $names[$index] . "}}";
      $content =~ s/\Q$placeholder\E/$substitutions->[$index]/g;
    }
    print $content;
  ' "$1" "$2"
}

test_changed_workflow_skills_are_installed_in_all_harnesses() {
  local harness file relative question_tool skill_tool dispatch_tool expected entry operation reference target missing=0
  for harness in claude opencode codex; do
    case "$harness" in
      claude) question_tool='AskUserQuestion'; skill_tool='Skill'; dispatch_tool='Agent' ;;
      opencode) question_tool='question'; skill_tool='skill'; dispatch_tool='subagent' ;;
      codex) question_tool='request_user_input'; skill_tool='/skills or $skill-name'; dispatch_tool='spawn_agent' ;;
    esac
    for file in "${workflow_files[@]}"; do
      relative="${file#skills/}"
      expected="$TEST_TMP/expected-$harness/$relative"
      mkdir -p "$(dirname "$expected")"
      if ! _write_expected_installed_skill "$harness" "$REPO_ROOT/$file" > "$expected" || ! cmp -s "$expected" "$TEST_TMP/$harness/skills/$relative"; then
        _fail "installed_content_${harness}_${relative//\//_}" "installed skill differs from its correctly substituted source"
        missing=1
      fi
    done
    for entry in create-tickets work-on-ticket; do
      case "$entry" in
        create-tickets) operation=ticket-creation.md ;;
        work-on-ticket) operation=ticket-recovery.md ;;
      esac
      for file in tickets.md "$operation"; do
        reference="../_shared/$file"
        target="$TEST_TMP/$harness/skills/$entry/$reference"
        if ! grep -Fq "\`$reference\`" "$TEST_TMP/$harness/skills/$entry/SKILL.md" || [[ ! -f "$target" ]] || [[ ! "$target" -ef "$TEST_TMP/$harness/skills/_shared/$file" ]]; then
          _fail "installed_ticket_reference_${harness}_${entry}_${file}" "installed relative reference does not resolve to the intended regular file"
          missing=1
        else
          _pass "installed_ticket_reference_${harness}_${entry}_${file}"
        fi
      done
    done
  done
  if (( missing == 0 )); then
    _pass "changed_workflow_skills_are_installed_in_all_harnesses"
  fi
}

test_changed_common_rules_are_installed_in_all_harnesses() {
  local harness file target skill_tool expected actual codex_output missing=0
  local rule_files=('workflow.md' 'skills-policy.md' 'testing.md')
  local manifest=() languages=()
  RULES_SOURCE="$REPO_ROOT/rules"
  for harness in claude opencode; do
    target="$TEST_TMP/$harness/rules/common"
    install_files_from_dir "$RULES_SOURCE/common" "$target" rules/common manifest rule_files
    if [[ "$harness" == claude ]]; then
      substitute_tool_names "$target" CLAUDE_PLACEHOLDERS CLAUDE_SUBSTITUTIONS
      skill_tool='Skill'
    else
      substitute_tool_names "$target" OPENCODE_PLACEHOLDERS OPENCODE_SUBSTITUTIONS
      skill_tool='skill'
    fi
    for file in "${rule_files[@]}"; do
      if [[ ! -f "$target/$file" ]] || grep -Fq '{{' "$target/$file" || ! grep -Fq 'cumulative' "$target/$file"; then
        _fail "installed_rule_${harness}_${file}" "missing installed cumulative policy or unresolved placeholder"
        missing=1
      else
        expected="$(sed "s|{{INVOKE_SKILL_TOOL}}|$skill_tool|g" "$RULES_SOURCE/common/$file")"
        actual="$(cat "$target/$file")"
        if [[ "$actual" != "$expected" ]]; then
          _fail "installed_rule_${harness}_${file}" "installed rule differs from its correctly substituted source"
          missing=1
        fi
      fi
    done
  done
  target="$TEST_TMP/codex/AGENTS.md"
  _codex_render_agents_payload "$TEST_TMP/codex/payload.md" rule_files
  _codex_upsert_managed_block "$target" "$TEST_TMP/codex/payload.md"
  codex_output="$(test_codex_common_rules_are_in_the_managed_block)"
  if [[ "$codex_output" != '[PASS] codex_common_rules_are_in_the_managed_block' ]]; then
    _fail 'installed_rule_codex' "$codex_output"
    missing=1
  fi
  if (( missing == 0 )); then
    _pass "changed_common_rules_are_installed_in_all_harnesses"
  fi
}

test_final_audit_rechecks_only_affected_evidence_after_corrections() {
  local file content requirement pattern missing=0
  local requirements=(
    'skills/_shared/test-pruning.md|targeted recheck.{0,160}affected.{0,100}transitive.{0,100}survivor'
    'skills/_shared/test-pruning.md|missing.{0,100}evidence.{0,100}block'
    'skills/_shared/test-pruning.md|coverage gap.{0,120}in-scope.{0,120}TDD.{0,120}review.{0,120}checks'
    'skills/subagent-driven-development/SKILL.md|Only actual pruning edits require an independent bounded pruning-delta review of those edits and affected coverage'
    'skills/subagent-driven-development/SKILL.md|Run final verification after the last pruning edit and review correction'
    'README.md|earliest safe wave.{0,100}verified.{0,40}capacity'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement%%|*}"
    pattern="${requirement#*|}"
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "final_audit_recheck_${file//\//_}" "expected correction lifecycle: $pattern"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "final_audit_rechecks_only_affected_evidence_after_corrections"
  fi
}

test_cumulative_audit_preserves_each_task_baseline_and_skip_provenance() {
  local content requirement pattern missing=0
  local requirements=(
    'all task baselines|Retain the immutable workflow baseline, relevant task-start baselines and all accepted task/review checkpoints'
    'baseline inputs|Preserve pre-existing dirty and untracked content separately, even when it overlaps a touched path'
    'skip provenance|skip.{0,100}exact.{0,40}source.{0,100}scope.{0,100}reason.{0,100}consequence'
    'final prompt baseline|Immutable workflow baseline and relevant task-start HEAD/checkpoints:.{0,80}TASK_START_HEAD_AND_BASELINE_REFERENCE'
    'final prompt dirty snapshots|Relevant pre-existing dirty and untracked contents, preserved separately from task changes:.{0,100}PRE_EXISTING_CONTENT_IDENTITIES_OR_SNAPSHOTS'
  )
  content="$(tr '\n' ' ' < "$REPO_ROOT/skills/_shared/test-pruning.md" | tr -s '[:space:]' ' ')"
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "cumulative_baseline_${requirement%%|*}" "expected cumulative provenance: $pattern"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "cumulative_audit_preserves_each_task_baseline_and_skip_provenance"
  fi
}

_codex_testing_rule_matches_source() {
  python3 - "$1" "$REPO_ROOT/rules/common/testing.md" <<'PY'
import sys
from pathlib import Path

installed = Path(sys.argv[1]).read_bytes().splitlines(keepends=True)
source = Path(sys.argv[2]).read_bytes().splitlines(keepends=True)
start_marker = b'<!-- elelem:codex:start -->\n'
end_marker = b'<!-- elelem:codex:end -->\n'
rule_heading = b'## rules/common/testing.md\n'
canonical_heading = b'## Final test pruning\n'
start_lines = [index for index, line in enumerate(installed) if line == start_marker]
end_lines = [index for index, line in enumerate(installed) if line == end_marker]
if len(start_lines) != 1 or len(end_lines) != 1 or start_lines[0] >= end_lines[0]:
    raise SystemExit('managed block boundaries are missing, duplicated or unordered')
managed = installed[start_lines[0] + 1:end_lines[0]]
rule_indexes = [index for index, line in enumerate(managed) if line == rule_heading]
if len(rule_indexes) != 1:
    raise SystemExit('active testing rule entry is missing or duplicated')
rule_start = rule_indexes[0] + 1
rule_end = next((index for index in range(rule_start, len(managed)) if managed[index].startswith(b'## rules/')), len(managed))
active_rule = managed[rule_start:rule_end]
active_indexes = [index for index, line in enumerate(active_rule) if line == canonical_heading]
source_indexes = [index for index, line in enumerate(source) if line == canonical_heading]
if len(active_indexes) != 1 or len(source_indexes) != 1:
    raise SystemExit('canonical Final test pruning section is missing or duplicated')

def section(lines: list[bytes], index: int) -> list[bytes]:
    end = next((offset for offset in range(index + 1, len(lines)) if lines[offset].startswith(b'## ')), len(lines))
    return lines[index:end]

if section(active_rule, active_indexes[0]) != section(source, source_indexes[0]):
    raise SystemExit('active canonical section differs from the source section')
PY
}

_mutate_codex_testing_rule() {
  python3 - "$1" "$2" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
mutation = sys.argv[2]
lines = path.read_bytes().decode().splitlines(keepends=True)
start_marker = '<!-- elelem:codex:start -->'
end_marker = '<!-- elelem:codex:end -->'
rule_heading = '## rules/common/testing.md'
canonical_heading = '## Final test pruning'
start_lines = [index for index, line in enumerate(lines) if line == start_marker + '\n']
end_lines = [index for index, line in enumerate(lines) if line == end_marker + '\n']
if len(start_lines) != 1 or len(end_lines) != 1 or start_lines[0] >= end_lines[0]:
    raise SystemExit('mutation fixture has invalid managed block boundaries')
start, end = start_lines[0], end_lines[0]
rule_indexes = [index for index in range(start + 1, end) if lines[index] == rule_heading + '\n']
if mutation == 'missing-rule':
    if len(rule_indexes) != 1:
        raise SystemExit('mutation fixture does not have one canonical testing rule')
    rule_index = rule_indexes[0]
    rule_end = next((index for index in range(rule_index + 1, end) if lines[index].startswith('## rules/')), end)
    del lines[rule_index:rule_end]
else:
    if len(rule_indexes) != 1:
        raise SystemExit('mutation fixture does not have one canonical testing rule')
    rule_index = rule_indexes[0]
    rule_end = next((index for index in range(rule_index + 1, end) if lines[index].startswith('## rules/')), end)
    if mutation == 'duplicate-rule':
        lines[rule_end:rule_end] = lines[rule_index:rule_end]
    elif mutation == 'similar-rule':
        lines[rule_index] = lines[rule_index].replace(rule_heading, rule_heading + '-extension', 1)
    else:
        canonical_indexes = [index for index in range(rule_index + 1, rule_end) if lines[index] == canonical_heading + '\n']
        if len(canonical_indexes) != 1:
            raise SystemExit('mutation fixture does not have one canonical section')
        canonical_index = canonical_indexes[0]
        canonical_end = next((index for index in range(canonical_index + 1, rule_end) if lines[index].startswith('## ')), rule_end)
        canonical_section = lines[canonical_index:canonical_end]
        if mutation == 'duplicate-canonical':
            lines[canonical_end:canonical_end] = canonical_section
        elif mutation == 'similar-canonical':
            lines[canonical_index] = lines[canonical_index].replace(canonical_heading, canonical_heading + ' extension', 1)
        elif mutation == 'canonical-outside':
            del lines[canonical_index:canonical_end]
            end = next(index for index, line in enumerate(lines) if line == end_marker + '\n')
            lines[end + 1:end + 1] = canonical_section
        elif mutation == 'canonical-in-other-rule':
            del lines[canonical_index:canonical_end]
            rule_end -= len(canonical_section)
            lines[rule_end:rule_end] = ['## rules/elelem-language-packs.md\n', *canonical_section]
        elif mutation == 'missing-canonical':
            del lines[canonical_index:canonical_end]
        else:
            raise SystemExit(f'unknown mutation: {mutation}')
path.write_bytes(''.join(lines).encode())
PY
}

_test_codex_testing_rule_mutation_rejected() {
  local mutation="$1" case_name="$2" expected_reason="$3"
  local fixture="$TEST_TMP/codex-testing-$case_name/AGENTS.md" output before after status=0
  mkdir -p "$(dirname "$fixture")"
  cp "$TEST_TMP/codex/AGENTS.md" "$fixture"
  before="$(shasum -a 256 "$fixture" | awk '{print $1}')"
  if ! _mutate_codex_testing_rule "$fixture" "$mutation"; then
    _fail "codex_testing_rule_$case_name" 'malformed fixture mutation did not run'
    return
  fi
  after="$(shasum -a 256 "$fixture" | awk '{print $1}')"
  if [[ "$before" == "$after" ]]; then
    _fail "codex_testing_rule_$case_name" 'malformed fixture mutation did not change the installed rules'
    return
  fi
  output="$(_codex_testing_rule_matches_source "$fixture" 2>&1)" || status=$?
  if (( status == 0 )) || ! grep -Fq "$expected_reason" <<< "$output"; then
    _fail "codex_testing_rule_$case_name" "checker did not reject the fixture for: $expected_reason"
    return
  fi
  _pass "codex_testing_rule_$case_name"
}

test_codex_testing_rule_matches_installed_source() {
  if _codex_testing_rule_matches_source "$TEST_TMP/codex/AGENTS.md"; then
    _pass 'codex_testing_rule_matches_installed_source'
  else
    _fail 'codex_testing_rule_matches_installed_source' 'unmodified installed testing rule did not match the source section'
  fi
}

test_codex_testing_rule_rejects_missing_rule() {
  _test_codex_testing_rule_mutation_rejected missing-rule missing-rule 'active testing rule entry is missing or duplicated'
}

test_codex_testing_rule_rejects_duplicate_rule() {
  _test_codex_testing_rule_mutation_rejected duplicate-rule duplicate-rule 'active testing rule entry is missing or duplicated'
}

test_codex_testing_rule_rejects_similar_rule() {
  _test_codex_testing_rule_mutation_rejected similar-rule similar-rule 'active testing rule entry is missing or duplicated'
}

test_codex_testing_rule_rejects_duplicate_canonical_section() {
  _test_codex_testing_rule_mutation_rejected duplicate-canonical duplicate-canonical 'canonical Final test pruning section is missing or duplicated'
}

test_codex_testing_rule_rejects_similar_canonical_section() {
  _test_codex_testing_rule_mutation_rejected similar-canonical similar-canonical 'canonical Final test pruning section is missing or duplicated'
}

test_codex_testing_rule_rejects_canonical_section_outside_managed_block() {
  _test_codex_testing_rule_mutation_rejected canonical-outside canonical-outside 'canonical Final test pruning section is missing or duplicated'
}

test_codex_testing_rule_rejects_canonical_section_in_other_rule() {
  _test_codex_testing_rule_mutation_rejected canonical-in-other-rule canonical-in-other-rule 'canonical Final test pruning section is missing or duplicated'
}

test_codex_testing_rule_rejects_missing_canonical_section() {
  _test_codex_testing_rule_mutation_rejected missing-canonical missing-canonical 'canonical Final test pruning section is missing or duplicated'
}

test_codex_common_rules_are_in_the_managed_block() {
  local target="$TEST_TMP/codex/AGENTS.md" file actual expected missing=0
  if ! grep -Fxq "$CODEX_MANAGED_START" "$target" || ! grep -Fxq "$CODEX_MANAGED_END" "$target"; then
    _fail "codex_common_rules_are_in_the_managed_block" "expected the installed Codex managed block"
    return
  fi
  for file in workflow.md skills-policy.md; do
    actual="$(awk -v start="$CODEX_MANAGED_START" -v end="$CODEX_MANAGED_END" -v label="## rules/common/$file" '
      $0 == start {inside=1; next}
      $0 == end {inside=0; capture=0; next}
      inside && $0 == label {count++; capture=1; skip=1; next}
      capture && /^## rules\/common\// {capture=0}
      capture && $0 == "# On-demand language packs" {capture=0}
      capture && skip {skip=0; if ($0 == "") next}
      capture {print}
      END {if (count != 1) exit 1}
    ' "$target")" || actual=''
    expected="$(sed 's|{{INVOKE_SKILL_TOOL}}|/skills or $skill-name|g' "$REPO_ROOT/rules/common/$file")"
    if [[ "$actual" != "$expected" ]]; then
      _fail "codex_rule_content_${file}" "expected the complete substituted rule inside the managed block"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "codex_common_rules_are_in_the_managed_block"
  fi
}

test_codex_rule_check_rejects_content_moved_outside_the_managed_block() {
  local fixture="$TEST_TMP/moved-rule" output
  mkdir -p "$fixture/codex"
  awk '
    /^## rules\/common\/workflow.md$/ {capture=1}
    capture && /^## rules\/common\// && $0 != "## rules/common/workflow.md" {capture=0}
    capture && /^<!-- elelem:codex:end -->$/ {capture=0}
    capture {moved = moved $0 "\n"; next}
    {print}
    END {printf "%s", moved}
  ' "$TEST_TMP/codex/AGENTS.md" > "$fixture/codex/AGENTS.md"
  output="$(TEST_TMP="$fixture" test_codex_common_rules_are_in_the_managed_block)"
  if ! grep -Fq '[FAIL] codex_rule_content_workflow.md' <<< "$output"; then
    _fail 'codex_rule_check_rejects_content_moved_outside_the_managed_block' 'a rule outside the managed block was accepted'
    return
  fi
  _pass 'codex_rule_check_rejects_content_moved_outside_the_managed_block'
}

test_codex_rule_check_rejects_changed_rule_content() {
  local fixture="$TEST_TMP/changed-rule" output
  mkdir -p "$fixture/codex"
  cp "$TEST_TMP/codex/AGENTS.md" "$fixture/codex/AGENTS.md"
  if ! _mutate_codex_workflow_rule "$fixture/codex/AGENTS.md"; then
    _fail 'codex_rule_check_rejects_changed_rule_content' 'the workflow rule mutation was not applied'
    return
  fi
  output="$(TEST_TMP="$fixture" test_codex_common_rules_are_in_the_managed_block)"
  if ! grep -Fq '[FAIL] codex_rule_content_workflow.md' <<< "$output"; then
    _fail 'codex_rule_check_rejects_changed_rule_content' 'changed rule content was accepted'
    return
  fi
  _pass 'codex_rule_check_rejects_changed_rule_content'
}

test_codex_rule_check_rejects_duplicate_managed_rule_sections() {
  local fixture="$TEST_TMP/duplicate-rule-section" output
  mkdir -p "$fixture/codex"
  cp "$TEST_TMP/codex/AGENTS.md" "$fixture/codex/AGENTS.md"
  perl -0777 -i -pe 's/(^## rules\/common\/workflow\.md\n.*?)(?=^## rules\/common\/|^<!-- elelem:codex:end -->)/$1$1/ms' "$fixture/codex/AGENTS.md"
  output="$(TEST_TMP="$fixture" test_codex_common_rules_are_in_the_managed_block)"
  if ! grep -Fq '[FAIL] codex_rule_content_workflow.md' <<< "$output"; then
    _fail 'codex_rule_check_rejects_duplicate_managed_rule_sections' 'duplicate canonical rule sections were accepted'
    return
  fi
  _pass 'codex_rule_check_rejects_duplicate_managed_rule_sections'
}

test_codex_rule_check_rejects_a_similarly_named_rule_heading() {
  local fixture="$TEST_TMP/similar-rule-heading" output
  mkdir -p "$fixture/codex"
  cp "$TEST_TMP/codex/AGENTS.md" "$fixture/codex/AGENTS.md"
  perl -0777 -i -pe 's/^## rules\/common\/workflow\.md$/## rules\/common\/workflow.md-extra/m' "$fixture/codex/AGENTS.md"
  output="$(TEST_TMP="$fixture" test_codex_common_rules_are_in_the_managed_block)"
  if ! grep -Fq '[FAIL] codex_rule_content_workflow.md' <<< "$output"; then
    _fail 'codex_rule_check_rejects_a_similarly_named_rule_heading' 'a similarly named heading was accepted as the canonical rule'
    return
  fi
  _pass 'codex_rule_check_rejects_a_similarly_named_rule_heading'
}

test_coordinator_reuses_the_executors_final_gate_evidence() {
  local file content requirement pattern missing=0
  local coordinator_pattern='before accepting that evidence, invoke `verification-before-completion` through `\{\{INVOKE_SKILL_TOOL\}\}`'
  local requirements=(
    'skills/workflow-coordinator/SKILL.md|evidence gate.{0,100}settled combined inputs.{0,100}valid reuse'
    'skills/subagent-driven-development/SKILL.md|coordinator alone owns audit dispatch and state, with no nested audit dispatch'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement%%|*}"
    pattern="${requirement#*|}"
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "audit_phase_ownership_${file//\//_}" "expected one audit handoff: $pattern"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "coordinator_reuses_the_executors_final_gate_evidence"
  fi
}

test_pruning_delta_review_receives_audit_evidence_and_criteria() {
  local file content requirement pattern missing=0
  local requirements=(
    'skills/_shared/test-pruning.md|read-only reviewer, the exact pruning diff, accepted post-prune snapshot, decisions/recovery and affected coverage'
    'skills/_shared/test-pruning.md|Check authorised application, the canonical decisions and survivor requirements'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement%%|*}"
    pattern="${requirement#*|}"
    content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "final_review_handoff_${file//\//_}" "expected review dispatch input: $pattern"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "pruning_delta_review_receives_audit_evidence_and_criteria"
  fi
}


test_installed_skill_checks_reject_wrong_tracker_mappings() {
  local harness copy fixture output missing=0
  for harness in claude opencode codex; do
    fixture="$TEST_TMP/wrong-tracker-$harness"
    for copy in claude opencode codex; do
      mkdir -p "$fixture/$copy"
      cp -R "$TEST_TMP/$copy/skills" "$fixture/$copy/skills"
    done
    output="$(
      TEST_TMP="$fixture"
      passed=0
      failed=0
      if [[ "$harness" == claude ]]; then
        CLAUDE_SUBSTITUTIONS[3]='wrong_tracker'
        _copy_and_substitute_harness claude "$fixture/claude/skills" _skill_resolve_dst CLAUDE_PLACEHOLDERS CLAUDE_SUBSTITUTIONS
      elif [[ "$harness" == opencode ]]; then
        OPENCODE_SUBSTITUTIONS[3]='wrong_tracker'
        _copy_and_substitute_harness opencode "$fixture/opencode/skills" _skill_resolve_dst OPENCODE_PLACEHOLDERS OPENCODE_SUBSTITUTIONS
      else
        CODEX_SUBSTITUTIONS[3]='wrong_tracker'
        test_codex_installer_copy_and_substitution
      fi
      if ! grep -Fq 'wrong_tracker' "$fixture/$harness/skills/subagent-driven-development/SKILL.md"; then
        printf 'MUTATION_NOT_APPLIED\n'
      fi
      test_changed_workflow_skills_are_installed_in_all_harnesses
    )"
    if grep -Fq 'MUTATION_NOT_APPLIED' <<< "$output" || ! grep -Fq "[FAIL] installed_content_${harness}_subagent-driven-development_SKILL.md" <<< "$output"; then
      _fail "wrong_tracker_mapping_${harness}" "the installer check accepted an incorrect tracker mapping"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "installed_skill_checks_reject_wrong_tracker_mappings"
  fi
}


_mutate_codex_workflow_rule() {
  local target="$1"
  grep -Fq 'final test-pruning task' "$target" || return 1
  perl -i -pe 's/final test-pruning task/per-task pruning audit/' "$target" || return 1
  grep -Fq 'per-task pruning audit' "$target"
}

test_codex_rule_check_rejects_content_moved_outside_the_managed_block() {
  local fixture="$TEST_TMP/codex-rule-outside" output
  mkdir -p "$fixture/codex"
  awk -v label='## rules/common/workflow.md' '
    $0 == label {capture=1}
    capture && /^## rules\/common\// && $0 != label {capture=0}
    capture {moved=moved $0 ORS; next}
    {print}
    END {printf "%s", moved}
  ' "$TEST_TMP/codex/AGENTS.md" > "$fixture/codex/AGENTS.md"
  output="$(TEST_TMP="$fixture"; passed=0; failed=0; test_codex_common_rules_are_in_the_managed_block)"
  if ! grep -Fq '[FAIL] codex_rule_content_workflow.md:' <<< "$output" || grep -Fq '[PASS]' <<< "$output"; then
    _fail 'codex_rule_check_rejects_content_moved_outside_the_managed_block' 'checker accepted a rule moved outside the managed block'
    return
  fi
  _pass 'codex_rule_check_rejects_content_moved_outside_the_managed_block'
}

test_codex_rule_check_rejects_changed_rule_content() {
  local fixture="$TEST_TMP/codex-rule-changed" output
  mkdir -p "$fixture/codex"
  cp "$TEST_TMP/codex/AGENTS.md" "$fixture/codex/AGENTS.md"
  if ! _mutate_codex_workflow_rule "$fixture/codex/AGENTS.md"; then
    _fail 'codex_rule_check_rejects_changed_rule_content' 'rule mutation was not applied'
    return
  fi
  output="$(TEST_TMP="$fixture"; passed=0; failed=0; test_codex_common_rules_are_in_the_managed_block)"
  if ! grep -Fq '[FAIL] codex_rule_content_workflow.md:' <<< "$output" || grep -Fq '[PASS]' <<< "$output"; then
    _fail 'codex_rule_check_rejects_changed_rule_content' 'checker accepted changed rule content'
    return
  fi
  _pass 'codex_rule_check_rejects_changed_rule_content'
}

test_common_rule_checks_reject_wrong_skill_tool_mappings() {
  local harness fixture output missing=0
  for harness in claude opencode codex; do
    fixture="$TEST_TMP/wrong-rule-tool-$harness"
    mkdir -p "$fixture/codex"
    output="$(
      TEST_TMP="$fixture"
      passed=0
      failed=0
      if [[ "$harness" == claude ]]; then
        CLAUDE_SUBSTITUTIONS[5]='wrong_tool'
      elif [[ "$harness" == opencode ]]; then
        OPENCODE_SUBSTITUTIONS[5]='wrong_tool'
      else
        CODEX_SUBSTITUTIONS[5]='wrong_tool'
      fi
      test_changed_common_rules_are_installed_in_all_harnesses
      if [[ "$harness" == codex ]]; then
        test_codex_common_rules_are_in_the_managed_block
      fi
    )"
    local expected_failure="[FAIL] installed_rule_${harness}_skills-policy.md"
    if [[ "$harness" == codex ]]; then
      expected_failure='[FAIL] codex_rule_content_skills-policy.md'
    fi
    if ! grep -Fq "$expected_failure" <<< "$output"; then
      _fail "wrong_rule_mapping_${harness}" "the common rule check accepted an incorrect skill tool"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass "common_rule_checks_reject_wrong_skill_tool_mappings"
  fi
}

_implementation_selection_has_automatic_fallback_permission() {
  python3 - "$1" <<'PY'
import re
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text()
section = re.search(
    r"^### Explicit alternative and task pin\s*\n(.*?)(?=^### |\Z)",
    text,
    re.M | re.S,
)
legacy_permission = False
if section is not None:
    for paragraph in re.split(r"\n\s*\n", section[1]):
        normalised = re.sub(r"\s+", " ", paragraph.strip())
        if (
            re.match(
                r"Use only the current effective session selection, including its applicable "
                r"reasoning effort or variant, as the configuration fallback candidate\.",
                normalised,
            )
            and re.search(
                r"If usable, warn and continue without a routine prompt",
                normalised,
            )
        ):
            legacy_permission = True
            break
synthetic_permission = re.search(
    r"configuration fault.{0,120}continue with the current model without a prompt"
    r"|configuration fault.{0,160}current (effective )?(session )?model.{0,100}"
    r"(fallback|continue).{0,100}without (a )?(routine )?prompt",
    text,
    re.I | re.S,
)
raise SystemExit(0 if legacy_permission or synthetic_permission else 1)
PY
}

_check_implementation_selection_consumers() {
  local root="$1" scope="$2" requirement file pattern content missing=0
  local requirements=(
    'wave-planning/SKILL.md|lowest capable implementation tier.{0,80}`low`.{0,30}`medium`.{0,30}`high`.{0,100}rationale'
    'wave-planning/SKILL.md|specialist.{0,100}independent.{0,80}model'
    'wave-planning/SKILL.md|after.{0,80}implementation tiers.{0,120}preflight.{0,100}before readiness review'
    'wave-planning/SKILL.md|shared.{0,80}subagent-dispatch.md'
    '_shared/wave-readiness.md|requested implementation tier.{0,100}rationale.{0,100}independent specialist'
    '_shared/wave-readiness.md|preflight candidate'
    '_shared/wave-readiness.md|applicable exact user request'
    '_shared/wave-readiness.md|unresolved.{0,140}GAPS'
    '_shared/wave-readiness.md|READY.{0,100}exact reviewed schedule.{0,100}preflight'
    'subagent-driven-development/SKILL.md|load and apply.{0,100}subagent-dispatch.md.{0,120}preflight.{0,100}retained pins and drift checks'
    'subagent-driven-development/SKILL.md|actual invocation settings.{0,100}pin.{0,80}before sending'
    'subagent-driven-development/implementer-prompt.md|caller-side routing checklist.{0,80}non-executable'
    'subagent-driven-development/implementer-prompt.md|Routing and prerequisites are completed by the caller and stay outside the worker packet'
    '_shared/task-briefs.md|configured source/revision.{0,100}requested tier.{0,80}rationale'
    '_shared/task-briefs.md|native selector.{0,100}resolved provider/API target'
    '_shared/task-briefs.md|fallback flag.{0,60}reason.{0,60}warning.{0,100}historical'
    '_shared/task-briefs.md|current tool schema.{0,60}catalogue/capability.{0,60}explicit-routing evidence'
    '_shared/task-briefs.md|compare the actual invocation settings.{0,100}pin before sending'
    '_shared/subagent-dispatch.md|unsupported required effort.{0,100}invocation mismatch'
    '_shared/subagent-dispatch.md|corrections.{0,100}reuse.{0,80}retained actual pin'
    '_shared/subagent-dispatch.md|Do not reselect.{0,100}current session model'
    '_shared/subagent-dispatch.md|material configuration drift.{0,100}authorisation'
    '_shared/subagent-dispatch.md|runtime.{0,100}outside.{0,100}policy'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement%%|*}"; pattern="${requirement#*|}"
    content="$(tr '\n' ' ' < "$root/$file" | tr -s '[:space:]' ' ')"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "${scope}_implementation_selection_${file//\//_}" "missing consumer contract: $pattern"
      missing=1
    fi
  done
  local critical_requirements=(
    'exact_model_request|Where that live tool requires an explicit user model request, obtain an exact model/variant request for each named task and its bounded in-scope corrections'
    'route_drift_consent|A target, variant, required effort, selector identity affecting the route or task-scope change invalidates the affected consent and preflight'
  )
  for requirement in "${critical_requirements[@]}"; do
    local identifier="${requirement%%|*}"
    pattern="${requirement#*|}"
    content="$(tr '\n' ' ' < "$root/_shared/subagent-dispatch.md" | tr -s '[:space:]' ' ')"
    if ! grep -Fqi "$pattern" <<< "$content"; then
      _fail "${scope}_implementation_selection_${identifier}" "missing critical clause: $pattern"
      missing=1
    fi
  done
  if ! _check_implementation_invocation_shape "$root/subagent-driven-development/implementer-prompt.md"; then
    _fail "${scope}_implementation_selection_opencode_invocation" 'missing labelled sibling OpenCode agent and model arguments'
    missing=1
  fi
  if _implementation_selection_has_automatic_fallback_permission "$root/_shared/subagent-dispatch.md"; then
    _fail "${scope}_implementation_selection_configuration_fallback" 'affirmative automatic current-model fallback permission remains'
    missing=1
  fi
  (( missing != 0 )) || _pass "${scope}_implementation_selection_consumers"
}


test_implementation_selection_consumers_use_the_shared_contract() {
  _check_implementation_selection_consumers "$REPO_ROOT/skills" source
}


test_implementation_selection_consumers_are_installed_in_all_harnesses() {
  local harness
  for harness in claude opencode codex; do
    _check_implementation_selection_consumers "$TEST_TMP/$harness/skills" "$harness"
  done
}

_check_implementation_invocation_shape() {
  python3 - "$1" <<'PY'
import re
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text()
section = re.search(r"^#### OpenCode invocation shape \(non-executable\)\n(.*?)(?=^#### |^## |\Z)", text, re.M | re.S)
if section is None:
    raise SystemExit("labelled OpenCode invocation example is missing")
blocks = re.findall(r"^```text\n(.*?)^```", section[1], re.M | re.S)
if len(blocks) != 1:
    raise SystemExit("labelled OpenCode invocation example must contain one text block")
call = re.search(r"(?ms)^subagent\(\{\n(.*?)^\}\)$", blocks[0])
if call is None:
    raise SystemExit("OpenCode example is not a labelled subagent call shape")
agent = re.search(r"^(\s*)agent: \"\[independent specialist\]\",$", call[1], re.M)
model = re.search(r"^(\s*)model: \"\[authorised native selector\]\",?$", call[1], re.M)
if agent is None or model is None or agent[1] != model[1]:
    raise SystemExit("OpenCode example must provide sibling agent and model fields")
PY
}

test_implementation_invocation_shape_is_present_in_all_harnesses() {
  local relative harness path missing=0
  relative='subagent-driven-development/implementer-prompt.md'
  for path in "$REPO_ROOT/skills/$relative"; do
    if ! _check_implementation_invocation_shape "$path"; then
      _fail 'source_implementation_invocation_shape' 'expected sibling OpenCode agent and model fields'
      missing=1
    fi
  done
  for harness in claude opencode codex; do
    path="$TEST_TMP/$harness/skills/$relative"
    if ! _check_implementation_invocation_shape "$path"; then
      _fail "${harness}_implementation_invocation_shape" 'expected sibling OpenCode agent and model fields'
      missing=1
    fi
  done
  (( missing != 0 )) || _pass 'implementation_invocation_shape_is_present_in_all_harnesses'
}

_mutate_implementation_selection_fixture() {
  python3 - "$1" "$2" <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
mutation = sys.argv[2]
patterns = {
    "missing-model": (r'^  model: "\[authorised native selector\]",\n', ""),
    "missing-model-crash": (r'^  model: "\[authorised native selector\]",\n', ""),
    "missing-request": (
        r"Where that live tool requires an explicit user model request,\s+obtain an\s+exact model/variant request for each named task and its bounded in-scope\s+corrections\.",
        "",
    ),
    "missing-drift": (
        r"A target, variant, required effort, selector identity affecting\s+the route or task-scope change invalidates the affected consent and preflight\.",
        "",
    ),
    "automatic-fallback": (
      r"\Z",
      "\nIf the configuration fault is missing, continue with the current model without a prompt.\n",
    ),
    "legacy-fallback": (
        r"(?=### Resolution procedure)",
        "Use only the current effective session selection, including its applicable\n"
        "reasoning effort or variant, as the configuration fallback candidate. Verify it\n"
        "is available, capable and explicitly routable to the same specialist before\n"
        "dispatch. If usable, warn and continue without a routine prompt, retaining the\n"
        "requested tier separately from the actual fallback selection. Do not manufacture\n"
        "a variant such as `#high`, drop effort/variant or silently rely on inheritance.\n"
        "No arbitrary working-model search, omitted-model defaults or workflow tier\n"
        "escalation is permitted. Non-configuration capability or routing insufficiency\n"
        "requires a decision, as does an unusable or unverifiable current model. A valid\n"
        "mapping that cannot handle the task is not a configuration-fallback opportunity.\n\n",
    ),
}
pattern, replacement = patterns[mutation]
content, count = re.subn(pattern, replacement, path.read_text(), count=1, flags=re.M)
if count != 1:
    raise SystemExit(f"mutation {mutation} did not match exactly once")
path.write_text(content)
if mutation == "missing-model-crash":
    path.write_bytes(path.read_bytes() + b"\xff")
PY
}

_check_implementation_selection_mutation() {
  local harness="$1" mutation="$2" failure_id="$3"
  local suffix="${4:-}"
  local fixture="$TEST_TMP/selection-mutation-$harness-$mutation${suffix:+-$suffix}"
  local relative file before after output stderr_file expected_stderr_file failures stderr_mismatch=0
  case "$mutation" in
    missing-model|missing-model-crash) relative='subagent-driven-development/implementer-prompt.md' ;;
    *) relative='_shared/subagent-dispatch.md' ;;
  esac
  mkdir -p "$fixture/$harness"
  cp -R "$TEST_TMP/$harness/skills" "$fixture/$harness/skills"
  file="$fixture/$harness/skills/$relative"
  before="$(shasum -a 256 "$file" | awk '{print $1}')"
  _mutate_implementation_selection_fixture "$file" "$mutation" || return 1
  after="$(shasum -a 256 "$file" | awk '{print $1}')"
  [[ "$before" != "$after" ]] || return 1
  stderr_file="$fixture/checker.stderr"
  output="$(passed=0; failed=0; _check_implementation_selection_consumers "$fixture/$harness/skills" "$harness" 2>"$stderr_file")"
  failures="$(grep -c '^\[FAIL\]' <<< "$output" || true)"
  if [[ "$mutation" == missing-model ]]; then
    expected_stderr_file="$fixture/expected.stderr"
    printf '%s\n' 'OpenCode example must provide sibling agent and model fields' > "$expected_stderr_file"
    cmp -s "$stderr_file" "$expected_stderr_file" || stderr_mismatch=1
  elif [[ -s "$stderr_file" ]]; then
    stderr_mismatch=1
  fi
  if [[ "$failures" == 1 ]] &&
    grep -Fq "[FAIL] ${harness}_implementation_selection_${failure_id}:" <<< "$output" &&
    (( stderr_mismatch == 0 )); then
    return 0
  fi
  printf '%s\n' "$output" >&2
  cat "$stderr_file" >&2
  return 1
}

test_implementation_selection_mutations_are_rejected() {
  local harness mutation failure_id index missing=0
  local harnesses=(claude opencode codex)
  local mutations=(missing-model missing-request missing-drift automatic-fallback legacy-fallback)
  local failure_ids=(opencode_invocation exact_model_request route_drift_consent configuration_fallback configuration_fallback)
  for harness in "${harnesses[@]}"; do
    for index in "${!mutations[@]}"; do
      mutation="${mutations[$index]}"
      failure_id="${failure_ids[$index]}"
      if _check_implementation_selection_mutation "$harness" "$mutation" "$failure_id"; then
        _pass "${harness}_selection_mutation_${mutation}"
      else
        _fail "${harness}_selection_mutation_${mutation}" 'the consumer checker did not report the intended missing safeguard'
        missing=1
      fi
    done
  done
  (( missing != 0 )) || _pass 'implementation_selection_mutations_are_rejected'
}

test_negative_selection_mutations_do_not_leak_stderr() {
  local stderr_file="$TEST_TMP/selection-mutation-stderr.log"
  if ! _check_implementation_selection_mutation opencode missing-model opencode_invocation stderr-check 2>"$stderr_file"; then
    cat "$stderr_file" >&2
    _fail 'negative_selection_mutations_do_not_leak_stderr' 'the expected invocation-shape failure was not detected'
  elif [[ -s "$stderr_file" ]]; then
    cat "$stderr_file" >&2
    _fail 'negative_selection_mutations_do_not_leak_stderr' 'expected checker diagnostics escaped to stderr'
  else
    _pass 'negative_selection_mutations_do_not_leak_stderr'
  fi
}

test_negative_selection_checker_rejects_incidental_crashes() {
  local output_file="$TEST_TMP/selection-mutation-crash.output"
  if _check_implementation_selection_mutation opencode missing-model-crash opencode_invocation crash-check 2>"$output_file"; then
    cat "$output_file" >&2
    _fail 'negative_selection_checker_rejects_incidental_crashes' 'an incidental checker crash was accepted as the intended safeguard failure'
  elif ! grep -Fq '[FAIL] opencode_implementation_selection_opencode_invocation:' "$output_file" ||
    ! grep -Fq 'UnicodeDecodeError' "$output_file"; then
    cat "$output_file" >&2
    _fail 'negative_selection_checker_rejects_incidental_crashes' 'the rejected checker output did not retain both the intended failure and incidental crash'
  else
    _pass 'negative_selection_checker_rejects_incidental_crashes'
  fi
}


test_opencode_installs_the_actual_shell_enumeration_tools() {
  local target="$TEST_TMP/opencode-tools"
  mkdir -p "$target"
  printf 'Execute with {{SHELL_EXEC_TOOL}}.\nEnumerate by {{MODEL_ENUMERATION}}.\n' > "$target/tools.md"
  substitute_tool_names "$target" OPENCODE_PLACEHOLDERS OPENCODE_SUBSTITUTIONS
  if [[ "$(cat "$target/tools.md")" != $'Execute with shell.\nEnumerate by running `opencode models` with the shell tool, which lists every available model, one per line.' ]]; then
    _fail 'opencode_installs_the_actual_shell_enumeration_tools' 'installed instructions must name shell for execution and model enumeration'
    return
  fi
  _pass 'opencode_installs_the_actual_shell_enumeration_tools'
}

test_implementation_consumers_require_fail_closed_configuration_faults() {
  local file="$REPO_ROOT/skills/_shared/subagent-dispatch.md"
  local content
  content="$(tr '\n' ' ' < "$file" | tr -s '[:space:]' ' ')"
  if ! grep -Fqi 'A configuration fault blocks affected dispatch.' <<< "$content"; then
    _fail 'implementation_consumers_require_fail_closed_configuration_faults' 'canonical policy must block affected dispatch on a configuration fault'
  elif _implementation_selection_has_automatic_fallback_permission "$file"; then
    _fail 'implementation_consumers_require_fail_closed_configuration_faults' 'canonical policy permits an automatic current-model fallback'
  else
    _pass 'implementation_consumers_require_fail_closed_configuration_faults'
  fi
}

test_blocker_containment_policy_is_dependency_scoped() {
  local file='skills/_shared/subagent-dispatch.md'
  local content requirement pattern missing=0
  local requirements=(
    'task-local dependency closure|Task-local: pause the task and its transitive dependants'
    'shared-contract dependency closure|Shared-contract: pause producers or consumers whose production or consumption of an affected contract or resource is invalid, and their downstream dependants.{0,180}An unaffected producer.{0,120}may continue'
    'global safety scope|Global safety: stop all new dispatch when workflow-wide authorisation, ownership, isolation or safe operation is invalid'
    'impact assessment before dispatch|Assess a blocker.s impact before any further dispatch'
    'blocker impact record|In the existing coordinator-owned task records, record the blocking condition, class or unresolved classification, affected tasks/contracts/resources, evidence, independence rationale and recovery condition'
    'continuation schedule and stable inputs|Continue only already-authorised eligible work within the approved schedule.{0,240}stable inputs'
    'continuation_prerequisites_and_authorisation|Continue only already-authorised eligible work.{0,120}with valid prerequisites, approval and readiness'
    'generated_test-write_ownership|disjoint ownership including generated and test writes'
    'available resources and relevant evidence|available resources, relevant assumptions and evidence'
    'later-wave_exclusion|never permits entering a later wave early'
    'review_and_completion_barriers|bypassing review, acceptance, verification or integration barriers'
    'broad_check_writer_barrier|Broad checks wait until all relevant writers stop'
    'unknown impact boundary|For unknown impact, pause potentially affected work and continue only where an unaffected boundary can be demonstrated'
    'provisional hold is not global classification|If no safe boundary can be established, provisionally hold all new dispatch until scope is established; do not mislabel uncertainty as a proven global safety failure'
    'safe cancellation and settlement|Cancel affected active work only where safe cancellation is supported and safe. Otherwise let it settle without claiming it was cancelled or stopped.{0,180}do not automatically accept its output'
    'retain unaffected and renew affected evidence|Preserve unaffected valid work and evidence. Renew affected assumptions, contracts, approval, readiness, review and verification under.{0,60}phase-evidence.md'
    'review finding containment|applicable review has unresolved issues affecting the scope.{0,180}do not hold proven-independent eligible work'
    'resume after resolution and revalidation|Resume affected work only after supported resolution is recorded and dependent eligibility is revalidated'
    'no unchanged retries or silent scope change|Do not force unchanged retries, silently expand scope, redesign, escalate the model tier or patch worker code in the coordinator context'
    'unresolved required work blocks completion|Required unresolved work or barriers continue to block overall completion'
  )
  content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
  for requirement in "${requirements[@]}"; do
    pattern="${requirement#*|}"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "blocker_containment_${requirement%%|*}" "expected shared blocker policy for ${requirement%%|*}"
      missing=1
    fi
  done
  if (( missing == 0 )); then
    _pass 'blocker_containment_policy_is_dependency_scoped'
  fi
}

test_blocker_review_findings_are_scoped_to_affected_work() {
  local file='skills/_shared/subagent-dispatch.md'
  local content
  content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
  if ! grep -Eiq 'applicable review has unresolved issues affecting the scope.{0,180}do not hold proven-independent eligible work' <<< "$content"; then
    _fail 'blocker_review_findings_are_scoped_to_affected_work' 'expected unresolved review findings to block affected scope without holding proven-independent work'
    return
  fi
  _pass 'blocker_review_findings_are_scoped_to_affected_work'
}

_check_ticketing_contracts() {
  local root="$1" dispatch="${2:-all}" requirement file phrase content missing=0 live_case_id=54 skip_case
  local requirements=(
    'skills/_shared/ticket-creation.md|If Task-to-Story is explicitly rejected'
    'skills/_shared/ticket-creation.md|Give the Task no native parent'
    'skills/_shared/ticket-creation.md|Do not also make the Task a native child of the Epic'
    'skills/_shared/ticket-creation.md|When a native relationship succeeds, its immediate parent must match the body'
    'skills/_shared/ticket-recovery.md|use the native parent field first'
    'skills/_shared/ticket-recovery.md|Story theme'
    'skills/_shared/ticket-recovery.md|complete Epic `## Design`'
    'skills/_shared/ticket-creation.md|Do not retry an uncertain operation'
    'skills/_shared/ticket-creation.md|attempt each Epic-to-Task relationship at most once'
    'skills/_shared/ticket-recovery.md|Epic: #N` in the Task body records the ancestor and does not replace the Story parent'
    'skills/_shared/ticket-creation.md|A rejected flat Epic-to-Task relationship uses the same textual Epic reference'
    'skills/_shared/ticket-creation.md|complete rendered Epic body'
    'skills/_shared/ticket-creation.md|Do not create children under a missing or incomplete Epic'
    'skills/_shared/ticket-creation.md|An Epic body update may be attempted at most once'
    'skills/_shared/ticket-creation.md|Do not evade a limit with additional headings'
    'skills/detect-ticketing-system/SKILL.md|`confirmed`, `candidate`, `ambiguous`, `unsupported` or `none`'
    'skills/detect-ticketing-system/SKILL.md|MCP > remote > CLI'
    'skills/detect-ticketing-system/SKILL.md|| one supported MCP | confirmed |'
    'skills/detect-ticketing-system/SKILL.md|| multiple MCP matches and a matching remote | ambiguous |'
    'skills/detect-ticketing-system/SKILL.md|| one supported matching remote | confirmed |'
    'skills/detect-ticketing-system/SKILL.md|| one CLI-only match | candidate |'
    'skills/detect-ticketing-system/SKILL.md|| unsupported remote and supported CLI | unsupported |'
    'skills/create-tickets/SKILL.md|ask the user to select and confirm a supported target before using a backend'
    'skills/create-tickets/SKILL.md|do not call that backend'
    'skills/create-tickets/SKILL.md|confirm that target with the user before any writes'
    'skills/create-tickets/SKILL.md|give the Task no native parent'
    'skills/create-tickets/SKILL.md|matching textual parent references in Story and Task bodies when creating them'
    'skills/create-tickets/SKILL.md|Never give a Story-grouped Task a native Epic parent'
    'skills/create-tickets/SKILL.md|attempt each Epic-to-Task relationship at most once'
    'skills/create-tickets/SKILL.md|keep the successful Epic-to-Story relationship'
    'skills/create-tickets/SKILL.md|stop further ticket creation and relationship writes'
    'skills/create-tickets/SKILL.md|Do not retry rejected edges'
    'skills/create-tickets/SKILL.md|Do not repeat that body write'
    'skills/work-on-ticket/SKILL.md|ask the user to select and confirm a supported target before fetching'
    'skills/work-on-ticket/SKILL.md|do not call that backend'
    'skills/work-on-ticket/SKILL.md|Adapt its fields to the actual exposed question-tool interface'
    'skills/work-on-ticket/SKILL.md|multiSelect: false'
    'skills/work-on-ticket/SKILL.md|Plain-text confirmation is not sufficient'
  )
  for requirement in "${requirements[@]}"; do
    skip_case=0
    case "$dispatch:$live_case_id" in
      live:57|live:58|live:59|live:60|live:62|live:63|live:65|live:66|live:67|live:68|live:69|live:70|live:71|live:72|live:73|live:74|live:75|live:76|live:77|live:78|live:79|live:80|live:81|live:83|live:84|live:85|live:86|live:87|live:88|live:89|live:90|live:91)
        skip_case=1
        ;;
    esac
    live_case_id=$((live_case_id + 1))
    (( skip_case == 0 )) || continue
    file="${requirement%%|*}"
    phrase="${requirement#*|}"
    content="$(<"$root/$file")"
    if grep -Fqi "$phrase" <<< "$content"; then
      _pass "ticketing_contract_${file##*/}_${phrase//[^[:alnum:]]/_}"
    else
      _fail "ticketing_contract_${file##*/}_${phrase//[^[:alnum:]]/_}" "expected $file to preserve $phrase"
      missing=1
    fi
  done
  (( missing == 0 ))
}

test_ticketing_contracts_match_approved_workflow() {
  _check_ticketing_contracts "$REPO_ROOT" live || true
}

_test_ticketing_contract_mutation_is_rejected() {
  local name="$1" relative="$2" before="$3" after="$4"
  local fixture="$TEST_TMP/ticketing-contract-$name" output status=0 source expected
  local sources=(
    'skills/_shared/tickets.md'
    'skills/_shared/ticket-creation.md'
    'skills/_shared/ticket-recovery.md'
    'skills/detect-ticketing-system/SKILL.md'
    'skills/create-tickets/SKILL.md'
    'skills/work-on-ticket/SKILL.md'
    '_tests/workflow_scenarios.md'
  )
  for source in "${sources[@]}"; do
    mkdir -p "$fixture/$(dirname "$source")"
    cp "$REPO_ROOT/$source" "$fixture/$source"
  done
  if ! output="$(_check_ticketing_contracts "$fixture" 2>&1)"; then
    _fail "ticketing_contract_mutation_$name" "unmodified fixture failed: $output"
    return
  fi
  if ! grep -Fq "$before" "$fixture/$relative"; then
    _fail "ticketing_contract_mutation_$name" "required clause is absent before mutation"
    return
  fi
  TICKET_MUTATION_BEFORE="$before" TICKET_MUTATION_AFTER="$after" perl -0777 -i -pe 's/\Q$ENV{TICKET_MUTATION_BEFORE}\E/$ENV{TICKET_MUTATION_AFTER}/g' "$fixture/$relative"
  if grep -Fq "$before" "$fixture/$relative"; then
    _fail "ticketing_contract_mutation_$name" "mutation did not replace the unsafe or required clause"
    return
  fi
  output="$(_check_ticketing_contracts "$fixture" 2>&1)" || status=$?
  expected="ticketing_contract_${relative##*/}_${before//[^[:alnum:]]/_}"
  if (( status == 0 )) || ! grep -Fq "[FAIL] $expected:" <<< "$output"; then
    _fail "ticketing_contract_mutation_$name" "checker accepted the mutated ticket contract"
    return
  fi
  _pass "ticketing_contract_mutation_$name"
}

test_ticketing_contracts_reject_unsafe_mutations() {
  _test_ticketing_contract_mutation_is_rejected cli_confirmation 'skills/detect-ticketing-system/SKILL.md' '| one CLI-only match | candidate |' '| one CLI-only match | confirmed |'
  _test_ticketing_contract_mutation_is_rejected pickup_fetch 'skills/work-on-ticket/SKILL.md' 'ask the user to select and confirm a supported target before fetching' 'fetch the unresolved target immediately'
  _test_ticketing_contract_mutation_is_rejected github_parent 'skills/create-tickets/SKILL.md' 'give the Task no native parent' 'attach the Task to both the Story and the Epic'
  _test_ticketing_contract_mutation_is_rejected body_retry 'skills/_shared/ticket-creation.md' 'An Epic body update may be attempted at most once' 'An Epic body update may be attempted repeatedly'
}

_check_instruction_contracts() {
  local root="$1" requirement file label pattern content missing=0
  local requirements=(
    'skills/_shared/code-review.md|unclear finding containment|unclear.{0,100}block.{0,100}potentially affected'
    'skills/_shared/code-review.md|recorded independence before continuation|record.{0,160}dependency.{0,100}input.{0,100}resource independence'
    'skills/_shared/code-review.md|unknown impact containment|unknown impact.{0,120}potentially affected'
    'skills/receiving-code-review/SKILL.md|evaluation separated from execution|evaluation.{0,100}execution authority'
    'skills/receiving-code-review/SKILL.md|active workflow executor handoff|active workflow.{0,180}owning executor'
    'skills/receiving-code-review/SKILL.md|outside workflow coordinator route|outside an active workflow.{0,140}workflow-coordinator'
    'skills/receiving-code-review/SKILL.md|severity only within eligible work|severity.{0,100}authorised.{0,80}eligible'
    'skills/receiving-code-review/SKILL.md|human feedback source distinction|human partner.{0,100}trusted.{0,100}scope'
    'skills/receiving-code-review/SKILL.md|external feedback verification retained|external reviewers.{0,100}verification'
    'rules/common/testing.md|stable local GREEN checks|GREEN.{0,100}new test.{0,120}stable task-local'
    'skills/test-driven-development/SKILL.md|GREEN diagram names local barrier|Verify passes.{0,30}Stable local checks'
    'rules/common/testing.md|failed local check prevents GREEN|failing.{0,100}local.{0,100}GREEN'
    'rules/common/testing.md|broad check barrier|broader checks.{0,100}deferred.{0,100}relevant writers stop'
    'skills/test-driven-development/SKILL.md|failure attribution before correction|unrelated.{0,100}uncertain.{0,120}(return|escalat|contain)'
    'skills/test-driven-development/SKILL.md|stable task-local regression GREEN|stable task-local.{0,120}GREEN'
    'skills/requesting-code-review/SKILL.md|grounded optional example scope|approved requirement.{0,100}supported-contract defect'
    'skills/requesting-code-review/code-reviewer.md|grounded blocking examples|approved requirement.{0,100}supported-contract defect'
    'skills/requesting-code-review/code-reviewer.md|optional feature is advisory|optional.{0,120}advisory.{0,100}approval'
    'skills/design-review/SKILL.md|revision sequence|Planning.{0,100}consolidates.{0,100}independent review.{0,100}explicit user approval.{0,100}readiness'
    'skills/_shared/wave-readiness.md|revision sequence|Planning.{0,100}consolidat.{0,100}independent design review.{0,100}explicit user approval.{0,100}readiness'
    'skills/debugging/investigator-prompt.md|evidence assignment form|EVIDENCE_GATHERING.{0,100}bounded question.{0,100}scope'
    'skills/debugging/investigator-prompt.md|hypothesis assignment form|HYPOTHESIS_TESTING.{0,100}claim.{0,100}predicted observation.{0,100}scope'
    'skills/debugging/investigator-prompt.md|hypothesis outcomes|CONFIRMED.{0,30}ELIMINATED.{0,30}INCONCLUSIVE'
    'skills/debugging/investigator-prompt.md|read-only assignments|read-only investigator'
    'skills/debugging/investigator-prompt.md|no instrumentation edits|Do not modify files.{0,80}add logging'
    'skills/debugging/SKILL.md|Phase 3 uses evidence gathering|Phase 3.{0,160}EVIDENCE_GATHERING'
    'skills/debugging/SKILL.md|Phase 5 uses hypothesis testing|Phase 5.{0,160}HYPOTHESIS_TESTING'
    'skills/debugging/SKILL.md|instrumentation task is separately authorised|instrumentation.{0,140}separately authorised.{0,160}stable'
    'skills/subagent-driven-development/reviewer-prompt.md|task reviewer uses shared capability selection|scope.{0,100}capability.{0,120}stricter.{0,100}approved'
    'skills/design-review/SKILL.md|portable read placeholder|{{READ_FILE_TOOL}}'
    'skills/debugging/SKILL.md|portable read placeholder|{{READ_FILE_TOOL}}'
    'skills/receiving-code-review/SKILL.md|portable read placeholder|{{READ_FILE_TOOL}}'
    'skills/requesting-code-review/SKILL.md|portable read placeholder|{{READ_FILE_TOOL}}'
    'skills/test-driven-development/SKILL.md|portable read placeholder|{{READ_FILE_TOOL}}'
    'skills/verification-before-completion/SKILL.md|portable read placeholder|{{READ_FILE_TOOL}}'
    'skills/brainstorming/SKILL.md|schematic question schema|schematic.{0,120}actual exposed.{0,100}single.{0,100}tool.*multiSelect: false'
  )
  for requirement in "${requirements[@]}"; do
    file="${requirement%%|*}"
    label="${requirement#*|}"
    pattern="${label#*|}"
    label="${label%%|*}"
    content="$(tr '\n' ' ' < "$root/$file" | tr -s '[:space:]' ' ')"
    if grep -Eiq "$pattern" <<< "$content"; then
      _pass "instruction_contract_${label}"
    else
      _fail "instruction_contract_${label}" "expected $file to satisfy $pattern"
      missing=1
    fi
  done
  (( missing == 0 ))
}

test_instruction_contracts_match_approved_workflow() {
  _check_instruction_contracts "$REPO_ROOT" || true
}

test_instruction_contracts_reject_obsolete_advice() {
  local root="${1:-$REPO_ROOT}" path content stale=0
  local forbidden=(
    'skills/_shared/code-review.md|do not implement any of the items until the unclear ones are clarified'
    'skills/receiving-code-review/SKILL.md|Implement in severity order'
    'skills/requesting-code-review/SKILL.md|no progress indicators on long repair runs'
    "skills/requesting-code-review/code-reviewer.md|No --help flag, users won't discover --concurrency"
    'skills/requesting-code-review/code-reviewer.md|Consider config file for excluded projects (portability)'
    'skills/subagent-driven-development/reviewer-prompt.md|reviews require the high-capability tier specified by the workflow design'
    'skills/debugging/SKILL.md|add temporary logging'
    'skills/debugging/SKILL.md|Read tool'
    'skills/receiving-code-review/SKILL.md|Read tool'
    'skills/requesting-code-review/SKILL.md|Read tool'
    'skills/test-driven-development/SKILL.md|Read tool'
    'skills/verification-before-completion/SKILL.md|Read tool'
  )
  for path in "${forbidden[@]}"; do
    local file="${path%%|*}"
    local phrase="${path#*|}"
    content="$(tr '\n' ' ' < "$root/$file" | tr -s '[:space:]' ' ')"
    if grep -Fq "$phrase" <<< "$content"; then
      _fail "obsolete_instruction_${file//\//_}" "obsolete advice remains: $phrase"
      stale=1
    fi
  done
  (( stale != 0 )) || _pass 'instruction_contracts_reject_obsolete_advice'
}

_test_obsolete_instruction_mutation_is_rejected() {
  local name="$1" relative="$2" prohibited="$3"
  local fixture="$TEST_TMP/obsolete-instruction-$name" output source
  local sources=(
    'skills/_shared/code-review.md'
    'skills/receiving-code-review/SKILL.md'
    'skills/requesting-code-review/SKILL.md'
    'skills/requesting-code-review/code-reviewer.md'
    'skills/subagent-driven-development/reviewer-prompt.md'
    'skills/debugging/SKILL.md'
    'skills/research/SKILL.md'
    'skills/workflow-coordinator/SKILL.md'
    'skills/test-driven-development/SKILL.md'
    'skills/verification-before-completion/SKILL.md'
  )
  for source in "${sources[@]}"; do
    mkdir -p "$fixture/$(dirname "$source")"
    cp "$REPO_ROOT/$source" "$fixture/$source"
  done
  printf '\n%s\n' "$prohibited" >> "$fixture/$relative"
  output="$(test_instruction_contracts_reject_obsolete_advice "$fixture" 2>&1)"
  if ! grep -Fq "[FAIL] obsolete_instruction_${relative//\//_}" <<< "$output"; then
    _fail "obsolete_instruction_mutation_$name" "guard accepted reintroduced wording: $prohibited"
    return
  fi
  _pass "obsolete_instruction_mutation_$name"
}

test_instruction_contracts_reject_reintroduced_obsolete_wording() {
  _test_obsolete_instruction_mutation_is_rejected progress 'skills/requesting-code-review/SKILL.md' 'Important: no progress indicators on long repair runs'
  _test_obsolete_instruction_mutation_is_rejected help 'skills/requesting-code-review/code-reviewer.md' "No --help flag, users won't discover --concurrency"
  _test_obsolete_instruction_mutation_is_rejected configuration 'skills/requesting-code-review/code-reviewer.md' 'Consider config file for excluded projects (portability)'
  _test_obsolete_instruction_mutation_is_rejected research_committee 'skills/research/SKILL.md' 'Committee mode is available only when the user explicitly chooses the less-conversational approach for Research, independently of any later Planning choice.'
  _test_obsolete_instruction_mutation_is_rejected coordinator_committee 'skills/workflow-coordinator/SKILL.md' $'Committee mode is an\nexplicit less-conversational choice, not an automatic alternative.'
  _test_obsolete_instruction_mutation_is_rejected reviewer_tier 'skills/subagent-driven-development/reviewer-prompt.md' $'reviews require the high-capability tier\nspecified by the workflow design.'
}

test_instruction_contract_checker_rejects_a_missing_review_handoff() {
  local fixture="$TEST_TMP/instruction-contract-mutation" output status=0
  local relative
  local files=(
    'skills/_shared/code-review.md'
    'skills/receiving-code-review/SKILL.md'
    'skills/requesting-code-review/SKILL.md'
    'skills/requesting-code-review/code-reviewer.md'
    'skills/subagent-driven-development/reviewer-prompt.md'
    'rules/common/testing.md'
    'skills/test-driven-development/SKILL.md'
    'skills/design-review/SKILL.md'
    'skills/_shared/wave-readiness.md'
    'skills/debugging/SKILL.md'
    'skills/debugging/investigator-prompt.md'
    'skills/research/SKILL.md'
    'skills/workflow-coordinator/SKILL.md'
    'skills/verification-before-completion/SKILL.md'
    'skills/brainstorming/SKILL.md'
    '_tests/workflow_scenarios.md'
  )
  for relative in "${files[@]}"; do
    mkdir -p "$fixture/$(dirname "$relative")"
    cp "$REPO_ROOT/$relative" "$fixture/$relative"
  done
  perl -0777 -i -pe 's/owning executor/reviewer role/g' "$fixture/skills/receiving-code-review/SKILL.md"
  if ! grep -Fq 'reviewer role' "$fixture/skills/receiving-code-review/SKILL.md"; then
    _fail 'instruction_contract_checker_rejects_a_missing_review_handoff' 'mutation did not remove the handoff contract'
    return
  fi
  output="$(_check_instruction_contracts "$fixture" 2>&1)" || status=$?
  if (( status == 0 )) || ! grep -Fq '[FAIL] instruction_contract_active workflow executor handoff' <<< "$output"; then
    _fail 'instruction_contract_checker_rejects_a_missing_review_handoff' 'checker did not reject the removed executor handoff contract'
    return
  fi
  _pass 'instruction_contract_checker_rejects_a_missing_review_handoff'
}

_check_blocker_policy_mutation_rejected() {
  local case_name="$1" requirement="$2" safeguard="$3"
  local file='skills/_shared/subagent-dispatch.md'
  local fixture="$TEST_TMP/blocker-policy-$case_name" output
  mkdir -p "$fixture/skills/_shared"
  cp "$REPO_ROOT/$file" "$fixture/$file"
  BLOCKER_POLICY_MUTATION="$safeguard" perl -0777 -i -pe 's/\Q$ENV{BLOCKER_POLICY_MUTATION}\E//g' "$fixture/$file"
  if grep -Fq "$safeguard" "$fixture/$file"; then
    _fail "blocker_policy_mutation_$case_name" "mutation did not remove $requirement"
    return 1
  fi
  output="$(REPO_ROOT="$fixture"; passed=0; failed=0; test_blocker_containment_policy_is_dependency_scoped)"
  if grep -Fq '[PASS] blocker_containment_policy_is_dependency_scoped' <<< "$output"; then
    _fail "blocker_policy_mutation_$case_name" "checker accepted policy with $requirement removed"
  elif grep -Fq "[FAIL] blocker_containment_$requirement:" <<< "$output"; then
    _pass "blocker_policy_mutation_$case_name"
  else
    _fail "blocker_policy_mutation_$case_name" "checker did not report the missing $requirement safeguard"
  fi
}


test_blueprint_lifecycle_summaries_are_explicit() {
  local requirement name file pattern content
  local requirements=(
    'router_gates|skills/brainstorming/SKILL.md|does not skip Research, Design Review, explicit design approval, Implementation Planning, independent blueprint review, separate user blueprint approval or Wave Planning'
    'lightweight_gates|skills/brainstorming-skip/SKILL.md|does not skip Research, independent Design Review, explicit design approval, Implementation Planning, independent blueprint review, separate user blueprint approval or Wave Planning'
    'merge_gates|skills/merge-main/SKILL.md|independent design review, explicit user design approval, `implementation-planning`, independent blueprint review, separate user blueprint approval, wave planning and readiness remain coordinator phases'
    'debugging_instruction_validation|skills/debugging/SKILL.md|Phase 7:.*coordinator validates applicable approved blueprint instructions.{0,100}before scheduling'
    'debugging_covered_correction|skills/debugging/SKILL.md|Phase 7:.*Reuse valid covered blueprint instructions and task contracts.{0,140}without redundant approval.{0,160}missing or stale instructions.{0,160}coordinator'
    'readme_phase_order|README.md|Independent Design Review.{0,100}explicit user design approval.{0,100}`implementation-planning`.{0,180}independent blueprint review.{0,100}separate explicit user approval.{0,100}Wave Planning.{0,80}readiness review.{0,100}implementation'
    'readme_preparation_responsibility|README.md|`implementation-planning` prepares precise file-level instructions.{0,180}independent blueprint review.{0,180}`wave-planning` packages approved blueprint units'
    'readme_design_purpose|README.md|`plan.md` records what.{0,100}approved design'
    'readme_blueprint_purpose|README.md|`blueprint.md` records how.{0,100}approved implementation instructions'
    'readme_wave_purpose|README.md|`waves.md` records ownership, complete task contracts and schedule'
    'readme_schema_ownership|README.md|canonical blueprint and task schemas remain in `skills/_shared/task-briefs.md`'
    'readme_persistence_owner|README.md|coordinator alone persists.{0,100}`blueprint.md`.{0,100}separate user approval.{0,80}exact revision'
    'readme_capability_limit|README.md|Complete instructions can make lower-capability implementation suitable.{0,150}not mandatory.{0,80}no speed guarantee'
    'readme_instruction_activation|README.md|Reinstall updated workflow instructions.{0,100}blueprint phase.{0,100}installers and native model configuration remain unchanged'
  )
  for requirement in "${requirements[@]}"; do
    name="${requirement%%|*}"
    file="${requirement#*|}"; pattern="${file#*|}"; file="${file%%|*}"
    content=''
    [[ ! -f "$REPO_ROOT/$file" ]] || content="$(tr '\n' ' ' < "$REPO_ROOT/$file" | tr -s '[:space:]' ' ')"
    if grep -Eiq "$pattern" <<< "$content"; then
      _pass "blueprint_summary_$name"
    else
      _fail "blueprint_summary_$name" "expected $file to protect $name"
    fi
  done
}

test_blueprint_frontmatter_check_is_registered() {
  if ! printf '%s\n' "${skill_files[@]}" | grep -Fxq 'skills/implementation-planning/SKILL.md' || printf '%s\n' "${skill_files[@]}" | grep -Fxq 'skills/implementation-planning/blueprint-reviewer-prompt.md'; then
    _fail 'blueprint_frontmatter_check_is_registered' 'register the implementation-planning skill, not its supporting prompt, for frontmatter validation'
    return
  fi
  _pass 'blueprint_frontmatter_check_is_registered'
}

_check_blueprint_installed_links() {
  local root="$1" relative="$2" reference
  [[ -f "$root/$relative" ]] || return 1
  while IFS= read -r reference; do
    if _is_source_reference "$reference" || [[ "$reference" == 'blueprint-reviewer-prompt.md' ]]; then
      [[ -f "$root/$(dirname "$relative")/$reference" ]] || return 1
    fi
  done < <(grep -Eo '`[^`]+\.md`' "$root/$relative" | sed -E 's/^`([^`]*)`$/\1/' || true)
}

test_blueprint_skill_and_prompt_are_delivered_with_resolving_links() {
  local harness relative
  for harness in claude opencode codex; do
    for relative in implementation-planning/SKILL.md implementation-planning/blueprint-reviewer-prompt.md; do
      if _check_blueprint_installed_links "$TEST_TMP/$harness/skills" "$relative"; then
        _pass "${harness}_blueprint_delivery_${relative//\//_}"
      else
        _fail "${harness}_blueprint_delivery_${relative//\//_}" 'expected the installed blueprint instruction file with resolving source links'
      fi
    done
  done
}

_check_skill_frontmatter
test_blueprint_lifecycle_summaries_are_explicit
test_coordinator_reuses_the_executors_final_gate_evidence
test_pruning_delta_review_receives_audit_evidence_and_criteria
test_wave_planning_maximises_safe_static_width
test_final_audit_preserves_union_scope_after_reviews_and_barriers
test_operative_sources_do_not_schedule_pruning_before_final_review
test_final_audit_rechecks_only_affected_evidence_after_corrections
test_cumulative_audit_preserves_each_task_baseline_and_skip_provenance
test_phase_evidence_contract
test_verification_evidence_is_reused_by_input_validity
test_verification_policy_rejects_blanket_rerun_and_restore_rules
test_phase_evidence_boundary_references
test_claude_installer_copy_and_substitution
test_opencode_installer_copy_and_substitution
test_codex_installer_copy_and_substitution
test_implementation_selection_consumers_use_the_shared_contract
test_implementation_selection_mutations_are_rejected
test_negative_selection_mutations_do_not_leak_stderr
test_negative_selection_checker_rejects_incidental_crashes
test_blocker_containment_policy_is_dependency_scoped
test_blocker_review_findings_are_scoped_to_affected_work
test_ticketing_contracts_match_approved_workflow
test_ticketing_contracts_reject_unsafe_mutations
test_instruction_contracts_match_approved_workflow
test_instruction_contracts_reject_obsolete_advice
test_opencode_installs_the_actual_shell_enumeration_tools
test_changed_workflow_skills_are_installed_in_all_harnesses
test_changed_common_rules_are_installed_in_all_harnesses
test_codex_testing_rule_matches_installed_source
test_codex_testing_rule_rejects_missing_rule
test_codex_testing_rule_rejects_duplicate_rule
test_codex_testing_rule_rejects_similar_rule
test_codex_testing_rule_rejects_duplicate_canonical_section
test_codex_testing_rule_rejects_similar_canonical_section
test_codex_testing_rule_rejects_canonical_section_outside_managed_block
test_codex_testing_rule_rejects_canonical_section_in_other_rule
test_codex_testing_rule_rejects_missing_canonical_section
test_test_pruning_contract_is_documented
test_installed_context_procedure_links_resolve
test_auditor_policy_categories_and_decisions_are_explicit
test_auditor_rule_discovery_freezes_complete_harness_sources
test_auditor_inventory_merge_recovery_and_dependency_invalidation
test_removal_handoff_requires_survivors_only_when_the_criterion_does
test_uncertain_survivor_handling_does_not_override_named_removal
test_archived_evidence_has_one_dispatcher_owner_and_preserves_auditor_obligations
test_canonical_rule_resolution_uses_verified_active_scope
test_on_demand_pruning_authority_contract
test_installed_on_demand_criteria_sources
test_auditor_contract_is_wired_to_workers_reviewers_docs_and_scenarios
test_auditor_prompt_supplies_category_definitions_and_authority_inputs
test_final_pruning_task_honors_scoped_pruning_audit_skips
test_final_pruning_runs_once_after_cumulative_reviewer_pass
test_cumulative_review_pass_adapts_the_actual_reviewer_result
test_ordinary_handoff_sources_reject_pruning_prerequisites
test_tdd_completion_gate_is_behaviour_based
test_pruning_safety_gates_are_explicit
test_auditor_rule_source_is_harness_aware_and_bounded
test_stale_workflow_lifecycle_instructions_are_absent
test_gitignore_excludes_workflow_artifacts
test_new_backticked_source_references_resolve
test_parallel_agent_readiness_contract_reference

total=$(( passed + failed ))
printf '\n%s/%s tests passed\n' "$passed" "$total"
(( failed == 0 )) || exit 1
