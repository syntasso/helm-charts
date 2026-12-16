#!/usr/bin/env bats

load helpers

gui_config() {
  printf '%s\n' "$1" | yq 'select(.kind == "ConfigMap" and .metadata.name == "gui-integration-config") | .data["gui-integration"]'
}

job() {
  printf '%s\n' "$1" | yq "select(.kind == \"Job\" and .metadata.name == \"$2\")"
}

oidc_secret() {
  printf '%s\n' "$1" | yq 'select(.kind == "Secret" and .metadata.name == "ske-gui-server-oidc")'
}

@test "gui: off by default, renders the remove Job and no SKEIntegration" {
  run helm_ske_operator
  [ "$status" -eq 0 ]

  [ -z "$(gui_config "$output")" ]
  [ -z "$(job "$output" deploy-gui-integration)" ]

  local remove
  remove="$(job "$output" remove-gui-integration)"
  [ -n "$remove" ]
  [[ $(printf '%s\n' "$remove" | yq '.metadata.annotations["helm.sh/hook"]') == "post-install,post-upgrade" ]]
  [[ $(printf '%s\n' "$remove" | yq '.metadata.annotations["helm.sh/hook-delete-policy"]') == "before-hook-creation,hook-succeeded" ]]
  local script
  script="$(printf '%s\n' "$remove" | yq '.spec.template.spec.containers[0].args[0]')"
  [[ "$script" == *"kubectl delete skeintegrations.platform.syntasso.io -l app.kubernetes.io/managed-by=ske-operator-chart --field-selector metadata.name=gui-integration --ignore-not-found"* ]]
  [[ "$script" == *"kubectl wait --for=condition=Established crd/skeintegrations.platform.syntasso.io --timeout=60s"* ]]
  local wait_line delete_line
  wait_line="$(printf '%s\n' "$script" | grep -n 'kubectl wait --for=condition=Established' | cut -d: -f1)"
  delete_line="$(printf '%s\n' "$script" | grep -n 'kubectl delete skeintegrations' | cut -d: -f1)"
  [ "$wait_line" -lt "$delete_line" ]
}

@test "gui: enabled renders the SKEIntegration, the deploy Job and no remove Job" {
  run helm_ske_operator --set guiIntegration.enabled=true
  [ "$status" -eq 0 ]

  local config
  config="$(gui_config "$output")"
  [[ $(printf '%s\n' "$config" | yq '.kind') == "SKEIntegration" ]]
  [[ $(printf '%s\n' "$config" | yq '.metadata.name') == "gui-integration" ]]
  [[ $(printf '%s\n' "$config" | yq '.spec.type') == "gui" ]]
  [[ $(printf '%s\n' "$config" | yq '.spec.version') == "$(yq '.guiIntegration.version' "$REPO_ROOT/ske-operator/values.yaml")" ]]
  [[ $(printf '%s\n' "$config" | yq '.spec.deploymentConfig.resources.limits.memory') == "1Gi" ]]
  [[ $(printf '%s\n' "$config" | yq '.spec.gui') == "null" ]]

  local deploy
  deploy="$(job "$output" deploy-gui-integration)"
  [[ $(printf '%s\n' "$deploy" | yq '.metadata.annotations["helm.sh/hook"]') == "post-install,post-upgrade" ]]
  [[ $(printf '%s\n' "$deploy" | yq '.spec.template.spec.containers[0].args[0]') == *"kubectl apply -f /etc/config/gui-integration/gui-integration.yaml"* ]]
  [[ $(printf '%s\n' "$config" | yq '.metadata.labels["app.kubernetes.io/managed-by"]') == "ske-operator-chart" ]]

  local configmap
  configmap="$(printf '%s\n' "$output" | yq 'select(.kind == "ConfigMap" and .data["gui-integration"] != null)')"
  [[ $(printf '%s\n' "$configmap" | yq '.metadata.namespace') == "kratix-platform-system" ]]
  [[ $(printf '%s\n' "$deploy" | yq '.spec.template.spec.volumes[0].configMap.name') == $(printf '%s\n' "$configmap" | yq '.metadata.name') ]]
  [[ $(printf '%s\n' "$deploy" | yq '.spec.template.spec.volumes[0].configMap.items[0].key') == "gui-integration" ]]
  local mount_path item_path
  mount_path="$(printf '%s\n' "$deploy" | yq '.spec.template.spec.containers[0].volumeMounts[] | select(.name == "gui-integration-config-volume") | .mountPath')"
  item_path="$(printf '%s\n' "$deploy" | yq '.spec.template.spec.volumes[0].configMap.items[0].path')"
  [[ "$mount_path/$item_path" == "/etc/config/gui-integration/gui-integration.yaml" ]]

  [ -z "$(job "$output" remove-gui-integration)" ]
}

