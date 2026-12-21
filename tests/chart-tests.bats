#!/usr/bin/env bats

# Chart tests: helm template + assertions. Run from repo root: bats tests/chart-tests.bats
# Requires: helm, bats (bats-core), yq

setup_file() {
  export REPO_ROOT
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  command -v helm >/dev/null || { echo "helm not found"; exit 1; }
  command -v yq >/dev/null || { echo "yq not found"; exit 1; }
}

# --- headlamp-gui ---

@test "headlamp-gui keeps the ske-gui chart's selector labels, so an existing ske-gui install can upgrade to it" {
  run helm template test "$REPO_ROOT/headlamp-gui"
  [ "$status" -eq 0 ]
  local deployment=$(echo "$output" | yq 'select(.kind == "Deployment")')
  [[ $(echo "$deployment" | yq '.spec.selector.matchLabels."app.kubernetes.io/name"') == "ske-gui" ]]
  [[ $(echo "$output" | yq 'select(.kind == "Service") | .spec.selector."app.kubernetes.io/name"') == "ske-gui" ]]
}

@test "headlamp-gui OIDC with secretRef: does not create a secret" {
  run helm template test "$REPO_ROOT/headlamp-gui" \
    --set oidc.issuerUrl=https://example.com \
    --set oidc.clientId=client \
    --set oidc.secretRef.name=custom-secret
  [[ "$output" != *"kind: Secret"* ]]
}

@test "headlamp-gui OIDC with secretRef: deployment references given secret" {
  run helm template test "$REPO_ROOT/headlamp-gui" \
    --set oidc.issuerUrl=https://example.com \
    --set oidc.clientId=client \
    --set oidc.secretRef.name=custom-secret-name \
    --set oidc.secretRef.key=custom-secret-key
  local deployment=$(echo "$output" | yq '.spec.template.spec.containers[0].env[] | select(.name == "OIDC_CLIENT_SECRET")')

  [[ $(echo "$deployment" | yq '.valueFrom.secretKeyRef.name') == "custom-secret-name" ]]
  [[ $(echo "$deployment" | yq '.valueFrom.secretKeyRef.key') == "custom-secret-key" ]]
}

@test "headlamp-gui OIDC with inline clientSecret: headlamp-oidc-secret is created" {
  run helm template test "$REPO_ROOT/headlamp-gui" \
    --set oidc.issuerUrl=https://example.com \
    --set oidc.clientId=client \
    --set oidc.clientSecret=superSecret

  local deployment=$(echo "$output" | yq '.spec.template.spec.containers[0].env[] | select(.name == "OIDC_CLIENT_SECRET")')

  [[ "$output" == *"kind: Secret"* ]]
  [[ $(echo "$deployment" | yq '.valueFrom.secretKeyRef.name') == "headlamp-oidc-secret" ]]
  [[ $(echo "$deployment" | yq '.valueFrom.secretKeyRef.key') == "clientSecret" ]]
}

# --- k8s-health-agent ---

@test "k8s-health-agent imagePullSecret set: registry-secret is not rendered and deployment references the given secret" {
  run helm template test "$REPO_ROOT/k8s-health-agent" \
    --set imageRegistry.imagePullSecret=my-existing-pull-secret \
    --set skeLicense=""
  [ "$status" -eq 0 ]
  local secrets
  secrets=$(printf '%s\n' "$output" | yq 'select(.kind == "Secret") | .metadata.name')
  [[ "$secrets" != *"syntasso-registry"* ]]
  local pull_secrets
  pull_secrets=$(printf '%s\n' "$output" | yq 'select(.kind == "Deployment") | .spec.template.spec.imagePullSecrets[].name')
  [[ "$pull_secrets" == *"my-existing-pull-secret"* ]]
  [[ "$pull_secrets" != *"syntasso-registry"* ]]
}

# --- ske-operator resources ---

cr_from_configmap() {
  # $1: rendered output, $2: configmap name, $3: data key
  echo "$1" | yq "select(.kind == \"ConfigMap\" and .metadata.name == \"$2\") | .data[\"$3\"]" | yq '.'
}

