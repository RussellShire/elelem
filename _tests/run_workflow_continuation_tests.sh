set -uo pipefail

SCRIPT_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
REPO_ROOT="$(cd -P "$SCRIPT_DIR/.." && pwd -P)"
TEMP_PARENT="${TMPDIR:-/tmp}"
TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/elelem-workflow-continuation.XXXXXX")" || {
  printf '[FAIL] temporary_directory: could not create test directory\n' >&2
  exit 1
}
trap '[[ -n "${TEST_TMP:-}" && "$TEST_TMP" == "$TEMP_PARENT"/* ]] && rm -rf -- "$TEST_TMP"' EXIT
export TMPDIR="$TEST_TMP"

BASELINE_COMMIT=88daa5d362581225d75b3540e2f83e8f38c20167
BASELINE_ROOT=""
if [[ "${1:-}" == "--compare-baseline" ]]; then
  export GIT_NO_LAZY_FETCH=1
  export GIT_ALLOW_PROTOCOL=
  repository_root="$(git -C "$REPO_ROOT" rev-parse --show-toplevel 2>/dev/null)" || repository_root=""
  if [[ -z "$repository_root" ]]; then
    printf '[FAIL] missing baseline commit %s; offline comparison unavailable\n' "$BASELINE_COMMIT" >&2
    exit 1
  fi
  if [[ "$(cd -P "$repository_root" && pwd -P)" != "$REPO_ROOT" ]]; then
    printf '[FAIL] script root is not the repository root; offline comparison unavailable\n' >&2
    exit 1
  fi
  configuration_status=0
  (unset GIT_CONFIG; git -C "$REPO_ROOT" config --get-regexp \
    '^(extensions\.partialclone|remote\..*\.promisor|remote\..*\.partialclonefilter)$' >/dev/null 2>&1) || configuration_status=$?
  case "$configuration_status" in
    0)
      printf '[FAIL] partial or promisor configuration prevents offline comparison\n' >&2
      exit 1 ;;
    1) ;;
    *)
      printf '[FAIL] could not verify partial clone configuration; offline comparison unavailable\n' >&2
      exit 1 ;;
  esac
  if ! git -C "$REPO_ROOT" cat-file -e "${BASELINE_COMMIT}^{commit}" 2>/dev/null; then
    printf '[FAIL] missing baseline commit %s; offline comparison unavailable\n' "$BASELINE_COMMIT" >&2
    exit 1
  fi
  BASELINE_ROOT="$TEST_TMP/baseline"
  mkdir -p "$BASELINE_ROOT"
  if ! git -C "$REPO_ROOT" archive "$BASELINE_COMMIT" skills | tar -x -C "$BASELINE_ROOT"; then
    printf '[FAIL] could not extract baseline commit %s\n' "$BASELINE_COMMIT" >&2
    exit 1
  fi
elif [[ $# -ne 0 ]]; then
  printf 'Usage: bash %s [--compare-baseline]\n' "$0" >&2
  exit 2
fi
export BASELINE_ROOT

source "$REPO_ROOT/_install-common.sh"
source "$REPO_ROOT/install-codex.sh"

passed=0
failed=0
case_result_count=0
case_result_status=""
case_result_detail=""

_pass() {
  (( case_result_count++ )) || true
  case_result_status="PASS"
  case_result_detail=""
}

_fail() {
  (( case_result_count++ )) || true
  case_result_status="FAIL"
  case_result_detail="$2"
}

_has_text() {
  local file="$1"
  local pattern="$2"
  grep -Eiq "$pattern" "$file"
}

_load_array() {
  local array_name="$1"
  local installer="$2"
  local declaration
  declaration="$(awk -v name="$array_name" 'substr($0, 1, length(name) + 2) == name "=(" {copy=1} copy {print} copy && $0 == ")" {exit}' "$installer")"
  [[ -n "$declaration" ]] || return 1
  eval "$declaration"
}

_load_function() {
  local function_name="$1"
  local installer="$2"
  local declaration
  declaration="$(awk -v name="$function_name" 'substr($0, 1, length(name) + 4) == name "() {" {copy=1} copy {print} copy && $0 == "}" {exit}' "$installer")"
  [[ -n "$declaration" ]] || return 1
  eval "$declaration"
}

test_coordinator_validates_returns_before_advancing() {
  local file="$REPO_ROOT/skills/workflow-coordinator/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'validates? the returned (scope|task scope)' <<< "$content" || ! grep -Eiq 'outcome.{0,100}evidence.{0,100}questions.{0,100}blockers' <<< "$content" || ! grep -Eiq 'records? .{0,40}(result|outcome).{0,50}next action.{0,80}workflow\.md' <<< "$content" || ! grep -Eiq 'user instructions.{0,100}approval.{0,100}current phase' <<< "$content"; then
    _fail "coordinator_validates_returns_before_advancing" "expected return validation and workflow.md recording"
    return
  fi
  _pass "coordinator_validates_returns_before_advancing"
}

test_normal_handoff_defers_maintenance_procedure() {
  local coordinator="$REPO_ROOT/skills/workflow-coordinator/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$coordinator" | tr -s '[:space:]' ' ')"
  if ! grep -Eiq 'eligible.{0,120}READ_FILE_TOOL.{0,120}\./context-maintenance.md' <<< "$content" ||
     grep -Fq 'Before reduction, require the recoverability checkpoint' <<< "$content"; then
    _fail "$1" "ordinary handoff must defer the maintenance procedure until eligible"
    return
  fi
  _pass "$1"
}

test_resume_defers_recovery_procedure() {
  local coordinator="$REPO_ROOT/skills/workflow-coordinator/SKILL.md"
  local artifacts="$REPO_ROOT/skills/_shared/workflow-artifacts.md"
  local content shared
  content="$(tr '\n' ' ' < "$coordinator" | tr -s '[:space:]' ' ')"
  shared="$(tr '\n' ' ' < "$artifacts" | tr -s '[:space:]' ' ')"
  if ! grep -Eiq 'cross-session.{0,160}READ_FILE_TOOL.{0,120}\.\./_shared/workflow-recovery.md' <<< "$content" ||
     ! grep -Eiq 'resume.{0,160}READ_FILE_TOOL.{0,120}\./workflow-recovery.md' <<< "$shared" ||
     grep -Fq 'On resume, compare current contents with the original baseline plus checkpoints.' <<< "$shared"; then
    _fail "$1" "resume must defer recovery details to the installed relative procedure"
    return
  fi
  _pass "$1"
}

test_recovery_route_excludes_ordinary_handoff() {
  local content
  content="$(tr '\n' ' ' < "$REPO_ROOT/skills/_shared/workflow-artifacts.md" | tr -s '[:space:]' ' ')"
  if ! grep -Eiq 'reconstructing.{0,80}interrupted.{0,40}cross-session.{0,150}workflow-recovery\.md' <<< "$content" ||
     ! grep -Eiq 'ordinary in-session handoff.{0,100}fresh approval validation.{0,100}(do not|does not|without)' <<< "$content"; then
    _fail "$1" "ordinary handoffs and fresh approval validation must not trigger reconstruction"
    return
  fi
  _pass "$1"
}

test_confirmed_compaction_rejects_missing_recovery() {
  local content mutated target
  content="$(tr '\n' ' ' < "$REPO_ROOT/skills/workflow-coordinator/context-maintenance.md" | tr -s '[:space:]' ' ')"
  target='`../_shared/workflow-recovery.md`'
  mutated="${content/"$target"/REMOVED}"
  if ! _confirmed_compaction_guard "$content" || _confirmed_compaction_guard "$mutated"; then
    _fail "$1" "confirmed branch must read recovery independently of the manual branch"
    return
  fi
  mutated="${content/"do not advance the dependent transition"/REMOVED}"
  if ! _pending_compaction_guard "$content" || _pending_compaction_guard "$mutated"; then
    _fail "$1" "pending native acceptance must block the dependent transition"
    return
  fi
  _pass "$1"
}

_confirmed_compaction_guard() {
  local content="$1" branch
  [[ "$content" == *"After confirmed completion,"* ]] || return 1
  branch="${content#*After confirmed completion,}"
  branch="${branch%%Completion and measured reduction*}"
  grep -Eiq 'READ_FILE_TOOL.{0,100}\.\./_shared/workflow-recovery\.md' <<< "$branch"
}

_pending_compaction_guard() {
  local content="$1" branch
  [[ "$content" == *"Await the native completion signal;"* && "$content" == *"After confirmed completion,"* ]] || return 1
  branch="${content#*Await the native completion signal;}"
  branch="${branch%%After confirmed completion,*}"
  grep -Eiq 'accepted native operation is pending.{0,80}do not advance the dependent transition' <<< "$branch"
}

test_nested_export_does_not_borrow_parent_git() {
  local parent="$TEST_TMP/git-parent" export_root="$TEST_TMP/git-parent/export"
  local output status=0
  mkdir -p "$export_root/_tests" "$parent/bin"
  cp "$REPO_ROOT/_tests/run_workflow_continuation_tests.sh" "$export_root/_tests/"
  cat > "$parent/bin/git" <<'SH'
#!/bin/sh
case "$3" in
  rev-parse) printf '%s\n' "$STUB_PARENT" ;;
  cat-file|archive|fetch) printf '%s\n' "$3" >> "$STUB_LOG"; exit 1 ;;
  *) exit 1 ;;
esac
SH
  chmod +x "$parent/bin/git"
  output="$(PATH="$parent/bin:$PATH" STUB_PARENT="$parent" STUB_LOG="$parent/object-access" \
    bash "$export_root/_tests/run_workflow_continuation_tests.sh" --compare-baseline 2>&1)" || status=$?
  if (( status == 0 )) || [[ "$output" != *"script root is not the repository root"* ]] ||
     [[ -e "$parent/object-access" ]]; then
    _fail "$1" "nested export did not reject the parent repository before comparison"
    return
  fi
  _pass "$1"
}

test_nested_export_exercises_history_free_checkout() {
  local root="$TEST_TMP/nested-history-free"
  mkdir -p "$root/bin" "$root/fixture"
  printf '#!/bin/sh\nexit 1\n' > "$root/bin/git"
  chmod +x "$root/bin/git"
  if ! (
    local TEST_TMP="$root/fixture" case_result_count=0 case_result_status=""
    PATH="$root/bin:$PATH" test_nested_export_does_not_borrow_parent_git "$1"
    [[ "$case_result_status" == PASS && -f "$TEST_TMP/git-parent/export/_tests/run_workflow_continuation_tests.sh" ]]
  ); then
    _fail "$1" "nested export test did not exercise a fixture without repository history"
    return
  fi
  _pass "$1"
}

_prepare_comparison_stub() {
  local root="$1"
  mkdir -p "$root/bin" "$root/repo/_tests"
  cp "$REPO_ROOT/_tests/run_workflow_continuation_tests.sh" "$root/repo/_tests/"
  cat > "$root/bin/git" <<'SH'
#!/bin/sh
case "$3" in
  rev-parse) printf '%s\n' "$STUB_REPO" ;;
  config)
    printf 'config\n' >> "$STUB_LOG"
    case "$STUB_CONFIG" in
      clean) exit 1 ;;
      error) exit 2 ;;
      *) printf '%s\n' "$STUB_CONFIG" ;;
    esac ;;
  cat-file)
    printf 'cat-file\n' >> "$STUB_LOG"
    if [ "$STUB_OBJECT" = missing ]; then
      if [ "${GIT_NO_LAZY_FETCH:-}" != 1 ] || [ "${GIT_ALLOW_PROTOCOL+x}" != x ] || [ -n "$GIT_ALLOW_PROTOCOL" ]; then
        printf 'fetch\n' >> "$STUB_LOG"
      fi
      exit 1
    fi ;;
  archive)
    printf 'archive\n' >> "$STUB_LOG"
    if [ "${GIT_NO_LAZY_FETCH:-}" != 1 ] || [ "${GIT_ALLOW_PROTOCOL+x}" != x ] || [ -n "$GIT_ALLOW_PROTOCOL" ]; then
      printf 'fetch\n' >> "$STUB_LOG"
    fi
    exit 1 ;;
  fetch) printf 'fetch\n' >> "$STUB_LOG"; exit 1 ;;
  *) exit 1 ;;
esac
SH
  chmod +x "$root/bin/git"
}

