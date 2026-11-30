#!/usr/bin/env bash
# Ejecutar desde cualquier directorio; sin backend, perfil AWS ni archivos locales no versionados.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
# git y tar son imprescindibles (copia limpia del worktree). Las demás herramientas
# solo omiten su sección, con aviso visible y resumen final.
for tool in git tar; do
  command -v "$tool" >/dev/null || { echo "Falta requisito: $tool" >&2; exit 127; }
done
have() { command -v "$1" >/dev/null 2>&1; }
ran=(); skipped=()
skip() { printf '\n!! OMITIDO: %s (falta %s)\n' "$1" "$2" >&2; skipped+=("$1 [falta $2]"); }
umask 077
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/src" "$tmp/home" "$tmp/plugin-cache"
cd "$root"
git ls-files -z -- scripts infrastructure |
  tar -cf - --null -T - | tar -xf - -C "$tmp/src"
cd "$tmp/src"
run() {
  local label=$1; shift
  printf '\n== %s ==\n' "$label"
  env -i PATH="$PATH" HOME="$tmp/home" PYTHONDONTWRITEBYTECODE=1 AWS_EC2_METADATA_DISABLED=true TF_IN_AUTOMATION=1 TF_INPUT=0 CHECKPOINT_DISABLE=1 TF_PLUGIN_CACHE_DIR="$tmp/plugin-cache" "$@" || {
    local rc=$?; printf 'FALLO: %s (código %s)\n' "$label" "$rc" >&2; exit "$rc";
  }
  ran+=("$label")
}
for suite in scripts/test_infra.py scripts/test_lambda_zip.py scripts/test_preparar_cuenta.py; do
  if ! have python3; then skip "$suite" python3
  else run "$suite" python3 "$suite" -v; fi
done
modules=(bootstrap dynamodb bedrock ec2 cost-budget lambda ci-roles)
init=(-backend=false -input=false -lockfile=readonly)
if [[ -n ${TF_LOCAL_PROVIDER_DIR:-} ]]; then init+=("-plugin-dir=${TF_LOCAL_PROVIDER_DIR}"); fi
for module in "${modules[@]}"; do
  cd "$tmp/src/infrastructure/$module"
  if ! have terraform; then skip "$module / fmt, init, validate y test" terraform; continue; fi
  run "$module / fmt" terraform fmt -check -recursive
  run "$module / init local" terraform init "${init[@]}"
  run "$module / validate" terraform validate -no-color
  run "$module / test simulado" terraform test -no-color
done
printf '\n== Resumen ==\nEjecutadas: %d\nOmitidas: %d\n' "${#ran[@]}" "${#skipped[@]}"
if (( ${#skipped[@]} )); then
  printf '  - %s\n' "${skipped[@]}"
  echo 'OK PARCIAL: lo ejecutado pasó, pero hubo secciones omitidas; instalar lo que falta (scripts/install-tools.sh).'
else
  echo 'OK: suites locales y siete módulos Terraform.'
fi
