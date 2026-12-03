"""Pruebas de scripts/preparar-cuenta.sh con aws, gh, terraform y git falsos; sin red ni IAM real."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parent / 'preparar-cuenta.sh'
SECRETO = 'LLAVE-SECRETA-NO-IMPRIMIR'
# Todo lo que escribe en AWS o GitHub; el modo plan no puede ejecutar ninguna de estas llamadas.
ESCRITURAS = re.compile(r'create-bucket|create-user|create-access-key|delete-access-key|put-(user|role)-policy|secret set| -X |--input|terraform .* apply ')
FAKE = r'''#!/usr/bin/env python3
import json, os, sys
tool, a = os.path.basename(sys.argv[0]), sys.argv[1:]
e = os.environ.get
open(e('FAKE_LOG'), 'a').write(tool + ' ' + ' '.join(a) + '\n')
def rc(flag): sys.exit(0 if e(flag) == '1' else 1)
if tool == 'aws':
    if a[:2] == ['sts', 'get-caller-identity']: print('123456789012 arn:aws:iam::123456789012:user/admin')
    elif a[:2] == ['s3api', 'head-bucket']:
        # El bucket existe si ya estaba o si el apply de bootstrap terminó bien.
        sys.exit(0 if e('FAKE_BUCKET') == '1' or os.path.exists(os.path.join(os.path.dirname(e('FAKE_LOG')), 'bucket-creado')) else 1)
    elif a[:2] == ['iam', 'get-user']: rc('FAKE_USER')
    elif a[:2] == ['iam', 'create-access-key']: print(json.dumps({'AccessKey': {'AccessKeyId': 'AKIAEJEMPLO', 'SecretAccessKey': ''' + repr(SECRETO) + r'''}}))
    elif a[:2] == ['service-quotas', 'list-service-quotas']:
        if e('FAKE_QUOTAS') == 'error': sys.exit(254)
        v = 0 if e('FAKE_QUOTAS') == 'cero' else 100000
        print(json.dumps({'Quotas': [{'QuotaName': 'Cross-region model inference tokens per day for Amazon Nova Micro', 'Value': v},
                                     {'QuotaName': 'Cross-region model inference requests per minute for Amazon Nova Micro', 'Value': 100},
                                     {'QuotaName': 'Otra cuota de otro modelo', 'Value': 0}]}))
    elif a[:1] == ['bedrock']: print(json.dumps({'authorizationStatus': 'AUTHORIZED', 'regionAvailability': 'AVAILABLE', 'entitlementAvailability': 'AVAILABLE'}))
elif tool == 'git':
    if 'merge-base' in a: sys.exit(int(e('FAKE_BEHIND')))
elif tool == 'gh':
    if a[:2] == ['repo', 'view']: print('o/r')
    elif a[:2] == ['secret', 'set']:
        sys.stdin.read()
        if e('FAKE_GH_SECRET_FAIL') == '1': sys.exit(1)
    elif a[0] == 'api' and a[1].endswith('/environments/infra-lab'): rc('FAKE_ENV')
    elif a[0] == 'api' and '/variables/' in a[1] and '--jq' in a:
        if e('FAKE_VARS') == '1': print({'STATE_BUCKET': 'bucket-ejemplo', 'STATE_REGION': 'us-east-2', 'LAB_REGION': 'us-east-2'}[a[1].rsplit('/', 1)[1]])
    elif a[0] == 'api' and a[1].endswith('/actions/secrets'): print('\n'.join(x for x in e('FAKE_SECRETS', '').split(',') if x))
    elif a[0] == 'api' and 'deployment-branch-policies' in a[1] and '--jq' in a: print('0')
elif tool == 'terraform':
    cmd = [x for x in a if not x.startswith('-chdir')][0]
    # Como Terraform real: con un bloque backend declarado, plan/apply exigen un init que lo haya inicializado.
    d = next((x.split('=', 1)[1] for x in a if x.startswith('-chdir=')), '.')
    tiene_backend = any('backend "s3"' in open(os.path.join(d, f)).read() for f in os.listdir(d) if f.endswith('.tf'))
    marca = os.path.join(os.path.dirname(e('FAKE_LOG')), 'init-' + d.replace('/', '_'))
    hay_bucket = e('FAKE_BUCKET') == '1' or os.path.exists(os.path.join(os.path.dirname(e('FAKE_LOG')), 'bucket-creado'))
    if cmd == 'init' and '-migrate-state' in a and not hay_bucket:
        print('Error: NoSuchBucket'); sys.exit(1)
    if cmd == 'init':
        open(marca, 'w').write('1' if tiene_backend and '-backend=false' not in a else '0')
    if cmd in ('plan', 'apply') and tiene_backend and (not os.path.exists(marca) or open(marca).read() != '1'):
        print('Error: Backend initialization required'); sys.exit(1)
    es_bootstrap = d.endswith('/bootstrap')
    if cmd == 'apply' and es_bootstrap:
        if e('FAKE_BOOT_FAIL') == '1':
            print('Error: creating S3 Bucket: AccessDenied'); sys.exit(1)
        open(os.path.join(os.path.dirname(e('FAKE_LOG')), 'bucket-creado'), 'w').write('1')
    if cmd == 'plan':
        out = next(x for x in a if x.startswith('-out=')).split('=', 1)[1]
        open(out, 'w').write('plan'); print('Plan: 1 to add, 0 to change, ' + e('FAKE_DESTROYS') + ' to destroy.'); sys.exit(int(e('FAKE_PLAN_RC')))
    if cmd == 'output':
        # Un tipo nuevo (bedrock) solo existe en el estado después del apply de ci-roles.
        applied = 'ci-roles apply ' in open(e('FAKE_LOG')).read()
        print('{"dynamodb": "{}", "rds": "{}"' + (', "bedrock": "{}"' if applied else '') + '}')
    if cmd == 'apply': print('Apply complete! Resources: 1 added')
'''
PREPARADA = dict(FAKE_BUCKET='1', FAKE_USER='1', FAKE_ENV='1', FAKE_VARS='1', FAKE_SECRETS='AWS_ACCOUNT_ID,AWS_ACCESS_KEY_ID,AWS_SECRET_ACCESS_KEY')
VACIA = dict(FAKE_BUCKET='0', FAKE_USER='0', FAKE_ENV='0', FAKE_VARS='0', FAKE_SECRETS='')


class Preparar(unittest.TestCase):
    def run_script(self, answer='', plan_rc=0, behind=0, destroys=0, extra=(), cuenta=PREPARADA, apply=True, **fake):
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            (t / 'bin').mkdir()
            for tool in ('aws', 'gh', 'terraform', 'git'):
                (t / 'bin' / tool).write_text(FAKE)
                (t / 'bin' / tool).chmod(0o755)
            log = t / 'log'
            log.write_text('')
            (t / 'lab.env').write_text('# prueba\nLAB_REGION=us-east-2\nSTATE_REGION=us-east-2\nSTATE_BUCKET=bucket-ejemplo  # comentario\n')
            env = {**os.environ, 'PATH': f'{t}/bin:{os.environ["PATH"]}', 'FAKE_LOG': str(log), 'FAKE_PLAN_RC': str(plan_rc), 'FAKE_BEHIND': str(behind),
                   'FAKE_DESTROYS': str(destroys), 'AWS_PROFILE': 'x', 'LAB_ENV_FILE': str(t / 'lab.env'), **cuenta, **fake}
            for k in ('LAB_REGION', 'STATE_REGION', 'STATE_BUCKET', 'SOURCE_PRINCIPAL_ARN'):
                env.pop(k, None)
            p = subprocess.run(['bash', str(SCRIPT), *(['--apply'] if apply else []), *extra], input=answer, capture_output=True, text=True, env=env)
            return p, log.read_text()

    # --- modo plan: cero escrituras ---
    def test_plan_no_escribe_nada_ni_en_cuenta_vacia_ni_en_preparada(self):
        for nombre, cuenta in (('vacía', VACIA), ('preparada', PREPARADA)):
            with self.subTest(cuenta=nombre):
                p, calls = self.run_script(cuenta=cuenta, apply=False, plan_rc=2)
                self.assertEqual(p.returncode, 0, p.stderr)
                self.assertIsNone(ESCRITURAS.search(calls), calls)
                self.assertNotIn('APLICAR', p.stderr)
                self.assertIn('no se escribió nada', p.stdout)

    def test_plan_de_cuenta_preparada_dice_sin_cambios(self):
        p, _ = self.run_script(cuenta=PREPARADA, apply=False)
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIn('Se crearía con --apply (0)', p.stdout)
        self.assertIn('Falta / requiere tu atención (0)', p.stdout)

    def test_plan_de_cuenta_vacia_lista_todo_lo_que_crearia(self):
        p, calls = self.run_script(cuenta=VACIA, apply=False)
        for esperado in ('bucket', 'usuario IAM devops-lab-operator', 'environment infra-lab', 'variable STATE_BUCKET', 'secreto AWS_ACCOUNT_ID', 'secreto AWS_SECRET_ACCESS_KEY'):
            self.assertIn(esperado, p.stdout)
        # Sin bucket no hay estado donde planificar ci-roles.
        self.assertNotRegex(calls, r'terraform .*ci-roles plan')

    # --- cuotas de Bedrock: solo aviso ---
    def test_cuota_de_bedrock_en_cero_avisa_sin_bloquear(self):
        p, calls = self.run_script(cuenta=PREPARADA, apply=False, FAKE_QUOTAS='cero')
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIn('Bedrock no podrá invocarse en esta cuenta: cuota en 0; pide aumento en Service Quotas o sáltalo', p.stdout)
        self.assertIn('service-quotas list-service-quotas --service-code bedrock --region us-east-2', calls)
        self.assertIn('Falta / requiere tu atención (1)', p.stdout)

    def test_cuota_de_bedrock_con_valor_no_avisa(self):
        p, _ = self.run_script(cuenta=PREPARADA, apply=False)
        self.assertNotIn('cuota en 0', p.stdout)
        self.assertIn('Falta / requiere tu atención (0)', p.stdout)

    def test_cuota_de_bedrock_ilegible_es_aviso_no_error(self):
        p, _ = self.run_script(cuenta=PREPARADA, apply=False, FAKE_QUOTAS='error')
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIn('no se pudieron consultar las cuotas de Bedrock', p.stdout)

    def test_resumen_del_apply_no_lista_el_marcador_de_ci_roles_pendiente(self):
        p, _ = self.run_script('APLICAR\n', plan_rc=2, cuenta=VACIA)
        self.assertEqual(p.returncode, 0, p.stderr)
        resumen = p.stdout.split('== Resumen ==')[1]
        self.assertNotIn('se planifica tras crear el bucket', resumen)
        self.assertIn('ci-roles: Plan:', resumen)
        plan = self.run_script(cuenta=VACIA, apply=False)[0]
        self.assertIn('se planifica tras crear el bucket', plan.stdout)

    # --- cuenta vacía: crea todo ---
    def test_cuenta_vacia_crea_bucket_identidad_roles_y_github_en_orden(self):
        p, calls = self.run_script('APLICAR\n', plan_rc=2, cuenta=VACIA)
        self.assertEqual(p.returncode, 0, p.stderr)
        orden = [calls.index(x) for x in ('apply -input=false -auto-approve', 'iam create-user', 'iam create-access-key', 'ci-roles plan', 'ci-roles apply', 'put-user-policy')]
        self.assertEqual(orden, sorted(orden), calls)
        self.assertIn('init -migrate-state', calls)
        self.assertIn('secret set AWS_ACCESS_KEY_ID --repo o/r', calls)
        self.assertIn('secret set AWS_SECRET_ACCESS_KEY --repo o/r', calls)
        self.assertIn('secret set AWS_ACCOUNT_ID --repo o/r', calls)
        self.assertIn('-X PUT repos/o/r/environments/infra-lab', calls)
        for k in ('STATE_BUCKET', 'STATE_REGION', 'LAB_REGION'):
            self.assertIn(f'variables/{k}', calls)
        self.assertEqual(calls.count('put-user-policy'), 3)

    def test_si_falla_el_bucket_se_detiene_antes_de_crear_identidad(self):
        p, calls = self.run_script('APLICAR\n', plan_rc=2, cuenta=VACIA, FAKE_BOOT_FAIL='1')
        self.assertNotEqual(p.returncode, 0)
        self.assertIn('Falló la creación del bucket', p.stderr)
        self.assertNotIn('init -migrate-state', calls)
        self.assertNotIn('iam create-user', calls)

    def test_la_llave_nunca_se_imprime_ni_se_registra(self):
        p, calls = self.run_script('APLICAR\n', plan_rc=2, cuenta=VACIA)
        for texto in (p.stdout, p.stderr, calls):
            self.assertNotIn(SECRETO, texto)
            self.assertNotIn('AKIAEJEMPLO', texto.replace('--access-key-id AKIAEJEMPLO', ''))

    def test_si_gh_falla_se_borra_la_llave_recien_creada(self):
        p, calls = self.run_script('APLICAR\n', plan_rc=2, cuenta=VACIA, FAKE_GH_SECRET_FAIL='1')
        self.assertEqual(p.returncode, 1)
        self.assertIn('delete-access-key --user-name devops-lab-operator --access-key-id AKIAEJEMPLO', calls)
        self.assertNotIn(SECRETO, p.stdout + p.stderr)

    # --- cuenta preparada: no hace nada salvo las políticas de assume ---
    def test_cuenta_preparada_no_crea_nada(self):
        p, calls = self.run_script('APLICAR\n', plan_rc=0)
        self.assertEqual(p.returncode, 0, p.stderr)
        for prohibido in ('create-bucket', 'create-user', 'create-access-key', 'secret set', ' -X ', '-auto-approve', ' apply '):
            self.assertNotIn(prohibido, calls)
        self.assertEqual(calls.count('put-user-policy'), 2)

    # --- usuario de CI existente ---
    def test_usuario_existente_no_recibe_llaves_ni_se_toca(self):
        p, calls = self.run_script('APLICAR\n', cuenta={**PREPARADA, 'FAKE_SECRETS': 'AWS_ACCOUNT_ID', 'FAKE_VARS': '0'})
        self.assertEqual(p.returncode, 0, p.stderr)
        for prohibido in ('create-user', 'create-access-key', 'delete-access-key', 'secret set AWS_ACCESS', 'secret set AWS_SECRET'):
            self.assertNotIn(prohibido, calls)
        self.assertIn('Falta / requiere tu atención (2)', p.stdout)
        self.assertIn('no se crean ni rotan llaves', p.stdout)

    # --- salvaguardas heredadas ---
    def test_sin_confirmacion_no_escribe_nada(self):
        for rc in (0, 2):
            for answer in ('', 'no\n'):
                with self.subTest(rc=rc, answer=answer):
                    p, calls = self.run_script(answer, rc, cuenta=VACIA)
                    self.assertEqual(p.returncode, 1, p.stderr)
                    self.assertIsNone(ESCRITURAS.search(calls), calls)

    def test_con_cambios_aplica_roles_y_politicas_tras_confirmar(self):
        p, calls = self.run_script('APLICAR\n', 2)
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIn('Escribe APLICAR', p.stderr)
        # Los permisos se leen tras el apply: el tipo nuevo (bedrock) no se omite en la primera pasada.
        self.assertEqual(calls.count('put-user-policy'), 3)
        self.assertIn('infra-bedrock-assume', calls)
        self.assertLess(calls.index('ci-roles apply '), calls.index('output -json source_permissions'))

    def test_se_niega_si_la_copia_esta_detras_de_origin_main(self):
        p, calls = self.run_script('APLICAR\n', 2, behind=1)
        self.assertEqual(p.returncode, 1)
        self.assertIn('detrás de origin/main', p.stderr)
        self.assertIsNone(ESCRITURAS.search(calls), calls)

    def test_aborta_con_destroys_salvo_permitir_destroy(self):
        p, calls = self.run_script('APLICAR\n', 2, destroys=1)
        self.assertEqual(p.returncode, 1)
        self.assertIn('--permitir-destroy', p.stderr)
        self.assertIsNone(ESCRITURAS.search(calls), calls)
        p, calls = self.run_script('APLICAR\n', 2, destroys=1, extra=('--permitir-destroy',))
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertRegex(calls, r'terraform .* apply ')

    def test_falta_el_archivo_de_configuracion(self):
        p, _ = self.run_script(apply=False, LAB_ENV_FILE='/no/existe')
        self.assertEqual(p.returncode, 1)
        self.assertIn('Falta', p.stderr)


if __name__ == '__main__':
    unittest.main()
