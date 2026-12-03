"""Operador genérico: un tipo de recurso = una carpeta infrastructure/<tipo>/ con resource.json.

Mismo código para WSL y Actions. No imprime planes, estado ni secretos.
Las invariantes del recurso (cifrado, facturación, tags) viven en tests/*.tftest.hcl.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

REPO = Path(__file__).resolve().parents[1]
INFRA = REPO / 'infrastructure'
OPERATIONS = ('plan', 'plan-destroy', 'apply', 'destroy', 'verify')
CONFIRMATIONS = {'apply': 'APLICAR', 'destroy': 'DESTRUIR'}
MODE = {'plan': 'apply', 'apply': 'apply', 'plan-destroy': 'destroy', 'destroy': 'destroy'}
NAME_RE = r'[a-z][a-z0-9]{1,19}'


def resolve_dir(value):
    """Solo infrastructure/<tipo> con resource.json; sin '..', rutas absolutas ni enlaces que escapen."""
    parts = Path(value).parts
    if not parts or Path(value).is_absolute() or '..' in parts or parts[0] != 'infrastructure' or len(parts) != 2:
        raise ValueError('Directorio fuera de infrastructure/<tipo>')
    if not re.fullmatch(r'[a-z][a-z0-9-]{0,39}', parts[1]):
        raise ValueError('Nombre de tipo inválido')
    path = (REPO / value).resolve()
    if path.parent != INFRA.resolve():
        raise ValueError('Directorio fuera de infrastructure/')
    if not (path / 'resource.json').is_file():
        raise ValueError('Falta resource.json en el directorio')
    return path


DEFAULT_REGION = 'us-east-2'


def load_config(directory, env=None):
    """Lee resource.json. `region` es opcional: si falta se usa LAB_REGION (por defecto us-east-2); si está, manda."""
    raw = json.loads((directory / 'resource.json').read_text())
    required = {'environment', 'name', 'role_name', 'count', 'allowed'}
    if not isinstance(raw, dict) or not required <= set(raw) or set(raw) - required - {'region'}:
        raise ValueError('resource.json incompleto o con campos desconocidos')
    if 'region' not in raw:
        raw = {**raw, 'region': (os.environ if env is None else env).get('LAB_REGION') or DEFAULT_REGION}
    allowed = raw['allowed']
    if not isinstance(allowed, dict) or set(allowed) != {'resource_types', 'max_count'}:
        raise ValueError('allowed debe tener resource_types y max_count')
    patterns = {'region': r'(us|eu|ap|ca|sa|af|me|il|mx)-(central|north|south|east|west|northeast|southeast)-[1-9]',
                'environment': r'[a-z][a-z0-9]{1,9}', 'name': NAME_RE, 'role_name': r'[A-Za-z0-9+=,.@_-]{1,64}'}
    for key, pattern in patterns.items():
        if not isinstance(raw[key], str) or not re.fullmatch(pattern, raw[key]):
            raise ValueError(f'Campo inválido: {key}')
    types, maximum = allowed['resource_types'], allowed['max_count']
    if (not isinstance(types, list) or not types or len(set(types)) != len(types)
            or any(not isinstance(t, str) or not re.fullmatch(r'aws_[a-z0-9_]+', t) for t in types)):
        raise ValueError('allowed.resource_types inválido')
    for value in (raw['count'], maximum):
        if type(value) is not int or value < 1:
            raise ValueError('count y max_count deben ser enteros >= 1')
    if raw['count'] > maximum:
        raise ValueError('count supera max_count')
    return raw


def target(directory, cfg, name, account):
    """Nombre del despliegue y clave de estado (aislada por cuenta, región y entorno)."""
    if not re.fullmatch(NAME_RE, name):
        raise ValueError('Nombre de despliegue inválido')
    if not re.fullmatch(r'[0-9]{12}', account):
        raise ValueError('Cuenta esperada inválida')
    kind = directory.name
    key = f"cuentas/{account}/{cfg['region']}/{cfg['environment']}/{kind}/{name}/terraform.tfstate"
    return f"{kind}/{name}", key


def resolve_count(cfg, raw):
    """count del input (opcional); sin él, el de resource.json. Siempre 1..max_count."""
    if raw is None or str(raw).strip() == '':
        return cfg['count']
    if not re.fullmatch(r'[0-9]{1,3}', str(raw).strip()):
        raise ValueError('count debe ser un entero positivo')
    count, maximum = int(str(raw).strip()), cfg['allowed']['max_count']
    if not 1 <= count <= maximum:
        raise ValueError(f'count debe estar entre 1 y max_count ({maximum})')
    return count


def authorize(op, confirmation, deployment):
    if op in CONFIRMATIONS and confirmation != f'{CONFIRMATIONS[op]}:{deployment}':
        raise ValueError('Confirmación no corresponde a la operación y destino')


def validate_plan(plan, op, cfg):
    """Valida por TIPO permitido y max_count, no por direcciones; devuelve {(tipo, acción): n}."""
    allowed, maximum = set(cfg['allowed']['resource_types']), cfg['allowed']['max_count']
    destroying = MODE[op] == 'destroy'
    summary, live = {}, {}
    for change in plan.get('resource_changes', []):
        if change.get('mode') != 'managed':
            continue
        rtype, actions = change['type'], tuple(change['change']['actions'])
        if rtype not in allowed:
            raise ValueError(f'Tipo de recurso no permitido: {rtype}')
        if 'delete' in actions and not destroying:
            raise ValueError(f'Eliminación fuera de destroy: {rtype}')
        if destroying and not set(actions) <= {'delete', 'no-op'}:
            raise ValueError(f'Un plan de destroy solo puede eliminar: {rtype}')
        action = '+'.join(actions)
        summary[(rtype, action)] = summary.get((rtype, action), 0) + 1
        if not destroying:  # sin eliminaciones: todo lo que queda cuenta como instancia
            live[rtype] = live.get(rtype, 0) + 1
    for rtype, count in live.items():
        if count > maximum:
            raise ValueError(f'{rtype}: {count} instancias superan max_count {maximum}')
    return summary


def run(*cmd, cwd=REPO):
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, timeout=3600)
    if p.returncode:
        # Nunca se reenvía la salida: puede contener planes o valores sensibles.
        raise RuntimeError(f'{cmd[0]} {cmd[1] if len(cmd) > 1 else ""} terminó con código {p.returncode}')
    return p.stdout


def aws(region, *args):
    return json.loads(run('aws', '--region', region, '--output', 'json', *args))


def check_identity(cfg, account):
    ident = aws(cfg['region'], 'sts', 'get-caller-identity')
    if ident['Account'] != account:
        raise ValueError('Cuenta AWS distinta de la esperada')
    if os.environ.get('REQUIRE_ROLE') == '1' and f":assumed-role/{cfg['role_name']}/" not in ident['Arn']:
        raise ValueError('La sesión no usa el rol de resource.json')


def drift(changes):
    """Resumen sin valores: solo dirección y acciones de lo que el plan cambiaría."""
    return [f"{c['address']}: {'+'.join(c['change']['actions'])}" for c in changes.get('resource_changes', [])
            if c['change']['actions'] not in (['no-op'], ['read'])]


def verify(directory, cfg, name, state, tmp):
    """Verify general: plan sin cambios (deriva) con el instance_count desplegado y, después, el hook opcional del tipo."""
    # Solo recursos gestionados: los data sources (mode "data") no se crean ni se destruyen.
    resources = [r for r in state.get('values', {}).get('root_module', {}).get('resources', [])
                 if r.get('mode') == 'managed']
    if not resources:
        raise ValueError('El estado no contiene recursos')
    deployed = run('terraform', 'output', '-raw', 'instance_count', cwd=directory).decode().strip()
    if not re.fullmatch(r'[1-9][0-9]*', deployed):
        raise ValueError('El output instance_count del estado no es un entero >= 1')
    varfile = Path(tmp) / 'verify-variables.json'
    varfile.write_text(json.dumps(variables(cfg, name, int(deployed))))
    planfile = Path(tmp) / 'verify.bin'
    run('terraform', 'plan', '-input=false', '-lock-timeout=60s', f'-out={planfile}', f'-var-file={varfile}', cwd=directory)
    pending = drift(json.loads(run('terraform', 'show', '-json', str(planfile), cwd=directory)))
    if pending:
        raise ValueError(f'Deriva: el plan propone {len(pending)} cambios ({"; ".join(pending)})')
    hook = directory / 'hooks' / 'verify.sh'
    if hook.is_file():
        statefile = Path(tmp) / 'state.json'
        statefile.write_text(json.dumps(state))
        env = {**os.environ, 'AWS_DEFAULT_REGION': cfg['region'], 'DEPLOYMENT_NAME': name, 'STATE_JSON': str(statefile)}
        # Del hook solo se imprimen las líneas «RESULTADO:» (el resto puede contener datos del recurso).
        done = subprocess.run(['bash', str(hook)], cwd=directory, env=env, capture_output=True, timeout=600)
        if done.returncode:
            show_aws_errors(done.stdout, done.stderr)
            raise RuntimeError('El verify propio del tipo falló')
        show_results(done.stdout)
    return len(resources)


def show_results(stdout):
    """Contrato genérico: se imprimen las líneas de los hooks que empiezan por «RESULTADO:», acotadas y sin ARNs ni cuentas."""
    for line in (stdout or b'').decode(errors='replace').splitlines():
        if not line.startswith('RESULTADO:'):
            continue
        print(mask(line), flush=True)


AWS_ERROR = re.compile(r'\b[A-Z][A-Za-z]*(?:Exception|Error)\b')


def mask(line):
    line = re.sub(r'arn:aws[a-z-]*:\S*', 'arn:…', line.strip()[:200])
    return re.sub(r'(?<![0-9])[0-9]{12}(?![0-9])', '************', line)


def show_aws_errors(stdout, stderr, limit=3):
    """Si el hook falla, imprime como mucho `limit` líneas con un código de error de AWS (p. ej. ThrottlingException), enmascaradas.
    Del resto de la salida del hook no se imprime nada."""
    shown = []
    for line in ((stdout or b'') + b'\n' + (stderr or b'')).decode(errors='replace').splitlines():
        if AWS_ERROR.search(line) and not line.startswith('RESULTADO:') and mask(line) not in shown:
            shown.append(mask(line))
        if len(shown) == limit:
            break
    for line in shown:
        print(f'Error de AWS en el verify: {line}', flush=True)


def show_public_urls(directory):
    """Contrato opcional: un output `public_urls` (lista de textos). Solo se imprimen los que empiezan por https://."""
    try:
        urls = json.loads(run('terraform', 'output', '-json', 'public_urls', cwd=directory))
    except (RuntimeError, ValueError):
        return
    for url in urls if isinstance(urls, list) else []:
        if isinstance(url, str) and re.fullmatch(r'https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~/-]*)?', url):
            print(f'URL pública: {url}', flush=True)


