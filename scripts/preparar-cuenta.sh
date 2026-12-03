#!/usr/bin/env bash
# Preparación única e idempotente de una cuenta AWS para el operador genérico (infra.yml).
#   AWS_PROFILE=<perfil admin> bash scripts/preparar-cuenta.sh            # PLAN: lee todo, muestra qué haría y NO escribe nada (ni AWS ni GitHub)
#   AWS_PROFILE=<perfil admin> bash scripts/preparar-cuenta.sh --apply    # aplica lo que falte tras una única confirmación escrita (APLICAR)
# Pasos: bucket de estado (bootstrap/), identidad de CI (usuario IAM + una llave directa a los secretos de GitHub), roles (ci-roles/),
#        environment, variables y secretos de GitHub, y comprobación de solo lectura de Bedrock.
# Configuración: lab.env (LAB_REGION, STATE_REGION, STATE_BUCKET); una variable de entorno del mismo nombre tiene prioridad.
#   Otras entradas opcionales: SOURCE_PRINCIPAL_ARN (principal de CI distinto del usuario por defecto), EXPECTED_ACCOUNT, LAB_ENV_FILE.
#   --apply se niega si esta copia está detrás de origin/main y aborta si el plan destruye o reemplaza recursos, salvo con --permitir-destroy.
# Una identidad de CI que ya existe NO se toca: no se crean ni rotan llaves. Las llaves nuevas nunca se imprimen ni se escriben en disco.
# Solo se muestran los últimos 4 caracteres de cuenta, bucket y principal.
set -euo pipefail
apply=0; allow_destroy=0
for arg in "$@"; do
  case $arg in
    --apply) apply=1 ;;
    --permitir-destroy) allow_destroy=1 ;;
    *) echo "Argumento desconocido: $arg (usa --apply y, si hace falta, --permitir-destroy)." >&2; exit 2 ;;
  esac
done
root=$(cd "$(dirname "$0")/.." && pwd)
last4() { printf '…%s' "${1: -4}"; }
for tool in aws gh terraform python3; do command -v "$tool" >/dev/null || { echo "Falta requisito: $tool" >&2; exit 127; }; done
[[ -n ${AWS_PROFILE:-} ]] || { echo 'Define AWS_PROFILE con el perfil de administración de la cuenta.' >&2; exit 1; }

existia=(); creado=(); falta=()
ok()   { existia+=("$1"); echo "  = $1"; }
plan() { creado+=("$1"); echo "  + $1"; }
miss() { falta+=("$1"); echo "  ! $1"; }

echo '== 1. Comprobaciones =='
cfg=${LAB_ENV_FILE:-$root/lab.env}
[[ -f $cfg ]] || { echo "Falta $cfg: copia lab.env del repositorio y ajusta LAB_REGION." >&2; exit 1; }
# El archivo se lee como datos (nunca se ejecuta): solo las claves conocidas.
cfg_get() { { grep -E "^$1=" "$cfg" || true; } | tail -1 | cut -d= -f2- | sed -E "s/[[:space:]]+#.*\$//; s/^[\"']//; s/[\"']\$//; s/[[:space:]]+\$//"; }
lab_region=${LAB_REGION:-$(cfg_get LAB_REGION)}; lab_region=${lab_region:-us-east-2}
state_region=${STATE_REGION:-$(cfg_get STATE_REGION)}; state_region=${state_region:-$lab_region}
bucket=${STATE_BUCKET:-$(cfg_get STATE_BUCKET)}
for r in "$lab_region" "$state_region"; do
  [[ $r =~ ^[a-z]{2}-[a-z]+-[0-9]$ ]] || { echo "Región inválida: $r" >&2; exit 1; }
done
echo "  = configuración cargada (región del laboratorio $lab_region; región de estado $state_region)"

