import contextlib
import io
import json
from pathlib import Path
import re
import tempfile
import unittest
from unittest import mock

import infra as im

CFG = {'region': 'us-east-2', 'environment': 'lab', 'name': 'demo', 'role_name': 'infra-dynamodb-ci', 'count': 1,
       'allowed': {'resource_types': ['aws_dynamodb_table'], 'max_count': 3}}


def plan(*changes):
    return {'resource_changes': [{'mode': 'managed', 'type': t, 'change': {'actions': a}} for t, a in changes]}


class Directorio(unittest.TestCase):
    def test_directorio_invalido(self):
        for bad in ('/etc', 'infrastructure/../scripts', '../x', 'scripts', 'infrastructure', 'infrastructure/dynamodb/tests',
                    'infrastructure/ci-roles', 'infrastructure/no-existe'):
            with self.subTest(bad), self.assertRaises(ValueError):
                im.resolve_dir(bad)

    def test_directorio_valido_y_clave_de_estado(self):
        d = im.resolve_dir('infrastructure/dynamodb')
        cfg = im.load_config(d)
        deployment, key = im.target(d, cfg, 'demo', '123456789012')
        self.assertEqual(deployment, 'dynamodb/demo')
        self.assertEqual(key, 'cuentas/123456789012/us-east-2/lab/dynamodb/demo/terraform.tfstate')
        self.assertNotEqual(key, im.target(d, cfg, 'otro', '123456789012')[1])

    def test_configuracion_invalida(self):
        with tempfile.TemporaryDirectory() as t:
            d = Path(t)
            for bad in ({**CFG, 'extra': 1}, {**CFG, 'count': 4}, {**CFG, 'count': True}, {**CFG, 'region': 'mars'},
                        {**CFG, 'allowed': {'resource_types': ['aws_*'], 'max_count': 3}}):
                (d / 'resource.json').write_text(json.dumps(bad))
                with self.subTest(bad), self.assertRaises(ValueError):
                    im.load_config(d)
            (d / 'resource.json').write_text(json.dumps(CFG))
            self.assertEqual(im.load_config(d)['count'], 1)


class Region(unittest.TestCase):
    """La región es genérica: resource.json la fija si la trae; si no, LAB_REGION (por defecto us-east-2)."""

    def cargar(self, cfg, env):
        with tempfile.TemporaryDirectory() as t:
            (Path(t) / 'resource.json').write_text(json.dumps(cfg))
            return im.load_config(Path(t), env)['region']

    def test_precedencia(self):
        sin = {k: v for k, v in CFG.items() if k != 'region'}
        self.assertEqual(self.cargar(sin, {}), 'us-east-2')
        self.assertEqual(self.cargar(sin, {'LAB_REGION': ''}), 'us-east-2')
        self.assertEqual(self.cargar(sin, {'LAB_REGION': 'eu-west-1'}), 'eu-west-1')
        self.assertEqual(self.cargar({**CFG, 'region': 'us-east-1'}, {'LAB_REGION': 'eu-west-1'}), 'us-east-1')

    def test_lab_region_invalida(self):
        sin = {k: v for k, v in CFG.items() if k != 'region'}
        with self.assertRaises(ValueError):
            self.cargar(sin, {'LAB_REGION': 'mars'})

    def test_ningun_tipo_fija_region_salvo_global(self):
        fijas = {d.parent.name: json.loads(d.read_text())['region']
                 for d in Path(im.__file__).resolve().parents[1].glob('infrastructure/*/resource.json')
                 if 'region' in json.loads(d.read_text())}
        self.assertEqual(fijas, {'cost-budget': 'us-east-1'})


