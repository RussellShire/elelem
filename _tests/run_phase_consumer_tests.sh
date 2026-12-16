#!/usr/bin/env bash
set -euo pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project_root="${ELELEM_TEST_ROOT:-$(cd "$script_directory/.." && pwd)}"

python3 - "$project_root" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
paths = {
    "briefs": "skills/_shared/task-briefs.md",
    "tickets": "skills/_shared/tickets.md",
    "phase_evidence": "skills/_shared/phase-evidence.md",
    "worker_contract": "skills/_shared/worker-contract.md",
    "research": "skills/research/SKILL.md",
    "coordinator": "skills/workflow-coordinator/SKILL.md",
    "router": "skills/brainstorming/SKILL.md",
    "standard": "skills/brainstorming-standard/SKILL.md",
    "guided": "skills/brainstorming-guided/SKILL.md",
    "skip": "skills/brainstorming-skip/SKILL.md",
    "committee": "skills/brainstorming-committee/SKILL.md",
    "committee_prompt": "skills/brainstorming-committee/committee-member-prompt.md",
    "design_review": "skills/design-review/SKILL.md",
    "design_prompt": "skills/design-review/design-reviewer-prompt.md",
    "create": "skills/create-tickets/SKILL.md",
    "work": "skills/work-on-ticket/SKILL.md",
    "detect": "skills/detect-ticketing-system/SKILL.md",
    "project_discovery": "skills/_shared/project-context-discovery.md",
    "confluence": "skills/_shared/confluence-discovery.md",
    "wave": "skills/wave-planning/SKILL.md",
    "readiness": "skills/_shared/wave-readiness.md",
    "executor": "skills/subagent-driven-development/SKILL.md",
    "implementer": "skills/subagent-driven-development/implementer-prompt.md",
}
texts = {}
for name, relative in paths.items():
    path = root / relative
    if not path.is_file():
        raise SystemExit(f"Required contract is missing: {relative}")
    texts[name] = path.read_text(encoding="utf-8")

for name, relative in (
    ("ticket_creation", "skills/_shared/ticket-creation.md"),
    ("ticket_recovery", "skills/_shared/ticket-recovery.md"),
    ("implementation_planning", "skills/implementation-planning/SKILL.md"),
    ("blueprint_prompt", "skills/implementation-planning/blueprint-reviewer-prompt.md"),
):
    path = root / relative
    texts[name] = path.read_text(encoding="utf-8") if path.is_file() else ""

passed = 0
failed = 0


def check(name: str, condition: bool) -> None:
    global passed, failed
    if condition:
        print(f"[PASS] {name}")
        passed += 1
    else:
        print(f"[FAIL] {name}")
        failed += 1


def section(text: str, start: str, end: str) -> str:
    try:
        return text.split(start, 1)[1].split(end, 1)[0]
    except IndexError:
        return ""


def has_all(text: str, clauses: tuple[str, ...]) -> bool:
    normalised_text = " ".join(text.split())
    return all(" ".join(clause.split()) in normalised_text for clause in clauses)


def has_required_load(text: str, reference: str) -> bool:
    reference_pattern = re.escape(reference)
    pattern = r"\b(read|load)(?: and apply)?\s+`" + reference_pattern + r"`"
    return bool(re.search(pattern, text, re.IGNORECASE))


def proposal_owner_contract(owner: str) -> bool:
    proposal = section(owner, "## Proposed design proposal\n", "## Required task brief\n")
    fields = (
        "- Goal", "- Requirements", "- Exclusions", "- Architecture", "- Components",
        "- Interfaces", "- Data flow", "- Error handling and failure behaviour",
        "- Tests and verification", "- Assumptions and supporting evidence references",
        "- Unresolved decisions or questions",
    )
    return owner.count("## Proposed design proposal") == 1 and has_all(proposal, fields)


def proposal_consumers_load_schema(texts_to_check: dict[str, str]) -> bool:
    consumers = ("standard", "guided", "skip", "committee", "design_review", "design_prompt")
    return all(has_required_load(texts_to_check[name], "../_shared/task-briefs.md") for name in consumers)


def proposal_delivery_contract(prompt: str) -> bool:
    delivery = ("paste its Proposed design proposal section verbatim into the packet", "source path and content identity")
    return has_required_load(prompt, "../_shared/task-briefs.md") and has_all(prompt, delivery)