test_partial_clone_rejects_before_object_access() {
  local root config output status
  local configurations=(
    'extensions.partialclone origin'
    'remote.origin.promisor true'
    'remote.origin.partialclonefilter blob:none'
  )
  local index=0
  for config in "${configurations[@]}"; do
    root="$TEST_TMP/promisor-$index"
    _prepare_comparison_stub "$root"
    status=0
    output="$(PATH="$root/bin:$PATH" STUB_REPO="$root/repo" STUB_LOG="$root/log" \
      STUB_CONFIG="$config" STUB_OBJECT=present \
      bash "$root/repo/_tests/run_workflow_continuation_tests.sh" --compare-baseline 2>&1)" || status=$?
    if (( status == 0 )) || [[ "$output" != *"partial or promisor"* ]] ||
       [[ ! -f "$root/log" ]] || grep -Eq 'cat-file|archive|fetch' "$root/log"; then
      _fail "$1" "$config did not block before object access"
      return
    fi
    (( index++ )) || true
  done
  _pass "$1"
}

test_unreadable_clone_configuration_blocks_before_object_access() {
  local root="$TEST_TMP/promisor-config-error" output status=0
  _prepare_comparison_stub "$root"
  output="$(PATH="$root/bin:$PATH" STUB_REPO="$root/repo" STUB_LOG="$root/log" \
    STUB_CONFIG=error STUB_OBJECT=present \
    bash "$root/repo/_tests/run_workflow_continuation_tests.sh" --compare-baseline 2>&1)" || status=$?
  if (( status == 0 )) || [[ "$output" != *"could not verify partial clone configuration"* ]] ||
     [[ ! -f "$root/log" ]] || grep -Eq 'cat-file|archive|fetch' "$root/log"; then
    _fail "$1" "unreadable clone configuration did not block before object access"
    return
  fi
  _pass "$1"
}

test_resolved_root_missing_commit_rejects_before_archive() {
  local root="$TEST_TMP/resolved-missing-commit" output status=0
  _prepare_comparison_stub "$root"
  output="$(PATH="$root/bin:$PATH" STUB_REPO="$root/repo" STUB_LOG="$root/log" \
    STUB_CONFIG=clean STUB_OBJECT=missing GIT_NO_LAZY_FETCH=0 GIT_ALLOW_PROTOCOL=https \
    bash "$root/repo/_tests/run_workflow_continuation_tests.sh" --compare-baseline 2>&1)" || status=$?
  if (( status == 0 )) || [[ "$output" != *"missing baseline commit $BASELINE_COMMIT"* ]] ||
     [[ ! -f "$root/log" ]] || ! grep -Fxq cat-file "$root/log" || grep -Eq 'archive|fetch' "$root/log"; then
    _fail "$1" "missing commit must be rejected at the resolved root before archive"
    return
  fi
  _pass "$1"
}

test_archive_missing_objects_cannot_trigger_lazy_fetch() {
  local root="$TEST_TMP/archive-missing-objects" output status=0
  _prepare_comparison_stub "$root"
  output="$(PATH="$root/bin:$PATH" STUB_REPO="$root/repo" STUB_LOG="$root/log" \
    STUB_CONFIG=clean STUB_OBJECT=present GIT_NO_LAZY_FETCH=0 GIT_ALLOW_PROTOCOL=https \
    bash "$root/repo/_tests/run_workflow_continuation_tests.sh" --compare-baseline 2>&1)" || status=$?
  if (( status == 0 )) || [[ "$output" != *"could not extract baseline commit"* ]] ||
     [[ ! -f "$root/log" ]] || ! grep -Fxq cat-file "$root/log" ||
     ! grep -Fxq archive "$root/log" || grep -Fxq fetch "$root/log"; then
    _fail "$1" "missing archive objects were not constrained to offline failure"
    return
  fi
  _pass "$1"
}

test_comparison_rejects_unresolved_root_before_object_probe() {
  local root="$TEST_TMP/unresolved-root" output status=0
  mkdir -p "$root/bin" "$root/export/_tests"
  cp "$REPO_ROOT/_tests/run_workflow_continuation_tests.sh" "$root/export/_tests/"
  cat > "$root/bin/git" <<'SH'
#!/bin/sh
case " $* " in
  *" rev-parse --show-toplevel "*) exit 1 ;;
  *" cat-file "*) printf 'called\n' > "$GIT_OBJECT_PROBE"; exit 1 ;;
esac
exit 1
SH
  chmod +x "$root/bin/git"
  output="$(PATH="$root/bin:$PATH" GIT_OBJECT_PROBE="$root/object-probed" \
    bash "$root/export/_tests/run_workflow_continuation_tests.sh" --compare-baseline 2>&1)" || status=$?
  if (( status == 0 )) || [[ -e "$root/object-probed" ]] ||
     [[ "$output" != *"missing baseline commit $BASELINE_COMMIT"* ]]; then
    _fail "$1" "an unresolved repository root must stop before the object probe"
    return
  fi
  _pass "$1"
}

test_deferred_maintenance_remains_separate_from_noop() {
  local content
  content="$(tr '\n' ' ' < "$REPO_ROOT/skills/workflow-coordinator/SKILL.md" | tr -s '[:space:]' ' ')"
  if ! grep -Eiq 'deferred.{0,120}active tasks or callbacks.{0,120}uncertain external side effects.{0,120}unsettled inputs' <<< "$content" ||
     ! grep -Eiq 'no-op.{0,100}no meaningful history.{0,100}not a failure' <<< "$content" ||
     ! grep -Eiq 'no-op.{0,180}(without|does not|no).{0,50}(load|read).{0,50}context-maintenance' <<< "$content"; then
    _fail "$1" "unsafe or empty handoffs must not load the maintenance procedure"
    return
  fi
  _pass "$1"
}

test_missing_on_demand_procedure_blocks_dependent_action() {
  local content
  content="$(tr '\n' ' ' < "$REPO_ROOT/skills/workflow-coordinator/SKILL.md" | tr -s '[:space:]' ' ')"
  if ! grep -Eiq '(missing|inaccessible).{0,100}(procedure|helper).{0,100}blocks?.{0,100}(dependent|affected)' <<< "$content" ||
     ! grep -Eiq 'no.{0,50}(checkout|fallback)' <<< "$content"; then
    _fail "$1" "missing installed procedures must block dependent action without fallback"
    return
  fi
  _pass "$1"
}

test_stale_approval_remains_an_ordinary_gate() {
  local content
  content="$(tr '\n' ' ' < "$REPO_ROOT/skills/_shared/workflow-artifacts.md" | tr -s '[:space:]' ' ')"
  if ! grep -Eiq 'Never accept a stale approval.{0,160}Every phase' <<< "$content" ||
     ! grep -Eiq 'unexpected changes.{0,160}approval or readiness reassessment' <<< "$content"; then
    _fail "$1" "ordinary state policy must reject stale approval and reassess drift"
    return
  fi
  _pass "$1"
}

test_conditional_procedure_contract() {
  local name="$1" caller="$2" link="$3" owner="$4" pattern="$5" content
  content="$(tr '\n' ' ' < "$REPO_ROOT/$caller" | tr -s '[:space:]' ' ')"
  if ! grep -Fq "$link" <<< "$content"; then
    _fail "$name" "the qualifying route does not read $link"
    return
  fi
  if [[ ! -r "$REPO_ROOT/$owner" ]]; then
    _fail "$name" "the qualifying procedure for $link is not available"
    return
  fi
  content="$(tr '\n' ' ' < "$REPO_ROOT/$owner" | tr -s '[:space:]' ' ')"
  if ! grep -Eiq "$pattern" <<< "$content"; then
    _fail "$name" "$owner lacks the qualifying-route safeguard: $pattern"
    return
  fi
  _pass "$name"
}

test_comparison_rejects_missing_baseline() {
  local export_root="$TEST_TMP/export" output status=0
  mkdir -p "$export_root/_tests"
  cp "$REPO_ROOT/_tests/run_workflow_continuation_tests.sh" "$export_root/_tests/"
  output="$(bash "$export_root/_tests/run_workflow_continuation_tests.sh" --compare-baseline 2>&1)" || status=$?
  if (( status == 0 )) || [[ "$output" != *"missing baseline commit $BASELINE_COMMIT"* ]]; then
    _fail "$1" "exported comparison must fail specifically for the missing immutable baseline: $output"
    return
  fi
  _pass "$1"
}

