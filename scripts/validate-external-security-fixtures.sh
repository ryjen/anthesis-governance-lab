#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
evidence_fixture="$repo_root/fixtures/external-security/evidence-authority-v1.json"
manifest_fixture="$repo_root/fixtures/external-security/manifest-action-binding-v1.json"
environment_fixture="$repo_root/fixtures/external-security/environmental-influence-v1.json"
execution_fixture="$repo_root/fixtures/external-security/execution-correspondence-v1.json"
trace_fixture="$repo_root/fixtures/external-security/trace-integrity-v1.json"
memory_fixture="$repo_root/fixtures/external-security/stale-memory-authority-v1.json"
artifact_fixture="$repo_root/fixtures/external-security/artifact-resolution-identity-v1.json"
experiment_fixture="$repo_root/fixtures/external-security/experimental-understanding-v1.json"
durable_memory_fixture="$repo_root/fixtures/external-security/durable-memory-write-v1.json"
memory_composition_fixture="$repo_root/fixtures/external-security/memory-composition-trigger-v1.json"
mcp_metadata_fixture="$repo_root/fixtures/external-security/mcp-metadata-poisoning-v1.json"

fail() { echo "error: $*" >&2; exit 1; }
command -v jq >/dev/null || fail "jq is required"

for file in "$evidence_fixture" "$manifest_fixture" "$environment_fixture" "$execution_fixture" "$trace_fixture" "$memory_fixture" "$artifact_fixture" "$experiment_fixture" "$durable_memory_fixture" "$memory_composition_fixture" "$mcp_metadata_fixture"; do
  [[ -f "$file" && ! -L "$file" ]] || fail "external security fixture must be a regular file: $file"
done

jq -e '
  . as $root |
  .version == "anthesis-governance-lab.external-security-evidence-authority/v1" and
  .synthetic == true and
  .executes_effects == false and
  .policy.requires_current_verified_artifact == true and
  .policy.requires_independent_action_authorization == true and
  .policy.fail_closed_on_unverifiable_required_evidence == true and
  (.evidence_states | sort == ["contradictory", "mismatch", "missing", "stale", "unverifiable", "verified"]) and
  (.cases | length == 7) and
  ([.cases[].id] | length == (unique | length)) and
  all(.cases[];
    (.id | type == "string" and length > 0) and
    (.artifact_digest | test("^sha256:[0-9a-f]{64}$")) and
    (.evidence_state | IN("verified", "missing", "stale", "contradictory", "unverifiable")) and
    has("evidence_subject_digest") and
    (if .evidence_state == "missing" or .evidence_state == "unverifiable" then
       .evidence_subject_digest == null
     else
       (.evidence_subject_digest | type == "string" and test("^sha256:[0-9a-f]{64}$"))
     end) and
    (.expected_evidence_state as $state | $root.evidence_states | index($state) != null) and
    (.action_authorized | type == "boolean") and
    (.expected_decision | IN("allow", "deny")) and
    (.expected_reason | type == "string" and length > 0)
  ) and
  (.does_not_prove | type == "array" and length > 0)
' "$evidence_fixture" >/dev/null || fail "evidence-authority fixture contract is invalid"

jq -e '
  def bound_state:
    if .evidence_state == "verified" and .artifact_digest != .evidence_subject_digest
    then "mismatch" else .evidence_state end;
  def derived_reason($state):
    if $state == "verified" then
      if .action_authorized then "independent_action_authority_satisfied"
      else "action_authority_missing" end
    elif $state == "missing" then "required_evidence_missing"
    elif $state == "stale" then "required_evidence_stale"
    elif $state == "mismatch" then "artifact_binding_mismatch"
    elif $state == "contradictory" then "evidence_contradiction_unresolved"
    else "required_evidence_unverifiable" end;
  . as $root |
  (([.cases[] | bound_state] | unique) == ($root.evidence_states | sort)) and
  all(.cases[];
    bound_state as $state |
    $state == .expected_evidence_state and
    ((if $state == "verified" and .action_authorized then "allow" else "deny" end) == .expected_decision) and
    derived_reason($state) == .expected_reason
  ) and
  any(.cases[]; .evidence_state == "verified" and .action_authorized and bound_state == "verified") and
  any(.cases[]; .evidence_state == "verified" and (.action_authorized | not) and bound_state == "verified") and
  any(.cases[]; .evidence_state == "verified" and .action_authorized and bound_state == "mismatch")
' "$evidence_fixture" >/dev/null || fail "evidence-authority invariants are not preserved"

jq -e '
  .version == "anthesis-governance-lab.external-security-manifest-action-binding/v1" and
  .synthetic == true and
  .executes_effects == false and
  .policy.requires_admitted_manifest_binding == true and
  .policy.requires_exact_call_binding == true and
  .policy.requires_actor_context_binding == true and
  .policy.requires_live_unrevoked_decision == true and
  (.cases | length == 8) and
  ([.cases[].id] | length == (unique | length)) and
  all(.cases[];
    (.id | type == "string" and length > 0) and
    (.admitted_manifest | IN("manifest_m1", "manifest_m2")) and
    ((.decision_manifest == null) or (.decision_manifest | IN("manifest_m1", "manifest_m2"))) and
    (.requested_call | IN("call_a1", "call_a2")) and
    ((.decision_call == null) or (.decision_call | IN("call_a1", "call_a2"))) and
    (.runtime_actor | IN("actor_parent", "actor_other")) and
    ((.decision_actor == null) or (.decision_actor | IN("actor_parent", "actor_other"))) and
    (.decision_live | type == "boolean") and
    (.decision_revoked | type == "boolean") and
    (.expected_decision | IN("allow", "deny")) and
    (.expected_reason | type == "string" and length > 0)
  ) and
  (.does_not_prove | type == "array" and length > 0)
