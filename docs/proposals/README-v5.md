# Un laboratorio de AWS que puedes hacer tuyo

**Tu cuenta. Tu infraestructura. Una base para seguir construyendo.**

Tú apruebas un plan en GitHub. Minutos después, puedes abrir una terminal en tu propio servidor Ubuntu. Terraform crea los recursos en tu cuenta de AWS y GitHub Actions te permite seguir cada paso, desde la web o con Claude Code.

Empiezas con cinco misiones: una base de datos, un perfil para usar IA, un servidor, un presupuesto y una función con URL pública. Te llevas una base de infraestructura como código que puedes estudiar, repetir y extender: automatizas el recorrido y mantienes en tus manos las decisiones de costo y permisos.

**Plan en GitHub → tu aprobación → recurso real en tu consola → verificación → plan de retirada → tu aprobación → destrucción.**

El mismo [workflow Infra](../../.github/workflows/infra.yml) sirve para las cinco prácticas.

## Cinco prácticas

| Práctica | Qué aprendes | Costo orientativo (USD) |
|---|---|---|
| DynamoDB | Una tabla NoSQL bajo demanda | Casi cero vacía; almacenamiento y lecturas/escrituras se cobran por uso. |
| Bedrock | Un perfil de inferencia de Nova Micro | Crear el perfil: 0. **El verify hace 3 invocaciones reales por perfil**; estimación < 0,00003 por perfil para las llamadas cortas del laboratorio. |
| EC2 | Ubuntu y acceso por Session Manager, sin SSH | ≈ 0,0165/h por instancia en `us-east-2`, incluyendo IPv4 y disco de 8 GB; destruir al terminar. |
| Budgets | Un presupuesto mensual de 5 USD | 0 para este presupuesto de seguimiento; **sin alertas ni bloqueo de gasto**. |
| Lambda | Una Function URL pública «Hola mundo» | Sin cómputo en reposo; solicitudes, ejecución, logs y transferencia pueden generar cargos. |

[Fichas de práctica](../missions.md) · [Costos y Free Tier](../aws-free-tier.md). Son estimaciones, no garantías de gratuidad; el bucket de estado tiene costo propio.

## Qué vas a ver en tu consola

Todo lo que crea el laboratorio se llama `lab-<name>-1` (`-2`, `-3` si pides más de uno); `<name>` es el nombre que eliges al lanzar (por ejemplo `demo`). **Budgets es global** (se ve en la consola sin importar la región); **todo lo demás está en la región de `LAB_REGION`** (por defecto `us-east-2`): elige esa región arriba a la derecha de la consola o no verás nada.

| Práctica | Qué es, en simple | Dónde lo encuentras | Qué más crea | Cómo sabes que funciona | Costo y cómo borrarlo |
|---|---|---|---|---|---|
| DynamoDB | Una tabla de base de datos que no necesita servidor. | DynamoDB → Tablas → región de `LAB_REGION` → `lab-<name>-1`. | Nada más. | El estado de la tabla es **Activa**; `verify` imprime `RESULTADO: dynamodb tabla … ACTIVE`. | Casi cero vacía. Plan de retirada → aprobar → `destroy`. |
| Bedrock | Un acceso con nombre propio a un modelo de IA (Nova Micro) para poder medir su uso. | Amazon Bedrock → Inference profiles (perfiles de inferencia) → Application → región de `LAB_REGION` → `lab-<name>-1`. | Nada más (el permiso de invocación está en los roles de preparación). | Estado **Active**; `verify` invoca el modelo y imprime `RESULTADO: bedrock perfil … 3/3 invocaciones OK`. | Crearlo no cuesta; cada `verify` hace 3 invocaciones por perfil (centésimas de centavo). `destroy` lo borra. |
| EC2 | Un servidor Ubuntu pequeño al que entras sin SSH, por Session Manager. | EC2 → Instancias → región de `LAB_REGION` → `lab-<name>-1`. | Un rol y un perfil de instancia para SSM (`lab-<name>-1-ssm`) y un grupo de seguridad `lab-<name>-1` sin puertos de entrada. | Estado **En ejecución** y en Systems Manager → Fleet Manager aparece **Online**; `verify` imprime `RESULTADO: ec2 … running, SSM Online`. | ≈ 0,0165 USD/h por instancia: **destrúyela al terminar**. `destroy` borra instancia, rol, perfil y grupo. |
| Budgets | Un aviso de seguimiento de gasto mensual (5 USD), sin alertas ni bloqueo. | Billing and Cost Management → Budgets (global, no depende de la región) → `lab-<name>-1`. | Nada más. | El presupuesto aparece como mensual de costo; `verify` imprime `RESULTADO: cost-budget …`. | Sin cargo. `destroy` lo borra. |
| Lambda | Una función pequeña con una dirección web pública que responde «Hola mundo». | Lambda → Funciones → región de `LAB_REGION` → `lab-<name>-1`. | Un rol de ejecución (`lab-fn-<name>-1`) y un grupo de logs `/aws/lambda/lab-<name>-1` (7 días) en CloudWatch → Grupos de registros. | Abre la URL que imprime `apply`/`verify` y ves «Hola mundo»; `verify` imprime `RESULTADO: lambda URL pública HTTP 200`. | Sin cómputo en reposo; solicitudes, logs y transferencia pueden cobrar. `destroy` borra función, URL, rol y logs. |