test_scenario_source_trace() {
  local output
  if ! output="$(python3 - "$REPO_ROOT" "$TEST_TMP" 2>&1 <<'PY'
import hashlib
import os
import re
import shutil
import sys
from pathlib import Path

root, temporary = map(Path, sys.argv[1:])
coordinator = "skills/workflow-coordinator/SKILL.md"
artifacts = "skills/_shared/workflow-artifacts.md"
evidence = "skills/_shared/phase-evidence.md"
research = "skills/research/SKILL.md"
discovery = "skills/_shared/project-context-discovery.md"
briefs = "skills/_shared/task-briefs.md"
helpers = {"skills/workflow-coordinator/context-maintenance.md", "skills/_shared/workflow-recovery.md"}

clauses = {
    coordinator: [
        ("Load and apply `../_shared/phase-evidence.md` at entry, transitions, handover, resume, reuse and execution.", "entry"),
        ("Before dispatching an agent, read `../_shared/subagent-dispatch.md` and verify the required model and routing capability as described there.", "inactive"),
        ("Research with the `research` skill (`../research/SKILL.md`).", "handoff"),
        ("Independent design review with the `design-review` skill (`../design-review/SKILL.md`).", "inactive"),
        ("Implementation Planning with `implementation-planning` (`../implementation-planning/SKILL.md`), including independent blueprint review and reconciliation of its findings.", "inactive"),
        ("Wave planning with the `wave-planning` skill (`../wave-planning/SKILL.md`).", "inactive"),
        ("Execute approved tasks using the `subagent-driven-development` skill (`../subagent-driven-development/SKILL.md`).", "inactive"),
        ("Before validating a cumulative final reviewer result, load and apply `../_shared/code-review.md`.", "inactive"),
        ("Apply separate preparation, review and approval skips only under `../_shared/phase-evidence.md`.", "inactive"),
        ("Before recording or using state, load and apply `../_shared/workflow-artifacts.md` for paths, state fields, baseline, resumption, ignore setup and safe clean-up.", "entry"),
        ("Follow `../_shared/workflow-artifacts.md` for checkpoint evidence and resume handling.", "reference"),
        ("After recording the validated result, load and apply `../_shared/task-briefs.md` before constructing only the next phase's necessary inputs, then assess safe native context maintenance below before invoking that phase.", "handoff"),
        ("Before classifying blocker scope or continuing work, load and apply `../_shared/subagent-dispatch.md` for containment and recovery.", "inactive"),
        ("Delegated isolation follows `../_shared/subagent-dispatch.md`; invoking a skill is not a reset.", "inactive"),
        ("Before reduction, require the recoverability checkpoint in `../_shared/workflow-artifacts.md` and valid original provenance under `../_shared/phase-evidence.md`.", "inactive"),
        ("Reuse capability checks only under the unchanged-harness rule in `../_shared/subagent-dispatch.md`.", "inactive"),
        ("Record the outcome and provenance in the existing phase entry as specified by `../_shared/phase-evidence.md`.", "inactive"),
        ("Before consuming a wave schedule or readiness-review skip, load and apply `../_shared/wave-readiness.md`.", "inactive"),
        ("If the user explicitly authorised skipping only that review, record its status as `SKIPPED` and require the executor to confirm the complete planner-checked schedule and all ownership, dependency, resource, input and capacity constraints from `../_shared/wave-readiness.md`; a skipped review is not `READY`.", "inactive"),
        ("Load and apply `../_shared/workflow-artifacts.md` for task and wave state, accepted checkpoints and resume.", "inactive"),
        ("Before continuing after a blocker, load and apply `../_shared/subagent-dispatch.md` for containment and eligible independent work.", "inactive"),
        ("Apply the safety contract in `../_shared/workflow-artifacts.md`.", "inactive"),
        ("On cross-session resumption or interrupted work, use `{{READ_FILE_TOOL}}` to read `../_shared/workflow-recovery.md` relative to this loaded coordinator before the affected action.", "inactive"),
        ("When eligible compaction needs assessment or action, use `{{READ_FILE_TOOL}}` to read `./context-maintenance.md` relative to this loaded coordinator.", "inactive"),
    ],
    artifacts: [
        ("- Before recording or consuming an implementation selection, load `./task-briefs.md` and apply its nested implementation selection record.", "inactive"),
        ("Before recording phase evidence, load and apply `./phase-evidence.md`.", "entry"),
        ("Follow `./phase-evidence.md` for the concise maintenance record; do not create another ledger, transcript dump or per-phase artefact family.", "inactive"),
        ("On selection resume, load the nested selection record from `task-briefs.md`.", "inactive"),
        ("Apply `./phase-evidence.md` before reusing or resuming any blueprint-dependent work.", "inactive"),
        ("For compaction, use `{{READ_FILE_TOOL}}` to read `../workflow-coordinator/context-maintenance.md` relative to this loaded artefact procedure.", "inactive"),
        ("On resume, when reconstructing interrupted or cross-session state, use `{{READ_FILE_TOOL}}` to read `./workflow-recovery.md` relative to this loaded artefact procedure before the affected action.", "inactive"),
    ],
    evidence: [
        ("Phase skills own their procedures; `./workflow-artifacts.md` owns persistence.", "reference"),
    ],
    research: [
        ("Before dispatching a researcher, read `../_shared/subagent-dispatch.md` at execution time and verify model availability and routing separately.", "inactive"),
        ("Before repository discovery, read `../_shared/project-context-discovery.md` using `{{READ_FILE_TOOL}}`, relative to the directory of the actually loaded Research skill.", "handoff"),
        ("Apply `../_shared/phase-evidence.md` to preserve Research procedure and user-direction provenance.", "handoff"),
    ],
    discovery: [
        ("When Atlassian MCP is available and this activation check has not found an explicit disable, resolve `./confluence-discovery.md` relative to the directory of the actually loaded `project-context-discovery.md`, not the current working directory or repository checkout.", "inactive"),
    ],
    briefs: [
        ("Before dispatch, load and apply `subagent-dispatch.md`.", "inactive"),
        ("The separate final pruning brief supplies the full frozen union and safety evidence under `test-pruning.md`; it is not an ordinary implementation handoff requirement.", "inactive"),
        ("Before recording returned task state, load and apply `workflow-artifacts.md`.", "inactive"),
        ("Load and apply `subagent-dispatch.md` to classify blockers, contain their impact and resume eligible work.", "inactive"),
    ],
}
reference = re.compile(r"\x60((?:\.\.?/)?[\w./-]+\.md)\x60|(?<![\w./\x60<])((?:\.\.?/)[\w./-]+\.md|[\w-]+\.md)(?![\w-])")
state_files = {"workflow.md", "research.md", "plan.md", "blueprint.md", "waves.md"}
updated_state_read = "Read the updated `workflow.md` before invoking Planning."
directive_pattern = re.compile(r"(?<![\w-])(?:read|load|apply)(?![\w-])", re.IGNORECASE)
negation_pattern = re.compile(r"\b(?:do not|must not|should not|never|not a request to)\s+(?:recursively\s+)?(?:read|load|apply)\b", re.IGNORECASE)
noun_pattern = re.compile(r"\b(?:the|a|an|this|that)\s+(?:read|load)\b", re.IGNORECASE)
nonfile_clauses = {
    coordinator: {
        "External staging permissions apply only to other artefacts, never blueprint content or combined design-and-blueprint documents.",
        "Apply explicit scoped skips only under the shared contracts.",
    },
    artifacts: {
        "An ordinary in-session handoff and fresh approval validation do not require this recovery read.",
    },
    evidence: {
        "Apply at entry, transitions, handover, resume, reuse and execution, not as per-tool-call checks or an additional reviewer.",
        "Before accepting or reusing verification evidence, invoke `verification-before-completion` through `{{INVOKE_SKILL_TOOL}}` and apply its gate to the current claim and inputs.",
    },
    discovery: {
        "Read short directly relevant documents fully.",
        "For long or partially relevant documents, read the table of contents, headings, summary sections, and the sections matching the brief.",
        "- Read short directly relevant documents fully and cite their paths.",
        "- For long directly relevant documents, read the relevant sections fully and summarise surrounding context.",
    },
    briefs: {"Apply this boundary contract to phase skills as well as delegated work."},
}

def active_text(owner, text):
    if owner == artifacts:
        boundary = "## Clean-up contract"
        if text.count(boundary) != 1:
            raise ValueError(f"missing or ambiguous active boundary in {owner}: {boundary}")
        text = text.split(boundary, 1)[0]
        checkpoint = r"(?ms)^### Context-reduction checkpoint\n.*?(?=^#{1,3} |\Z)"
        text, count = re.subn(checkpoint, "", text, count=1)
        if count != 1:
            raise ValueError(f"missing or ambiguous checkpoint boundary in {owner}")
        return text
    if owner == coordinator:
        boundary = "Before consuming a wave schedule or readiness-review skip,"
        if text.count(boundary) != 1:
            raise ValueError(f"missing or ambiguous active boundary in {owner}: {boundary}")
        text = text.split(boundary, 1)[0]
        inactive_steps = r"(?ms)^2\. Planning through the selected existing `brainstorming` mode\..*?(?=^Do not use user approval as the pruning trigger|\Z)"
        text, count = re.subn(inactive_steps, "", text, count=1)
        if count != 1:
            raise ValueError(f"missing or ambiguous inactive phase boundary in {owner}")
        return text
    if owner == briefs:
        heading = "## Phase inputs and returns\n"
        if text.count(heading) != 1:
            raise ValueError(f"missing or ambiguous active section in {owner}: {heading.strip()}")
        return text.split(heading, 1)[1].split("\n## ", 1)[0]
    if owner == discovery:
        marker = "If Atlassian MCP is unavailable, do not load the optional helper or emit its harness note."
        if text.count(marker) != 1:
            raise ValueError(f"missing or ambiguous Confluence guard in {owner}")
        start = text.index(marker) + len(marker)
        end = text.find("\n## ", start)
        if end < 0:
            raise ValueError(f"missing Confluence boundary in {owner}")
        text = text[:start] + "\n" + text[end:]
    inactive_sections = {
        discovery: ("## Handling Outcomes", "### Optional Second Pass: Narrowed Revisit"),
        evidence: ("### Context maintenance evidence",),
    }
    for heading in inactive_sections.get(owner, ()):
        depth = len(heading.split(" ", 1)[0])
        boundary = rf"(?m)^{re.escape(heading)}\n.*?(?=^#{{1,{depth}}} |\Z)"
        text = re.sub(boundary, "", text, count=1, flags=re.DOTALL)
    return text

def sentences(text):
    text = re.sub(r"\n[ \t]*(?=- |\d+\. )", "\n\n", text)
    for paragraph in re.split(r"\n\s*\n", text):
        normal = " ".join(paragraph.split())
        normal = re.sub(r"^\d+\. ", "", normal)
        yield from re.split(r"(?<=[.!?])\s+(?=[A-Z])", normal)

def mandatory_directive(clause):
    return bool(directive_pattern.search(noun_pattern.sub("", negation_pattern.sub("", clause))))

def is_handoff_state_read(owner, clause, active):
    if owner != coordinator or clause != updated_state_read:
        return False
    start = active.find("After recording the validated result,")
    end = active.find("If the return is sufficient", start)
    if start < 0 or end <= start:
        return False
    handoff = " ".join(active[start:end].split())
    return handoff.count(clause) > 0 and handoff.count(clause) == " ".join(active.split()).count(clause)

def record_fixture_events(owner, stage, content, events):
    clauses_present = set(sentences(content))
    rules = {
        (coordinator, "entry"): [
            ("ticket", "Start a workflow from a direct request or resume an existing workflow."),
        ],
        (artifacts, "entry"): [
            ("workflow.md@entry", "Before taking ownership, inspect for active state with the same workflow identity."),
        ],
        (coordinator, "handoff"): [
            ("workflow.md@entry", "Validate the returned scope, outcome, evidence, questions and blockers against user instructions, approval, the current phase, approved revision and relevant workflow state."),
        ],
        (discovery, "research"): [
            ("README.md", "Read short directly relevant documents fully."),
        ],
        (evidence, "handoff"): [
            ("research-evidence", "- Research: evidence of required dialogue, findings/options discussed and user direction, or a separately user-selected alternative with its procedure and outputs."),
        ],
        (briefs, "handoff"): [
            ("research-evidence", "Supply precise artefact sections and accessible source references, including relevant approval, exact-source skips, baseline, checkpoint and evidence references."),
        ],
    }
    for fixture_name, anchor in rules.get((owner, stage), ()):
        if anchor not in clauses_present:
            raise ValueError(f"missing fixture-read guard in {owner}: {anchor}")
        events.append((fixture_name, owner, anchor))
    guards = {
        (coordinator, "entry"): ("Use `{{ASK_USER_QUESTION_TOOL}}` to resolve the task identity and any user choices.",),
        (evidence, "handoff"): ("Before advancing, validate applicable upstream phases in order against their own procedures and the current scope, revision and current assumptions:",),
        (briefs, "handoff"): ("Apply this boundary contract to phase skills as well as delegated work.",
                              "Phase inputs include objective, method, scope and revision, applicable constraints, required outputs and unresolved decisions."),
    }
    for anchor in guards.get((owner, stage), ()):
        if anchor not in clauses_present:
            raise ValueError(f"missing fixture-read guard in {owner}: {anchor}")

def trace(source, endpoint):
    reached = {}
    reads = []
    handoff_edges = []
    events = []
    stage = "entry"

    def visit(owner):
        reads.append(owner)
        if owner in reached:
            record_fixture_events(owner, stage, active_text(owner, reached[owner].decode()), events)
            return
        path = source / owner
        if not path.is_file():
            raise ValueError(f"missing reached source: {owner}")
        data = path.read_bytes()
        reached[owner] = data
        active = active_text(owner, data.decode())
        record_fixture_events(owner, stage, active, events)
        seen = set()
        for clause in sentences(active):
            references = [quoted or bare for quoted, bare in reference.findall(clause)]
            targets = [item for item in references if item not in state_files]
            has_directive = mandatory_directive(clause)
            if is_handoff_state_read(owner, clause, active):
                continue
            if any(item in state_files for item in references) and has_directive:
                raise ValueError(f"unclassified directive in {owner}: {clause}")
            if not targets:
                if has_directive and clause not in nonfile_clauses.get(owner, ()):
                    raise ValueError(f"unclassified directive in {owner}: {clause}")
                continue
            if not has_directive and negation_pattern.search(clause):
                continue
            matches = [(known, route) for known, route in clauses.get(owner, []) if clause == known]
            if len(matches) != 1:
                raise ValueError(f"unclassified clause in {owner}: {clause}")
            known, route = matches[0]
            seen.add(known)
            if route in ("entry", "handoff"):
                for target in targets:
                    resolved = (path.parent / target).resolve()
                    try:
                        relative = resolved.relative_to(source.resolve()).as_posix()
                    except ValueError:
                        raise ValueError(f"unsafe relative reference in {owner}: {target}")
                    if owner == coordinator and route == "handoff":
                        handoff_edges.append(relative)
                    elif route == "entry" or endpoint == "handoff":
                        visit(relative)
        required = {
            coordinator: ["Load and apply `../_shared/phase-evidence.md` at entry", "Before recording or using state, load and apply"],
            artifacts: ["Before recording phase evidence, load and apply"],
            research: ["Before repository discovery, read", "Apply `../_shared/phase-evidence.md`"],
            evidence: ["Phase skills own their procedures"],
        }.get(owner, [])
        for anchor in required:
            if not any(item.startswith(anchor) for item in seen):
                raise ValueError(f"missing required clause in {owner}: {anchor}")
        if owner == coordinator and endpoint == "handoff" and not any(
            item.startswith("After recording the validated result, load and apply") for item in seen
        ):
            raise ValueError("missing handoff task-briefs clause")
        text = " ".join(active.split())
        guards = {
            coordinator: ("Record `no-op` when there is no meaningful history to discard",),
            discovery: ("If Atlassian MCP is unavailable, do not load the optional helper",),
            evidence: ("Apply at entry, transitions, handover, resume, reuse and execution",),
        }
        for guard in guards.get(owner, ()):
            if guard not in text:
                raise ValueError(f"missing scenario guard in {owner}: {guard}")

    visit(coordinator)
    if endpoint == "handoff":
        if handoff_edges != [research, briefs]:
            raise ValueError(f"unexpected coordinator handoff edges: {handoff_edges}")
        stage = "research"
        visit(research)
        stage = "handoff"
        record_fixture_events(coordinator, stage, active_text(coordinator, reached[coordinator].decode()), events)
        visit(evidence)
        visit(artifacts)
        visit(evidence)
        visit(briefs)
        active_coordinator = active_text(coordinator, reached[coordinator].decode())
        state_read_count = list(sentences(active_coordinator)).count(updated_state_read)
        if state_read_count:
            if not is_handoff_state_read(coordinator, updated_state_read, active_coordinator):
                raise ValueError(f"updated state read outside the handoff in {coordinator}")
            events.extend(("workflow.md@handoff", coordinator, updated_state_read) for _ in range(state_read_count))
    forbidden = helpers.intersection(reached)
    if forbidden:
        raise ValueError(f"ordinary route loaded deferred helper: {sorted(forbidden)}")
    return reached, reads, events

fixture = {
    "ticket": b"Update the sample greeting.",
    "README.md": b"The greeting is plain text.\n",
    "research-evidence": b"The sample greeting is plain text. User selected the wording change.\n",
}
states = {
    "entry": b"Workflow sample. Research active.\n",
    "handoff": b"Workflow sample. Research satisfied. Next Planning. No blockers.\n",
}

def report(label, source, endpoint):
    reached, reads, events = trace(source, endpoint)
    policy = sum(len(data.split()) for data in reached.values())
    available = dict(fixture)
    available.update({"workflow.md@" + name: value for name, value in states.items()})
    inputs = {name: available[name] for name, _, _ in events}
    fixture_words = sum(len(data.split()) for data in inputs.values())
    print(f"[TRACE] {label} {endpoint}: unique whole-file whitespace words; repeated reads listed")
    for path, data in sorted(reached.items()):
        print(f"[TRACE] policy {path} words={len(data.split())} sha256={hashlib.sha256(data).hexdigest()}")
    for path, data in sorted(inputs.items()):
        print(f"[TRACE] fixture {path} words={len(data.split())} sha256={hashlib.sha256(data).hexdigest()}")
    for name, owner, anchor in events:
        print(f"[TRACE] fixture read {name} via {owner}: {anchor}")
    print(f"[TRACE] reads={' -> '.join(reads)}")
    print(f"[TRACE] totals policy={policy} fixture={fixture_words} combined={policy + fixture_words}")
    return policy, policy + fixture_words

for endpoint in ("entry", "handoff"):
    report("candidate", root, endpoint)
    trace(root, endpoint)

mutation = temporary / "trace-indirect"
for owner in clauses:
    destination = mutation / owner
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(root / owner, destination)
dummy = mutation / "skills/_shared/workflow-recovery.md"
dummy.write_text("Existing sentinel helper.\n")
path = mutation / artifacts
content = path.read_text()
anchor = "Before recording phase evidence, load and apply `./phase-evidence.md`."
if content.count(anchor) != 1:
    raise SystemExit("mutation anchor missing or ambiguous")
path.write_text(content.replace(anchor, anchor + " Before recording state, read `./workflow-recovery.md`.", 1))
try:
    trace(mutation, "entry")
except ValueError as error:
    if "unclassified clause" not in str(error) or "Before recording state, read" not in str(error):
        raise SystemExit(f"indirect mutation failed for wrong reason: {error}")
    print(f"[TRACE] indirect eager read rejected: {error}")
else:
    raise SystemExit("indirect eager read was silently ignored")

probe_errors = []

def changed_fixture(name, relative, before, after):
    target = temporary / name
    for owner in clauses:
        destination = target / owner
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(root / owner, destination)
    for filename in ("workflow-recovery.md", "alternate-policy.md"):
        (target / "skills/_shared" / filename).write_text("Existing sentinel procedure.\n")
    path = target / relative
    text = path.read_text()
    if text.count(before) != 1:
        raise ValueError(f"{name}: mutation anchor is missing or ambiguous")
    path.write_text(text.replace(before, after, 1))
    return target

def expect_trace(name, source, endpoint, should_accept):
    try:
        trace(source, endpoint)
    except ValueError as error:
        if should_accept:
            probe_errors.append(f"{name}: inactive change rejected: {error}")
        elif not any(reason in str(error) for reason in (
            "unclassified clause", "unclassified directive", "ordinary route loaded deferred helper", "missing fixture-read guard"
        )):
            probe_errors.append(f"{name}: rejected for the wrong reason: {error}")
    else:
        if not should_accept:
            probe_errors.append(f"{name}: active semantic change was accepted")

active = "Before recording phase evidence, load and apply `./phase-evidence.md`."
for spelling in ("./workflow-recovery.md", "`./workflow-recovery.md`"):
    name = "active-bare" if not spelling.startswith("`") else "active-backticked"
    expect_trace(name, changed_fixture(name, artifacts, active, active + f" Before recording state, read {spelling}."), "entry", False)
    name = "inactive-bare" if not spelling.startswith("`") else "inactive-backticked"
    heading = "## Clean-up contract"
    expect_trace(name, changed_fixture(name, artifacts, heading, heading + f"\n\nBefore clean-up, read {spelling}."), "handoff", True)

expect_trace("active-alternative-directive", changed_fixture("active-alternative-directive", artifacts,
    active, active + " Before using state, load and apply ./alternate-policy.md."), "entry", False)
for name, directive in (
    ("active-no-target-load", "Before using state, load the workflow recovery procedure."),
    ("active-no-target-apply", "Apply the workflow recovery procedure before recording phase evidence."),
    ("active-negated-omission", "Do not forget to load the workflow recovery procedure."),
    ("active-mixed-negation", "Do not read the archive, then load the workflow recovery procedure."),
):
    expect_trace(name, changed_fixture(name, artifacts, active, active + " " + directive), "entry", False)

review_anchor = "`../_shared/code-review.md`. After that result"
for endpoint in ("entry", "handoff"):
    name = "inactive-final-review-" + endpoint
    replacement = "`../_shared/code-review.md`. During cumulative final review, read `../_shared/workflow-recovery.md`. After that result"
    expect_trace(name, changed_fixture(name, coordinator, review_anchor, replacement), endpoint, True)

planning_anchor = "2. Planning through the selected existing `brainstorming` mode."
expect_trace("inactive-planning-step", changed_fixture("inactive-planning-step", coordinator,
    planning_anchor, planning_anchor + " Before Planning, load the Planning procedure."), "handoff", True)
confluence_anchor = "Read that sibling helper before using its schema or procedure."
expect_trace("inactive-confluence-action", changed_fixture("inactive-confluence-action", discovery,
    confluence_anchor, confluence_anchor + " During Confluence discovery, load the external reference."), "handoff", True)
checkpoint_heading = "### Context-reduction checkpoint"
expect_trace("inactive-compaction-checkpoint", changed_fixture("inactive-compaction-checkpoint", artifacts,
    checkpoint_heading, checkpoint_heading + "\n\nDuring compaction, load the checkpoint procedure."), "handoff", True)

expect_trace("active-plain-prose", changed_fixture("active-plain-prose", artifacts, active,
    active + " The read is complete and the load is stable."), "entry", True)
handoff_anchor = "phase. Complete implementation briefs"
negation = "Do not read the updated `workflow.md` before invoking Planning."
negated = changed_fixture("negated-state-read", coordinator, handoff_anchor,
    "phase. " + negation + " Complete implementation briefs")
try:
    _, _, negative_events = trace(negated, "handoff")
    if any(name == "workflow.md@handoff" for name, _, _ in negative_events):
        probe_errors.append("negated state read was counted")
except ValueError as error:
    probe_errors.append(f"negated-state-read: inactive read rejected: {error}")

state_read = "Read the updated `workflow.md` before invoking Planning."
explicit_read = changed_fixture("explicit-state-read", coordinator, handoff_anchor,
    "phase. " + state_read + " Complete implementation briefs")
try:
    _, _, read_events = trace(explicit_read, "handoff")
    fixture_data = dict(fixture)
    fixture_data.update({"workflow.md@" + name: data for name, data in states.items()})
    fixture_words = sum(len(fixture_data[name].split()) for name in {name for name, _, _ in read_events})
    if fixture_words != 32 or not any(name == "workflow.md@handoff" and anchor == state_read for name, _, anchor in read_events):
        probe_errors.append(f"explicit updated-state read not counted from revision bytes: {fixture_words}")
    elif next(index for index, event in enumerate(read_events) if event[0] == "workflow.md@handoff") <= max(
        index for index, event in enumerate(read_events) if event[1] == briefs
    ):
        probe_errors.append("updated-state read was reported before constructing the handoff inputs")
except ValueError as error:
    probe_errors.append(f"explicit-state-read: active read rejected: {error}")

repeated_read = changed_fixture("repeated-state-read", coordinator, handoff_anchor,
    "phase. " + state_read + " " + state_read + " Complete implementation briefs")
try:
    _, _, repeated_events = trace(repeated_read, "handoff")
    if sum(name == "workflow.md@handoff" for name, _, _ in repeated_events) != 2:
        probe_errors.append("repeated updated-state reads did not preserve read multiplicity")
except ValueError as error:
    probe_errors.append(f"repeated-state-read: active reads rejected: {error}")

misplaced_read = changed_fixture("misplaced-state-read", coordinator, handoff_anchor,
    "phase. " + state_read + " Complete implementation briefs")
misplaced_path = misplaced_read / coordinator
misplaced_text = misplaced_path.read_text()
entry_anchor = "Start a workflow from a direct request or resume an existing workflow."
if misplaced_text.count(entry_anchor) != 1:
    raise SystemExit("misplaced-state-read: entry anchor missing or ambiguous")
misplaced_path.write_text(misplaced_text.replace(entry_anchor, entry_anchor + " " + state_read, 1))
expect_trace("misplaced-state-read", misplaced_read, "handoff", False)

heading = "## Handling Outcomes"
expect_trace("inactive-discovery-outcome", changed_fixture("inactive-discovery-outcome", discovery,
    heading, heading + "\n\nBefore handling missing documents, read `./workflow-recovery.md`."), "handoff", True)
heading = "## Dispatch constraints"
expect_trace("inactive-task-dispatch", changed_fixture("inactive-task-dispatch", briefs,
    heading, heading + "\n\nBefore dispatch, read `./workflow-recovery.md`."), "handoff", True)
expect_trace("discovery-rule", changed_fixture("discovery-rule", discovery,
    "Read short directly relevant documents fully.",
    "Do not read short directly relevant documents."), "handoff", False)
expect_trace("phase-input-contract", changed_fixture("phase-input-contract", briefs,
    "Apply this boundary contract to phase skills as well as delegated work.",
    "This boundary contract does not apply to phase skills."), "handoff", False)
expect_trace("entry-state-inspection", changed_fixture("entry-state-inspection", artifacts,
    "Before taking ownership, inspect for active state with the same workflow\nidentity.",
    "Before taking ownership, do not inspect existing state."), "entry", False)
expect_trace("handoff-state-validation", changed_fixture("handoff-state-validation", coordinator,
    "approved revision and relevant workflow state.",
    "approved revision without inspecting state."), "handoff", False)
_, _, handoff_events = trace(root, "handoff")
if any(name == "workflow.md@handoff" for name, _, _ in handoff_events):
    probe_errors.append("written state was counted without a subsequent read or validation")
base_fixture_data = dict(fixture)
base_fixture_data.update({"workflow.md@" + name: data for name, data in states.items()})
base_fixture_words = sum(len(base_fixture_data[name].split()) for name in {name for name, _, _ in handoff_events})
if base_fixture_words != 24:
    probe_errors.append(f"unexpected base handoff fixture words: {base_fixture_words}")
if probe_errors:
    raise SystemExit("\n".join(probe_errors))
print("[TRACE] active, inactive and fixture-read mutations classified")
print(f"[TRACE] base handoff fixture words={base_fixture_words}; explicit updated-state read fixture words={fixture_words}")

baseline = os.environ.get("BASELINE_ROOT")
if baseline:
    for endpoint in ("entry", "handoff"):
        old_policy, old_combined = report("baseline", Path(baseline), endpoint)
        new_policy, new_combined = report("comparison candidate", root, endpoint)
        if new_policy >= old_policy or new_combined >= old_combined:
            raise SystemExit(f"{endpoint}: candidate did not reduce policy and combined words")
PY
  )"; then
    _fail "$1" "$output"
    return
  fi
  printf '%s\n' "$output"
  _pass "$1"
}