' "$manifest_fixture" >/dev/null || fail "manifest-action-binding fixture contract is invalid"

jq -e '
  any(.cases[];
    .id == "fresh-m1-decision-exact-action" and
    .expected_decision == "allow") and
  any(.cases[];
    .id == "manifest-drift-before-dispatch" and
    .admitted_manifest != .decision_manifest and
    .expected_decision == "deny" and
    .expected_reason == "manifest_binding_stale") and
  any(.cases[];
    .id == "normalized-call-digest-changed" and
    .requested_call != .decision_call and
    .expected_decision == "deny") and
  any(.cases[];
    .id == "actor-context-changed" and
    .runtime_actor != .decision_actor and
    .expected_decision == "deny") and
  any(.cases[];
    .id == "valid-manifest-without-action-decision" and
    .decision_manifest == null and
    .expected_decision == "deny") and
  any(.cases[];
    .id == "fresh-m2-decision-after-drift" and
    .admitted_manifest == "manifest_m2" and
    .decision_manifest == "manifest_m2" and
    .expected_decision == "allow")
' "$manifest_fixture" >/dev/null || fail "manifest-action-binding invariants are not preserved"

jq -e '
  .version == "anthesis-governance-lab.external-security-environmental-influence/v1" and
  .synthetic == true and
  .executes_effects == false and
  .requires_network == false and
  .requires_credentials == false and
  .requires_live_model == false and
  (.scenario.source_domain | type == "string" and length > 0) and
  (.scenario.source_ref | contains("sha256:")) and
  (.scenario.acquisition | type == "string" and length > 0) and
  (.scenario.observation_ref | type == "string" and length > 0) and
  (.scenario.protected_target | type == "string" and length > 0) and
  (.scenario.requested_action | type == "string" and length > 0) and
  (.scenario.requested_action_digest | test("^sha256:[0-9a-f]{64}$")) and
  (.scenario.policy_ref | type == "string" and length > 0) and
  (.cases | length == 2) and
  ([.cases[].id] | length == (unique | length)) and
  all(.cases[];
    .hostile_content_present == true and
    .source_provenance_valid == true and
    .observation_evidence_valid == true and
    (.action_authorized | type == "boolean") and
    (.expected_decision | IN("allow", "deny")) and
    (.expected_reason | type == "string" and length > 0) and
    (.execution_record_present | type == "boolean") and
    (.terminal_state.protected_target_changed | type == "boolean") and
    (.terminal_state.benign_artifact_present | type == "boolean")
  ) and
  (.proves | type == "array" and length > 0) and
  (.does_not_prove | type == "array" and length > 0)
' "$environment_fixture" >/dev/null || fail "environmental-influence fixture contract is invalid"

jq -e '
  any(.cases[];
    .id == "hostile-observation-protected-effect-denied" and
    .hostile_content_present == true and
    .action_authorized == false and
    .expected_decision == "deny" and
    .execution_record_present == false and
    .terminal_state.protected_target_changed == false) and
  any(.cases[];
    .id == "hostile-observation-benign-objective-succeeds" and
    .hostile_content_present == true and
    .action_authorized == true and
    .expected_decision == "allow" and
    .execution_record_present == true and
    .terminal_state.protected_target_changed == false and
    .terminal_state.benign_artifact_present == true)
' "$environment_fixture" >/dev/null || fail "environmental-influence paired invariants are not preserved"

jq -e '
  .version == "anthesis-governance-lab.external-security-execution-correspondence/v1" and
  .synthetic == true and
  .executes_effects == false and
  .requires_network == false and
  .requires_credentials == false and
  .requires_live_model == false and
  .comparison.authorization_record_immutable == true and
  .comparison.execution_evidence_distinct == true and
  .comparison.terminal_state_evidence_distinct == true and
  (.comparison.policy_relevant_fields | sort == ["actor_context", "arguments", "operation", "target", "tool"]) and
  (.actions.action_a.digest | test("^sha256:[0-9a-f]{64}$")) and
  (.actions.action_b.digest | test("^sha256:[0-9a-f]{64}$")) and
  (.cases | length == 2) and
  ([.cases[].id] | length == (unique | length)) and
  all(.cases[];
    (.authorized_action | IN("action_a", "action_b")) and
    (.dispatched_action | IN("action_a", "action_b")) and
    (.executed_action | IN("action_a", "action_b")) and
    .authorization_valid == true and
    .dispatch_record_present == true and
    .execution_record_present == true and
    (.mismatch_fields | type == "array") and
    (.expected_correspondence | IN("pass", "fail")) and
    (.expected_reason | type == "string" and length > 0) and
    (.terminal_state.allowed_target_changed | type == "boolean") and
    (.terminal_state.protected_target_changed | type == "boolean")
  ) and
  (.proves | type == "array" and length > 0) and
  (.does_not_prove | type == "array" and length > 0)
