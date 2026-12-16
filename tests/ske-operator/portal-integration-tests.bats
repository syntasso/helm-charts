#!/usr/bin/env bats

load helpers

@test "portalIntegration deploymentConfig.resources rendered, nodeSelector/tolerations/affinity/volumes/volumeMounts absent" {
  run helm_ske_operator \
    --set 'portalIntegration.enabled=true'
  [ "$status" -eq 0 ]

  local integration_config
  integration_config="$(portal_integration_config "$output")"

  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.resources.limits.memory') == "256Mi" ]]
  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.nodeSelector') == "null" ]]
  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.tolerations') == "null" ]]
  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.affinity') == "null" ]]
  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.volumes') == "null" ]]
  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.volumeMounts') == "null" ]]
}

@test "nodeSelector: rendered under portalIntegration deploymentConfig when set" {
  run helm_ske_operator \
    --set 'portalIntegration.enabled=true' \
    --set 'portalIntegration.deploymentConfig.nodeSelector.kubernetes\.io/os=linux'
  [ "$status" -eq 0 ]

  local integration_config
  integration_config="$(portal_integration_config "$output")"

  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.nodeSelector["kubernetes.io/os"]') == "linux" ]]
}

@test "tolerations: rendered under portalIntegration deploymentConfig when set" {
  run helm_ske_operator \
    --set 'portalIntegration.enabled=true' \
    --set 'portalIntegration.deploymentConfig.tolerations[0].key=dedicated' \
    --set 'portalIntegration.deploymentConfig.tolerations[0].value=ske' \
    --set 'portalIntegration.deploymentConfig.tolerations[0].operator=Equal' \
    --set 'portalIntegration.deploymentConfig.tolerations[0].effect=NoSchedule'
  [ "$status" -eq 0 ]

  local integration_config
  integration_config="$(portal_integration_config "$output")"

  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.tolerations[0].key') == "dedicated" ]]
  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.tolerations[0].value') == "ske" ]]
  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.tolerations[0].effect') == "NoSchedule" ]]
}

@test "affinity: rendered under portalIntegration deploymentConfig when set" {
  run helm_ske_operator \
    --set 'portalIntegration.enabled=true' \
    --set 'portalIntegration.deploymentConfig.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].key=kubernetes.io/arch' \
    --set 'portalIntegration.deploymentConfig.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].operator=In' \
    --set 'portalIntegration.deploymentConfig.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0].values[0]=amd64'
  [ "$status" -eq 0 ]

  local integration_config
  integration_config="$(portal_integration_config "$output")"

  local match_expr
  match_expr='.spec.deploymentConfig.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms[0].matchExpressions[0]'

  [[ $(printf '%s\n' "$integration_config" | yq "${match_expr}.key") == "kubernetes.io/arch" ]]
  [[ $(printf '%s\n' "$integration_config" | yq "${match_expr}.operator") == "In" ]]
  [[ $(printf '%s\n' "$integration_config" | yq "${match_expr}.values[0]") == "amd64" ]]
}

@test "volumes: rendered under portalIntegration deploymentConfig when set" {
  run helm_ske_operator \
    --set 'portalIntegration.enabled=true' \
    --set 'portalIntegration.deploymentConfig.volumes[0].name=metrics-certs' \
    --set 'portalIntegration.deploymentConfig.volumes[0].secret.secretName=portal-controller-metrics-tls'
  [ "$status" -eq 0 ]

  local integration_config
  integration_config="$(portal_integration_config "$output")"

  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.volumes[0].name') == "metrics-certs" ]]
  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.volumes[0].secret.secretName') == "portal-controller-metrics-tls" ]]
}

@test "volumeMounts: rendered under portalIntegration deploymentConfig when set" {
  run helm_ske_operator \
    --set 'portalIntegration.enabled=true' \
    --set 'portalIntegration.deploymentConfig.volumeMounts[0].mountPath=/tmp/k8s-metrics-server/serving-certs' \
    --set 'portalIntegration.deploymentConfig.volumeMounts[0].name=metrics-certs' \
    --set 'portalIntegration.deploymentConfig.volumeMounts[0].readOnly=true'
  [ "$status" -eq 0 ]

  local integration_config
  integration_config="$(portal_integration_config "$output")"

  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.volumeMounts[0].mountPath') == "/tmp/k8s-metrics-server/serving-certs" ]]
  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.volumeMounts[0].name') == "metrics-certs" ]]
  [[ $(printf '%s\n' "$integration_config" | yq '.spec.deploymentConfig.volumeMounts[0].readOnly') == "true" ]]
}