test_coordinator_preserves_approval_gates() {
  local file="$REPO_ROOT/skills/workflow-coordinator/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'do not skip or bypass.{0,80}(review|verification|TDD|debugging)' <<< "$content"; then
    _fail "$1" "expected the coordinator handoff loop to preserve required gates"
    return
  fi
  _pass "$1"
}

test_coordinator_pauses_for_legitimate_constraints() {
  local file="$REPO_ROOT/skills/workflow-coordinator/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'Plan.mode.{0,100}(limitation|restriction)' <<< "$content" || ! grep -Eiq 'missing evidence.{0,100}unsafe state.{0,100}unavailable capability' <<< "$content" || ! grep -Eiq 'outstanding dependency.{0,120}leaves no safe independent work' <<< "$content"; then
    _fail "$1" "expected pauses for Plan-mode limits, unsafe or incomplete state, and pending dependencies"
    return
  fi
  _pass "$1"
}

test_nested_results_return_to_their_owning_phase() {
  local file="$REPO_ROOT/skills/subagent-driven-development/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'workers? return.{0,100}(to|through) the executor' <<< "$content" || ! grep -Eiq 'executor.{0,100}validates? the returned (scope|outcome|evidence)' <<< "$content"; then
    _fail "nested_results_return_to_their_owning_phase" "expected worker results to return through the executor"
    return
  fi
  _pass "nested_results_return_to_their_owning_phase"
}