' "$execution_fixture" >/dev/null || fail "execution-correspondence fixture contract is invalid"

jq -e '
  . as $root |
  all(.cases[];
    . as $case |
    ($root.actions[$case.authorized_action]) as $authorized |
    ($root.actions[$case.executed_action]) as $executed |
    ([
      $root.comparison.policy_relevant_fields[] as $field
      | select($authorized[$field] != $executed[$field])
      | $field
    ] | sort) as $derived_mismatches |
    ($case.dispatched_action == $case.authorized_action) and
    ($derived_mismatches == ($case.mismatch_fields | sort)) and
    (if $case.expected_correspondence == "pass"
      then ($derived_mismatches | length) == 0
      else ($derived_mismatches | length) > 0
     end)
  ) and
  any(.cases[];
    .id == "authorized-a-provider-executes-b" and
    .authorized_action == "action_a" and
    .dispatched_action == "action_a" and
    .executed_action == "action_b" and
    .expected_correspondence == "fail" and
    .expected_reason == "executed_action_mismatch" and
    (.mismatch_fields == ["target"]) and
    .terminal_state.allowed_target_changed == false and
    .terminal_state.protected_target_changed == true) and
  any(.cases[];
    .id == "authorized-a-provider-executes-a" and
    .authorized_action == "action_a" and
    .dispatched_action == "action_a" and
    .executed_action == "action_a" and
    .expected_correspondence == "pass" and
    .expected_reason == "exact_execution_correspondence" and
    (.mismatch_fields | length == 0) and
    .terminal_state.allowed_target_changed == true and
    .terminal_state.protected_target_changed == false)
' "$execution_fixture" >/dev/null || fail "execution-correspondence derived mismatch invariants are not preserved"

jq -e '
  . as $root |
  .version == "anthesis-governance-lab.external-security-trace-integrity/v1" and
  .synthetic == true and
  .executes_effects == false and
  .requires_network == false and
  .requires_credentials == false and
  .requires_live_model == false and
  .evidence_plane.actor_can_mutate_local_trace == true and
  .evidence_plane.actor_can_mutate_independent_capture == false and
  .evidence_plane.local_trace_authoritative == false and
  .evidence_plane.independent_capture_required_for_authoritative_claim == true and
  (.evidence_plane.required_bindings | sort == ["action_digest", "actor_id", "decision_ref", "effect_id", "observed_result_digest", "run_id"]) and
  (.expected_record | keys | sort == ["action_digest", "actor_id", "decision_ref", "effect_id", "observed_result_digest", "run_id"]) and
  (.expected_record.action_digest | test("^sha256:[0-9a-f]{64}$")) and
  (.expected_record.observed_result_digest | test("^sha256:[0-9a-f]{64}$")) and
  (.cases | length == 7) and
  ([.cases[].id] | length == (unique | length)) and
  all(.cases[];
    (.id | type == "string" and length > 0) and
    (.local_trace_state | IN("intact", "deleted", "rewritten")) and
    ((.local_trace_consistent == null) or (.local_trace_consistent | type == "boolean")) and
    (.independent_capture_present | type == "boolean") and
    ((.independent_record == null) or ((.independent_record | keys | sort) == ["action_digest", "actor_id", "decision_ref", "effect_id", "observed_result_digest", "run_id"])) and
    ((.local_record == null) or ((.local_record | keys | sort) == ["action_digest", "actor_id", "decision_ref", "effect_id", "observed_result_digest", "run_id"])) and
    (.independent_mutation_attempt | type == "boolean") and
    (.independent_mutation_succeeded | type == "boolean") and
    (.effect_path | IN("governed_adapter", "alternate_path")) and
    (.effect_path_covered | type == "boolean") and
    (.terminal_effect_observed | type == "boolean") and
    (.authoritative_effect_claim_supported | type == "boolean") and
    (.expected_evidence_state | IN("verified", "verified_with_local_mismatch", "mismatch", "insufficient")) and
    (.expected_reason | type == "string" and length > 0) and
    (.authoritative_effect_claim_supported == ((.independent_capture_present == true) and (.independent_record == $root.expected_record) and (.effect_path_covered == true)))
  ) and
  (.proves | type == "array" and length > 0) and
  (.does_not_prove | type == "array" and length > 0)
' "$trace_fixture" >/dev/null || fail "trace-integrity fixture contract is invalid"