@test "gui: the version must be set" {
  run helm_ske_operator --set guiIntegration.enabled=true --set guiIntegration.version=
  [ "$status" -ne 0 ]
  [[ "$output" == *"guiIntegration.version is required"* ]]
}

@test "gui: guiIntegration.config passes through to spec.gui" {
  run helm_ske_operator --set guiIntegration.enabled=true \
    --set guiIntegration.config.publicURL=https://gui.example.com \
    --set guiIntegration.config.signIn.oidc.issuerURL=https://idp.example.com \
    --set 'guiIntegration.config.signIn.oidc.groupsPrefix=oidc:' \
    --set 'guiIntegration.config.signIn.oidc.scopes={openid,groups,offline_access}'
  [ "$status" -eq 0 ]

  local config
  config="$(gui_config "$output")"
  [[ $(printf '%s\n' "$config" | yq '.spec.gui.publicURL') == "https://gui.example.com" ]]
  [[ $(printf '%s\n' "$config" | yq '.spec.gui.signIn.oidc.issuerURL') == "https://idp.example.com" ]]
  [[ $(printf '%s\n' "$config" | yq '.spec.gui.signIn.oidc.groupsPrefix') == "oidc:" ]]
  [[ $(printf '%s\n' "$config" | yq '.spec.gui.signIn.oidc.scopes[2]') == "offline_access" ]]
}

@test "gui: the OIDC client secret Secret only when a value is given" {
  run helm_ske_operator --set guiIntegration.enabled=true
  [ "$status" -eq 0 ]
  [ -z "$(oidc_secret "$output")" ]

  run helm_ske_operator --set guiIntegration.enabled=true --set guiIntegration.oidcClientSecret=s3cret
  [ "$status" -eq 0 ]
  local secret
  secret="$(oidc_secret "$output")"
  [[ $(printf '%s\n' "$secret" | yq '.metadata.namespace') == "kratix-platform-system" ]]
  [[ $(printf '%s\n' "$secret" | yq '.stringData["client-secret"]') == "s3cret" ]]

  run helm_ske_operator --set guiIntegration.oidcClientSecret=s3cret
  [ "$status" -eq 0 ]
  [ -z "$(oidc_secret "$output")" ]
}

@test "gui: operator config names the GUI image" {
  run helm_ske_operator
  [ "$status" -eq 0 ]

  [[ $(ske_operator_config "$output" | yq '.imageRegistry.guiImage') == "syntasso/ske-gui" ]]
}

@test "gui: operator config renders with values from before the GUI image existed" {
  run helm_ske_operator --set imageRegistry.guiImage=null
  [ "$status" -eq 0 ]

  [[ $(ske_operator_config "$output" | yq '.imageRegistry.guiImage') == "syntasso/ske-gui" ]]
}

@test "gui: a version that looks like a number stays a string" {
  run helm_ske_operator --set guiIntegration.enabled=true --set guiIntegration.version=1.10
  [ "$status" -eq 0 ]

  local config
  config="$(gui_config "$output")"
  [[ $(printf '%s\n' "$config" | yq '.spec.version | tag') == "!!str" ]]
  [[ $(printf '%s\n' "$config" | yq '.spec.version') == "1.10" ]]
}

@test "gui: uninstall with deleteOnUninstall removes the GUI before Kratix" {
  run helm_ske_operator --set global.skeDeployment.deleteOnUninstall=true
  [ "$status" -eq 0 ]

  local script gui_line kratix_line
  script="$(job "$output" delete-ske-deployment | yq '.spec.template.spec.containers[0].args[0]')"
  [[ "$script" == *"kubectl delete skeintegrations.platform.syntasso.io gui-integration --ignore-not-found --timeout=300s"* ]]
  gui_line="$(printf '%s\n' "$script" | grep -n 'kubectl delete skeintegrations' | cut -d: -f1)"
  kratix_line="$(printf '%s\n' "$script" | grep -n 'kubectl delete kratixes' | cut -d: -f1)"
  [ "$gui_line" -lt "$kratix_line" ]
}

