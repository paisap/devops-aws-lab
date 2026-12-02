#!/usr/bin/env bash
# Verify propio de lambda: cada función del estado está Active y su Function URL responde 200 con «Hola mundo» (curl).
# Emite «RESULTADO: …» por función y por URL (el motor imprime esas líneas; la URL pública ya la muestra el motor).
# Entorno: AWS_DEFAULT_REGION, DEPLOYMENT_NAME y STATE_JSON (estado de Terraform en JSON).
set -euo pipefail
python3 - "$STATE_JSON" <<'PY' | while IFS=' ' read -r kind value; do
import json, sys
for r in json.load(open(sys.argv[1]))['values']['root_module']['resources']:
    if r['type'] == 'aws_lambda_function':
        print('fn', r['values']['function_name'])
    elif r['type'] == 'aws_lambda_function_url':
        print('url', r['values']['function_url'])
PY
  if [[ $kind == fn ]]; then
    [[ $(aws lambda get-function-configuration --function-name "$value" --query State --output text) == Active ]]
    echo "RESULTADO: lambda función $value Active"
  else
    # El permiso público tarda unos segundos en propagarse: se reintenta hasta ~1 minuto.
    ok=0
    for _ in $(seq 1 12); do
      resp=$(curl -sS --max-time 10 -w '\n%{http_code}' "$value" 2>/dev/null || true)
      if [[ ${resp##*$'\n'} == 200 && $resp == *"Hola mundo"* ]]; then ok=1; break; fi
      sleep 5
    done
    [[ $ok == 1 ]]
    echo 'RESULTADO: lambda URL pública HTTP 200 "Hola mundo"'
  fi
done
