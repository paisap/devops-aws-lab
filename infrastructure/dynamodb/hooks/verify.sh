#!/usr/bin/env bash
# Verify propio de DynamoDB: cada tabla del estado existe según describe-table.
# Emite «RESULTADO: …» por tabla (el motor imprime esas líneas; sin ARNs ni ID de cuenta).
# Entorno: AWS_DEFAULT_REGION, DEPLOYMENT_NAME y STATE_JSON (estado de Terraform en JSON).
set -euo pipefail
python3 - "$STATE_JSON" <<'PY' | while IFS= read -r table; do
import json, sys
for r in json.load(open(sys.argv[1]))['values']['root_module']['resources']:
    if r['type'] == 'aws_dynamodb_table':
        print(r['values']['name'])
PY
  status=$(aws dynamodb describe-table --table-name "$table" --query Table.TableStatus --output text)
  [[ $status == ACTIVE ]]
  echo "RESULTADO: dynamodb tabla $table $status"
done
