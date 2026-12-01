# Un laboratorio de AWS que puedes hacer tuyo

Aprende Terraform y GitHub Actions creando recursos en tu propia cuenta, desde la web o con Claude Code. El rastro es visible: **plan en GitHub → tu aprobación → recurso real en tu consola → verificación → plan de retirada → tu aprobación → destrucción**.

El mismo [workflow Infra](.github/workflows/infra.yml) sirve para las cinco prácticas.

## Cinco prácticas

| Práctica | Qué aprendes | Costo orientativo (USD) |
|---|---|---|
| DynamoDB | Una tabla NoSQL bajo demanda | Casi cero vacía; almacenamiento y lecturas/escrituras se cobran por uso. |
| Bedrock | Un perfil de inferencia de Nova Micro | Crear el perfil: 0. **El verify hace 3 invocaciones reales por perfil**; estimación < 0,00003 por perfil para las llamadas cortas del laboratorio. |
| EC2 | Ubuntu y acceso por Session Manager, sin SSH | ≈ 0,0165/h por instancia en `us-east-2`, incluyendo IPv4 y disco de 8 GB; destruir al terminar. |
| Budgets | Un presupuesto mensual de 5 USD | 0 para este presupuesto de seguimiento; **sin alertas ni bloqueo de gasto**. |
| Lambda | Una Function URL pública «Hola mundo» | Sin cómputo en reposo; solicitudes, ejecución, logs y transferencia pueden generar cargos. |

[Fichas de práctica](docs/missions.md) · [Costos y Free Tier](docs/aws-free-tier.md). Son estimaciones, no garantías de gratuidad; el bucket de estado tiene costo propio.

## Antes de empezar

- Ubuntu o Windows con WSL.
- Cuenta AWS con un usuario administrador que **no sea root**: el script lo rechaza en [scripts/preparar-cuenta.sh:48](scripts/preparar-cuenta.sh#L48).
- Cuenta GitHub y su CLI `gh`.
- Tu propia copia del repositorio con **Use this template**, con Actions habilitadas.

## Empieza aquí

1. **Prepara tu copia.** Clona tu repositorio, revisa los [requisitos y acceso local](docs/aws-local-access.md) y ejecuta primero `bash scripts/install-tools.sh`, luego `bash scripts/test-local.sh`.
2. **Configura tu cuenta.** Ajusta [lab.env](lab.env), inicia tú las sesiones AWS y GitHub y sigue [la preparación](COMANDOS.md#preparar-una-cuenta-nueva): plan, aprobación y `--apply`. Actions necesita `AWS_ACCESS_KEY_ID` y `AWS_SECRET_ACCESS_KEY` **del usuario CI, no del administrador**, y `AWS_ACCOUNT_ID` ([.github/workflows/infra.yml:76–78](.github/workflows/infra.yml#L76-L78)).
3. **Elige DynamoDB.** Sigue [la guía de Actions](comandoshuman.md) o [los comandos](COMANDOS.md).
4. **Completa el ciclo.** Revisa el plan y el costo, aprueba, verifica el recurso en tu consola y autoriza su retirada con otro plan. Continúa con la [cola de misiones](MEJORAS.md).

En Claude Code, desde la raíz del repositorio:
> Lee CLAUDE.md y guíame en modo GUIADO para preparar mi cuenta y hacer la primera misión pendiente de MEJORAS.md. Explícame el costo y espera mi aprobación antes de aplicar o destruir.

## Al terminar

- Destruye cada práctica con su plan de retirada y tu aprobación.
- Comprueba en la consola que no quedó ningún recurso de la práctica; el bucket de estado y los roles CI persisten.
- Borra las llaves del usuario CI si no seguirás usando el laboratorio.

Te recomendamos crear tu propia alerta de facturación: los presupuestos de esta práctica no envían avisos.

## Regiones según el código

`LAB_REGION` usa `us-east-2` por defecto; una región en `resource.json` tiene prioridad. DynamoDB, EC2 y Lambda usan esa configuración y dependen de la disponibilidad regional; EC2 requiere VPC por defecto. Budgets fija `us-east-1` porque es global.

Bedrock admite estas regiones de origen en [su módulo](infrastructure/bedrock/main.tf) y [los roles](infrastructure/ci-roles/main.tf): `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-north-1`, `eu-south-1`, `eu-south-2`, `eu-west-1` y `eu-west-3`. El acceso al modelo y las cuotas dependen de tu cuenta.

## Por qué existe

Para aprender siguiendo el camino del código a un recurso que puedes ver.
Para practicar decisiones de costo y permisos, además de comandos.
Para que puedas repetirlo, cambiarlo y hacerlo tuyo.