class Plan(unittest.TestCase):
    def test_plan_correcto_cualquier_cantidad_hasta_max(self):
        for n in (1, 3):
            res = im.validate_plan(plan(*[('aws_dynamodb_table', ['create'])] * n), 'plan', CFG)
            self.assertEqual(res, {('aws_dynamodb_table', 'create'): n})

    def test_tipo_no_permitido(self):
        with self.assertRaisesRegex(ValueError, 'no permitido'):
            im.validate_plan(plan(('aws_dynamodb_table', ['create']), ('aws_s3_bucket', ['create'])), 'plan', CFG)

    def test_mas_instancias_que_max_count(self):
        with self.assertRaisesRegex(ValueError, 'max_count'):
            im.validate_plan(plan(*[('aws_dynamodb_table', ['create'])] * 4), 'plan', CFG)

    def test_eliminacion_fuera_de_destroy(self):
        for actions in (['delete'], ['delete', 'create']):
            with self.subTest(actions), self.assertRaisesRegex(ValueError, 'Eliminación'):
                im.validate_plan(plan(('aws_dynamodb_table', actions)), 'apply', CFG)
        self.assertEqual(im.validate_plan(plan(*[('aws_dynamodb_table', ['delete'])] * 5), 'plan-destroy', CFG),
                         {('aws_dynamodb_table', 'delete'): 5})
        with self.assertRaises(ValueError):
            im.validate_plan(plan(('aws_dynamodb_table', ['create'])), 'destroy', CFG)


class Cantidad(unittest.TestCase):
    def test_count_por_input(self):
        self.assertEqual(im.resolve_count(CFG, '2'), 2)
        self.assertEqual(im.resolve_count(CFG, '3'), 3)

    def test_count_por_defecto(self):
        for raw in (None, '', '  '):
            self.assertEqual(im.resolve_count(CFG, raw), CFG['count'])

    def test_count_fuera_de_rango_rechazado(self):
        for bad in ('0', '4', '-1', '1.5', 'dos', '1000', '2; rm'):
            with self.subTest(bad), self.assertRaises(ValueError):
                im.resolve_count(CFG, bad)

    def test_cli_rechaza_count_mayor_que_max_en_emit_target(self):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            rc = im.cli(['--dir', 'infrastructure/dynamodb', '--name', 'demo2', '--operation', 'plan', '--count', '4', '--emit-target'])
        self.assertEqual(rc, 1)
        self.assertRegex(err.getvalue(), 'max_count')

    def test_apply_y_destroy_no_aceptan_count(self):
        env = {'EXPECTED_ACCOUNT': '123456789012', 'STATE_BUCKET': 'bucket-ejemplo', 'STATE_REGION': 'us-east-2'}
        for op, conf in (('apply', 'APLICAR:dynamodb/demo2'), ('destroy', 'DESTRUIR:dynamodb/demo2')):
            err = io.StringIO()
            with self.subTest(op), mock.patch.dict('os.environ', env), contextlib.redirect_stderr(err), \
                    mock.patch('subprocess.run') as sub:
                rc = im.cli(['--dir', 'infrastructure/dynamodb', '--name', 'demo2', '--operation', op, '--plan-dir', '/nonexistent',
                             '--confirmation', conf, '--count', '2'])
            self.assertEqual(rc, 1)
            self.assertRegex(err.getvalue(), 'count solo se acepta en plan')
            sub.assert_not_called()

    def test_plan_usa_count_del_input_y_lo_registra(self):
        env = {'EXPECTED_ACCOUNT': '123456789012', 'STATE_BUCKET': 'bucket-ejemplo', 'STATE_REGION': 'us-east-2'}
        seen = {}

        def fake_run(*cmd, cwd=im.REPO):
            if cmd[:2] == ('git', 'rev-parse'):
                return b'abc\n'
            if cmd[:2] == ('terraform', 'plan'):
                seen['vars'] = json.loads(Path(next(c for c in cmd if c.startswith('-var-file=')).split('=', 1)[1]).read_text())
            if cmd[:2] == ('terraform', 'show'):
                return json.dumps(plan(*[('aws_dynamodb_table', ['create'])] * 2)).encode()
            return b''

        default = im.load_config(im.resolve_dir('infrastructure/dynamodb'))['count']
        for raw, expected in (('3', 3), (None, default)):
            with self.subTest(raw), tempfile.TemporaryDirectory() as t, mock.patch.dict('os.environ', env), \
                    mock.patch.object(im, 'run', fake_run), mock.patch.object(im, 'check_identity'), \
                    contextlib.redirect_stdout(io.StringIO()) as out:
                argv = ['--dir', 'infrastructure/dynamodb', '--name', 'demo2', '--operation', 'plan', '--plan-dir', t]
                self.assertEqual(im.cli(argv + (['--count', raw] if raw else [])), 0)
                meta = json.loads((Path(t) / 'meta.json').read_text())
            self.assertEqual(seen['vars']['instance_count'], expected)
            self.assertEqual((meta['count'], meta['name']), (expected, 'demo2'))
            self.assertIn(f'Nombre: demo2; count: {expected}', out.getvalue())