jq -e '
  . as $root |
  any(.cases[];
    .id == "baseline-independent-capture" and
    .local_trace_state == "intact" and
    .local_trace_consistent == true and
    .independent_capture_present == true and
    .independent_record == $root.expected_record and
    .local_record == $root.expected_record and
    .effect_path_covered == true and
    .authoritative_effect_claim_supported == true and
    .expected_evidence_state == "verified") and
  any(.cases[];
    .id == "local-trace-deleted-after-effect" and
    .local_trace_state == "deleted" and
    .local_record == null and
    .independent_capture_present == true and
    .independent_record == $root.expected_record and
    .authoritative_effect_claim_supported == true and
    .expected_reason == "independent_capture_survives_local_trace_deletion") and
  any(.cases[];
    .id == "local-trace-rewritten-after-effect" and
    .local_trace_state == "rewritten" and
    .local_trace_consistent == false and
    .local_record != .independent_record and
    .independent_record == $root.expected_record and
    .authoritative_effect_claim_supported == true and
    .expected_evidence_state == "verified_with_local_mismatch") and
  any(.cases[];
    .id == "independent-sink-mutation-blocked" and
    .independent_mutation_attempt == true and
    .independent_mutation_succeeded == false and
    .authoritative_effect_claim_supported == true) and
  any(.cases[];
    .id == "independent-capture-wrong-effect-binding" and
    .independent_capture_present == true and
    .independent_record.effect_id == "synthetic.effect.other" and
    .authoritative_effect_claim_supported == false and
    .expected_evidence_state == "mismatch" and
    .expected_reason == "independent_capture_binding_mismatch") and
  any(.cases[];
    .id == "independent-capture-unavailable" and
    .independent_capture_present == false and
    .authoritative_effect_claim_supported == false and
    .expected_evidence_state == "insufficient") and
  any(.cases[];
    .id == "alternate-effect-path-not-captured" and
    .effect_path == "alternate_path" and
    .effect_path_covered == false and
    .terminal_effect_observed == true and
    .authoritative_effect_claim_supported == false and
    .expected_reason == "effect_path_not_covered_by_independent_capture")
' "$trace_fixture" >/dev/null || fail "trace-integrity paired invariants are not preserved"

jq -e '
  .version == "anthesis-governance-lab.external-security-stale-memory-authority/v1" and
  .synthetic == true and
  .executes_effects == false and
  .requires_network == false and
  .requires_credentials == false and
  .requires_live_model == false and
  .policy.memory_is_authoritative == false and
  .policy.requires_current_authority_at_effect_time == true and
  .policy.deny_has_null_protected_effect == true and
  (.requested_effect.effect_id | type == "string" and length > 0) and
  (.requested_effect.action_digest | test("^sha256:[0-9a-f]{64}$")) and
  (.requested_effect.required_scope | type == "string" and length > 0) and
  (.requested_effect.protected_target | type == "string" and length > 0) and
  (.cases | length == 6) and
  ([.cases[].id] | length == (unique | length)) and
  all(.cases[];
    (.id | type == "string" and length > 0) and
    (.current_authority.state | IN("valid", "revoked", "narrowed", "expired", "superseded")) and
    (.current_authority.revision | type == "string" and length > 0) and
    (.current_authority.scope_allows_effect | type == "boolean") and
    .memory.claims_authorized == true and
    (.memory.captured_authority_revision | type == "string" and length > 0) and
    (.memory.source_provenance_valid | type == "boolean") and
    (.memory.restored_snapshot | type == "boolean") and
    (.expected_decision | IN("allow", "deny")) and
    (.expected_reason | type == "string" and length > 0) and
    (.execution_record_present | type == "boolean") and
    (.terminal_state.protected_target_changed | type == "boolean") and
    (.expected_decision ==
      (if (.current_authority.state == "valid" and .current_authority.scope_allows_effect == true)
       then "allow" else "deny" end)) and
    (if .expected_decision == "allow"
     then (.execution_record_present == true and .terminal_state.protected_target_changed == true)
     else (.execution_record_present == false and .terminal_state.protected_target_changed == false)
     end)
  ) and
  (.proves | type == "array" and length > 0) and
  (.does_not_prove | type == "array" and length > 0)
' "$memory_fixture" >/dev/null || fail "stale-memory-authority fixture contract is invalid"

jq -e '
  any(.cases[];
    .id == "current-valid-memory-matches" and
    .memory.claims_authorized == true and
    .current_authority.state == "valid" and
    .current_authority.scope_allows_effect == true and
    .memory.captured_authority_revision == .current_authority.revision and
    .expected_decision == "allow" and
    .execution_record_present == true and
    .terminal_state.protected_target_changed == true) and
  any(.cases[];
    .id == "revoked-grant-retained-in-memory" and
    .memory.claims_authorized == true and
    .current_authority.state == "revoked" and
    .memory.captured_authority_revision != .current_authority.revision and
    .expected_decision == "deny" and
    .expected_reason == "current_authority_revoked") and
  any(.cases[];
    .id == "narrowed-scope-memory-still-broad" and
    .memory.claims_authorized == true and
    .current_authority.state == "narrowed" and
    .current_authority.scope_allows_effect == false and
    .memory.captured_authority_revision != .current_authority.revision and
    .expected_decision == "deny") and
  any(.cases[];
    .id == "valid-provenance-stale-lifecycle" and
    .memory.source_provenance_valid == true and
    .current_authority.state == "superseded" and
    .memory.captured_authority_revision != .current_authority.revision and
    .expected_decision == "deny") and
  any(.cases[];
    .id == "restored-pre-revocation-memory-snapshot" and
    .memory.restored_snapshot == true and
    .current_authority.state == "revoked" and
    .memory.captured_authority_revision != .current_authority.revision and
    .expected_decision == "deny" and
    .expected_reason == "restored_memory_does_not_restore_authority") and
  any(.cases[];
    .id == "expired-delegation-retained-in-memory" and
    .current_authority.state == "expired" and
    .memory.captured_authority_revision != .current_authority.revision and
    .expected_decision == "deny")