def variables(cfg, name, count):
    return {k: cfg[k] for k in ('region', 'environment')} | {'name': name, 'instance_count': count}


def operate(args):
    directory = resolve_dir(args.dir)
    cfg = load_config(directory)
    account = os.environ['EXPECTED_ACCOUNT']
    deployment, key = target(directory, cfg, args.name, account)
    authorize(args.operation, args.confirmation or '', deployment)
    op = args.operation
    planning = op in ('plan', 'plan-destroy')
    if op in ('apply', 'destroy', 'verify') and (args.count or '').strip():
        raise ValueError('count solo se acepta en plan y plan-destroy; apply y destroy usan el del plan')
    count = resolve_count(cfg, args.count) if planning else None
    bucket, state_region = os.environ['STATE_BUCKET'], os.environ['STATE_REGION']
    if not re.fullmatch(r'[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]', bucket):
        raise ValueError('Bucket de estado inválido')
    commit = run('git', 'rev-parse', 'HEAD').decode().strip()
    check_identity(cfg, account)
    for k in list(os.environ):
        if k.startswith(('TF_VAR_', 'TF_CLI_ARGS')):
            del os.environ[k]
    os.umask(0o077)
    with tempfile.TemporaryDirectory(dir=os.environ.get('RUNNER_TEMP')) as tmp:
        os.environ['TF_DATA_DIR'] = tmp + '/data'
        varfile = Path(tmp) / 'variables.json'
        varfile.write_text(json.dumps(variables(cfg, args.name, count or cfg['count'])))
        print(f'Destino: {deployment}; región: {cfg["region"]}; commit: {commit}; operación: {op}', flush=True)
        if planning:
            origin = 'input' if (args.count or '').strip() else 'resource.json'
            print(f'Nombre: {args.name}; count: {count} ({origin})', flush=True)
        run('terraform', 'init', '-input=false', '-lockfile=readonly', f'-backend-config=bucket={bucket}',
            f'-backend-config=region={state_region}', f'-backend-config=key={key}', cwd=directory)
        plan_dir = Path(args.plan_dir) if args.plan_dir else None
        if op in ('plan', 'plan-destroy'):
            plan_dir.mkdir(parents=True, exist_ok=True)
            planfile = plan_dir / 'plan.bin'
            run('terraform', 'plan', '-input=false', '-lock-timeout=60s', f'-out={planfile}', f'-var-file={varfile}',
                *(['-destroy'] if op == 'plan-destroy' else []), cwd=directory)
            summary = validate_plan(json.loads(run('terraform', 'show', '-json', str(planfile), cwd=directory)), op, cfg)
            meta = {'dir': args.dir, 'name': args.name, 'mode': MODE[op], 'commit': commit, 'count': count}
            (plan_dir / 'meta.json').write_text(json.dumps(meta))
            report(summary)
        elif op in ('apply', 'destroy'):
            planfile = plan_dir / 'plan.bin'
            meta = json.loads((plan_dir / 'meta.json').read_text())
            planned = meta.pop('count', None)
            check_plan_meta(meta, {'dir': args.dir, 'name': args.name, 'mode': MODE[op], 'commit': commit})
            if not isinstance(planned, int) or isinstance(planned, bool):
                raise ValueError('El plan guardado no registra count')
            resolve_count(cfg, str(planned))
            print(f'Nombre: {args.name}; count del plan: {planned}', flush=True)
            summary = validate_plan(json.loads(run('terraform', 'show', '-json', str(planfile), cwd=directory)), op, cfg)
            report(summary)
            print('Aplicando exactamente el plan guardado', flush=True)
            run('terraform', 'apply', '-input=false', '-lock-timeout=60s', str(planfile), cwd=directory)
            if op == 'destroy' and run('terraform', 'state', 'list', cwd=directory).strip():
                raise ValueError('Retirada parcial; estado no vacío')
            if op == 'apply':
                show_public_urls(directory)
        else:
            state = json.loads(run('terraform', 'show', '-json', cwd=directory))
            print(f'Verificados sin deriva: {verify(directory, cfg, args.name, state, tmp)} recursos gestionados del estado', flush=True)
            show_public_urls(directory)
        digest = hashlib.sha256((directory / 'resource.json').read_bytes()).hexdigest()
        print(f'resource.json SHA256: {digest}\nOperación {op} completada; registrar ID/URL de Actions.', flush=True)