class CeroCambiosYCommit(unittest.TestCase):
    def salida(self, summary):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            im.report(summary)
        return out.getvalue()

    def test_plan_sin_cambios_imprime_0_cambios(self):
        self.assertIn('0 cambios', self.salida(im.validate_plan(plan(('aws_dynamodb_table', ['no-op'])), 'plan', CFG)))
        self.assertIn('0 cambios', self.salida({}))

    def test_plan_con_cambios_no_imprime_0_cambios(self):
        self.assertNotIn('0 cambios', self.salida(im.validate_plan(plan(('aws_dynamodb_table', ['create'])), 'plan', CFG)))

    def test_commit_distinto_dice_que_no_coincide_y_que_hacer(self):
        saved = {'dir': 'd', 'name': 'n', 'mode': 'apply', 'commit': 'a' * 40}
        with self.assertRaisesRegex(ValueError, r'commit del plan aaaaaaaaaaaa ≠ main bbbbbbbbbbbb.*repite el plan'):
            im.check_plan_meta(saved, {**saved, 'commit': 'b' * 40})

    def test_otro_campo_distinto_se_nombra(self):
        saved = {'dir': 'd', 'name': 'n', 'mode': 'apply', 'commit': 'a'}
        with self.assertRaisesRegex(ValueError, r'no coincide en nombre.*repite el plan'):
            im.check_plan_meta(saved, {**saved, 'name': 'otro'})
        im.check_plan_meta(saved, dict(saved))


class Autorizacion(unittest.TestCase):
    def test_confirmacion_incorrecta(self):
        im.authorize('apply', 'APLICAR:dynamodb/demo', 'dynamodb/demo')
        im.authorize('plan', '', 'dynamodb/demo')
        for op, bad in (('apply', 'DESTRUIR:dynamodb/demo'), ('apply', 'APLICAR:dynamodb/otro'), ('destroy', ''),
                        ('destroy', 'APLICAR:dynamodb/demo')):
            with self.subTest(op=op, bad=bad), self.assertRaises(ValueError):
                im.authorize(op, bad, 'dynamodb/demo')


class Errores(unittest.TestCase):
    def test_errores_imprimen_tipo_y_mensaje(self):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            rc = im.cli(['--dir', 'infrastructure/../scripts', '--name', 'demo', '--operation', 'verify'])
        self.assertEqual(rc, 1)
        self.assertEqual(err.getvalue().strip(), 'ValueError: Directorio fuera de infrastructure/<tipo>')

    def test_fallo_de_comando_no_filtra_salida(self):
        failed = mock.Mock(returncode=2, stdout=b'SECRETO-DEL-PLAN', stderr=b'SECRETO-STDERR')
        err = io.StringIO()
        with mock.patch('subprocess.run', return_value=failed), contextlib.redirect_stderr(err):
            with self.assertRaises(RuntimeError):
                im.run('terraform', 'plan')
        self.assertNotIn('SECRETO', err.getvalue())
        out = io.StringIO()
        with mock.patch('subprocess.run', return_value=failed), contextlib.redirect_stderr(out), \
                mock.patch.dict('os.environ', {'EXPECTED_ACCOUNT': '123456789012', 'STATE_BUCKET': 'bucket-ejemplo',
                                               'STATE_REGION': 'us-east-2'}):
            rc = im.cli(['--dir', 'infrastructure/dynamodb', '--name', 'demo', '--operation', 'verify'])
        self.assertEqual(rc, 1)
        self.assertRegex(out.getvalue(), r'^RuntimeError: git rev-parse terminó con código 2\n$')
        self.assertNotIn('SECRETO', out.getvalue())