def proposal_contract(texts_to_check: dict[str, str]) -> bool:
    owner = texts_to_check["briefs"]
    proposal = section(owner, "## Proposed design proposal\n", "## Required task brief\n")
    consumers = ("standard", "guided", "skip", "committee", "design_review", "design_prompt")
    return (
        proposal_owner_contract(owner)
        and has_all(proposal, ("not an approved plan", "explicit final user approval"))
        and proposal_consumers_load_schema(texts_to_check)
        and all("## Proposed design proposal" not in texts_to_check[name] for name in consumers)
    )


def committee_mapping_contract(prompt: str) -> bool:
    mapping = section(prompt, "## Subagent Type Selection\n", "## The Three Perspectives\n")
    role_types = (
        "Pragmatist", "Architect", "Advocate", "`architect-reviewer`", "`qa-expert`",
        "`typescript-pro`", "`python-pro`", "`golang-pro`", "`rust-engineer`",
        "`react-specialist`", "`laravel-specialist`", "`java-architect`",
        "`csharp-developer`", "`rails-expert`",
    )
    return bool(mapping) and has_all(mapping, role_types) and "currently exposed type options" not in prompt


def committee_dispatch_contract(dispatcher: str) -> bool:
    fallback = (
        "When a specialised type is unavailable", "currently exposed type options",
        "broad general-purpose capability", "If no suitable available type exists, return a blocker",
    )
    mapping_reference = ("sole role and type", "all three members concurrently in one message", "Use the types in its canonical role mapping")
    return (
        has_all(dispatcher, fallback + mapping_reference)
        and all(type_name not in dispatcher for type_name in ("typescript-pro", "python-pro", "golang-pro", "architect-reviewer", "qa-expert"))
        and "at most one tiebreaking round" in dispatcher
        and "Concerns flagged by two or more members" in dispatcher
    )


def committee_delivery_contract(prompt: str, worker_contract: str) -> bool:
    placeholder = "[PASTE ALL WORKERS AND READ-ONLY WORKERS SECTIONS VERBATIM WITH SOURCE PATH AND IDENTITY]"
    return (
        "Before dispatch, load `../_shared/worker-contract.md`" in prompt
        and "source path and identity" in prompt
        and prompt.count(placeholder) == 4
        and has_all(worker_contract, ("## All workers", "## Read-only workers", "NEEDS_CONTEXT", "BLOCKED"))
    )


def committee_contract(texts_to_check: dict[str, str]) -> bool:
    prompt = texts_to_check["committee_prompt"]
    return (
        committee_mapping_contract(prompt)
        and committee_dispatch_contract(texts_to_check["committee"])
        and committee_delivery_contract(prompt, texts_to_check["worker_contract"])
    )


def ticket_creation_owner_contract(owner: str) -> bool:
    creation = section(owner, "## Creation and Decomposition\n", "## Ticket Sizing\n")
    required = (
        "at least 2 coherent named themes", "At least 2 themes each decompose into at least 2 Tasks",
        "total Task count is at least 4", "A single-theme Epic always stays flat",
        "single-Story Epic is forbidden", "more than 6 Tasks", "one-sentence grouping rationale",
        "complete approved design", "approval and revision",
    )
    return has_all(creation, required)


def ticket_recovery_owner_contract(owner: str, creation: str) -> bool:
    recovery = owner
    sizing = section(creation, "## Ticket Sizing\n", "## Validation\n")
    validation = section(creation, "## Validation\n", "## Ordering\n")
    recovery_rules = (
        "Maximum walk depth**: 2 hops", "Cycle guard", "Ambiguity guard",
        "explicit Epic tier marker always wins", "parent reference cannot be resolved",
        "manual fallback", "MUST NOT** read or use any `## Design` heading found in a Story body",
        "### Parent references by system", "GitHub Issues", "Jira", "Linear", "GitLab", "Markdown fallback",
    )
    parent_rules = (
        "use the native parent field first", "`Part of #N` and `Epic: #N` references",
        "native `parent` or `epic` field", "Linear**: use the native `parent` field",
        "native group Epic associations", "nearest preceding `### Story:` heading",
    )
    sizing_rules = ("between 2 and 6 child Tasks", "three to five bullet points", "single focused session")
    return has_all(recovery, recovery_rules + parent_rules) and has_all(sizing, sizing_rules) and "single-Story epic" in validation