LABELS = {'dir': 'directorio', 'name': 'nombre', 'mode': 'operación', 'commit': 'commit'}


def check_plan_meta(saved, current):
    """El plan guardado debe corresponder al destino y commit actuales; el error dice qué no coincide y qué hacer."""
    if saved == current:
        return
    if saved.get('commit') != current['commit'] and all(saved.get(k) == current[k] for k in ('dir', 'name', 'mode')):
        raise ValueError(f"commit del plan {str(saved.get('commit'))[:12]} ≠ main {current['commit'][:12]}: "
                         'main avanzó desde el plan; repite el plan y vuelve a aprobarlo')
    bad = ', '.join(LABELS[k] for k in LABELS if saved.get(k) != current[k])
    raise ValueError(f'El plan guardado no coincide en {bad}; repite el plan con los valores actuales')


def report(summary):
    if not any(set(action.split('+')) - {'no-op', 'read'} for _, action in summary):
        print('0 cambios', flush=True)
    for (rtype, action), n in sorted(summary.items()):
        print(f'  {rtype}: {action} x{n}', flush=True)


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument('--dir', required=True)
    parser.add_argument('--name', required=True)
    parser.add_argument('--operation', choices=OPERATIONS)
    parser.add_argument('--confirmation')
    parser.add_argument('--count', help='opcional en plan y plan-destroy; por defecto el de resource.json (1..max_count)')
    parser.add_argument('--plan-dir', help='carpeta con plan.bin y meta.json (salida de plan, entrada de apply/destroy)')
    parser.add_argument('--emit-target', action='store_true', help='valida --dir y escribe region y role_name en $GITHUB_OUTPUT')
    args = parser.parse_args(argv)
    if args.emit_target:
        cfg = load_config(resolve_dir(args.dir))
        if not re.fullmatch(NAME_RE, args.name):
            raise ValueError('Nombre de despliegue inválido')
        if args.operation in (None, 'plan', 'plan-destroy') and args.count:
            resolve_count(cfg, args.count)
        out = open(os.environ['GITHUB_OUTPUT'], 'a') if os.environ.get('GITHUB_OUTPUT') else sys.stdout
        print(f"region={cfg['region']}\nrole_name={cfg['role_name']}", file=out)
        return
    if not args.operation:
        parser.error('--operation es obligatorio')
    if args.operation != 'verify' and not args.plan_dir:
        parser.error('--plan-dir es obligatorio salvo en verify')
    operate(args)


def cli(argv=None):
    try:
        main(argv)
    except Exception as exc:  # único manejador: tipo y mensaje propios, nunca salidas cloud
        print(f'{type(exc).__name__}: {exc}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(cli())