@test "ske-operator: default values keep the operator container limits" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set-string 'skeDeployment.workflows.resourcePipelineNamespace='
  local container=$(echo "$output" | yq 'select(.kind == "Deployment" and .metadata.name == "ske-operator-controller-manager") | .spec.template.spec.containers[0]')
  [[ $(echo "$container" | yq '.resources.limits.cpu') == "100m" ]]
  [[ $(echo "$container" | yq '.resources.limits.memory') == "256Mi" ]]
}

@test "ske-operator: limits set to null removes limits from the operator container" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set-string 'skeDeployment.workflows.resourcePipelineNamespace=' \
    --set skeOperator.resources.limits=null
  local container=$(echo "$output" | yq 'select(.kind == "Deployment" and .metadata.name == "ske-operator-controller-manager") | .spec.template.spec.containers[0]')
  [[ $(echo "$container" | yq '.resources.limits') == "null" ]]
  [[ $(echo "$container" | yq '.resources.requests.cpu') == "100m" ]]
}

@test "ske-operator: null cpu limit renders the Kratix CR without a cpu limit" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set-string 'skeDeployment.workflows.resourcePipelineNamespace=' \
    --set skeDeployment.deploymentConfig.resources.limits.cpu=null
  local cr=$(cr_from_configmap "$output" ske-deployment-config ske-deployment)
  [[ $(echo "$cr" | yq '.spec.deploymentConfig.resources.limits.cpu') == "null" ]]
  [[ $(echo "$cr" | yq '.spec.deploymentConfig.resources.limits.memory') == "256Mi" ]]
  [[ $(echo "$cr" | yq '.spec.deploymentConfig.resources.requests.cpu') == "100m" ]]
}

@test "ske-operator: null limits and requests render an empty resources block in the Kratix CR" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set-string 'skeDeployment.workflows.resourcePipelineNamespace=' \
    --set skeDeployment.deploymentConfig.resources.limits=null \
    --set skeDeployment.deploymentConfig.resources.requests=null
  local cr=$(cr_from_configmap "$output" ske-deployment-config ske-deployment)
  [[ $(echo "$cr" | yq '.spec.deploymentConfig.resources') == "{}" ]]
}

@test "ske-operator: null limits and requests render an empty resources block for the platform manager" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set-string 'skeDeployment.workflows.resourcePipelineNamespace=' \
    --set skeDeployment.platformManagerDeploymentConfig.resources.limits=null \
    --set skeDeployment.platformManagerDeploymentConfig.resources.requests=null
  local cr=$(cr_from_configmap "$output" ske-deployment-config ske-deployment)
  [[ $(echo "$cr" | yq '.spec.platformManagerDeploymentConfig.resources') == "{}" ]]
}

@test "ske-operator: null limits and requests render an empty resources block for an integration" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set-string 'skeDeployment.workflows.resourcePipelineNamespace=' \
    --set portalIntegration.enabled=true \
    --set portalIntegration.deploymentConfig.resources.limits=null \
    --set portalIntegration.deploymentConfig.resources.requests=null
  local cr=$(cr_from_configmap "$output" portal-integration-config portal-integration)
  [[ $(echo "$cr" | yq '.spec.deploymentConfig.resources') == "{}" ]]
}

@test "ske-operator: post-install jobs use skeDeployment.deployJob.resources" {
  run helm template test "$REPO_ROOT/ske-operator" \
    --set-string 'skeDeployment.workflows.resourcePipelineNamespace=' \
    --set portalIntegration.enabled=true \
    --set skeDeployment.deployJob.resources.limits.cpu=null
  for job in deploy-ske-deployment deploy-portal-integration; do
    local container=$(echo "$output" | yq "select(.kind == \"Job\" and .metadata.name == \"$job\") | .spec.template.spec.containers[0]")
    [[ $(echo "$container" | yq '.resources.limits.cpu') == "null" ]]
    [[ $(echo "$container" | yq '.resources.requests.cpu') == "100m" ]]
  done
}

# --- scripts/update-headlamp-gui ---