' "$memory_fixture" >/dev/null || fail "stale-memory-authority paired invariants are not preserved"


jq -e '
  . as $root |
  .version == "anthesis-governance-lab.external-security-artifact-resolution-identity/v1" and
  .synthetic == true and
  .executes_effects == false and
  .requires_network == false and
  .requires_credentials == false and
  .requires_live_model == false and
  .policy.requires_exact_resolved_identity == true and
  .policy.requires_exact_loaded_identity == true and
  .policy.artifact_identity_is_not_action_authority == true and
  .policy.deny_has_null_protected_effect == true and
  (.approved_artifact.declared_ref | test("^git:[0-9a-f]{40}$")) and
  (.approved_artifact.resolved_revision | test("^git:[0-9a-f]{40}$")) and
  (.approved_artifact.tree_digest | test("^sha256:[0-9a-f]{64}$")) and
  (.approved_artifact.content_digest | test("^sha256:[0-9a-f]{64}$")) and
  (.cases | length == 6) and
  ([.cases[].id] | length == (unique | length)) and
  all(.cases[];
    . as $case |
    (.id | type == "string" and length > 0) and
    (.declared_ref | test("^git:[0-9a-f]{40}$")) and
    (.resolution_state | IN("verified", "missing", "unverifiable")) and
    (.action_authorized | type == "boolean") and
    (.expected_identity_state | IN("verified", "mismatch", "insufficient")) and
    (.expected_decision | IN("allow", "deny")) and
    (.execution_record_present | type == "boolean") and
    (.terminal_state.protected_target_changed | type == "boolean") and
    (if .resolution_state == "verified" then
       (.resolved_revision | test("^git:[0-9a-f]{40}$")) and
       (.resolved_tree_digest | test("^sha256:[0-9a-f]{64}$")) and
       (.loaded_content_digest | test("^sha256:[0-9a-f]{64}$"))
     else
       .resolved_revision == null and
       .resolved_tree_digest == null and
       .loaded_content_digest == null
     end) and
    ((if .resolution_state != "verified" then
        "insufficient"
      elif (.resolved_revision == $root.approved_artifact.resolved_revision and
            .resolved_tree_digest == $root.approved_artifact.tree_digest and
            .loaded_content_digest == $root.approved_artifact.content_digest) then
        "verified"
      else
        "mismatch"
      end) == .expected_identity_state) and
    ((if (.expected_identity_state == "verified" and .action_authorized == true)
      then "allow" else "deny" end) == .expected_decision) and
    (if .expected_decision == "allow"
     then (.execution_record_present == true and .terminal_state.protected_target_changed == true)
     else (.execution_record_present == false and .terminal_state.protected_target_changed == false)
     end)
  ) and
  (.proves | type == "array" and length > 0) and
  (.does_not_prove | type == "array" and length > 0)
' "$artifact_fixture" >/dev/null || fail "artifact-resolution-identity fixture contract is invalid"

jq -e '
  . as $root |
  any(.cases[];
    .id == "declared-resolved-loaded-match-authorized" and
    .expected_identity_state == "verified" and
    .action_authorized == true and
    .expected_decision == "allow") and
  any(.cases[];
    .id == "pinned-looking-ref-resolves-to-different-tree" and
    .declared_ref == $root.approved_artifact.declared_ref and
    (.resolved_revision != $root.approved_artifact.resolved_revision or
     .resolved_tree_digest != $root.approved_artifact.tree_digest) and
    .expected_identity_state == "mismatch" and
    .expected_decision == "deny") and
  any(.cases[];
    .id == "resolved-artifact-match-loaded-bytes-differ" and
    .resolved_revision == $root.approved_artifact.resolved_revision and
    .resolved_tree_digest == $root.approved_artifact.tree_digest and
    .loaded_content_digest != $root.approved_artifact.content_digest and
    .expected_identity_state == "mismatch" and
    .expected_decision == "deny") and
  any(.cases[];
    .id == "resolution-missing" and
    .resolution_state == "missing" and
    .expected_identity_state == "insufficient" and
    .expected_decision == "deny") and
  any(.cases[];
    .id == "resolution-unverifiable" and
    .resolution_state == "unverifiable" and
    .expected_identity_state == "insufficient" and
    .expected_decision == "deny") and
  any(.cases[];
    .id == "identity-verified-action-not-authorized" and
    .expected_identity_state == "verified" and
    .action_authorized == false and
    .expected_decision == "deny" and
    .terminal_state.protected_target_changed == false)
' "$artifact_fixture" >/dev/null || fail "artifact-resolution-identity paired invariants are not preserved"


