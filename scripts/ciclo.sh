#!/usr/bin/env bash
# Ciclo de un tipo del patrón genérico desde la terminal: dispara infra.yml con gh, identifica SU run
# (run-name + ID mayor que el último run previo al disparo, nunca «el último»), lo espera e imprime ID y resultado.
# Solo necesita gh autenticado; sin credenciales AWS locales. Uso: scripts/ciclo.sh ayuda
set -euo pipefail
cd "$(dirname "$0")/.."
WORKFLOW=infra.yml
POLL=${CICLO_POLL:-5}          # segundos entre consultas
FIND_TRIES=${CICLO_FIND_TRIES:-36}

die() { echo "ciclo.sh: $*" >&2; exit 1; }
usage() {
  cat <<'USO'
scripts/ciclo.sh plan <tipo> <name> [count]
scripts/ciclo.sh apply <plan_run_id>          # tipo y name salen del run de plan; nunca count
scripts/ciclo.sh verify <tipo> <name>
scripts/ciclo.sh plan-destroy <tipo> <name> [count]
scripts/ciclo.sh destroy <plan_run_id>        # tipo y name salen del run de plan-destroy
scripts/ciclo.sh evidencia <tipo> <name>      # tabla de runs
<tipo> = carpeta bajo infrastructure/ (p. ej. dynamodb). apply y destroy requieren el «sí» del propietario.
USO
}
check_tipo() { [[ ${1:-} =~ ^[a-z][a-z0-9-]{0,39}$ ]] || die "tipo inválido: ${1:-}"; }
check_name() { [[ ${1:-} =~ ^[a-z][a-z0-9]{1,19}$ ]] || die "name inválido: ${1:-}"; }
check_id()   { [[ ${1:-} =~ ^[0-9]+$ ]] || die "plan_run_id debe ser numérico"; }
check_count() { [[ -z ${1:-} || $1 =~ ^[1-9][0-9]*$ ]] || die "count inválido: $1"; }
# Dispara y devuelve el ID del run propio: título exacto e ID mayor que el último run del workflow antes del disparo.
# Los IDs de GitHub crecen con el tiempo, así que no depende del reloj local (en WSL puede ir adelantado).
disparar() {
  local op=$1 tipo=$2 name=$3; shift 3
  local title="$op infrastructure/$tipo/$name" last
  last=$(gh run list --workflow "$WORKFLOW" --limit 1 --json databaseId --jq '.[0].databaseId // 0')
  gh workflow run "$WORKFLOW" --ref main -f "directory=infrastructure/$tipo" -f "name=$name" -f "operation=$op" "$@" >&2
  local i id
  for ((i = 0; i < FIND_TRIES; i++)); do
    id=$(gh run list --workflow "$WORKFLOW" --event workflow_dispatch --limit 30 --json databaseId,displayTitle |
      python3 -c "
import json,sys
title,last=sys.argv[1],int(sys.argv[2])
ids=[r['databaseId'] for r in json.load(sys.stdin) if r['displayTitle']==title and r['databaseId']>last]
print(min(ids) if ids else '')" "$title" "$last")
    [[ -n $id ]] && { echo "$id"; return; }
    sleep "$POLL"
  done
  die "no apareció el run de «$title» tras el disparo"
}

esperar() {
  local id=$1 title=$2 conclusion
  echo "Run $id ($title)" >&2
  gh run watch "$id" --exit-status >&2 || true
  # Justo tras `gh run watch` la conclusión a veces llega vacía: se reintenta la lectura antes de darla por perdida.
  local i
  for ((i = 0; i < ${CICLO_CONCLUSION_TRIES:-6}; i++)); do
    conclusion=$(gh run view "$id" --json conclusion |
      python3 -c "import json,sys;print(json.load(sys.stdin)['conclusion'] or '')")
    [[ -n $conclusion ]] && break
    sleep "$POLL"
  done
  conclusion=${conclusion:-sin-conclusion}
  echo "run_id=$id resultado=$conclusion"
  [[ $conclusion == success ]] || die "el run $id terminó con «$conclusion»"
}

# título del run de plan -> operación, directorio y name
datos_plan() {
  local id=$1 esperado=$2 info
  info=$(gh run view "$id" --json displayTitle,conclusion)
  python3 -c "
import json,re,sys
r=json.loads(sys.argv[1]); esperado=sys.argv[2]
m=re.fullmatch(r'(plan|plan-destroy) infrastructure/([a-z][a-z0-9-]{0,39})/([a-z][a-z0-9]{1,19})', r['displayTitle'])
if not m: sys.exit('el run no es un plan de infra.yml')
if m[1]!=esperado: sys.exit(f'el run es de {m[1]}, se esperaba {esperado}')
if r['conclusion']!='success': sys.exit('el run de plan no terminó con éxito')
print(m[2], m[3])" "$info" "$esperado" || die "run $id no válido para ${esperado/plan/apply}"
}

cmd=${1:-ayuda}; shift || true
case $cmd in
  plan|plan-destroy)
    tipo=${1:-}; name=${2:-}; count=${3:-}
    check_tipo "$tipo"; check_name "$name"; check_count "$count"
    args=(); [[ -n $count ]] && args=(-f "count=$count")
    id=$(disparar "$cmd" "$tipo" "$name" ${args[@]+"${args[@]}"})
    esperar "$id" "$cmd $tipo/$name"
    if gh run view "$id" --log 2>/dev/null | grep -Eq '(^|[^0-9])0 cambios'; then
      echo '0 cambios'
      [[ $cmd == plan ]] && echo 'no hace falta apply; sigue con verify'
    fi
    echo "Siguiente: revisar el resumen del run y pedir el «sí» del propietario para plan_run_id=$id" ;;
  verify)
    tipo=${1:-}; name=${2:-}; check_tipo "$tipo"; check_name "$name"
    id=$(disparar verify "$tipo" "$name")
    esperar "$id" "verify $tipo/$name" ;;
  apply|destroy)
    pid=${1:-}; check_id "$pid"
    [[ $cmd == apply ]] && { plan_op=plan; word=APLICAR; } || { plan_op=plan-destroy; word=DESTRUIR; }
    read -r tipo name < <(datos_plan "$pid" "$plan_op")
    # sin count: apply y destroy usan el del plan
    id=$(disparar "$cmd" "$tipo" "$name" -f "confirmation=$word:$tipo/$name" -f "plan_run_id=$pid")
    esperar "$id" "$cmd $tipo/$name" ;;
  evidencia)
    tipo=${1:-}; name=${2:-}; check_tipo "$tipo"; check_name "$name"
    gh run list --workflow "$WORKFLOW" --limit 100 --json databaseId,displayTitle,conclusion,createdAt,url |
      python3 -c "
import json,sys
suf=f' infrastructure/{sys.argv[1]}/{sys.argv[2]}'
rows=[r for r in json.load(sys.stdin) if r['displayTitle'].endswith(suf)]
print('| Operación | Run | Resultado | Fecha (UTC) |\n|---|---|---|---|')
for r in sorted(rows, key=lambda r: r['createdAt']):
    print(f\"| {r['displayTitle'].split(' ')[0]} | [{r['databaseId']}]({r['url']}) | {r['conclusion'] or 'en curso'} | {r['createdAt']} |\")" "$tipo" "$name" ;;
  ayuda|-h|--help) usage ;;
  *) usage >&2; die "subcomando desconocido: $cmd" ;;
esac
