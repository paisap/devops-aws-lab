# Comandos

Desde la raíz del laboratorio. Para la web de Actions, usa [comandoshuman.md](comandoshuman.md).

## Pruebas locales sin credenciales

```bash
bash scripts/test-local.sh
```

Requiere Git y tar. Ejecuta tres suites Python y `fmt`, `init`, `validate` y tests con proveedores simulados en siete módulos Terraform. Usa Python 3 y Terraform 1.17.2; si faltan, el resumen informa `OK PARCIAL`, no validación completa. Copia los archivos versionados del worktree a un directorio temporal, sin backend ni perfil AWS; añade archivos nuevos al índice antes de probarlos.

`terraform init` puede descargar proveedores del registro público. `TF_LOCAL_PROVIDER_DIR` permite usar un espejo local compatible con los lockfiles. La suite no instala herramientas ni demuestra permisos IAM, facturación o despliegues reales. Revisa [install-tools.sh](scripts/install-tools.sh) si necesitas herramientas.

## Crear una copia desde la terminal

Ejecuta `gh repo create` desde una carpeta padre donde no exista ya el directorio local con el mismo nombre:

```bash
gh repo create mi-lab --template paisap/devops-aws-lab --private --clone
```

`--clone` intenta clonar en un directorio bajo la carpeta actual. Si ese destino ya existe, el repositorio remoto puede haberse creado aunque falle la clonación local. Para elegir otra ruta, crea primero el remoto sin `--clone` y clónalo después a un directorio nuevo:

```bash
gh repo create mi-lab --template paisap/devops-aws-lab --private
gh repo clone OWNER/mi-lab ~/mi-lab-copia
```

Sustituye `OWNER` por tu usuario u organización de GitHub. Si la creación informa un error de clonación, comprueba si el remoto ya existe antes de volver a ejecutar `gh repo create`.

## Preparar una cuenta nueva

Una vez por cuenta: repositorio propio con el laboratorio en `main`, AWS CLI v2 ≥ 2.32 para `aws login`, GitHub CLI, Python 3 y Terraform 1.17.2. Ajusta [lab.env](lab.env). El usuario inicia sus sesiones con una identidad no root y permisos de administración para esta preparación:

```bash
aws login --profile mi-lab
gh auth login
AWS_PROFILE=mi-lab bash scripts/preparar-cuenta.sh
```

El último comando es el **plan**: consulta AWS y GitHub, no aplica cambios. No es una prueba sin conexión. Revisa el resumen, costo de S3 y permisos. Después de aprobarlo, el propietario ejecuta:

```bash
AWS_PROFILE=mi-lab bash scripts/preparar-cuenta.sh --apply
# Escribe APLICAR personalmente cuando lo pida.
AWS_PROFILE=mi-lab bash scripts/preparar-cuenta.sh
# Revisa que no queden cambios ni faltantes.
```

La preparación crea lo que falta: bucket de estado cifrado, versionado y privado; identidad CI `devops-lab-operator`; roles por tipo; environment `infra-lab` restringido a `main`; variables de environment `STATE_BUCKET`, `STATE_REGION`, `LAB_REGION`; secretos de repositorio `AWS_ACCOUNT_ID`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`.

Una clave nueva pasa directamente a GitHub Secrets, sin mostrarse ni guardarse en disco. Si la identidad CI ya existe, no crea ni rota sus claves: resuelve los secretos faltantes en privado. Por ejemplo, con una clave nueva que va de AWS a GitHub sin mostrarse (IAM admite dos claves por usuario):

```bash
AWS_PROFILE=mi-lab aws iam create-access-key --user-name devops-lab-operator --output json |
  python3 -c 'import json,sys,subprocess; k=json.load(sys.stdin)["AccessKey"]