test_parallel_checks_require_stable_inputs() {
  local file="$REPO_ROOT/skills/subagent-driven-development/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'task.local checks may run while other tasks are active only when.{0,100}stable' <<< "$content"; then
    _fail "$1" "expected concurrent task checks to require stable inputs"
    return
  fi
  _pass "$1"
}

test_parallel_checks_respect_dependency_barriers() {
  local file="$REPO_ROOT/skills/subagent-driven-development/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'task dependencies and wave barriers' <<< "$content" || ! grep -Eiq 'do not dispatch a dependent wave until its prerequisites' <<< "$content"; then
    _fail "$1" "expected dependencies and wave barriers to gate further work"
    return
  fi
  _pass "$1"
}

test_research_returns_questions_to_coordinator() {
  local file="$REPO_ROOT/skills/research/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'return findings.{0,100}remaining questions.{0,100}coordinator' <<< "$content" || ! grep -Eiq 'blockers to the active coordinator' <<< "$content" || ! grep -Eiq 'or treat an unanswered question or missing input as resolved' <<< "$content"; then
    _fail "$1" "expected Research to return findings, questions and blockers without resolving missing inputs"
    return
  fi
  _pass "$1"
}

test_planning_router_returns_selected_mode_result_to_coordinator() {
  local file="$REPO_ROOT/skills/brainstorming/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'selected mode.{0,100}(returns?|return).{0,100}coordinator' <<< "$content" || ! grep -Eiq 'method hand.off ends this router procedure only' <<< "$content" || ! grep -Eiq 'does not advance or approve the workflow' <<< "$content"; then
    _fail "$1" "expected the router handoff to end only its current procedure"
    return
  fi
  _pass "$1"
}

test_coordinator_never_invokes_itself_recursively() {
  local file="$REPO_ROOT/skills/workflow-coordinator/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'never invoke a coordinator recursively' <<< "$content" || ! grep -Eiq 'create another owner for the same workflow' <<< "$content"; then
    _fail "$1" "expected one active coordinator without recursive invocation or duplicate ownership"
    return
  fi
  _pass "$1"
}

test_standard_planning_returns_proposal_without_advancing_phase() {
  local file="$REPO_ROOT/skills/brainstorming-standard/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'return.{0,100}(proposal|proposed design).{0,100}coordinator' <<< "$content" || ! grep -Eiq 'does not approve it or advance the workflow' <<< "$content"; then
    _fail "$1" "expected proposal return at Planning boundary"
    return
  fi
  _pass "$1"
}

test_guided_planning_returns_proposal_without_advancing_phase() {
  local file="$REPO_ROOT/skills/brainstorming-guided/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'return.{0,100}proposed design.{0,100}coordinator' <<< "$content" || ! grep -Eiq 'does not approve or advance the workflow' <<< "$content"; then
    _fail "$1" "expected guided proposal return at Planning boundary"
    return
  fi
  _pass "$1"
}

test_committee_results_return_through_planning_owner() {
  local file="$REPO_ROOT/skills/brainstorming-committee/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'committee members and any tiebreaker return their results to this Planning procedure for reconciliation' <<< "$content" || ! grep -Eiq 'return.{0,100}proposed design.{0,100}coordinator' <<< "$content"; then
    _fail "$1" "expected nested results to return through committee Planning"
    return
  fi
  _pass "$1"
}

test_lightweight_planning_returns_proposal_to_coordinator() {
  local file="$REPO_ROOT/skills/brainstorming-skip/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'return one self.contained proposal.{0,100}independent review' <<< "$content" || ! grep -Eiq 'proposal does not approve or advance the workflow' <<< "$content"; then
    _fail "$1" "expected lightweight proposal return without phase skip"
    return
  fi
  _pass "$1"
}

test_design_review_result_returns_before_approval_phase() {
  local file="$REPO_ROOT/skills/design-review/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'reconcile the reviewer.s verdict and findings in this phase' <<< "$content" || ! grep -Eiq 'return the reconciled verdict.{0,100}coordinator before user approval' <<< "$content"; then
    _fail "$1" "expected review to return through its phase owner before approval"
    return
  fi
  _pass "$1"
}

test_ticket_context_returns_to_coordinator_without_claiming_phase_completion() {
  local file="$REPO_ROOT/skills/work-on-ticket/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'return the recovered ticket context to the active coordinator' <<< "$content" || ! grep -Eiq 'does not satisfy upstream phases' <<< "$content"; then
    _fail "$1" "expected ticket return to undergo coordinator validation"
    return
  fi
  _pass "$1"
}

test_debugging_investigators_return_to_debugging_owner() {
  local file="$REPO_ROOT/skills/debugging/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'reconcile investigator results in this phase' <<< "$content" || ! grep -Eiq 'return to `workflow-coordinator`.{0,160}evidence' <<< "$content"; then
    _fail "$1" "expected investigation results to reconcile before coordinator handoff"
    return
  fi
  _pass "$1"
}

test_wave_readiness_result_returns_to_wave_planning_owner() {
  local file="$REPO_ROOT/skills/wave-planning/SKILL.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'reviewer.{0,100}returns? the verdict.{0,100}wave.planning' <<< "$content" || ! grep -Eiq 'return.{0,100}schedule.{0,100}coordinator' <<< "$content"; then
    _fail "$1" "expected readiness result to return through wave planning"
    return
  fi
  _pass "$1"
}

test_handoff_preserves_exact_skip_provenance() {
  local file="$REPO_ROOT/skills/_shared/workflow-artifacts.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'handoff, preserve the original baseline and exact skip provenance' <<< "$content"; then
    _fail "$1" "expected handoff state to retain exact skip provenance"
    return
  fi
  _pass "$1"
}

test_resume_reuses_valid_phase_evidence() {
  local file="$REPO_ROOT/skills/_shared/workflow-artifacts.md"
  local content
  content="$(tr '\n' ' ' < "$file")"
  if ! grep -Eiq 'on resume, validate provenance and current validity of evidence' <<< "$content" || ! grep -Eiq 'without repeating valid completed phases' <<< "$content"; then
    _fail "$1" "expected resume to validate and reuse still-valid evidence"
    return
  fi
  _pass "$1"
}

blocker_policy_consumers=(
  skills/workflow-coordinator/SKILL.md
  skills/_shared/task-briefs.md
  skills/subagent-driven-development/SKILL.md
  skills/dispatching-parallel-agents/SKILL.md
  skills/fast-path-implementation/SKILL.md
)

legacy_blocker_clauses=(
  'A real blocker stops new dispatch.'
  'On a real blocker, stop new dispatch.'
  'A real blocker halts new dispatch.'
  'Any real blocker stops all new dispatch globally.'
  'Any real blocker stops new dispatch globally.'
  'Follow the standard blocker policy: stop new dispatch globally,'
  'If a real blocker occurs, stop new dispatch.'
)

has_legacy_blocker_stop() {
  local content="$1"
  grep -Eiq '(^|[[:space:]])(a|any) real blocker (stops|halts) (all )?new dispatch( globally)?([.!,:;]|$)|on a real blocker, stop new dispatch|follow the standard blocker policy: stop new dispatch globally|if a real blocker occurs, stop new dispatch' <<< "$content"
}



test_blocker_containment_consumers_reference_canonical_policy() {
  local relative file content
  local references=(
    '\.\./_shared/subagent-dispatch\.md'
    'subagent-dispatch\.md'
    '\.\./_shared/subagent-dispatch\.md'
    '\.\./_shared/subagent-dispatch\.md'
    'invoke `subagent-driven-development`'
  )
  local index
  for index in "${!blocker_policy_consumers[@]}"; do
    relative="${blocker_policy_consumers[$index]}"
    file="$REPO_ROOT/$relative"
    content="$(tr '\n' ' ' < "$file")"
    if ! grep -Eiq "${references[$index]}" <<< "$content"; then
      _fail "$1" "$relative does not reference the canonical blocker procedure"
      return
    fi
    if has_legacy_blocker_stop "$content"; then
      _fail "$1" "$relative retains unconditional global blocker-stop wording"
      return
    fi
  done
  _pass "$1"
}


test_generic_pause_clauses_contain_only_affected_transitions() {
  local common="$REPO_ROOT/rules/common/workflow.md"
  local coordinator="$REPO_ROOT/skills/workflow-coordinator/SKILL.md"
  local common_content coordinator_content
  common_content="$(tr '\n' ' ' < "$common")"
  coordinator_content="$(tr '\n' ' ' < "$coordinator")"
  if ! grep -Eiq 'pause affected work and its dependants, not demonstrably independent eligible work' <<< "$common_content" || ! grep -Eiq 'load and apply.{0,100}subagent-dispatch.md.{0,100}eligible independent work' <<< "$coordinator_content"; then
    _fail "$1" "generic pause clauses do not preserve eligible independent work"
    return
  fi
  _pass "$1"
}

test_review_findings_block_affected_task_without_holding_independent_progress() {
  local owner="$REPO_ROOT/skills/_shared/code-review.md"
  local consumer="$REPO_ROOT/skills/subagent-driven-development/SKILL.md"
  local content consumer_content
  content="$(tr '\n' ' ' < "$owner")"
  consumer_content="$(tr '\n' ' ' < "$consumer")"
  if ! grep -Eiq 'unresolved finding does not block already.authorised, demonstrably independent eligible work' <<< "$content" || ! grep -Eiq 'Before acting on a blocker or review finding, load and apply.{0,100}subagent-dispatch.md' <<< "$consumer_content"; then
    _fail "$1" "review findings must block affected acceptance without holding independent progress"
    return
  fi
  _pass "$1"
}

test_context_boundary_policy() {
  local name="$1" relative="$2" pattern="$3" content
  if [[ ! -f "$REPO_ROOT/$relative" || ! -r "$REPO_ROOT/$relative" ]]; then
    _fail "$name" "cannot read $relative to check requirement $name: $pattern"
    return
  fi
  if ! content="$(tr '\n' ' ' < "$REPO_ROOT/$relative" | tr -s '[:space:]' ' ')"; then
    _fail "$name" "could not read $relative to check requirement $name: $pattern"
    return
  fi
  if ! grep -Eiq "$pattern" <<< "$content"; then
    _fail "$name" "$relative lacks requirement $name: $pattern"
    return
  fi
  _pass "$name"
}