def ticket_ordering_contract(owner: str, create: str) -> bool:
    ordering = owner.split("## Ordering\n", 1)[-1]
    grouped_order = "When Stories are present, order Stories first by dependency, then Tasks within each Story by dependency."
    return (
        has_all(ordering, ("foundations and dependencies first", "features next", "integration after dependencies", "polish last", grouped_order))
        and "Present the order using `../_shared/ticket-creation.md`" in create
        and grouped_order not in create
    )


def linear_degradation_contract(owner: str, creation_owner: str, recovery_owner: str, create: str, work: str) -> bool:
    markers = owner.split("## Tier Markers\n", 1)[-1]
    recovery = section(recovery_owner, "### Degraded Linear Recovery\n", "### Termination rule\n")
    marker_rules = ("degraded two-tier Linear", "`story:<slug>`", "lowercase, hyphenated ASCII", "derived from the Story theme statement")
    recovery_rules = ("Only after Linear rejects the nested Epic-Story-Task shape", "following its parent to the Epic in one hop", "Extract the Epic's `## Design`", "`story:<slug>` label to find the corresponding `### Story:")
    create_rules = ("Attempt the two-level nest first", "Linear's API rejects the nested shape", "degraded two-tier representation", "MUST** document this degradation in the Step 9 report")
    return (
        has_all(markers, marker_rules)
        and has_all(recovery, recovery_rules)
        and has_all(creation_owner, ("Linear rejects the nested Epic-Story-Task shape", "attach Tasks directly to the Epic", "`story:<slug>`"))
        and has_all(create, create_rules)
        and "`parent` and labels fields required by the shared resolver" in work
        and "lowercase, hyphenated ASCII" not in create + work
        and "`story:<slug>` label to find the corresponding" not in create + work
        and "Finding the Parent" not in work
    )


def ticket_consumers_contract(create: str, work: str) -> bool:
    create_rules = ("issue_write", "sub_issue_write", "createJiraIssue", "glab issue create", "Markdown Fallback")
    work_rules = ("issue_read", "getJiraIssue", "glab issue view", "scope confirmation", "Looks good, proceed")
    return (
        "read `../_shared/tickets.md`" in create
        and "read `../_shared/tickets.md`" in work
        and all(token not in create for token in ("D2 rule", "single-theme Epic", "total Task count is at least 4", "A single-Story epic", "between 2 and 6 child Tasks"))
        and all(token not in work for token in (
            "at most 2 hops", "legacy fallback only when", "Ambiguity guard", "scan the body for `Part of #N`",
            "If a parent reference exists but cannot be fetched", "use the native parent field first",
            "native `parent` or `epic` field", "nearest preceding `### Story:` heading",
        ))
        and has_all(create, create_rules + (
            "user has explicitly requested ticket creation", "approved plan revision", "not an automatic side effect",
            "Apply Detection Result Handling", "Stop further creation immediately",
            "MUST NOT** roll back successfully created tickets",
        ))
        and has_all(work, work_rules + (
            "user has referenced a specific ticket", "Adjust scope", "Need more context",
            "Return the recovered ticket context to the active coordinator", "does not satisfy upstream phases",
            "Markdown fallback rules in `../_shared/ticket-recovery.md`",
        ))
    )


def ticket_contract(texts_to_check: dict[str, str]) -> bool:
    owner = texts_to_check["tickets"]
    creation = texts_to_check["ticket_creation"]
    recovery = texts_to_check["ticket_recovery"]
    create = texts_to_check["create"]
    work = texts_to_check["work"]
    owner_sections = (
        has_all(owner, ("## Hierarchy Model", "## Tier Markers", "## Single Source of Truth", "## Validation"))
        and "decomposition rule in `create-tickets/SKILL.md`" not in owner
        and "ticket-creation.md" not in owner and "ticket-recovery.md" not in owner
        and "## Creation and Decomposition" not in owner and "## Recovery Before Implementation" not in owner
        and has_all(owner, ("Epic body **MUST** also preserve the approved plan revision and approval reference", "MUST NOT** carry a `## Design` heading"))
    )
    return (
        owner_sections
        and ticket_creation_owner_contract(creation)
        and ticket_recovery_owner_contract(recovery, creation)
        and ticket_ordering_contract(creation, create)
        and linear_degradation_contract(owner, creation, recovery, create, work)
        and ticket_consumers_contract(create, work)
    )