setup_update_headlamp_gui() {
  workdir="$(mktemp -d)"
  mkdir -p "$workdir/scripts" "$workdir/bin"
  cp "$REPO_ROOT/scripts/update-headlamp-gui" "$workdir/scripts/"
  cp -r "$REPO_ROOT/headlamp-gui" "$workdir/headlamp-gui"
  cat > "$workdir/bin/gh" <<EOF2
#!/usr/bin/env bash
printf '%s\n' $1
EOF2
  chmod +x "$workdir/bin/gh"
}

run_update_headlamp_gui() {
  (cd "$workdir" && PATH="$workdir/bin:$PATH" ./scripts/update-headlamp-gui)
}

@test "update-headlamp-gui: a Headlamp patch tagged headlamp-ske reaches the Headlamp chart" {
  setup_update_headlamp_gui "headlamp-ske-v0.17.14 ske-gui-v1.0.0 ske-gui-v0.17.13"
  run run_update_headlamp_gui
  [ "$status" -eq 0 ]
  [[ $(yq '.appVersion' "$workdir/headlamp-gui/Chart.yaml") == "v0.17.14" ]]
  [[ $(yq '.imageRegistry.imageVersion' "$workdir/headlamp-gui/values.yaml") == "v0.17.14" ]]
}

@test "update-headlamp-gui: takes the highest 0.x version, whatever its tag name or listing order" {
  setup_update_headlamp_gui "ske-gui-v0.17.13 headlamp-ske-v0.17.9 ske-gui-v0.9.0"
  run run_update_headlamp_gui
  [ "$status" -eq 0 ]
  [[ $(yq '.appVersion' "$workdir/headlamp-gui/Chart.yaml") == "v0.17.13" ]]
}

@test "update-headlamp-gui: a new SKE GUI release leaves the Headlamp chart alone" {
  setup_update_headlamp_gui "ske-gui-v1.0.0"
  before="$(yq '.appVersion' "$REPO_ROOT/headlamp-gui/Chart.yaml")"
  run run_update_headlamp_gui
  [ "$status" -ne 0 ]
  [[ "$output" == *"No release found for ske gui"* ]]
  [[ $(yq '.appVersion' "$workdir/headlamp-gui/Chart.yaml") == "$before" ]]
}

# --- scripts/generate-templates-and-crds ---

setup_generate_templates_and_crds() {
  workdir="$(mktemp -d)"
  mkdir -p "$workdir/scripts" "$workdir/kratix/crds" "$workdir/kratix/templates" "$workdir/kratix/files"
  cp "$REPO_ROOT/scripts/generate-templates-and-crds" "$workdir/scripts/"
}

@test "generate-templates-and-crds: the chart CRDs are the distribution's CRD documents, byte for byte" {
  setup_generate_templates_and_crds
  # Kubebuilder writes lists without extra indentation and wraps long
  # descriptions over several lines; the chart must keep both as written.
  cat > "$workdir/crd-a.yaml" <<'EOF2'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: as.platform.kratix.io
spec:
  versions:
  - name: v1alpha1
    schema:
      openAPIV3Schema:
        description: A long description that controller-gen wraps over
          more than one line.
        type: object
EOF2
  cat > "$workdir/crd-b.yaml" <<'EOF2'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: bs.platform.kratix.io
spec:
  versions:
  - name: v1alpha1
EOF2
  {
    printf 'apiVersion: v1\nkind: Namespace\nmetadata:\n  name: kratix-platform-system\n---\n'
    cat "$workdir/crd-a.yaml"
    printf -- '---\napiVersion: v1\nkind: ServiceAccount\nmetadata:\n  name: kratix-platform-controller-manager\n---\n'
    cat "$workdir/crd-b.yaml"
    printf -- '---\napiVersion: apps/v1\nkind: Deployment\nmetadata:\n  name: kratix-platform-controller-manager\n'
  } > "$workdir/kratix.yaml"
  { cat "$workdir/crd-a.yaml"; echo '---'; cat "$workdir/crd-b.yaml"; } > "$workdir/expected-crds.yaml"

  run "$workdir/scripts/generate-templates-and-crds" "$workdir/kratix.yaml"
  [ "$status" -eq 0 ]
  diff "$workdir/expected-crds.yaml" "$workdir/kratix/crds/platform_kratix_io_crds.yaml"
}