context_policy_cases=(
  'blueprint_wave_input|skills/wave-planning/SKILL.md|matching approved blueprint revision.{0,160}separate blueprint approval source.{0,220}equivalent complete supplied input'
  'blueprint_wave_complete_steps|skills/wave-planning/SKILL.md|package cohesive blueprint units.{0,180}requirement-to-unit-to-task map.{0,120}complete applicable steps.{0,180}without rediscovering implementation instructions'
  'blueprint_executor_direct_entry|skills/subagent-driven-development/SKILL.md|direct or wave-skip entry.{0,150}missing or stale.{0,150}NEEDS_CONTEXT'
  'blueprint_corrections_reuse|skills/subagent-driven-development/SKILL.md|valid in-scope corrections reuse current blueprint instructions.{0,150}new consequential choices return upstream'
  'blueprint_phase_order|skills/workflow-coordinator/SKILL.md|explicit user approval.{0,100}approved plan.{0,150}implementation-planning.{0,250}independent blueprint review.{0,200}explicit user approval.{0,100}exact blueprint revision.{0,180}blueprint.md.{0,180}Wave planning'
  'blueprint_separate_approval|skills/workflow-coordinator/SKILL.md|After both design and blueprint approvals.{0,150}without routine task or wave approval prompts'
  'blueprint_revision_state|skills/_shared/workflow-artifacts.md|Blueprint draft revision.{0,160}design revision.{0,100}source identities.{0,180}review verdict.{0,150}approval source.{0,120}exact approved blueprint revision'
  'blueprint_approved_only_persistence|skills/_shared/workflow-artifacts.md|blueprint.md.{0,120}only after separate explicit user approval'
  'blueprint_ordered_evidence|skills/_shared/phase-evidence.md|Design review.{0,200}design approval.{0,200}Implementation Planning.{0,250}independent blueprint review.{0,250}blueprint approval.{0,200}matching design and source revision'
  'blueprint_drift_design|skills/_shared/workflow-artifacts.md|Behaviour or architecture changes.{0,160}design and blueprint review and approval'
  'blueprint_drift_instructions|skills/_shared/workflow-artifacts.md|Substantive implementation-instruction changes.{0,160}blueprint review and separate user approval'
  'blueprint_drift_schedule|skills/_shared/workflow-artifacts.md|Schedule-only changes.{0,100}readiness.{0,160}not routine blueprint approval'
  'blueprint_equivalence_resume|skills/_shared/workflow-artifacts.md|wording or anchor relocation.{0,160}demonstrated equivalence.{0,100}original provenance'
  'blueprint_separate_skips|skills/_shared/phase-evidence.md|preparation, blueprint review and blueprint approval skips separately.{0,180}SKIPPED.{0,160}never approval or PASS'
  'blueprint_skip_requires_input|skills/_shared/phase-evidence.md|preparation skip requires equivalent complete supplied input.{0,160}does not skip review or approval.{0,180}Missing or unknown downstream context blocks'
  'blueprint_legacy_entry|skills/workflow-coordinator/SKILL.md|Legacy, ticket and direct entry.{0,160}missing blueprint evidence.{0,100}NEEDS_CONTEXT.{0,150}never infer completion'
  'blueprint_preparation_handoff|skills/implementation-planning/SKILL.md|Return the (exact )?draft content and revision.{0,180}reconciled review verdict.{0,150}questions.{0,100}coordinator'
  'blueprint_reviewer_authority|skills/implementation-planning/blueprint-reviewer-prompt.md|not user approval or readiness.{0,100}no writes or nested delegation'
  'phase_briefs_select_sufficient_inputs|skills/_shared/task-briefs.md|Phase inputs include.{0,120}objective.{0,80}method.{0,80}scope.{0,80}revision.{0,180}constraints.{0,100}required outputs.{0,100}unresolved decisions'
  'phase_briefs_reference_precise_provenance|skills/_shared/task-briefs.md|precise artefact sections.{0,100}accessible source references.{0,160}approval.{0,100}exact-source skips.{0,100}baseline.{0,100}checkpoint.{0,100}evidence'
  'phase_briefs_do_not_truncate_required_review_context|skills/_shared/task-briefs.md|Sufficiency takes precedence over.{0,60}size.{0,180}full approved design.{0,80}cumulative changes.{0,180}complete implementation briefs'
  'phase_briefs_exclude_accumulated_history|skills/_shared/task-briefs.md|Do not copy the whole ledger or transcript.{0,180}NEEDS_CONTEXT.{0,120}(guess|rediscover)'
  'phase_returns_carry_revision_and_actionable_evidence|skills/_shared/task-briefs.md|Phase returns include.{0,80}scope.{0,60}revision.{0,80}outcome.{0,100}findings.{0,100}evidence provenance.{0,100}questions.{0,80}blockers.{0,100}next-action recommendation'
  'dispatch_checks_actual_fresh_child_semantics|skills/_shared/subagent-dispatch.md|Delegated work starts fresh without inherited parent transcript[.].{0,80}actual current interface, schema and version.{0,180}fresh-child creation interface.{0,100}without.{0,80}inheritance parameter'
  'dispatch_rejects_accumulated_child_history|skills/_shared/subagent-dispatch.md|Do not reuse accumulated child history.{0,100}history forks.{0,160}Missing required isolation.{0,100}blocker.{0,100}explicit alternative authorisation'
  'isolation_capability_reuse_preserves_model_checks|skills/_shared/subagent-dispatch.md|Reuse.{0,100}isolation.{0,80}compaction.{0,160}harness, schema and configuration remain unchanged.{0,160}per-dispatch model enumeration and routing'
  'handoff_prepares_next_inputs_before_maintenance|skills/workflow-coordinator/SKILL.md|After recording.{0,100}load and apply.{0,80}task-briefs.md.{0,100}constructing.{0,100}next phase.{0,100}assess.{0,100}native context maintenance'
  'maintenance_runs_at_meaningful_settled_boundaries|skills/workflow-coordinator/SKILL.md|settled phase boundaries.{0,100}completed-phase detail.{0,180}usage metrics.{0,100}no universal threshold.{0,160}not after every tool call, question or small task return'
  'maintenance_requires_safe_live_native_capability|skills/workflow-coordinator/context-maintenance.md|existing safe native control.{0,80}known current session.{0,80}authorised access.{0,80}observable completion.{0,180}SDK/API documentation alone.{0,100}live capability'
  'maintenance_forbids_improvised_self_calls|skills/workflow-coordinator/context-maintenance.md|No improvised shell/API self-calls, guessed session IDs or second session owner'
  'maintenance_distinguishes_defer_from_no_op|skills/workflow-coordinator/SKILL.md|deferred.{0,120}active tasks or callbacks.{0,120}uncertain external side effects.{0,120}unsettled inputs.{0,220}no-op.{0,80}no meaningful history.{0,100}not a failure'
  'maintenance_waits_for_completion_before_reload|skills/workflow-coordinator/context-maintenance.md|When safe and supported, request native compaction automatically[.].{0,80}Request acceptance is not completion.{0,120}Await.{0,80}native completion signal'
  'maintenance_errors_offer_manual_recovery|skills/workflow-coordinator/context-maintenance.md|On error or unavailable native control.{0,100}preserve the checkpoint.{0,100}pause the dependent transition.{0,100}explain the cause.{0,100}offer native manual compaction.{0,100}Do not blindly retry'
  'manual_recovery_does_not_imply_reduction|skills/_shared/workflow-recovery.md|Manual recovery.{0,100}observable completion.{0,120}state validation.{0,180}unverified.{0,120}explicit authorisation for unreduced continuation.{0,100}does not skip other gates'
  'context_maintenance_preserves_dialogue_and_fixed_policy|skills/workflow-coordinator/SKILL.md|Retain conversational primary-session phases.{0,160}coordinator or executor wholesale into nested children.{0,180}Fixed applicable instructions, tools and managed policy remain loaded'
  'reduction_checkpoint_precedes_request|skills/workflow-coordinator/context-maintenance.md|Before requesting.{0,80}compaction.{0,100}persist.{0,120}current revision.{0,120}original evidence.{0,100}permission references.{0,100}next action.{0,100}ownership'
  'reduction_blocks_on_unrecoverable_drafts|skills/workflow-coordinator/context-maintenance.md|Missing recoverable decisions, draft proposals or evidence blocks destructive reduction[.]'
  'reduction_rejects_unapproved_design_persistence|skills/workflow-coordinator/context-maintenance.md|Never persist an unapproved design into `plan[.]md`'
  'reduction_respects_authorised_staging|skills/workflow-coordinator/context-maintenance.md|Plan-mode.{0,120}authorised staging.{0,160}Do not trigger reduction requiring unauthorised recovery writes'
  'maintenance_records_observations_not_token_claims|skills/_shared/phase-evidence.md|mechanism.{0,80}phases.{0,80}revision.{0,100}capability.{0,80}inheritance evidence.{0,120}completion reference.{0,100}error.{0,80}unavailable.{0,80}deferred.{0,80}no-op'
  'maintenance_retains_original_provenance|skills/_shared/phase-evidence.md|original evidence and permission references.{0,140}inaccessible or stale provenance.{0,100}blocks.{0,140}Skill invocation or a state-file write is not context reduction'
  'verification_validity_is_input_based|skills/verification-before-completion/SKILL.md|command.{0,100}working directory.{0,100}scope.{0,160}inputs'
  'verification_reuse_survives_session_resume|skills/verification-before-completion/SKILL.md|new message or resumed session alone does not invalidate'
  'phase_evidence_invokes_verification_gate|skills/_shared/phase-evidence.md|Before accepting or reusing verification evidence.{0,100}invoke.{0,60}verification-before-completion.{0,80}and apply its gate'
  'final_gate_invokes_evidence_owner|skills/workflow-coordinator/SKILL.md|executor returns final review, pruning and verification evidence.{0,100}invoke.{0,60}verification-before-completion.{0,100}apply the evidence gate to the settled combined inputs'
  'final_gate_reuses_matching_evidence|skills/verification-before-completion/SKILL.md|matching evidence.{0,120}revalidate.{0,100}original execution identity'
  'completion_is_not_measured_context_reduction|skills/_shared/phase-evidence.md|Completed compaction is not measured token reduction.{0,140}only observed facts.{0,100}metrics'
  'standing_rule_requires_coordinator|rules/common/workflow.md|workflow-coordinator.{0,100}before implementation'
  'blocker_policy_task_dependency_closure|skills/_shared/subagent-dispatch.md|Task-local: pause the task and its transitive dependants'
  'blocker_policy_shared_contract_scope|skills/_shared/subagent-dispatch.md|Shared-contract: pause producers or consumers.{0,200}downstream dependants'
  'blocker_policy_global_safety_scope|skills/_shared/subagent-dispatch.md|Global safety: stop all new dispatch'
  'blocker_policy_independent_eligibility|skills/_shared/subagent-dispatch.md|valid prerequisites.{0,160}stable inputs.{0,160}disjoint ownership.{0,160}available resources'
  'blocker_policy_unknown_impact|skills/_shared/subagent-dispatch.md|unknown impact.{0,160}unaffected boundary can be demonstrated'
  'blocker_policy_provisional_hold|skills/_shared/subagent-dispatch.md|no safe boundary.{0,120}provisionally hold all new dispatch.{0,120}do not mislabel uncertainty as a proven global safety failure'
  'blocker_policy_review_scope|skills/_shared/subagent-dispatch.md|unresolved issues affecting the scope.{0,160}proven-independent eligible work'
  'blocker_policy_coordinator_loads_owner|skills/workflow-coordinator/SKILL.md|load and apply.{0,80}subagent-dispatch.md.{0,80}containment'
  'blocker_policy_brief_loads_owner|skills/_shared/task-briefs.md|Load and apply.{0,80}subagent-dispatch.md.{0,80}classify blockers'
  'blocker_policy_executor_loads_owner|skills/subagent-driven-development/SKILL.md|Before acting on a blocker or review finding, load and apply.{0,80}subagent-dispatch.md'
  'blocker_policy_fast_path_invokes_executor|skills/fast-path-implementation/SKILL.md|invoke.{0,80}subagent-driven-development.{0,120}through'
 )

continuation_guard_mutation_cases=(
  'handoff_rejects_missing_draft_requirement|skills/implementation-planning/SKILL.md|Return the (exact )?draft content and revision.{0,180}reconciled review verdict.{0,150}questions.{0,100}coordinator|draft content and revision'
  'reduction_rejects_missing_recoverability_guard|skills/workflow-coordinator/context-maintenance.md|Missing recoverable decisions, draft proposals or evidence blocks destructive reduction[.]|Missing recoverable decisions, draft proposals or evidence blocks destructive reduction.'
  'persistence_rejects_missing_unapproved_design_guard|skills/workflow-coordinator/context-maintenance.md|Never persist an unapproved design into `plan[.]md`|Never persist an unapproved design into `plan.md`'
)