for n,f in (("AWS_ACCESS_KEY_ID","AccessKeyId"),("AWS_SECRET_ACCESS_KEY","SecretAccessKey")): subprocess.run(["gh","secret","set",n],input=k[f],text=True,check=True)'
```

Si la cuenta conserva roles `infra-*-ci` de una instalación anterior con otro bucket, el plan de roles intentará crearlos de nuevo y fallará: retíralos o reutiliza ese bucket en `STATE_BUCKET`. Comprueba también Bedrock: `preparar-cuenta.sh` avisa si una cuota de inferencia de Nova Micro está en 0 (el aviso no bloquea la preparación); detalle de las cuotas en la [ficha de Bedrock](docs/missions.md#2-bedrock--un-perfil-de-inferencia). Revisa también el costo de las tres invocaciones reales antes de `verify`. `--apply` se niega si la copia está detrás de `origin/main` o el plan IAM destruye/reemplaza recursos; no eludas ese control sin revisar la causa.

Las variables de entorno prevalecen sobre `lab.env`. Sin `STATE_BUCKET` se deriva el nombre por cuenta y región; sin `STATE_REGION` se usa `LAB_REGION`. No publiques valores propios. Más detalles de autenticación en [acceso local](docs/aws-local-access.md).

## Ciclo por terminal o agente

[ciclo.sh](scripts/ciclo.sh) necesita `gh` autenticado y Python 3; dispara [infra.yml](.github/workflows/infra.yml) desde `main`, espera y devuelve su resultado.

Ejemplo: una tabla, nombre de práctica `demo`. Ejecuta cada paso por separado:

```bash
bash scripts/ciclo.sh plan dynamodb demo 1
# Revisa el plan y el costo; aprueba ese plan antes de continuar.
bash scripts/ciclo.sh apply <plan_run_id>
bash scripts/ciclo.sh verify dynamodb demo
bash scripts/ciclo.sh plan-destroy dynamodb demo
# Revisa y aprueba la retirada; usa el identificador de ESTE plan.
bash scripts/ciclo.sh destroy <plan_run_id>
```

Los marcadores entre `<...>` se sustituyen, no se pegan literalmente en la terminal. `apply` y `destroy` toman tipo, nombre y cantidad del plan; `count` solo se pasa a `plan` y `plan-destroy` (1..3, por defecto `resource.json`). Otro nombre crea un estado independiente:
`cuentas/<cuenta>/<región>/<entorno>/<tipo>/<nombre>/terraform.tfstate`.

Si `main` cambió, genera otro plan. Un plan caducado también debe repetirse: el artefacto de Actions se conserva un día. Tras una interrupción, revisa la ejecución existente antes de volver a disparar cambios. Un job omitido no equivale a éxito.

## Usar otra región

Edita `LAB_REGION` y repite la preparación (plan, aprobación, apply): publica la región en `infra-lab` y ajusta permisos. Un `region` en `resource.json` tiene prioridad; `cost-budget` fija `us-east-1`. La lista de origen admitida por Bedrock está en [README](README.md#regiones-según-el-código). El prefijo `us.` o `eu.` de Nova Micro se deriva de ella. Fuera del mapa, el módulo rechaza el plan y no se crea el rol Bedrock.

Los recursos vivos no se trasladan al cambiar la región. Retíralos en su región original antes de reconfigurar los permisos.

## Particularidades por práctica

| Tipo | Verificación y costo |
|---|---|
| `dynamodb` | Describe cada tabla; las escrituras/lecturas de datos son un ejercicio opcional separado y facturable. |
| `bedrock` | Tres invocaciones reales por perfil: `converse`, `invoke-model`, `converse-stream`. Aproximadamente 10 tokens de entrada y hasta 10 de salida por llamada; estimación < 0,00003 USD por perfil, a confirmar con la tarifa vigente. |
| `ec2` | Comprueba `running` y SSM `Online`; puede esperar unos siete minutos. ≈ 0,0165 USD/h por instancia en `us-east-2`: cómputo 0,0104 + IPv4 0,005 + disco gp3 de 8 GB ~0,0011. |
| `cost-budget` | Presupuesto COST mensual de 5 USD, sin alertas. Seguimiento sin cargo; no es un límite de consumo. |
| `lambda` | Función activa y respuesta HTTP 200 con «Hola mundo» en URL pública. Cobra según uso, logs y transferencia; no garantizar gratuidad. |

EC2 requiere VPC por defecto; si falta, decide por separado cómo prepararla. Para entrar necesitas Session Manager Plugin y un perfil autorizado; sustituye el marcador por el ID de tu instancia, obtenido en privado de tu consola:

```bash
aws ssm start-session --profile mi-lab --target <instance-id> --region us-east-2
```

Lambda imprime su URL en el run de `apply` y de `verify`. No publiques datos privados en la función. Para futuros cambios de código, el paquete se regenera con `python3 infrastructure/lambda/package.py`; las pruebas comprueban su correspondencia con `src/`.

Al terminar cada práctica, planifica y autoriza su destrucción. El bucket, versiones del estado, identidad y roles CI persisten y requieren gestión separada. Ver [misiones](docs/missions.md) y [costos](docs/aws-free-tier.md).
