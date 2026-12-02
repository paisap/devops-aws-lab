#!/usr/bin/env bash
# Verify propio de Bedrock: cada perfil del estado está ACTIVE (APPLICATION) y responde a cuatro invocaciones reales:
# converse y invoke-model (CLI) y converse-stream (boto3, inferencia en streaming).
# Se conservan converse, invoke-model y converse-stream hasta validar en una cuenta nueva cuál de ellas marca la actividad
# del widget «Explore AWS» de la consola (en la cuenta del propietario la marcaron ConverseStream e InvokeModel, no Converse).
# Costo estimado por verify: tres llamadas de ~10 tokens de entrada y máx. 10 de salida por perfil con Nova Micro
# (precios de lista ~0,035 USD/M tokens de entrada y ~0,14 USD/M de salida: < 0,00003 USD por perfil, <= 0,00009 USD con 3).
# Confirmar tarifas vigentes en https://aws.amazon.com/bedrock/pricing/. El motor solo imprime las líneas RESULTADO: de este hook;
# el costo se informa en la parada previa al verify (COMANDOS.md).
# boto3 se instala solo si falta, en un venv temporal dentro del hook (se borra al salir).
# Emite «RESULTADO: …» por perfil (el motor imprime esas líneas; nunca el ARN).
# Entorno: AWS_DEFAULT_REGION, DEPLOYMENT_NAME y STATE_JSON (estado de Terraform en JSON).
set -euo pipefail
work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
py=python3
if ! python3 -c 'import boto3' 2>/dev/null; then
  python3 -m venv "$work/venv"
  "$work/venv/bin/pip" install --quiet --disable-pip-version-check 'boto3>=1.35,<2'
  py="$work/venv/bin/python"
fi
messages='[{"role":"user","content":[{"text":"Responde OK"}]}]'
body='{"messages":[{"role":"user","content":[{"text":"Responde OK"}]}],"inferenceConfig":{"maxTokens":10,"temperature":0}}'
python3 - "$STATE_JSON" <<'PY' | while IFS=' ' read -r arn pname; do
import json, sys
for r in json.load(open(sys.argv[1]))['values']['root_module']['resources']:
    if r['type'] == 'aws_bedrock_inference_profile':
        print(r['values']['arn'], r['values']['name'])
PY
  [[ $(aws bedrock get-inference-profile --inference-profile-identifier "$arn" --query '[status,type]' --output text) == $'ACTIVE\tAPPLICATION' ]]
  # 1. converse (CLI)
  reply=$(aws bedrock-runtime converse --model-id "$arn" --messages "$messages" \
    --inference-config '{"maxTokens":10,"temperature":0}' \
    --query 'output.message.content[0].text' --output text)
  [[ -n $reply && $reply != None ]]
  # 2. invoke-model (CLI)
  aws bedrock-runtime invoke-model --model-id "$arn" --body "$body" --cli-binary-format raw-in-base64-out "$work/out.json" >/dev/null
  [[ -n $("$py" -c 'import json,sys; print(json.load(open(sys.argv[1]))["output"]["message"]["content"][0]["text"])' "$work/out.json") ]]
  # 3. converse-stream (boto3): debe llegar al menos un fragmento de texto
  "$py" - "$arn" "$AWS_DEFAULT_REGION" <<'PY'
import sys, boto3
arn, region = sys.argv[1:3]
resp = boto3.client('bedrock-runtime', region_name=region).converse_stream(
    modelId=arn, messages=[{'role': 'user', 'content': [{'text': 'Responde OK'}]}],
    inferenceConfig={'maxTokens': 10, 'temperature': 0})
text = ''.join(e['contentBlockDelta']['delta'].get('text', '') for e in resp['stream'] if 'contentBlockDelta' in e)
sys.exit(0 if text.strip() else 1)
PY
  echo "RESULTADO: bedrock perfil $pname ACTIVE, 3/3 invocaciones OK"
done
