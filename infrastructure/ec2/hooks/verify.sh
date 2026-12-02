#!/usr/bin/env bash
# Verify propio de EC2: cada instancia del estado está running y SSM la ve Online (PingStatus).
# El registro en SSM tarda unos minutos tras el arranque: se reintenta hasta ~7 minutos por instancia.
# Emite «RESULTADO: …» por instancia (el motor imprime esas líneas).
# Entorno: AWS_DEFAULT_REGION, DEPLOYMENT_NAME y STATE_JSON (estado de Terraform en JSON).
set -euo pipefail
python3 - "$STATE_JSON" <<'PY' | while IFS= read -r id; do
import json, sys
for r in json.load(open(sys.argv[1]))['values']['root_module']['resources']:
    if r['type'] == 'aws_instance':
        print(r['values']['id'])
PY
  [[ $(aws ec2 describe-instances --instance-ids "$id" --query 'Reservations[0].Instances[0].State.Name' --output text) == running ]]
  online=0
  for _ in $(seq 1 28); do
    ping=$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$id" \
      --query 'InstanceInformationList[0].PingStatus' --output text)
    if [[ $ping == Online ]]; then online=1; break; fi
    sleep 15
  done
  [[ $online == 1 ]]
  echo "RESULTADO: ec2 $id running, SSM Online"
done