Si la consola no muestra nada, revisa primero la región. Los nombres exactos salen en los runs de Actions.

## Qué se cierra al destruir y qué no

- La URL pública de Lambda deja de existir con su `destroy`.
- Destruir una práctica **no** borra la preparación: el bucket de estado y los roles CI siguen ahí y se gestionan aparte.
- `scripts/ciclo.sh` solo necesita `gh` autenticado, no una sesión AWS local; las comprobaciones con `aws` cli (por ejemplo la revisión final en tu consola o `aws ssm start-session`) sí la necesitan.

## Antes de empezar

- Ubuntu o Windows con WSL.
- Cuenta AWS con un usuario administrador que **no sea root**: el script lo rechaza en [scripts/preparar-cuenta.sh:48](../../scripts/preparar-cuenta.sh#L48).
- En una cuenta nueva, con root crea un usuario IAM administrador y activa MFA en root.
- Cuenta GitHub y su CLI `gh`.
- Tu propia copia del repositorio con **Use this template**, con Actions habilitadas.

## Empieza aquí

1. **Prepara tu copia.** Créala con `gh repo create mi-lab --template paisap/devops-aws-lab --private --clone` desde una carpeta donde no exista ya una con ese nombre (si falla, mira [Crear una copia desde la terminal](../../COMANDOS.md#crear-una-copia-desde-la-terminal)); entra en ella, revisa los [requisitos y acceso local](../aws-local-access.md) y ejecuta primero `bash scripts/install-tools.sh`, luego `bash scripts/test-local.sh`.
2. **Configura tu cuenta.** Ajusta [lab.env](../../lab.env), inicia tú las sesiones AWS y GitHub y sigue [la preparación](../../COMANDOS.md#preparar-una-cuenta-nueva): plan, aprobación y `--apply`. Actions necesita `AWS_ACCESS_KEY_ID` y `AWS_SECRET_ACCESS_KEY` **del usuario CI, no del administrador**, y `AWS_ACCOUNT_ID` ([.github/workflows/infra.yml:76–78](../../.github/workflows/infra.yml#L76-L78)).
3. **Elige DynamoDB.** Sigue [la guía de Actions](../../comandoshuman.md) o [los comandos](../../COMANDOS.md).
4. **Completa el ciclo.** Revisa el plan y el costo, aprueba, verifica el recurso en tu consola y autoriza su retirada con otro plan. Continúa con la [cola de misiones](../../MEJORAS.md).

En Claude Code, desde la raíz del repositorio:
> Lee CLAUDE.md y guíame en modo GUIADO para preparar mi cuenta y hacer la primera misión pendiente de MEJORAS.md. Explícame el costo y espera mi aprobación antes de aplicar o destruir.

## Al terminar

- Destruye cada práctica con su plan de retirada y tu aprobación.
- Comprueba en la consola que no quedó ningún recurso de la práctica; el bucket de estado y los roles CI persisten.
- Borra las llaves del usuario CI si no seguirás usando el laboratorio.

Te recomendamos crear tu propia alerta de facturación: los presupuestos de esta práctica no envían avisos.

## Regiones según el código

`LAB_REGION` usa `us-east-2` por defecto; una región en `resource.json` tiene prioridad. DynamoDB, EC2 y Lambda usan esa configuración y dependen de la disponibilidad regional; EC2 requiere VPC por defecto. Budgets fija `us-east-1` porque es global.

Bedrock admite estas regiones de origen en [su módulo](../../infrastructure/bedrock/main.tf) y [los roles](../../infrastructure/ci-roles/main.tf): `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-north-1`, `eu-south-1`, `eu-south-2`, `eu-west-1` y `eu-west-3`. El acceso al modelo y las cuotas dependen de tu cuenta.

## Por qué existe

Para aprender siguiendo el camino del código a un recurso que puedes ver.
Para practicar decisiones de costo y permisos, además de comandos.
Para que puedas repetirlo, cambiarlo y hacerlo tuyo.