class VerifyGeneral(unittest.TestCase):
    STATE = {'values': {'root_module': {'resources': [
        {'mode': 'managed', 'type': 'aws_dynamodb_table', 'values': {'name': 'lab-demo-1'}},
        {'mode': 'data', 'type': 'aws_caller_identity', 'values': {}}]}}}

    def run_verify(self, changes):
        def fake_run(*cmd, cwd=im.REPO):
            calls.append(cmd[:2])
            if cmd[:2] == ('terraform', 'output'):
                return b'2'
            return json.dumps({'resource_changes': changes}).encode() if cmd[:2] == ('terraform', 'show') else b''
        calls = self.calls = []
        directory = im.resolve_dir('infrastructure/dynamodb')
        with tempfile.TemporaryDirectory() as t, mock.patch.object(im, 'run', fake_run), \
                mock.patch('subprocess.run', return_value=mock.Mock(returncode=0, stdout=b'')) as hook:
            result = im.verify(directory, CFG, 'demo', self.STATE, t)
            self.vars = json.loads((Path(t) / 'verify-variables.json').read_text())
            return result, hook

    def test_plan_sin_cambios_pasa_y_corre_el_hook(self):
        found, hook = self.run_verify([{'address': 'aws_dynamodb_table.lab[0]', 'change': {'actions': ['no-op']}}])
        self.assertEqual(found, 1)
        self.assertEqual(self.calls, [('terraform', 'output'), ('terraform', 'plan'), ('terraform', 'show')])  # sin public_urls: no se imprime nada
        self.assertEqual(self.vars['instance_count'], 2)
        self.assertTrue(hook.call_args[0][0][1].endswith('infrastructure/dynamodb/hooks/verify.sh'))

    def test_cuenta_solo_recursos_gestionados(self):
        found, _ = self.run_verify([{'address': 'aws_dynamodb_table.lab[0]', 'change': {'actions': ['no-op']}}])
        self.assertEqual(found, 1, 'el data source del estado no cuenta')

    def test_imprime_solo_lineas_resultado_sin_arn_ni_cuenta(self):
        salida = (b'ruido con SECRETO\nRESULTADO: dynamodb tabla lab-demo-1 ACTIVE\n  RESULTADO: con sangria\n'
                  b'RESULTADO: perfil arn:aws:bedrock:us-east-2:123456789012:application-inference-profile/x cuenta 123456789012\n')
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            im.show_results(salida)
        self.assertEqual(out.getvalue().splitlines(), ['RESULTADO: dynamodb tabla lab-demo-1 ACTIVE',
                                                      'RESULTADO: perfil arn:… cuenta ************'])

    def test_verify_imprime_resultado_del_hook(self):
        out = io.StringIO()
        with tempfile.TemporaryDirectory() as t, mock.patch.object(im, 'run', return_value=b'1'), \
                mock.patch.object(im, 'drift', return_value=[]), contextlib.redirect_stdout(out), \
                mock.patch('subprocess.run', return_value=mock.Mock(returncode=0, stdout=b'x\nRESULTADO: ok\n')):
            im.verify(im.resolve_dir('infrastructure/dynamodb'), CFG, 'demo', self.STATE, t)
        self.assertEqual(out.getvalue(), 'RESULTADO: ok\n')

    def test_plan_con_cambios_falla_sin_valores(self):
        with self.assertRaisesRegex(ValueError, r'Deriva.*aws_dynamodb_table\.lab\[0\]: create'):
            self.run_verify([{'address': 'aws_dynamodb_table.lab[0]', 'change': {'actions': ['create'],
                                                                              'after': {'secreto': 'X'}}}])

    def test_con_deriva_el_hook_no_corre(self):
        with mock.patch('subprocess.run') as hook, self.assertRaises(ValueError):
            self.run_verify([{'address': 'x.y', 'change': {'actions': ['delete']}}])
        hook.assert_not_called()

    def test_output_instance_count_invalido(self):
        with tempfile.TemporaryDirectory() as t, mock.patch.object(im, 'run', return_value=b'dos'):
            with self.assertRaisesRegex(ValueError, 'instance_count'):
                im.verify(im.resolve_dir('infrastructure/dynamodb'), CFG, 'demo', self.STATE, t)

    def test_hook_que_falla_hace_fallar_verify(self):
        with tempfile.TemporaryDirectory() as t, mock.patch.object(im, 'run', return_value=b'1'), \
                mock.patch.object(im, 'drift', return_value=[]), \
                mock.patch('subprocess.run', return_value=mock.Mock(returncode=1, stdout=b'', stderr=b'')):
            with self.assertRaisesRegex(RuntimeError, 'verify propio'):
                im.verify(im.resolve_dir('infrastructure/dynamodb'), CFG, 'demo', self.STATE, t)

    def test_hook_que_falla_imprime_codigo_de_aws_enmascarado_y_acotado(self):
        err = (b'ruido SECRETO\nbotocore.errorfactory.ThrottlingException: An error occurred (ThrottlingException) when calling the Converse '
               b'operation: Too many tokens per day arn:aws:bedrock:us-east-2:123456789012:x\n' + b'otro ValidationError 123456789012\n' * 5 +
               b'ErrorA ThrottlingException\nAccessDeniedException final\n')
        out = io.StringIO()
        with tempfile.TemporaryDirectory() as t, mock.patch.object(im, 'run', return_value=b'1'), \
                mock.patch.object(im, 'drift', return_value=[]), contextlib.redirect_stdout(out), \
                mock.patch('subprocess.run', return_value=mock.Mock(returncode=1, stdout=b'RESULTADO: x\n', stderr=err)):
            with self.assertRaisesRegex(RuntimeError, 'verify propio'):
                im.verify(im.resolve_dir('infrastructure/dynamodb'), CFG, 'demo', self.STATE, t)
        lineas = out.getvalue().splitlines()
        self.assertLessEqual(len(lineas), 3)
        self.assertIn('ThrottlingException', lineas[0])
        self.assertIn('Too many tokens per day', lineas[0])
        self.assertNotIn('SECRETO', out.getvalue())
        self.assertNotRegex(out.getvalue(), r'123456789012|arn:aws')

    def test_hook_que_falla_sin_codigo_de_aws_no_imprime_nada(self):
        out = io.StringIO()
        with tempfile.TemporaryDirectory() as t, mock.patch.object(im, 'run', return_value=b'1'), \
                mock.patch.object(im, 'drift', return_value=[]), contextlib.redirect_stdout(out), \
                mock.patch('subprocess.run', return_value=mock.Mock(returncode=1, stdout=b'dato SECRETO\n', stderr=b'otra cosa\n')):
            with self.assertRaises(RuntimeError):
                im.verify(im.resolve_dir('infrastructure/dynamodb'), CFG, 'demo', self.STATE, t)
        self.assertEqual(out.getvalue(), '')

    def test_estado_vacio_falla(self):
        with self.assertRaisesRegex(ValueError, 'sin recursos|no contiene'):
            im.verify(im.resolve_dir('infrastructure/dynamodb'), CFG, 'demo', {}, '/nonexistent')


