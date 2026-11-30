#!/usr/bin/env bash
# Verify propio: cada presupuesto del estado existe, es mensual y de costo (describe-budget).
# Entorno: DEPLOYMENT_NAME y STATE_JSON. AWS Budgets se consulta en us-east-1.
set -euo pipefail
account=$(aws sts get-caller-identity --query Account --output text)
python3 - "$STATE_JSON" <<'PY' | while IFS= read -r budget; do
import json, sys
for r in json.load(open(sys.argv[1]))['values']['root_module']['resources']:
    if r['type'] == 'aws_budgets_budget':
        print(r['values']['name'])
PY
  aws --region us-east-1 budgets describe-budget --account-id "$account" --budget-name "$budget" \
    --query 'Budget.[BudgetType,TimeUnit]' --output text | grep -qx $'COST\tMONTHLY'
done