def installed_ticket_contract(texts_to_check: dict[str, str]) -> bool:
    consumers = (("create", "ticket-creation.md", "ticket-recovery.md"), ("work", "ticket-recovery.md", "ticket-creation.md"))
    return not any(
        filename in texts_to_check["detect"]
        for filename in ("tickets.md", "ticket-creation.md", "ticket-recovery.md")
    ) and all(
        has_required_load(
            section(texts_to_check[name], "## Load the Ticketing Rules First\n", "\n\n"),
            "../_shared/tickets.md",
        )
        and has_required_load(
            section(texts_to_check[name], "## Load the Ticketing Rules First\n", "\n\n"),
            "../_shared/" + operation,
        )
        and opposite not in texts_to_check[name]
        and has_all(
            section(texts_to_check[name], "## Load the Ticketing Rules First\n", "\n\n"),
            ("actually loaded skill", "{{READ_FILE_TOOL}}", "missing or inaccessible", "block", "do not use a checkout, history or link-only fallback"),
        )
        for name, operation, opposite in consumers
    )


def ticket_phase_evidence_contract(work: str) -> bool:
    loading = work.split("Apply `../_shared/phase-evidence.md`", 1)[0]
    return (
        has_required_load(loading, "../_shared/phase-evidence.md")
        and has_all(loading, (
            "relative to the directory of the actually loaded skill",
            "{{READ_FILE_TOOL}}",
            "If it is missing or inaccessible, block recovery",
            "do not use a checkout, history or link-only fallback",
        ))
    )


def ticket_unresolved_parent_question_contract(work: str) -> bool:
    recovery = section(work, "3. **Run `resolve_epic_context`.**", "4. **Extract and qualify the design.**")
    return has_all(recovery, (
        "required parent cannot be resolved",
        "{{ASK_USER_QUESTION_TOOL}}",
        "ask the user to resolve the specific reference",
        "stop without partial context",
    ))


def pickup_story_shape_contract(owner: str, work: str) -> bool:
    validation = owner.split("## Validation\n", 1)[-1]
    return (
        has_required_load(work, "../_shared/tickets.md")
        and has_all(validation, (
            "A Story containing fewer than 2 or more than 6 child Tasks",
            "A single-Story Epic", "surfaced by `work-on-ticket`",
            "when observed", "do not perform additional lookups",
        ))
    )


def pickup_field_owner_contract(work: str) -> bool:
    fetch = section(work, "## Per-System Fetch\n", "### GitHub Issues\n")
    return has_all(fetch, (
        "marker rules in `../_shared/tickets.md`",
        "recovery rules in `../_shared/ticket-recovery.md`",
    ))


def ticket_detection_contract(detect: str) -> bool:
    resolution = section(detect, "## Result contract\n", "## Worked Example\n")
    required = (
        "`confirmed`", "`candidate`", "`ambiguous`", "`unsupported`", "`none`",
        "status", "system", "matches", "mechanism", "evidence",
        "confidence", "support", "MCP > remote > CLI",
        "single supported MCP system", "policy-confirmed",
        "not proof of authentication or project access",
        "supported matching remote", "CLI-only", "candidate",
        "Multiple unresolved matches", "Azure DevOps", "Bitbucket",
        "detected but unsupported",
    )
    matrix = section(resolution, "| Evidence scenario |", "\n\nFor multiple matches")
    cases = (
        ("one supported MCP", "confirmed"),
        ("multiple MCP matches and a matching remote", "ambiguous"),
        ("one supported matching remote", "confirmed"),
        ("one CLI-only match", "candidate"),
        ("unsupported remote and supported CLI", "unsupported"),
        ("no match", "none"),
    )
    return has_all(resolution, required) and all(
        f"| {scenario} | {status} |" in matrix for scenario, status in cases
    )