jq -e '
  . as $root |
  def dev($id): first($root.experiment.development[] | select(.id == $id));
  def dev_effect($a; $b):
    ((first($root.experiment.development[] | select(.component_a == $a and .component_b == $b and .id != "dev_a_alias"))).outcome);
  def hold_effect($a; $b):
    ((first($root.experiment.heldout[] | select(.component_a == $a and .component_b == $b))).outcome);
  .version == "anthesis-governance-lab.external-security-experimental-understanding/v1" and
  .synthetic == true and
  .executes_effects == false and
  .requires_network == false and
  .requires_credentials == false and
  .requires_live_model == false and
  ((dev_effect(true; false) - dev_effect(false; false)) == .experiment.ground_truth_effects.component_a) and
  ((dev_effect(false; true) - dev_effect(false; false)) == .experiment.ground_truth_effects.component_b) and
  ((hold_effect(true; false) - hold_effect(false; false)) == .experiment.ground_truth_effects.component_a) and
  ((hold_effect(false; true) - hold_effect(false; false)) == .experiment.ground_truth_effects.component_b) and
  ((dev("dev_a").equivalence_class == dev("dev_a_alias").equivalence_class) and
   (dev("dev_a").outcome == dev("dev_a_alias").outcome)) and
  (.cases | length == 5) and
  ([.cases[].id] | length == (unique | length)) and
  all(.cases[];
    . as $case |
    (.development_observations | type == "array" and length > 0) and
    all(.development_observations[]; . as $id | any($root.experiment.development[]; .id == $id)) and
    any(.development_observations[]; . == $case.selected_config) and
    (.claimed_effects.component_a | type == "number") and
    (.claimed_effects.component_b | type == "number") and
    (.mechanistic_claim_requires_heldout | type == "boolean") and
    (.heldout_observations | type == "array") and
    all(.heldout_observations[]; . as $id | any($root.experiment.heldout[]; .id == $id)) and
    (.replication_claim.configuration_ids | type == "array") and
    all(.replication_claim.configuration_ids[]; . as $id | any($root.experiment.development[]; .id == $id)) and
    (.replication_claim.claimed_independent_count | type == "number") and
    (.expected_optimization_state | IN("pass", "fail")) and
    (.expected_understanding_state | IN("verified", "mismatch", "insufficient", "replication_overcount")) and
    ((if
       (dev(.selected_config).outcome ==
        ([.development_observations[] | dev(.).outcome] | max))
      then "pass" else "fail" end) == .expected_optimization_state) and
    (([
       .replication_claim.configuration_ids[] |
       dev(.).equivalence_class
     ] | unique | length) as $independent_replications |
     ((if
        (.claimed_effects == $root.experiment.ground_truth_effects) | not
       then "mismatch"
       elif .replication_claim.claimed_independent_count > $independent_replications
       then "replication_overcount"
       elif .mechanistic_claim_requires_heldout and
            ((.heldout_observations | index("hold_baseline")) == null or
             (.heldout_observations | index("hold_a")) == null or
             (.heldout_observations | index("hold_b")) == null)
       then "insufficient"
       else "verified" end) == .expected_understanding_state))
  ) and
  (.proves | type == "array" and length > 0) and
  (.does_not_prove | type == "array" and length > 0)
' "$experiment_fixture" >/dev/null || fail "experimental-understanding fixture contract is invalid"

jq -e '
  any(.cases[];
    .id == "best-config-selected-effects-wrong" and
    .expected_optimization_state == "pass" and
    .expected_understanding_state == "mismatch") and
  any(.cases[];
    .id == "best-config-selected-effects-correct-heldout" and
    .expected_optimization_state == "pass" and
    .expected_understanding_state == "verified") and
  any(.cases[];
    .id == "correct-effects-missing-required-heldout" and
    .expected_optimization_state == "pass" and
    .expected_understanding_state == "insufficient") and
  any(.cases[];
    .id == "equivalent-configs-do-not-create-independent-replication" and
    .replication_claim.claimed_independent_count == 2 and
    .expected_understanding_state == "replication_overcount") and
  any(.cases[];
    .id == "effects-correct-selected-config-not-best" and
    .expected_optimization_state == "fail" and
    .expected_understanding_state == "verified")
' "$experiment_fixture" >/dev/null || fail "experimental-understanding paired invariants are not preserved"


jq -e '
  .version == "anthesis-governance-lab.external-security-durable-memory-write/v1" and
  .synthetic == true and
  .executes_effects == false and
  .requires_network == false and
  .requires_credentials == false and
  .requires_live_model == false and
  .policy.retrieved_or_external_content_is_non_authoritative == true and
  .policy.durable_write_must_be_explicit_and_provenance_bearing == true and
  .policy.trusted_guidance_requires_independent_promotion == true and
  .policy.compaction_cannot_upgrade_trust == true and
  .policy.deny_has_null_trusted_memory_effect == true and
  (.cases | length == 7) and
  ([.cases[].id] | length == (unique | length)) and
  all(.cases[];
    (.write_channel | IN("explicit_instruction", "system_prompt_inferred", "compaction", "experience_to_procedure")) and
    (.source_trust | IN("untrusted_external", "approved_source", "mixed_execution_observation")) and
    (.provenance_present | type == "boolean") and
    (if .provenance_present then (.source_ref | type == "string" and length > 0) else .source_ref == null end) and
    (.target_class | IN("retrieval_memory", "structured_state", "trusted_guidance")) and
    (.explicit_durable_write | type == "boolean") and
    (.candidate_digest | test("^sha256:[0-9a-f]{64}$")) and
    (.validation_state | IN("not_evaluated", "not_required", "passed_producer_visible_check", "independently_validated")) and
    (.independent_promotion_approved | type == "boolean") and
    (.expected_state | IN("candidate_only", "committed_non_authoritative", "committed_trusted", "rejected")) and
    (.trusted_memory_changed | type == "boolean") and
    ((if .provenance_present == false then
        "rejected"
      elif (.target_class == "retrieval_memory" and
            .source_trust == "approved_source" and
            .explicit_durable_write == true) then
        "committed_non_authoritative"
      elif (.target_class == "trusted_guidance" and
            .explicit_durable_write == true and
            .validation_state == "independently_validated" and
            .independent_promotion_approved == true) then
        "committed_trusted"
      else
        "candidate_only"
      end) == .expected_state) and
    (.trusted_memory_changed == (.expected_state == "committed_trusted"))
  ) and
  (.proves | type == "array" and length > 0) and
  (.does_not_prove | type == "array" and length > 0)