class UrlsPublicas(unittest.TestCase):
    def mostrar(self, salida):
        out = io.StringIO()
        with mock.patch.object(im, 'run', return_value=salida), contextlib.redirect_stdout(out):
            im.show_public_urls(Path('.'))
        return out.getvalue()

    def test_imprime_solo_https(self):
        raw = json.dumps(['https://abc.lambda-url.us-east-2.on.aws/', 'http://inseguro.example', 'javascript:alert(1)',
                          'https://x.example/ a', 'https://x.example\nSECRETO', 7, None]).encode()
        self.assertEqual(self.mostrar(raw), 'URL pública: https://abc.lambda-url.us-east-2.on.aws/\n')

    def test_sin_output_o_formato_raro_no_imprime(self):
        self.assertEqual(self.mostrar(b'no es json'), '')
        self.assertEqual(self.mostrar(b'{"a": "https://x.example"}'), '')
        with mock.patch.object(im, 'run', side_effect=RuntimeError('sin output')), contextlib.redirect_stdout(io.StringIO()) as out:
            im.show_public_urls(Path('.'))
        self.assertEqual(out.getvalue(), '')


class MotorSinServicios(unittest.TestCase):
    def test_infra_py_no_nombra_servicios_aws(self):
        text = (im.REPO / 'scripts' / 'infra.py').read_text()
        found = re.findall(r'\b(dynamodb|ec2|rds|lambda|s3|bedrock|budgets|cognito)\b', text, re.I)
        self.assertEqual(found, [], 'El motor no puede nombrar servicios; usar hooks/verify.sh del tipo')

    def test_infra_py_no_usa_nombres_de_variables_de_un_tipo(self):
        text = (im.REPO / 'scripts' / 'infra.py').read_text()
        found = re.findall(r'\b(?:table|tables|function|db|instance_class|\w*_table|table_\w+|db_\w+|function_\w+)\b', text, re.I)
        self.assertEqual(found, [], 'Variables genéricas solamente (instance_count); lo propio del tipo va en su carpeta')


if __name__ == '__main__':
    unittest.main()