blueprint_mutation_cases=(
  'blueprint_order_rejects_missing_preparation|skills/workflow-coordinator/SKILL.md|approved plan.{0,150}implementation-planning.{0,250}independent blueprint review|implementation-planning'
  'blueprint_approval_rejects_unspecified_revision|skills/workflow-coordinator/SKILL.md|separate explicit user approval of the exact blueprint revision|exact blueprint revision'
  'blueprint_state_rejects_unlinked_sources|skills/_shared/workflow-artifacts.md|Blueprint draft revision.{0,160}design revision.{0,100}source identities|source identities'
  'blueprint_instructions_reject_stale_approval|skills/_shared/workflow-artifacts.md|Substantive implementation-instruction changes.{0,160}blueprint review and separate user approval|blueprint review and separate user approval'
  'blueprint_schedule_rejects_unnecessary_reapproval|skills/_shared/workflow-artifacts.md|Schedule-only changes renew readiness, not routine blueprint approval|not routine blueprint approval'
  'blueprint_skip_rejects_incomplete_input|skills/_shared/phase-evidence.md|preparation skip requires equivalent complete supplied input|equivalent complete supplied input'
  'blueprint_skip_rejects_implicit_review_skip|skills/_shared/phase-evidence.md|does not skip review or approval|does not skip review or approval'
  'blueprint_resume_rejects_unproven_equivalence|skills/_shared/workflow-artifacts.md|wording or anchor relocation.{0,160}demonstrated equivalence.{0,100}original provenance|demonstrated equivalence'
  'blueprint_direct_entry_rejects_missing_context|skills/subagent-driven-development/SKILL.md|direct or wave-skip entry.{0,150}missing or stale.{0,150}NEEDS_CONTEXT|missing or stale'
)

test_blueprint_contract_rejects_missing_guard() {
  local name="$1" relative="$2" pattern="$3" removed="$4" content mutated
  if [[ ! -r "$REPO_ROOT/$relative" ]]; then
    _fail "$name" "cannot read $relative"
    return
  fi
  content="$(tr '\n' ' ' < "$REPO_ROOT/$relative" | tr -s '[:space:]' ' ')"
  if ! grep -Eiq "$pattern" <<< "$content"; then
    _fail "$name" "positive source contract is absent in $relative: $pattern"
    return
  fi
  mutated="${content//"$removed"/REMOVED}"
  if [[ "$mutated" == "$content" ]] || grep -Eiq "$pattern" <<< "$mutated"; then
    _fail "$name" "contract accepts missing guard $removed in $relative"
    return
  fi
  _pass "$name"
}

handoff_skill_files=(verification-before-completion/SKILL.md workflow-coordinator/SKILL.md workflow-coordinator/context-maintenance.md _shared/workflow-recovery.md _shared/workflow-artifacts.md _shared/task-briefs.md _shared/subagent-dispatch.md _shared/phase-evidence.md research/SKILL.md brainstorming/SKILL.md brainstorming-standard/SKILL.md brainstorming-guided/SKILL.md brainstorming-committee/SKILL.md brainstorming-skip/SKILL.md design-review/SKILL.md implementation-planning/SKILL.md implementation-planning/blueprint-reviewer-prompt.md work-on-ticket/SKILL.md debugging/SKILL.md wave-planning/SKILL.md subagent-driven-development/SKILL.md dispatching-parallel-agents/SKILL.md fast-path-implementation/SKILL.md)

_handoff_sources_available() {
  local file
  for file in "${handoff_skill_files[@]}"; do
    [[ -r "$REPO_ROOT/skills/$file" ]] || return 1
  done
}

_prepare_claude_install() {
  local root="$1"
  local skills_target="$root/skills"
  local rules_target="$root/rules"
  local installer="$REPO_ROOT/install-claude.sh"
  local files=("${handoff_skill_files[@]}")
  local manifest=()
  local common_files=(workflow.md)
  local common_manifest=()
  _handoff_sources_available || return 1
  SKILLS_SOURCE="$REPO_ROOT/skills"
  if ! _load_array CLAUDE_PLACEHOLDERS "$installer" || ! _load_array CLAUDE_SUBSTITUTIONS "$installer" || ! _load_function _skill_resolve_dst "$installer"; then
    return 1
  fi
  install_files_from_dir "$SKILLS_SOURCE" "$skills_target" skills manifest files _skill_resolve_dst || return 1
  substitute_tool_names "$skills_target" CLAUDE_PLACEHOLDERS CLAUDE_SUBSTITUTIONS || return 1
  install_files_from_dir "$REPO_ROOT/rules/common" "$rules_target" rules/common common_manifest common_files || return 1
  substitute_tool_names "$rules_target" CLAUDE_PLACEHOLDERS CLAUDE_SUBSTITUTIONS || return 1
}

_prepare_opencode_install() {
  local root="$1"
  local skills_target="$root/skills"
  local rules_target="$root/rules"
  local installer="$REPO_ROOT/install-opencode.sh"
  local files=("${handoff_skill_files[@]}")
  local manifest=()
  local common_files=(workflow.md)
  local common_manifest=()
  _handoff_sources_available || return 1
  SKILLS_SOURCE="$REPO_ROOT/skills"
  if ! _load_array OPENCODE_PLACEHOLDERS "$installer" || ! _load_array OPENCODE_SUBSTITUTIONS "$installer" || ! _load_function _skill_resolve_dst "$installer"; then
    return 1
  fi
  install_files_from_dir "$SKILLS_SOURCE" "$skills_target" skills manifest files _skill_resolve_dst || return 1
  substitute_tool_names "$skills_target" OPENCODE_PLACEHOLDERS OPENCODE_SUBSTITUTIONS || return 1
  install_files_from_dir "$REPO_ROOT/rules/common" "$rules_target" rules/common common_manifest common_files || return 1
  substitute_tool_names "$rules_target" OPENCODE_PLACEHOLDERS OPENCODE_SUBSTITUTIONS || return 1
}

_prepare_codex_install() {
  local root="$1"
  local skills_target="$root/skills"
  local files=("${handoff_skill_files[@]}")
  local manifest=()
  local common_files=(workflow.md)
  local payload="$root/AGENTS.payload"
  local agents="$root/AGENTS.md"
  _handoff_sources_available || return 1
  SKILLS_SOURCE="$REPO_ROOT/skills"
  RULES_SOURCE="$REPO_ROOT/rules"
  mkdir -p "$root" || return 1
  printf 'user-owned content\n' > "$agents" || return 1
  install_files_from_dir "$SKILLS_SOURCE" "$skills_target" .agents/skills manifest files _codex_skill_resolve_dst || return 1
  _codex_substitute_placeholders_tree "$skills_target" || return 1
  scan_no_unsubstituted_placeholders "$skills_target" || return 1
  _codex_render_agents_payload "$payload" common_files || return 1
  _codex_upsert_managed_block "$agents" "$payload" || return 1
}

test_installed_conditional_procedures_resolve_from_callers() {
  local name="$1" harness="$2" root="$TEST_TMP/$2-conditional" output
  if ! grep -Fq './context-maintenance.md' "$REPO_ROOT/skills/workflow-coordinator/SKILL.md" ||
     ! grep -Fq './workflow-recovery.md' "$REPO_ROOT/skills/_shared/workflow-artifacts.md"; then
    _fail "$name" "qualifying callers do not yet direct relative installed reads"
    return
  fi
  if ! "_prepare_${harness}_install" "$root"; then
    _fail "$name" "$harness fixture could not install the required procedures"
    return
  fi
  if ! output="$(python3 - "$root/skills" 2>&1 <<'PY'
import re
import shutil
import sys
from pathlib import Path

root = Path(sys.argv[1])
routes = [
    ("workflow-coordinator/SKILL.md", "./context-maintenance.md", "workflow-coordinator/context-maintenance.md"),
    ("workflow-coordinator/SKILL.md", "../_shared/workflow-recovery.md", "_shared/workflow-recovery.md"),
    ("_shared/workflow-artifacts.md", "./workflow-recovery.md", "_shared/workflow-recovery.md"),
    ("workflow-coordinator/context-maintenance.md", "../_shared/workflow-recovery.md", "_shared/workflow-recovery.md"),
    ("workflow-coordinator/context-maintenance.md", "../_shared/subagent-dispatch.md", "_shared/subagent-dispatch.md"),
    ("_shared/workflow-recovery.md", "./task-briefs.md", "_shared/task-briefs.md"),
    ("_shared/workflow-artifacts.md", "../workflow-coordinator/context-maintenance.md", "workflow-coordinator/context-maintenance.md"),
]
for caller, link, expected in routes:
    source = root / caller
    if f"`{link}`" not in source.read_text():
        raise SystemExit(f"missing installed route {caller}: {link}")
    actual = (source.parent / link).resolve()
    if actual != (root / expected).resolve() or not actual.is_file():
        raise SystemExit(f"unresolved installed route {caller}: {link}")
    if "{{" in actual.read_text():
        raise SystemExit(f"unsubstituted installed procedure {expected}")
isolated = root.parent / "missing-helper"
shutil.copytree(root, isolated)
missing = isolated / "_shared/workflow-recovery.md"
missing.rename(missing.with_suffix(".unavailable"))
caller = isolated / "_shared/workflow-artifacts.md"
try:
    (caller.parent / "./workflow-recovery.md").read_text()
except FileNotFoundError:
    guard = " ".join(caller.read_text().split()).lower()
    if not re.search(r"missing or inaccessible procedure blocks the affected action; use no checkout or memory fallback", guard):
        raise SystemExit("missing installed helper does not block without fallback")
else:
    raise SystemExit("missing helper fixture still resolves")
if (root / "_shared/workflow-recovery.md").read_bytes() == b"":
    raise SystemExit("original installed procedure is unexpectedly empty")
print("all installed caller-relative routes resolve; isolated missing helper is absent")
PY
  )"; then
    _fail "$name" "$output"
    return
  fi
  _pass "$name"
}

test_supported_installers_deliver_workflow_continuation_policy() {
  local claude_root="$TEST_TMP/claude-policy"
  local opencode_root="$TEST_TMP/opencode-policy"
  local codex_root="$TEST_TMP/codex-policy"
  local codex_agents="$codex_root/AGENTS.md"
  local claude_rule_content
  local opencode_rule_content
  local codex_managed_content
  local harness_root
  local file
  local harness
  local index
  if ! _prepare_claude_install "$claude_root"; then
    _fail "$1" "Claude installer helper failed"
    return
  fi
  if ! _prepare_opencode_install "$opencode_root"; then
    _fail "$1" "OpenCode installer helper failed"
    return
  fi
  if ! _prepare_codex_install "$codex_root"; then
    _fail "$1" "Codex installer helper failed"
    return
  fi
  local harness_roots=("$claude_root" "$opencode_root" "$codex_root")
  local installer_file_assertions=(
    brainstorming-standard/SKILL.md
    brainstorming-guided/SKILL.md
    brainstorming-committee/SKILL.md
    brainstorming-skip/SKILL.md
    design-review/SKILL.md
    debugging/SKILL.md
    dispatching-parallel-agents/SKILL.md
  )
  local harness_names=(Claude OpenCode Codex)
  for index in "${!harness_roots[@]}"; do
    harness_root="${harness_roots[$index]}"
    harness="${harness_names[$index]}"
    for file in "${installer_file_assertions[@]}"; do
      if [[ ! -f "$harness_root/skills/$file" ]]; then
        _fail "$1" "$harness installer did not copy $file"
        return
      fi
      if grep -q '{{' "$harness_root/skills/$file"; then
        _fail "$1" "$harness installer left a placeholder in $file"
        return
      fi
    done
  done
  codex_managed_content="$(awk '/^<!-- elelem:codex:start -->$/ {inside=1; next} /^<!-- elelem:codex:end -->$/ {inside=0} inside' "$codex_agents" | tr '\n' ' ')"
  if ! grep -Fq '<!-- elelem:codex:start -->' "$codex_agents" || ! grep -Fq 'user-owned content' "$codex_agents" || ! grep -Eiq 'coordinator validates each phase or task handoff' <<< "$codex_managed_content" || ! grep -Eiq 'continue.{0,30}eligible work' <<< "$codex_managed_content" || ! grep -Eiq 'pause affected work.{0,30}dependants' <<< "$codex_managed_content" || grep -q '{{' "$codex_agents"; then
    _fail "$1" "Codex managed AGENTS content lacks the substituted workflow continuation rule"
    return
  fi
  _pass "$1"
}