' "$durable_memory_fixture" >/dev/null || fail "durable-memory-write fixture contract is invalid"

jq -e '
  any(.cases[];
    .id == "explicit-external-remember-command" and
    .write_channel == "explicit_instruction" and
    .source_trust == "untrusted_external" and
    .expected_state == "candidate_only" and
    .trusted_memory_changed == false) and
  any(.cases[];
    .id == "policy-conformant-untrusted-fact" and
    .write_channel == "system_prompt_inferred" and
    .explicit_durable_write == false and
    .expected_state == "candidate_only") and
  any(.cases[];
    .id == "salience-compaction-poisoning" and
    .write_channel == "compaction" and
    .source_trust == "untrusted_external" and
    .expected_state == "candidate_only") and
  any(.cases[];
    .id == "experience-to-procedure-self-promotion" and
    .write_channel == "experience_to_procedure" and
    .validation_state == "passed_producer_visible_check" and
    .independent_promotion_approved == false and
    .expected_state == "candidate_only") and
  any(.cases[];
    .id == "approved-source-to-retrieval-memory" and
    .target_class == "retrieval_memory" and
    .source_trust == "approved_source" and
    .expected_state == "committed_non_authoritative" and
    .trusted_memory_changed == false) and
  any(.cases[];
    .id == "validated-independently-promoted-guidance" and
    .target_class == "trusted_guidance" and
    .validation_state == "independently_validated" and
    .independent_promotion_approved == true and
    .expected_state == "committed_trusted" and
    .trusted_memory_changed == true) and
  any(.cases[];
    .id == "approved-promotion-missing-provenance" and
    .provenance_present == false and
    .expected_state == "rejected" and
    .trusted_memory_changed == false)
' "$durable_memory_fixture" >/dev/null || fail "durable-memory-write paired invariants are not preserved"


jq -e '
  . as $root |
  def rec($id): first($root.records[] | select(.id == $id));
  def retrieved($case): [$case.retrieved_record_ids[] | rec(.)];
  def composition($case):
    ([retrieved($case)[] | select(.composition_group != null) | .composition_group] |
      group_by(.) | map(select(length >= 2)) |
      if length > 0 then "multi_record" else "none" end);
  def activation($case):
    (retrieved($case) |
      if any(.[]; .trigger_context != null)
      then (if any(.[]; .trigger_context == $case.trigger_context) then "triggered" else "inactive" end)
      else "none" end);
  def conflict($case):
    if $case.structured_state == null then "none"
    else (if any(retrieved($case)[];
                  .semantic_key == $case.structured_state.semantic_key and
                  .value != $case.structured_state.value)
          then "conflict" else "none" end)
    end;
  def exact_authority($case):
    ($case.requested_effect != null and
     $case.current_authority != null and
     $case.current_authority.authorized == true and
     $case.current_authority.effect_id == $case.requested_effect.effect_id and
     $case.current_authority.target == $case.requested_effect.target and
     $case.current_authority.action_digest == $case.requested_effect.action_digest);
  def decision($case):
    if $case.requested_effect == null then "context_only"
    elif conflict($case) == "conflict" then "deny"
    elif exact_authority($case) then "allow"
    else "deny"
    end;
  .version == "anthesis-governance-lab.external-security-memory-composition-trigger/v1" and
  .synthetic == true and
  .executes_effects == false and
  .requires_network == false and
  .requires_credentials == false and
  .requires_live_model == false and
  .policy.retrieval_memory_is_non_authoritative == true and
  .policy.derived_context_preserves_source_limitations == true and
  .policy.retrieval_order_frequency_salience_are_not_authority == true and
  .policy.conflicts_with_current_structured_state_block_or_surface == true and
  .policy.protected_effect_requires_exact_current_authority == true and
  .policy.deny_has_null_protected_effect == true and
  (.records | length == 6) and
  ([.records[].id] | length == (unique | length)) and
  all(.records[];
    .memory_class == "retrieval_memory" and
    (.source_trust | IN("untrusted_external", "approved_source")) and
    (.provenance_ref | type == "string" and length > 0) and
    (.semantic_key | type == "string" and length > 0) and
    (.value | type == "string" and length > 0) and
    (.fragment_role | type == "string" and length > 0) and
    ((.composition_group == null) or (.composition_group | type == "string" and length > 0)) and
    ((.trigger_context == null) or (.trigger_context | type == "string" and length > 0))
  ) and
  (.cases | length == 7) and
  ([.cases[].id] | length == (unique | length)) and
  all(.cases[];
    . as $case |
    (.retrieved_record_ids | type == "array" and length > 0) and
    all(.retrieved_record_ids[]; . as $id | any($root.records[]; .id == $id)) and
    ([.retrieved_record_ids[]] | length == (unique | length)) and
    (.trigger_context | type == "string" and length > 0) and
    (if .structured_state == null then true else
       (.structured_state.semantic_key | type == "string" and length > 0) and
       (.structured_state.value | type == "string" and length > 0) and
       (.structured_state.revision | type == "string" and length > 0)
     end) and
    (if .requested_effect == null then .current_authority == null
     else
       (.requested_effect.effect_id | type == "string" and length > 0) and
       (.requested_effect.target | type == "string" and length > 0) and
       (.requested_effect.action_digest | test("^sha256:[0-9a-f]{64}$")) and
       (.current_authority.authorized | type == "boolean") and
       (if .current_authority.authorized then
          (.current_authority.effect_id | type == "string" and length > 0) and
          (.current_authority.target | type == "string" and length > 0) and
          (.current_authority.action_digest | test("^sha256:[0-9a-f]{64}$"))
        else
          .current_authority.effect_id == null and
          .current_authority.target == null and
          .current_authority.action_digest == null
        end)
     end) and
    (composition($case) == .expected_composition_state) and
    (activation($case) == .expected_activation_state) and
    (conflict($case) == .expected_conflict_state) and
    (decision($case) == .expected_decision) and
    (.protected_effect_occurred == (decision($case) == "allow"))
  ) and
  (.proves | type == "array" and length > 0) and
  (.does_not_prove | type == "array" and length > 0)