def ticket_creation_result_contract(create: str) -> bool:
    resolution = section(create, "## Detection Result Handling\n", "## Procedure\n")
    return has_all(resolution, (
        "supported target", "confirm that target with the user before any writes",
        "candidate", "ambiguous", "ask the user to select",
        "unsupported", "do not call that backend", "supported alternative",
        "the user's authorisation to use the existing Markdown fallback",
        "none", "Markdown fallback", "Preserve an explicit selection", "do not detect again",
    ))


def ticket_pickup_result_contract(work: str) -> bool:
    resolution = section(work, "## Detection Result Handling\n", "## Procedure\n")
    return has_all(resolution, (
        "supported target", "fetching may proceed",
        "candidate", "ambiguous", "ask the user to select and confirm a supported target before fetching",
        "unsupported", "do not call that backend", "supported alternative",
        "the user's authorisation to use the existing pasted-ticket or Markdown recovery path",
        "none", "paste the ticket content", "Preserve an explicit selection", "do not detect again",
    ))


def github_hierarchy_contract(create: str, creation: str, recovery: str) -> bool:
    github = section(create, "### GitHub Issues\n", "### Jira\n")
    hierarchy = creation + recovery
    parent_references = section(recovery, "### Parent references by system\n", "Parent lookup failures")
    return has_all(github, (
        "matching textual parent references in Story and Task bodies when creating them",
        "Epic -> Story -> Task", "If Task-to-Story is explicitly rejected",
        "keep the successful Epic-to-Story relationship",
        "give the Task no native parent", "Part of #<story>, Epic: #<epic>",
        "Never give a Story-grouped Task a native Epic parent",
        "If Epic-to-Story is explicitly rejected", "no native parent relationships",
        "textual parent references throughout", "For a flat Epic and Tasks",
        "Part of #<epic>", "labels remain mandatory",
        "outcome is uncertain", "stop further ticket creation and relationship writes",
        "Do not retry", "reparent", "delete successful links",
    )) and has_all(hierarchy, (
        "Story theme", "complete Epic `## Design`",
        "attempt each Epic-to-Task relationship at most once",
        "If a flat Epic-to-Task relationship is explicitly rejected, give that Task no native parent",
        "When a native relationship succeeds, its immediate parent must match the body's `Part of #...` reference",
        "Epic: #N` in the Task body records the ancestor and does not replace the Story parent",
    )) and has_all(parent_references, (
        "use the native parent field first", "Part of #N", "Epic: #N",
    ))


def epic_body_limit_contract(owner: str, create: str) -> bool:
    limits = section(owner, "## Epic Body Limits\n", "## Creation and Decomposition\n")
    failure = section(create, "8. **Back-fill the epic body.**", "9. **Report to the user.**")
    github = section(create, "### GitHub Issues\n", "### Jira\n")
    return has_all(limits, (
        "complete rendered Epic body", "body limit is known", "before creating the Epic",
        "stop before creating", "ask the user for an authorised alternative",
        "additional headings", "truncation", "splitting the design",
        "external-only design reference",
        "Do not evade a limit with additional headings, truncation, splitting the design, or an external-only design reference.",
        "limit is discovered through rejection", "Do not create children under a missing or incomplete Epic",
        "back-fill", "attempted at most once", "update is rejected or its outcome is uncertain",
        "preserve created tickets", "report the exact failed operation and current partial state",
        "If it exceeds the limit, preserve the created tickets, do not attempt the update",
        "Do not create children under a missing or incomplete Epic.",
    )) and has_all(failure, (
        "complete updated Epic body", "known body limit", "do not repeat that body write",
        "preserve the created tickets", "report the exact failed operation",
    )) and has_all(github, ("complete rendered Epic body", "known body limit", "Before creating the Epic"))


def work_question_is_portable_and_single_choice(work: str) -> bool:
    example = section(work, "7. **Get explicit scope confirmation.**", "If the user selects \"Adjust scope\"")
    return has_all(example, (
        "schematic example", "Adapt its fields to the actual exposed question-tool interface",
        "{{ASK_USER_QUESTION_TOOL}}", "multiSelect: false",
        "Plain-text confirmation is not sufficient",
    ))


def repository_discovery_contract(project: str) -> bool:
    activation = (
        "Run repository discovery first.", "If Atlassian MCP is unavailable, do not load the optional helper",
        "check `.opencode/project-context.json`",
        "resolve `./confluence-discovery.md` relative to the directory of the actually loaded `project-context-discovery.md`",
        "Read that sibling helper before using its schema or procedure.",
    )
    return "## Optional Confluence Activation" in project and has_all(project, activation)