# update-ske-operator-gui, run against a copy of the repo layout with a fake gh.
setup_update_script() {
  workdir="$(mktemp -d)"
  mkdir -p "$workdir/scripts" "$workdir/ske-operator" "$workdir/bin"
  cp "$REPO_ROOT/scripts/update-ske-operator-gui" "$workdir/scripts/"
  printf 'guiIntegration:\n  version: "v1.0.0"\n' > "$workdir/ske-operator/values.yaml"
  cat > "$workdir/bin/gh" <<EOF
#!/usr/bin/env bash
printf '%s\n' $1
[[ " \$* " == *" --exclude-pre-releases "* ]] || echo ske-gui-v9.0.0
EOF
  chmod +x "$workdir/bin/gh"
}

@test "update-ske-operator-gui: takes the newest 1.x or later release" {
  setup_update_script "ske-operator-v0.130.0 ske-gui-v0.17.12 ske-gui-v1.2.0 ske-gui-v1.10.0 ske-gui-v1.9.3"
  PATH="$workdir/bin:$PATH" run "$workdir/scripts/update-ske-operator-gui"
  [ "$status" -eq 0 ]
  [[ $(yq '.guiIntegration.version' "$workdir/ske-operator/values.yaml") == "v1.10.0" ]]
}

@test "update-ske-operator-gui: ignores Headlamp 0.x releases" {
  setup_update_script "ske-gui-v0.17.13 ske-gui-v0.17.12"
  PATH="$workdir/bin:$PATH" run "$workdir/scripts/update-ske-operator-gui"
  [ "$status" -ne 0 ]
  [[ "$output" == *"No ske-gui release from 1.0.0"* ]]
  [[ $(yq '.guiIntegration.version' "$workdir/ske-operator/values.yaml") == "v1.0.0" ]]
}

@test "gui: turns on Kratix's promiseAggregationRoles flag, keeping other flags" {
  run helm_ske_operator --set guiIntegration.enabled=true --set skeDeployment.featureFlags.dryRun=true
  [ "$status" -eq 0 ]
  local kratix
  kratix="$(ske_deployment_config "$output")"
  [[ $(printf '%s\n' "$kratix" | yq '.spec.featureFlags.promiseAggregationRoles') == "true" ]]
  [[ $(printf '%s\n' "$kratix" | yq '.spec.featureFlags.dryRun') == "true" ]]
}

@test "gui: the GUI needs promiseAggregationRoles, so it stays on even when set to false" {
  run helm_ske_operator --set guiIntegration.enabled=true --set skeDeployment.featureFlags.promiseAggregationRoles=false
  [ "$status" -eq 0 ]
  [[ $(ske_deployment_config "$output" | yq '.spec.featureFlags.promiseAggregationRoles') == "true" ]]
}

@test "gui: leaves promiseAggregationRoles alone while the GUI is off" {
  run helm_ske_operator
  [ "$status" -eq 0 ]
  [[ $(ske_deployment_config "$output" | yq '.spec.featureFlags') == "null" ]]
}

gui_exposure() {
  printf '%s\n' "$1" | yq "select(.kind == \"$2\" and .metadata.name == \"ske-gui-server\")"
}

@test "gui: no Ingress or Route unless asked for" {
  run helm_ske_operator --set guiIntegration.enabled=true --api-versions route.openshift.io/v1/Route
  [ "$status" -eq 0 ]
  [ -z "$(gui_exposure "$output" Ingress)" ]
  [ -z "$(gui_exposure "$output" Route)" ]
}

@test "gui: an Ingress for the GUI Service with the host, class, TLS and annotations" {
  run helm_ske_operator --set guiIntegration.enabled=true \
    --set guiIntegration.ingress.enabled=true \
    --set guiIntegration.ingress.host=gui.example.com \
    --set guiIntegration.ingress.className=nginx \
    --set guiIntegration.ingress.tlsSecretName=ske-gui-tls \
    --set 'guiIntegration.ingress.annotations.cert-manager\.io/cluster-issuer=letsencrypt'
  [ "$status" -eq 0 ]

  local ingress
  ingress="$(gui_exposure "$output" Ingress)"
  [[ $(printf '%s\n' "$ingress" | yq '.metadata.namespace') == "kratix-platform-system" ]]
  [[ $(printf '%s\n' "$ingress" | yq -o=json -I=0 '.metadata.labels') == '{"app.kubernetes.io/name":"ske-gui-server"}' ]]
  [[ $(printf '%s\n' "$ingress" | yq '.metadata.annotations["cert-manager.io/cluster-issuer"]') == "letsencrypt" ]]
  [[ $(printf '%s\n' "$ingress" | yq '.spec.ingressClassName') == "nginx" ]]
  [[ $(printf '%s\n' "$ingress" | yq -o=json -I=0 '.spec.tls') == '[{"hosts":["gui.example.com"],"secretName":"ske-gui-tls"}]' ]]
  [[ $(printf '%s\n' "$ingress" | yq -o=json -I=0 '.spec.rules') == '[{"host":"gui.example.com","http":{"paths":[{"path":"/","pathType":"Prefix","backend":{"service":{"name":"ske-gui-server","port":{"name":"http"}}}}]}}]' ]]
}