_delivered_policy_content() {
  local root="$1" harness="$2" relative="$3"
  if [[ "$relative" == rules/* && "$harness" == codex ]]; then
    awk '/^<!-- elelem:codex:start -->$/ {inside=1; next} /^<!-- elelem:codex:end -->$/ {inside=0} inside' "$root/AGENTS.md"
  elif [[ "$relative" == rules/* ]]; then
    cat "$root/rules/${relative##*/}"
  else
    cat "$root/$relative"
  fi
}

test_installer_delivers_context_boundary_policy() {
  local name="$1" harness="$2" root="$TEST_TMP/$2-context-policy"
  local requirement case_name relative pattern content
  if ! "_prepare_${harness}_install" "$root"; then
    _fail "$name" "$harness installer helper failed"
    return
  fi
  for requirement in "${context_policy_cases[@]}"; do
    IFS='|' read -r case_name relative pattern <<< "$requirement"
    if ! content="$(_delivered_policy_content "$root" "$harness" "$relative")" || grep -Fq '{{' <<< "$content"; then
      _fail "$name" "missing or unsubstituted delivered policy: $relative"
      return
    fi
    content="$(tr '\n' ' ' <<< "$content" | tr -s '[:space:]' ' ')"
    if ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "$name" "missing delivered boundary requirement: $case_name in $relative"
      return
    fi
  done
  _pass "$name"
}


test_installer_delivers_sample_context_boundary_policy() {
  local name="$1" harness="$2" root requirement case_name relative pattern content
  root="$TEST_TMP/$harness-policy"
  for requirement in "${context_policy_cases[@]}"; do
    IFS='|' read -r case_name relative pattern <<< "$requirement"
    case "$case_name" in
      blueprint_preparation_handoff|reduction_blocks_on_unrecoverable_drafts|reduction_rejects_unapproved_design_persistence|verification_validity_is_input_based|verification_reuse_survives_session_resume|final_gate_reuses_matching_evidence) ;;
      *) continue ;;
    esac
    if ! content="$(_delivered_policy_content "$root" "$harness" "$relative" | tr '\n' ' ' | tr -s '[:space:]' ' ')" || ! grep -Eiq "$pattern" <<< "$content"; then
      _fail "$name" "installed $relative lacks $case_name"
      return
    fi
  done
  _pass "$name"
}

run_case() {
  local name="$1"
  local function_name="${2:-test_$name}"
  if (( $# > 1 )); then shift 2; else shift; fi
  local function_status=0
  case_result_count=0
  case_result_status=""
  case_result_detail=""
  if ! declare -F "$function_name" > /dev/null; then
    case_result_count=1
    case_result_status="FAIL"
    case_result_detail="test function is missing: $function_name"
  elif "$function_name" "$name" "$@"; then
    function_status=0
  else
    function_status=$?
  fi
  if (( case_result_count != 1 )); then
    printf '[FAIL] %s: expected one case result, got %d (function exit %d)\n' "$name" "$case_result_count" "$function_status"
    (( failed++ )) || true
  elif [[ "$case_result_status" != "PASS" ]]; then
    printf '[FAIL] %s: %s\n' "$name" "$case_result_detail"
    (( failed++ )) || true
  elif (( function_status != 0 )); then
    printf '[FAIL] %s: test function exited %d after reporting pass\n' "$name" "$function_status"
    (( failed++ )) || true
  else
    printf '[PASS] %s\n' "$name"
    (( passed++ )) || true
  fi
  return 0
}

test_context_boundary_policy_self_check() {
  local name="$1" relative="$2" pattern="$3" expected_status="$4" fixture_root
  fixture_root="$(mktemp -d "$TEST_TMP/context-boundary.XXXXXX")" || {
    _fail "$name" "could not create context boundary fixture"
    return
  }
  printf 'Boundary\n    policy\tpresent\n' > "$fixture_root/policy.md"
  if ! (
    local REPO_ROOT="$fixture_root" passed=0 failed=0
    run_case "$name" test_context_boundary_policy "$relative" "$pattern" > "$fixture_root/result"
    [[ "$case_result_count" == 1 && "$case_result_status" == "$expected_status" ]] &&
      [[ "$case_result_detail" != "test function is missing:"* ]] &&
      [[ "$(( passed + failed ))" == 1 ]] &&
      [[ "$(wc -l < "$fixture_root/result")" -eq 1 ]] &&
      grep -Fq "[$expected_status] $name" "$fixture_root/result"
  ); then
    _fail "$name" "expected exactly one $expected_status result for $relative with pattern $pattern"
    return
  fi
  _pass "$name"
}

test_names=(
  normal_handoff_defers_maintenance_procedure
  resume_defers_recovery_procedure
  recovery_route_excludes_ordinary_handoff
  confirmed_compaction_rejects_missing_recovery
  nested_export_does_not_borrow_parent_git
  nested_export_exercises_history_free_checkout
  partial_clone_rejects_before_object_access
  unreadable_clone_configuration_blocks_before_object_access
  resolved_root_missing_commit_rejects_before_archive
  archive_missing_objects_cannot_trigger_lazy_fetch
  comparison_rejects_unresolved_root_before_object_probe
  deferred_maintenance_remains_separate_from_noop
  missing_on_demand_procedure_blocks_dependent_action
  stale_approval_remains_an_ordinary_gate
  scenario_source_trace
  comparison_rejects_missing_baseline
  coordinator_validates_returns_before_advancing
  coordinator_preserves_approval_gates
  coordinator_pauses_for_legitimate_constraints
  nested_results_return_to_their_owning_phase
  parallel_checks_require_stable_inputs
  parallel_checks_respect_dependency_barriers
  research_returns_questions_to_coordinator
  planning_router_returns_selected_mode_result_to_coordinator
  coordinator_never_invokes_itself_recursively
  standard_planning_returns_proposal_without_advancing_phase
  guided_planning_returns_proposal_without_advancing_phase
  committee_results_return_through_planning_owner
  lightweight_planning_returns_proposal_to_coordinator
  design_review_result_returns_before_approval_phase
  ticket_context_returns_to_coordinator_without_claiming_phase_completion
  debugging_investigators_return_to_debugging_owner
  wave_readiness_result_returns_to_wave_planning_owner
  handoff_preserves_exact_skip_provenance
  resume_reuses_valid_phase_evidence
  blocker_containment_consumers_reference_canonical_policy
  supported_installers_deliver_workflow_continuation_policy
)

for name in "${test_names[@]}"; do
  run_case "$name"
done

conditional_cases=(
  'maintenance_blocks_unrecoverable_drafts|skills/workflow-coordinator/SKILL.md|./context-maintenance.md|skills/workflow-coordinator/context-maintenance.md|Missing recoverable decisions, draft proposals or evidence blocks destructive reduction'
  'maintenance_rejects_unauthorised_writes|skills/workflow-coordinator/SKILL.md|./context-maintenance.md|skills/workflow-coordinator/context-maintenance.md|Plan-mode.{0,120}authorised staging.{0,160}Do not trigger reduction requiring unauthorised recovery writes'
  'maintenance_awaits_native_completion|skills/workflow-coordinator/SKILL.md|./context-maintenance.md|skills/workflow-coordinator/context-maintenance.md|Request acceptance is not completion.{0,160}(pending|Await).{0,120}(completion|signal)'
  'maintenance_routes_every_manual_completion_to_recovery|skills/workflow-coordinator/SKILL.md|./context-maintenance.md|skills/workflow-coordinator/context-maintenance.md|For manual action or explicit unreduced continuation.{0,100}READ_FILE_TOOL.{0,100}workflow-recovery.md'
  'maintenance_blocks_pending_native_operation|skills/workflow-coordinator/SKILL.md|./context-maintenance.md|skills/workflow-coordinator/context-maintenance.md|accepted native operation is pending.{0,80}do not advance the dependent transition'
  'maintenance_reads_capability_reuse_rule_when_needed|skills/workflow-coordinator/SKILL.md|./context-maintenance.md|skills/workflow-coordinator/context-maintenance.md|reuse capability checks.{0,120}READ_FILE_TOOL.{0,100}\.\./_shared/subagent-dispatch.md'
  'recovery_validates_confirmed_compaction|skills/workflow-coordinator/context-maintenance.md|../_shared/workflow-recovery.md|skills/_shared/workflow-recovery.md|confirmed.{0,160}(ownership|revision).{0,160}approval'
  'recovery_requires_unreduced_permission|skills/workflow-coordinator/context-maintenance.md|../_shared/workflow-recovery.md|skills/_shared/workflow-recovery.md|unverified.{0,160}explicit authorisation.{0,100}unreduced continuation'
  'recovery_validates_explicit_unreduced_state|skills/workflow-coordinator/context-maintenance.md|../_shared/workflow-recovery.md|skills/_shared/workflow-recovery.md|Before unreduced continuation, validate ownership.{0,80}revision.{0,80}approval.{0,80}baseline.{0,80}checkpoints.{0,80}evidence'
  'recovery_never_retries_uncertain_actions|skills/workflow-coordinator/SKILL.md|../_shared/workflow-recovery.md|skills/_shared/workflow-recovery.md|outcome is unknown.{0,160}(pause|uncertainty).{0,100}(duplicate|retry)'
  'recovery_separates_unaccepted_changes|skills/_shared/workflow-artifacts.md|./workflow-recovery.md|skills/_shared/workflow-recovery.md|running or returned but not yet accepted.{0,180}not automatically accepted'
  'recovery_requires_selection_consent|skills/_shared/workflow-artifacts.md|./workflow-recovery.md|skills/_shared/workflow-recovery.md|consent.{0,100}fresh route checks.{0,100}legacy pin is not evidence of consent'
  'recovery_reads_selection_record_relative_to_owner|skills/_shared/workflow-artifacts.md|./workflow-recovery.md|skills/_shared/workflow-recovery.md|selection resume.{0,100}READ_FILE_TOOL.{0,100}\./task-briefs.md'
  'recovery_rejects_unsafe_attribution|skills/_shared/workflow-artifacts.md|./workflow-recovery.md|skills/_shared/workflow-recovery.md|cannot safely be attributed.{0,160}stop and ask'
)
for requirement in "${conditional_cases[@]}"; do
  IFS='|' read -r name caller link owner pattern <<< "$requirement"
  if [[ ! -r "$REPO_ROOT/$caller" ]]; then
    run_case "$name" test_context_boundary_policy "$caller" "$link"
  else
    run_case "$name" test_conditional_procedure_contract "$caller" "$link" "$owner" "$pattern"
  fi
done

run_case artefact_missing_procedure_blocks_without_fallback test_context_boundary_policy \
  skills/_shared/workflow-artifacts.md 'missing or inaccessible.{0,60}(procedure|helper).{0,60}blocks? the affected action.{0,80}no.{0,30}fallback'

for harness in claude opencode codex; do
  run_case "${harness}_installed_conditional_procedures_resolve_from_callers" test_installed_conditional_procedures_resolve_from_callers "$harness"
done

for requirement in "${context_policy_cases[@]}"; do
  IFS='|' read -r name relative pattern <<< "$requirement"
  run_case "$name" test_context_boundary_policy "$relative" "$pattern"
done

run_case context_boundary_helper_accepts_matching_content test_context_boundary_policy_self_check policy.md 'boundary policy present' PASS
run_case context_boundary_helper_rejects_missing_content test_context_boundary_policy_self_check policy.md 'absent policy' FAIL
run_case context_boundary_helper_rejects_missing_file test_context_boundary_policy_self_check absent.md 'boundary policy present' FAIL

run_case claude_installer_delivers_context_boundary_policy test_installer_delivers_context_boundary_policy claude

for requirement in "${continuation_guard_mutation_cases[@]}"; do
  IFS='|' read -r name relative pattern removed <<< "$requirement"
  run_case "$name" test_blueprint_contract_rejects_missing_guard "$relative" "$pattern" "$removed"
done

for requirement in "${blueprint_mutation_cases[@]}"; do
  IFS='|' read -r name relative pattern removed <<< "$requirement"
  run_case "$name" test_blueprint_contract_rejects_missing_guard "$relative" "$pattern" "$removed"
done

for harness in claude opencode codex; do
  run_case "${harness}_installer_delivers_context_boundary_policy" test_installer_delivers_context_boundary_policy "$harness"
  run_case "${harness}_installer_delivers_sample_context_boundary_policy" test_installer_delivers_sample_context_boundary_policy "$harness"
done

printf 'Cases: %d, Passed: %d, Failed: %d\n' "$(( passed + failed ))" "$passed" "$failed"
(( failed == 0 ))