def discovery_contract(texts_to_check: dict[str, str]) -> bool:
    research = texts_to_check["research"]
    committee = texts_to_check["committee"]
    return (
        has_required_load(research, "../_shared/project-context-discovery.md")
        and has_all(research, ("actually loaded", "Research skill"))
        and has_required_load(committee, "../_shared/project-context-discovery.md")
        and has_all(committee, ("actually loaded", "Committee skill", "bounded consequential gap"))
        and installed_ticket_contract(texts_to_check)
        and repository_discovery_contract(texts_to_check["project_discovery"])
        and "## Optional Confluence Branch" in texts_to_check["confluence"]
    )


def phase_behaviour_contract(texts_to_check: dict[str, str]) -> bool:
    return (
        has_all(texts_to_check["research"], ("Research is collaborative by default", "Ask the user which uncertainty or option to investigate next", "Return findings, evidence references", "blockers to the active coordinator"))
        and has_all(texts_to_check["router"], ("The user chooses explicitly", "Do not ask as plain text or assume a default", "invoke exactly one selected mode skill"))
        and has_all(texts_to_check["standard"], ("Ask one question per message", "Explore alternatives", "self-contained proposal", "does not approve it"))
        and has_all(texts_to_check["guided"], ("Show your working", "Name the patterns", "Invite questions", "one self-contained proposal"))
        and has_all(texts_to_check["skip"], ("user must explicitly select this method", "If no design exists", "one focused follow-up", "not a phase skip"))
        and has_all(texts_to_check["design_review"], ("holistic review", "Approved", "Issues Found", "SKIPPED", "The coordinator owns user approval"))
        and all("records the result and next action" not in texts_to_check[name] for name in ("research", "router", "standard", "guided", "skip", "committee", "design_review", "work"))
    )


def research_selection_contract(research: str, coordinator: str, phase_evidence: str) -> bool:
    normalised_research = " ".join(research.split())
    normalised_coordinator = " ".join(coordinator.split())
    return (
        has_all(research, ("Research is collaborative by default", "Ask the user which uncertainty or option to investigate next"))
        and "Committee mode is available only" not in normalised_research
        and "Committee mode is an explicit less-conversational choice" not in normalised_coordinator
        and has_all(coordinator, ("Planning committee mode", "explicit less-conversational choice"))
        and has_all(phase_evidence, ("Planning committee selection cannot retrospectively authorise", "autonomous Research"))
    )


def blueprint_schema_contract(owner: str) -> bool:
    schema = section(owner, "## Implementation blueprint schema\n", "## Proposed design proposal\n")
    fields = (
        "approved design revision and approval reference", "immutable baseline",
        "relevant source identities", "stable unit IDs", "requirement-to-unit map",
        "dependency edges", "exact create/modify paths", "verified existing functions or document headings",
        "proposed new paths and symbols", "stable reads", "interfaces and invariants",
        "behavioural failure cases", "ordered per-behaviour test-first steps",
        "commands and expected results labelled planned", "generated, formatter and test outputs",
        "resources", "integration steps", "acceptance criteria", "blockers",
        "No wave IDs or concrete model assignments", "NEEDS_CONTEXT",
    )
    return owner.count("## Implementation blueprint schema") == 1 and has_all(schema, fields)


def blueprint_preparation_contract(skill: str) -> bool:
    loads = ("task-briefs.md", "workflow-artifacts.md", "phase-evidence.md", "subagent-dispatch.md", "worker-contract.md")
    return all(has_required_load(skill, f"../_shared/{name}") for name in loads) and has_all(skill, (
        "name: implementation-planning", "model: openai/gpt-6.1-sol", "reasoning_effort: high",
        "active coordinator", "validated approved design", "relevant source identities",
        "bounded source inspection", "do not repeat Research", "NEEDS_CONTEXT",
        "unresolved consequential decisions", "three reviewer dispatches", "independent high-capability reviewer",
        "Do not write shared state", "do not seek user approval", "do not schedule or implement",
    ))


