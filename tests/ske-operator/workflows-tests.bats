#!/usr/bin/env bats

load helpers

@test "workflows: rendering fails when resourcePipelineNamespace is not set" {
  run helm template test "$REPO_ROOT/ske-operator"
  [ "$status" -ne 0 ]
  [[ "$output" == *"skeDeployment.workflows.resourcePipelineNamespace"* ]]
  [[ "$output" == *"https://docs.kratix.io"* ]]
}

@test "workflows: rendering fails when workflows is set without resourcePipelineNamespace" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set 'skeDeployment.workflows.other=true'
  [ "$status" -ne 0 ]
  [[ "$output" == *"skeDeployment.workflows.resourcePipelineNamespace"* ]]
}

@test "workflows: not checked when skeDeployment is disabled" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set 'skeDeployment.enabled=false'
  [ "$status" -eq 0 ]
}

@test "workflows: an empty resourcePipelineNamespace is rendered as empty" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set-string 'skeDeployment.workflows.resourcePipelineNamespace='
  [ "$status" -eq 0 ]

  local deployment_config
  deployment_config="$(ske_deployment_config "$output")"

  [[ $(printf '%s\n' "$deployment_config" | yq '.spec.workflows.resourcePipelineNamespace | tag') == "!!str" ]]
  [[ $(printf '%s\n' "$deployment_config" | yq '.spec.workflows.resourcePipelineNamespace') == "" ]]
}

@test "workflows: a namespace is rendered" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set-string 'skeDeployment.workflows.resourcePipelineNamespace=kratix-workflows'
  [ "$status" -eq 0 ]

  local deployment_config
  deployment_config="$(ske_deployment_config "$output")"

  [[ $(printf '%s\n' "$deployment_config" | yq '.spec.workflows.resourcePipelineNamespace') == "kratix-workflows" ]]
}

@test "workflows: rendering fails when resourcePipelineNamespace is null" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set 'skeDeployment.workflows.resourcePipelineNamespace=null'
  [ "$status" -ne 0 ]
  [[ "$output" == *"skeDeployment.workflows.resourcePipelineNamespace"* ]]
}

@test "workflows: rendering fails when resourcePipelineNamespace is left blank in a values file" {
  local values
  values="$(mktemp)"
  printf 'skeDeployment:\n  workflows:\n    resourcePipelineNamespace:\n' > "$values"

  run helm template test "$REPO_ROOT/ske-operator" -f "$values"
  [ "$status" -ne 0 ]
  [[ "$output" == *"skeDeployment.workflows.resourcePipelineNamespace"* ]]
}

@test "workflows: rendering fails when resourcePipelineNamespace is not a string" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set 'skeDeployment.workflows.resourcePipelineNamespace=true'
  [ "$status" -ne 0 ]
  [[ "$output" == *"skeDeployment.workflows.resourcePipelineNamespace"* ]]
}