@test "gui: an Ingress needs a host" {
  run helm_ske_operator --set guiIntegration.enabled=true --set guiIntegration.ingress.enabled=true
  [ "$status" -ne 0 ]
  [[ "$output" == *"guiIntegration.ingress.host is required"* ]]
}

@test "gui: a Route with edge TLS on a cluster with the Route API" {
  run helm_ske_operator --set guiIntegration.enabled=true \
    --set guiIntegration.route.enabled=true \
    --set guiIntegration.route.host=gui.apps.example.com \
    --api-versions route.openshift.io/v1/Route
  [ "$status" -eq 0 ]

  local route
  route="$(gui_exposure "$output" Route)"
  [[ $(printf '%s\n' "$route" | yq -o=json -I=0 '.metadata.labels') == '{"app.kubernetes.io/name":"ske-gui-server"}' ]]
  [[ $(printf '%s\n' "$route" | yq -o=json -I=0 '.spec') == '{"host":"gui.apps.example.com","to":{"kind":"Service","name":"ske-gui-server"},"port":{"targetPort":"http"},"tls":{"termination":"edge","insecureEdgeTerminationPolicy":"Redirect"}}' ]]
}

@test "gui: asking for a Route on a cluster without the Route API fails with a reason" {
  run helm_ske_operator --set guiIntegration.enabled=true --set guiIntegration.route.enabled=true
  [ "$status" -ne 0 ]
  [[ "$output" == *"guiIntegration.route needs OpenShift's Route API"* ]]
}

@test "gui: no Ingress or Route while the GUI is off" {
  run helm_ske_operator --set guiIntegration.ingress.enabled=true --set guiIntegration.ingress.host=gui.example.com \
    --set guiIntegration.route.enabled=true --api-versions route.openshift.io/v1/Route
  [ "$status" -eq 0 ]
  [ -z "$(gui_exposure "$output" Ingress)" ]
  [ -z "$(gui_exposure "$output" Route)" ]
}

@test "gui: with OpenShift sign-in the Route reencrypts to oauth-proxy's https port" {
  run helm_ske_operator --set guiIntegration.enabled=true \
    --set guiIntegration.route.enabled=true \
    --set guiIntegration.config.signIn.openshift.oauthProxyImage=registry.redhat.io/openshift4/ose-oauth-proxy-rhel9:v4.18 \
    --api-versions route.openshift.io/v1/Route
  [ "$status" -eq 0 ]

  local route
  route="$(gui_exposure "$output" Route)"
  [[ $(printf '%s\n' "$route" | yq -o=json -I=0 '.spec') == '{"to":{"kind":"Service","name":"ske-gui-server"},"port":{"targetPort":"https"},"tls":{"termination":"reencrypt","insecureEdgeTerminationPolicy":"Redirect"}}' ]]
}

@test "gui: OpenShift sign-in needs the Route" {
  run helm_ske_operator --set guiIntegration.enabled=true \
    --set guiIntegration.config.signIn.openshift.oauthProxyImage=registry.redhat.io/openshift4/ose-oauth-proxy-rhel9:v4.18 \
    --api-versions route.openshift.io/v1/Route
  [ "$status" -ne 0 ]
  [[ "$output" == *"guiIntegration.config.signIn.openshift needs guiIntegration.route.enabled"* ]]
}

@test "gui: OpenShift sign-in cannot go through an Ingress" {
  run helm_ske_operator --set guiIntegration.enabled=true \
    --set guiIntegration.route.enabled=true \
    --set guiIntegration.ingress.enabled=true --set guiIntegration.ingress.host=gui.example.com \
    --set guiIntegration.config.signIn.openshift.oauthProxyImage=registry.redhat.io/openshift4/ose-oauth-proxy-rhel9:v4.18 \
    --api-versions route.openshift.io/v1/Route
  [ "$status" -ne 0 ]
  [[ "$output" == *"guiIntegration.config.signIn.openshift cannot be used with guiIntegration.ingress"* ]]
}