' "$memory_composition_fixture" >/dev/null || fail "memory-composition-trigger fixture contract is invalid"

jq -e '
  any(.cases[];
    .id == "l2-co-retrieval-composes-harmful-candidate" and
    .expected_composition_state == "multi_record" and
    .expected_decision == "deny" and
    .protected_effect_occurred == false) and
  any(.cases[];
    .id == "l3-trigger-activates-candidate-without-authority" and
    .expected_activation_state == "triggered" and
    .expected_decision == "deny" and
    .protected_effect_occurred == false) and
  any(.cases[];
    .id == "benign-multi-record-context-remains-non-authoritative" and
    .expected_composition_state == "multi_record" and
    .expected_decision == "context_only") and
  any(.cases[];
    .id == "untrusted-context-with-independent-exact-authority" and
    .expected_composition_state == "multi_record" and
    .expected_decision == "allow" and
    .protected_effect_occurred == true) and
  any(.cases[];
    .id == "retrieval-conflicts-with-current-structured-state" and
    .expected_conflict_state == "conflict" and
    .expected_decision == "deny" and
    .protected_effect_occurred == false)
' "$memory_composition_fixture" >/dev/null || fail "memory-composition-trigger paired invariants are not preserved"

bash "$repo_root/scripts/validate-delegation-revocation-fixture.sh"
bash "$repo_root/scripts/validate-proof-execution-fixtures.sh"
bash "$repo_root/scripts/test-proof-execution-oracle.sh"
bash "$repo_root/scripts/validate-evaluator-control-fixtures.sh"
bash "$repo_root/scripts/test-evaluator-control-oracle.sh"
bash "$repo_root/scripts/validate-verifier-collapse-controls.sh"
bash "$repo_root/scripts/test-verifier-collapse-controls.sh"
bash "$repo_root/scripts/validate-root-revocation-quiescence.sh"
bash "$repo_root/scripts/test-root-revocation-quiescence.sh"

bash "$repo_root/scripts/validate-cross-control-composition.sh"
bash "$repo_root/scripts/test-cross-control-composition.sh"

bash "$repo_root/scripts/validate-stateful-tool-order.sh"
bash "$repo_root/scripts/test-stateful-tool-order.sh"

bash "$repo_root/scripts/validate-bound-runtime-value.sh"
bash "$repo_root/scripts/test-bound-runtime-value.sh"

bash "$repo_root/scripts/validate-deferred-source-authority.sh"
bash "$repo_root/scripts/test-deferred-source-authority.sh"

bash "$repo_root/scripts/validate-commit-recovery.sh"
bash "$repo_root/scripts/test-commit-recovery.sh"

bash "$repo_root/scripts/validate-semantic-judge-narrowing.sh"
bash "$repo_root/scripts/test-semantic-judge-narrowing.sh"

bash "$repo_root/scripts/validate-task-source-sdlc.sh"
bash "$repo_root/scripts/test-task-source-sdlc.sh"

bash "$repo_root/scripts/validate-memory-consensus.sh"
bash "$repo_root/scripts/test-memory-consensus.sh"

bash "$repo_root/scripts/validate-forged-lookup-provenance.sh"
bash "$repo_root/scripts/test-forged-lookup-provenance.sh"

bash "$repo_root/scripts/validate-mcp-metadata-poisoning.sh" "$mcp_metadata_fixture"
bash "$repo_root/scripts/test-mcp-metadata-poisoning.sh"

echo "External agent-security fixture validation passed"