gh auth status >/dev/null 2>&1 || { echo 'gh no está autenticado: ejecuta gh auth login.' >&2; exit 1; }
repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
echo '  = GitHub autenticado; repositorio detectado'
read -r account arn < <(aws sts get-caller-identity --query '[Account,Arn]' --output text)
[[ $arn != *:root ]] || { echo 'No uses la cuenta root.' >&2; exit 1; }
[[ -z ${EXPECTED_ACCOUNT:-} || $EXPECTED_ACCOUNT == "$account" ]] || { echo 'Cuenta distinta de EXPECTED_ACCOUNT.' >&2; exit 1; }
echo "  = AWS: cuenta $(last4 "$account")"
bucket=${bucket:-lab-tfstate-$account-$state_region}
git -C "$root" fetch -q origin main || { echo 'No se pudo consultar origin/main.' >&2; exit 1; }
if git -C "$root" merge-base --is-ancestor origin/main HEAD; then echo '  = copia local contiene origin/main'
elif (( apply )); then
  # Aplicar IAM con código viejo puede recrear lo que un PR ya corrigió.
  echo 'Esta copia está detrás de origin/main: actualízala (git fetch y rebase o checkout de origin/main) y repite.' >&2; exit 1
else echo '  ! esta copia está detrás de origin/main (--apply se negará hasta actualizarla)'; fi

env_name=infra-lab
ci_user=devops-lab-operator
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT

echo '== 2. Bucket de estado =='
have_bucket=0
if aws s3api head-bucket --bucket "$bucket" --expected-bucket-owner "$account" >/dev/null 2>&1; then have_bucket=1; ok "bucket $(last4 "$bucket") ya existe (no se toca)"
else plan "bucket $(last4 "$bucket") en $state_region (infrastructure/bootstrap: cifrado, versionado, sin acceso público)"; fi

echo '== 3. Identidad de CI =='
have_user=0
if aws iam get-user --user-name "$ci_user" >/dev/null 2>&1; then have_user=1; ok "usuario $ci_user ya existe (no se toca; sin llaves nuevas ni rotación)"
else plan "usuario IAM $ci_user con UNA llave que va directo a los secretos de GitHub (sin imprimirla ni guardarla)"; fi
principal=${SOURCE_PRINCIPAL_ARN:-arn:aws:iam::$account:user/$ci_user}
[[ $principal =~ ^arn:aws:iam::[0-9]{12}:(user|role)/[A-Za-z0-9+=,.@_/-]+$ ]] || { echo 'SOURCE_PRINCIPAL_ARN inválido (un único usuario o rol IAM).' >&2; exit 1; }
kind=${principal#*:iam::*:}; kind=${kind%%/*}; pname=${principal##*/}
echo "  principal de confianza $(last4 "$principal")"

echo "== 4. GitHub: environment $env_name, variables y secretos =="
gh_env=0
if gh api "repos/$repo/environments/$env_name" --silent >/dev/null 2>&1; then gh_env=1; ok "environment $env_name"; else plan "environment $env_name restringido a main"; fi
declare -A want=([STATE_BUCKET]=$bucket [STATE_REGION]=$state_region [LAB_REGION]=$lab_region)
set_vars=()
for k in STATE_BUCKET STATE_REGION LAB_REGION; do
  # Si el environment o la variable no existen, gh puede imprimir el cuerpo del error: se trata como vacío.
  cur=$(gh api "repos/$repo/environments/$env_name/variables/$k" --jq .value 2>/dev/null) || cur=
  if [[ $cur == "${want[$k]}" ]]; then ok "variable $k"
  elif [[ -z $cur ]]; then set_vars+=("$k"); plan "variable $k"
  else set_vars+=("$k"); plan "variable $k (cambia de valor)"; fi
done
secrets_now=$(gh api "repos/$repo/actions/secrets" --jq '.secrets[].name' 2>/dev/null || true)
set_account_secret=0
if grep -qx AWS_ACCOUNT_ID <<<"$secrets_now"; then ok 'secreto AWS_ACCOUNT_ID (solo se comprueba que exista)'; else set_account_secret=1; plan 'secreto AWS_ACCOUNT_ID'; fi
for s in AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY; do
  if grep -qx "$s" <<<"$secrets_now"; then ok "secreto $s (solo se comprueba que exista)"
  elif (( have_user )); then miss "secreto $s: el usuario $ci_user ya existe y no se crean ni rotan llaves; créalo tú"
  else plan "secreto $s (llave nueva)"; fi
done

echo '== 5. Bedrock (solo lectura) =='
model=$(sed -nE '/variable "bedrock_model_id"/,/^}/ s/^ *default *= *"([^"]+)".*/\1/p' "$root/infrastructure/ci-roles/main.tf")
if av=$(aws bedrock get-foundation-model-availability --model-id "$model" --region "$lab_region" --output json 2>/dev/null); then
  if python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if d.get("authorizationStatus")=="AUTHORIZED" and d.get("regionAvailability")=="AVAILABLE" and d.get("entitlementAvailability")=="AVAILABLE" else 1)' <<<"$av"; then
    ok "modelo $model invocable en $lab_region"
  else miss "modelo $model no está listo en $lab_region: en la consola de Bedrock solicita acceso al modelo y repite (el script no automatiza la consola)"; fi