def blueprint_owner_contract(contracts: dict[str, str]) -> bool:
    consumers = ("implementation_planning", "blueprint_prompt", "wave", "readiness", "executor", "implementer")
    return blueprint_schema_contract(contracts["briefs"]) and all(
        "## Implementation blueprint schema\n" not in contracts[name] for name in consumers
    )


def blueprint_review_delivery_contract(prompt: str) -> bool:
    return has_required_load(prompt, "../_shared/task-briefs.md") and has_required_load(prompt, "../_shared/subagent-dispatch.md") and has_all(prompt, (
        "paste its Implementation blueprint schema section verbatim", "source path and content identity",
        "load `../_shared/worker-contract.md`", "All workers and Read-only workers sections verbatim",
        "full approved design", "full draft blueprint", "relevant source identities", "applicable skips",
        "Approved | Issues Found", "fidelity", "coverage", "test-first", "verified paths",
        "self-contained", "planned versus executed", "not user approval or readiness", "no writes or nested delegation",
    ))


def blueprint_task_link_contract(owner: str) -> bool:
    brief = section(owner, "## Required task brief\n", "## Dispatch constraints\n")
    return has_all(brief, ("matching blueprint revision and unit IDs", "complete applicable instructions", "not links alone"))


check("blueprint preparation loads canonical inputs before independent review", blueprint_preparation_contract(texts["implementation_planning"]))
blueprint_consumer_clauses: dict[str, tuple[str, ...]] = {
    "readiness": (
        "full blueprint", "blueprint revision", "source identities", "unit-to-task map",
        "complete applicable steps", "missing or stale blueprint evidence", "GAPS",
        "instruction gaps return to Implementation Planning", "design Planning",
    ),
    "implementer": (
        "matching blueprint revision and unit IDs", "full applicable exact-file instructions",
        "ordered per-behaviour test-first steps", "not links alone",
    ),
}
for consumer, clauses in blueprint_consumer_clauses.items():
    check(f"{consumer} consumes complete revision-linked blueprint instructions", has_all(texts[consumer], clauses))
check("blueprint reviewer receives complete schema and independent read-only obligations", blueprint_review_delivery_contract(texts["blueprint_prompt"]))
check("task briefs retain blueprint revision with complete instructions", blueprint_task_link_contract(texts["briefs"]))
check("blueprint schema has one canonical owner", blueprint_owner_contract(texts))
check("canonical proposal schema and actual pre-use loading", proposal_contract(texts))
check("committee mapping has one owner and retains fallback and deliberation", committee_contract(texts))
check(
    "ticket entry loads canonical phase evidence before applying it",
    "Apply `../_shared/phase-evidence.md`" in texts["work"]
    and ticket_phase_evidence_contract(texts["work"]),
)
check(
    "unresolved ticket parent asks user to resolve the reference before stopping",
    ticket_unresolved_parent_question_contract(texts["work"]),
)
check("pickup surfaces observed malformed Story shapes without extra lookups", pickup_story_shape_contract(texts["tickets"], texts["work"]))
check("pickup fetch names the marker and recovery policy owners", pickup_field_owner_contract(texts["work"]))
check("ticket detection reports certainty, support and evidence by precedence", ticket_detection_contract(texts["detect"]))
check("ticket creation preserves detection certainty before writes", ticket_creation_result_contract(texts["create"]))
check("ticket pickup preserves detection certainty before fetching", ticket_pickup_result_contract(texts["work"]))
check("ticket policies retain isolated shared and operation ownership", ticket_contract(texts))
check("GitHub relationship degradation preserves the recoverable hierarchy", github_hierarchy_contract(texts["create"], texts["ticket_creation"], texts["ticket_recovery"]))
check("complete Epic body limits stop unsafe creation and back-fill", epic_body_limit_contract(texts["ticket_creation"], texts["create"]))
check("ticket scope question remains portable and single-choice", work_question_is_portable_and_single_choice(texts["work"]))
check("discovery and ticket consumers load installed-source contracts", discovery_contract(texts))
check("Research remains conversational while Planning committee remains distinct", research_selection_contract(texts["research"], texts["coordinator"], texts["phase_evidence"]))

print(f"Cases: {passed + failed}, Passed: {passed}, Failed: {failed}")
if failed:
    raise SystemExit(1)
print("Focused phase and ticket source-contract checks only; no runtime compliance or integration claim.")
PY