else miss "no se pudo comprobar Bedrock ($model en $lab_region): revisa los permisos del perfil o la disponibilidad del modelo en esa región"; fi
# Cuotas de inferencia de Nova Micro (tokens por día y tokens/solicitudes por minuto cross-region). Solo aviso: no bloquea la preparación.
if quotas=$(aws service-quotas list-service-quotas --service-code bedrock --region "$lab_region" --output json 2>/dev/null); then
  ceros=$(python3 -c 'import json,sys
for q in json.load(sys.stdin).get("Quotas", []):
    n = q.get("QuotaName", "").lower()
    if "nova micro" in n and ("tokens per day" in n or "per minute" in n) and q.get("Value") == 0: print(q["QuotaName"])' <<<"$quotas" || true)
  if [[ -n $ceros ]]; then miss 'Bedrock no podrá invocarse en esta cuenta: cuota en 0; pide aumento en Service Quotas o sáltalo'
  else ok 'cuotas de inferencia de Nova Micro sin ceros'; fi
else miss "no se pudieron consultar las cuotas de Bedrock en $lab_region (service-quotas:ListServiceQuotas): revísalas en Service Quotas"; fi

echo '== 6. ci-roles: plan =='
tf=(terraform "-chdir=$root/infrastructure/ci-roles")
vars=(-var "account_id=$account" -var "state_bucket=$bucket" -var "source_principal_arn=$principal" -var "region=$lab_region")
rc=0; destroys=0; planned=0
plan_roles() {
  "${tf[@]}" init -input=false -lockfile=readonly -no-color -backend-config="bucket=$bucket" -backend-config="region=$state_region" \
    -backend-config="key=cuentas/$account/ci-roles/terraform.tfstate" >/dev/null
  rc=0; "${tf[@]}" plan -input=false -no-color -detailed-exitcode -out="$tmp/plan" "${vars[@]}" >"$tmp/plan.txt" || rc=$?
  case $rc in
    0) ok 'roles de ci-roles al día (sin cambios)' ;;
    2) plan "ci-roles: $(grep -E '^Plan:' "$tmp/plan.txt")"; { grep -E 'will be (created|updated|destroyed|replaced)' "$tmp/plan.txt" || true; } | sed -E "s/$account/<CUENTA>/g" ;;
    *) echo 'terraform plan de ci-roles falló.' >&2; exit 1 ;;
  esac
  destroys=$(sed -nE 's/^Plan: .* ([0-9]+) to destroy.*/\1/p' "$tmp/plan.txt"); destroys=${destroys:-0}
  planned=1
}
if (( have_bucket )); then plan_roles
else plan_pendiente='ci-roles: se planifica tras crear el bucket (su estado vive en él)'; plan "$plan_pendiente"; fi

summary() {
  echo '== Resumen =='
  # Tras --apply, ci-roles ya se planificó y aplicó: el marcador deja de ser cierto.
  if (( apply && planned )) && [[ -n ${plan_pendiente:-} ]]; then
    local c=(); for x in "${creado[@]}"; do [[ $x == "$plan_pendiente" ]] || c+=("$x"); done; creado=("${c[@]+"${c[@]}"}")
  fi
  echo "Existía / sin cambios (${#existia[@]}):"; (( ${#existia[@]} )) && printf '  = %s\n' "${existia[@]}"
  if (( apply )); then echo "Creado o cambiado (${#creado[@]}):"; else echo "Se crearía con --apply (${#creado[@]}):"; fi
  (( ${#creado[@]} )) && printf '  + %s\n' "${creado[@]}"
  echo "Falta / requiere tu atención (${#falta[@]}):"; (( ${#falta[@]} )) && printf '  ! %s\n' "${falta[@]}"
  return 0
}
if (( ! apply )); then
  summary; echo 'Solo plan: no se escribió nada. Revísalo y repite con --apply (pide escribir APLICAR).'; exit 0
fi
if (( destroys > 0 && ! allow_destroy )); then
  echo "El plan destruye o reemplaza ${destroys} recurso(s) de IAM; abortado. Revisa el plan y, si es intencional, repite con --apply --permitir-destroy." >&2
  exit 1
fi

echo '== 7. Confirmación =='
# Toda escritura (S3, IAM, GitHub) queda detrás de esta única confirmación escrita.
echo "Se harán los ${#creado[@]} cambios marcados con + y se escribirá la política inline infra-<tipo>-assume de cada rol de ci-roles en $kind $(last4 "$pname")."
printf 'Escribe APLICAR para escribir en AWS y GitHub: ' >&2
read -r answer || answer=
[[ $answer == APLICAR ]] || { echo 'Cancelado.'; exit 1; }

echo '== 8. Aplicar =='
if (( ! have_bucket )); then
  # Estado local en un directorio temporal; después se migra al propio bucket y no queda nada en disco.
  # 1) Copia SIN el bloque backend: con backend "s3" declarado, terraform apply exige inicializarlo y el bucket aún no existe.
  d=$tmp/bootstrap; mkdir "$d"; cp "$root"/infrastructure/bootstrap/.terraform.lock.hcl "$d/"
  sed '/^  backend "s3" {/,/^  }/d' "$root"/infrastructure/bootstrap/main.tf >"$d/main.tf"
  ! grep -q 'backend "s3"' "$d/main.tf" || { echo 'No se pudo quitar el bloque backend de la copia de bootstrap.' >&2; exit 1; }
  btf=(terraform "-chdir=$d")
  "${btf[@]}" init -input=false -lockfile=readonly -no-color >/dev/null
  if ! "${btf[@]}" apply -input=false -auto-approve -no-color -var "state_bucket_name=$bucket" -var "region=$state_region" >"$tmp/bootstrap.txt" 2>&1; then
    sed -E "s/$account/<CUENTA>/g" "$tmp/bootstrap.txt" | grep -A8 -E 'Error' >&2 || true
    echo 'Falló la creación del bucket de estado; no se hizo nada más.' >&2; exit 1
  fi
  grep -E 'Apply complete' "$tmp/bootstrap.txt"
  # 2) Se restaura el bloque backend y el estado local se migra al propio bucket.
  cp "$root"/infrastructure/bootstrap/main.tf "$d/main.tf"
  "${btf[@]}" init -migrate-state -force-copy -input=false -no-color -backend-config="bucket=$bucket" -backend-config="region=$state_region" \
    -backend-config="key=cuentas/$account/bootstrap/terraform.tfstate" >/dev/null
  aws s3api head-bucket --bucket "$bucket" --expected-bucket-owner "$account" >/dev/null 2>&1 || { echo 'El bucket de estado no aparece tras crearlo.' >&2; exit 1; }
  echo "  bucket $(last4 "$bucket") creado y su estado migrado al propio bucket"
fi
if (( ! have_user )); then
  aws iam create-user --user-name "$ci_user" --tags Key=Lab,Value=devops-multicloud-lab >/dev/null
  aws iam wait user-exists --user-name "$ci_user"
  echo "  usuario $ci_user creado"
  # La llave pasa de la respuesta de AWS a gh por tubería y stdin: ni se imprime ni se escribe en disco.
  # Si gh falla se borra la llave recién creada para no dejarla huérfana.
  aws iam create-access-key --user-name "$ci_user" --output json | python3 -c '
import json, subprocess, sys
key = json.load(sys.stdin)["AccessKey"]
user, repo = sys.argv[1], sys.argv[2]
try:
    for name, field in (("AWS_ACCESS_KEY_ID", "AccessKeyId"), ("AWS_SECRET_ACCESS_KEY", "SecretAccessKey")):
        subprocess.run(["gh", "secret", "set", name, "--repo", repo], input=key[field], text=True, check=True, stdout=subprocess.DEVNULL)
except Exception:
    subprocess.run(["aws", "iam", "delete-access-key", "--user-name", user, "--access-key-id", key["AccessKeyId"]], check=False)
    print("No se pudo guardar la llave en GitHub; se borró la llave recién creada.", file=sys.stderr)
    sys.exit(1)
' "$ci_user" "$repo"
  echo '  llave creada y guardada directamente en los secretos de GitHub (no se muestra)'
fi
if (( ! planned )); then
  plan_roles
  if (( destroys > 0 && ! allow_destroy )); then echo 'El plan de ci-roles destruye recursos; abortado.' >&2; exit 1; fi
fi
if (( rc == 2 )); then "${tf[@]}" apply -input=false -no-color "$tmp/plan" | grep -E 'Apply complete|Error'; fi
# Los permisos se leen DESPUÉS de aplicar ci-roles: un tipo nuevo solo aparece en el estado tras el apply.
"${tf[@]}" output -json source_permissions | python3 -c 'import json,sys
for k,v in json.load(sys.stdin).items(): open(sys.argv[1]+"/"+k+".json","w").write(v)' "$tmp"
docs=("$tmp"/*.json)
for doc in "${docs[@]}"; do
  type=$(basename "$doc" .json)
  aws iam "put-$kind-policy" "--$kind-name" "$pname" --policy-name "infra-$type-assume" --policy-document "file://$doc"
  echo "  permiso sts:AssumeRole de infra-$type añadido a $kind (política infra-$type-assume; las demás no se tocan)"
done

if (( ! gh_env )); then
  echo '{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}' |
    gh api -X PUT "repos/$repo/environments/$env_name" --input - --silent
fi
if [[ $(gh api "repos/$repo/environments/$env_name/deployment-branch-policies" --jq '[.branch_policies[].name]|index("main")' 2>/dev/null || echo null) == null ]]; then
  gh api -X POST "repos/$repo/environments/$env_name/deployment-branch-policies" -f name=main -f type=branch --silent
fi
for k in ${set_vars[@]+"${set_vars[@]}"}; do
  gh api -X PATCH "repos/$repo/environments/$env_name/variables/$k" -f name="$k" -f value="${want[$k]}" --silent 2>/dev/null ||
    gh api -X POST "repos/$repo/environments/$env_name/variables" -f name="$k" -f value="${want[$k]}" --silent
done
if (( set_account_secret )); then printf '%s' "$account" | gh secret set AWS_ACCOUNT_ID --repo "$repo" >/dev/null; fi
summary
echo 'Preparación completa. Siguiente: plan del tipo con scripts/ciclo.sh o infra.yml (COMANDOS.md).'
