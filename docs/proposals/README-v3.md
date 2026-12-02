# Del código a la evidencia

**Un laboratorio AWS que se aprende recorriendo el ciclo completo.**

Terraform describe los recursos; GitHub Actions ejecuta las operaciones; tú revisas el plan, autorizas y compruebas el resultado en tu cuenta. La web y Claude Code usan el mismo [workflow Infra](../../.github/workflows/infra.yml) para cinco prácticas.

## El contrato de cada recorrido

| Etapa | Decisión o comprobación |
|---|---|
| `plan` | Revisar tipo, nombre, cantidad, región, commit y costo. |
| Tu aprobación | Autorizar ese plan de creación. |
| `apply` | Aplicar el plan identificado por su ejecución. |
| `verify` | Comprobar el recurso; en Bedrock hay invocaciones facturables. |
| `plan-destroy` | Revisar exactamente qué se retirará. |
| Tu nueva aprobación | Autorizar ese plan de retirada. |
| `destroy` | Retirar y comprobar la ausencia del recurso. |

**La evidencia se obtiene al ejecutar; este README no afirma que tu cuenta ya esté preparada ni que las prácticas estén desplegadas.** Un job omitido o un dispatch aceptado no sustituye la comprobación.

## Preparación · Antes de registrar tu primer plan

Necesitas Ubuntu o Windows con WSL, una cuenta AWS con identidad administradora **no root**, GitHub y su CLI `gh`.

1. Crea tu copia con **Use this template**, habilita Actions y clónala.
2. Revisa [requisitos y acceso local](../aws-local-access.md); desde la raíz ejecuta `bash scripts/install-tools.sh` y después `bash scripts/test-local.sh`. Son comprobaciones locales, no evidencia de permisos IAM o despliegue en AWS.
3. Ajusta [lab.env](../../lab.env) e inicia personalmente las sesiones de AWS y GitHub.
4. Sigue [la preparación](../../COMANDOS.md#preparar-una-cuenta-nueva): plan, revisión de costo y permisos, aprobación y `--apply` ejecutado por el propietario. Repite el plan para confirmar faltantes.

Actions usa `AWS_ACCESS_KEY_ID` y `AWS_SECRET_ACCESS_KEY` **del usuario CI, no del administrador**, y `AWS_ACCOUNT_ID`. La preparación incluye bucket de estado y roles CI; consulta [el mecanismo de autenticación](../aws-local-access.md#preparación-y-autenticación-de-actions), incluidas las claves existentes.

### Escoge tu interfaz

- [Actions, paso a paso](../../comandoshuman.md): formulario y ejecución por operación.
- [Terminal](../../COMANDOS.md#ciclo-por-terminal-o-agente): `ciclo.sh` requiere `gh` autenticado y Python 3, no una sesión AWS local.
- **Claude Code**, desde la raíz:

> Lee CLAUDE.md y guíame en modo GUIADO para preparar mi cuenta y hacer la primera misión pendiente de MEJORAS.md. Explícame el costo y espera mi aprobación antes de aplicar o destruir.

Las consultas mediante `aws` CLI y `aws ssm start-session` sí necesitan sesión AWS autorizada. Empieza con DynamoDB y sigue la [cola](../../MEJORAS.md) y las [fichas de misión](../missions.md).

## Inventario · Qué vas a crear y cuánto podría costar

Los recursos principales se llaman `lab-<name>-1`, `-2` y `-3` según la cantidad solicitada. Elige `<name>`, por ejemplo `demo`; comprueba los nombres exactos en los runs.

### 01 / DynamoDB

- **Objeto:** tabla NoSQL bajo demanda, sin servidor que administrar ni recursos auxiliares.
- **Ubicación:** DynamoDB → Tablas → región de `LAB_REGION` → `lab-<name>-1`.
- **Evidencia esperada:** estado Activa; `RESULTADO: dynamodb tabla … ACTIVE`.
- **Costo orientativo:** casi cero vacía; solicitudes y almacenamiento se cobran por uso.
- **Retirada autorizada:** `destroy` elimina la tabla.

### 02 / Bedrock

- **Objeto:** perfil de aplicación de Nova Micro; sin recursos auxiliares. Los permisos de invocación están en los roles de preparación.
- **Ubicación:** Amazon Bedrock → Inference profiles → Application → región de `LAB_REGION` → `lab-<name>-1`.
- **Evidencia esperada:** perfil Active; `RESULTADO: bedrock perfil … ACTIVE, 3/3 invocaciones OK`.
- **Costo orientativo:** creación del perfil sin cargo; **verify hace tres invocaciones reales por perfil**, estimadas en < 0,00003 USD para las llamadas cortas. Revisa el costo antes de invocar.
- **Retirada autorizada:** elimina el perfil de aplicación, no el modelo base.

### 03 / EC2

- **Objeto:** `t3.micro`, Ubuntu 26.04 LTS amd64 y disco gp3 cifrado de 8 GB. VPC por defecto necesaria; acceso por SSM, sin puerto 22 ni clave SSH.
- **Auxiliares:** rol y perfil `lab-<name>-1-ssm`, grupo de seguridad `lab-<name>-1` sin puertos de entrada.
- **Ubicación:** EC2 → Instancias → región de `LAB_REGION` → `lab-<name>-1`; Systems Manager → Fleet Manager para SSM.
- **Evidencia esperada:** En ejecución y Online; `RESULTADO: ec2 … running, SSM Online`.
- **Costo orientativo:** ≈ 0,0165 USD/h por instancia en `us-east-2`, con cómputo, IPv4 y disco. Transferencia y extras aparte.
- **Retirada autorizada:** elimina instancia, disco, rol, perfil y grupo. No la dejes encendida al cerrar la práctica.

### 04 / Budgets

- **Objeto:** presupuesto mensual de costo de 5 USD, sin auxiliares.
- **Ubicación:** Billing and Cost Management → Budgets → `lab-<name>-1`; servicio global.
- **Evidencia esperada:** presupuesto mensual de costo; `RESULTADO: cost-budget …`.
- **Costo orientativo:** sin cargo para este seguimiento. **No envía alertas ni bloquea gasto.**
- **Retirada autorizada:** elimina el presupuesto.

### 05 / Lambda

- **Objeto:** función «Hola mundo» con URL pública; requiere autorización específica para esa exposición.
- **Auxiliares:** rol `lab-fn-<name>-1` y grupo `/aws/lambda/lab-<name>-1`, con retención de siete días, en CloudWatch → Grupos de registros.
- **Ubicación:** Lambda → Funciones → región de `LAB_REGION` → `lab-<name>-1`.
- **Evidencia esperada:** la URL impresa en `apply` o `verify` muestra «Hola mundo»; `RESULTADO: lambda URL pública HTTP 200 "Hola mundo"`.
- **Costo orientativo:** sin cómputo en reposo; solicitudes, ejecución, logs y transferencia pueden cobrar, también por tráfico ajeno.
- **Retirada autorizada:** elimina función, URL, rol y logs; la URL deja de existir.

Ojo: los resultados anteriores son **señales esperadas del código**, no logs de una ejecución realizada. Las cifras son [estimaciones del diseño](../aws-free-tier.md), no tarifas vigentes comprobadas ni garantías de gratuidad. El bucket de estado tiene costo propio.

## Configuración · Región y alcance

`LAB_REGION` usa `us-east-2` por defecto; `region` en `resource.json` tiene prioridad. DynamoDB, EC2 y Lambda dependen de disponibilidad regional. EC2 necesita VPC por defecto. Budgets es global y fija `us-east-1`.

Bedrock permite como origen `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-north-1`, `eu-south-1`, `eu-south-2`, `eu-west-1` y `eu-west-3`, según [el módulo](../../infrastructure/bedrock/main.tf) y [los roles](../../infrastructure/ci-roles/main.tf). El acceso al modelo y las cuotas dependen de tu cuenta.

Si no encuentras un recurso, revisa primero la región de la consola. Budgets aparece sin depender de esa selección.

## Trazabilidad · Qué conservar durante la sesión

Registra tipo, nombre, cantidad, región, commit y referencia del run aprobado. `apply` y `destroy` usan los datos del plan; no cambies la cantidad al aplicarlo. Si cambia `main` o vence el artefacto (un día), repite el plan y su aprobación.

Tras una interrupción, consulta la ejecución existente antes de reintentar. Conserva referencias de ejecución sin publicar credenciales, estados Terraform ni datos personales. Los [comandos](../../COMANDOS.md) detallan el procedimiento; las [fichas](../missions.md) incluyen coexistencia de dos nombres y retirada por separado.

## Cierre · Lo que desaparece y lo que queda

- Cada práctica necesita plan de retirada y aprobación antes de `destroy`.
- Confirma en la consola la ausencia de sus recursos; no confundas un error de permisos con ausencia.
- **El bucket de estado y los roles CI permanecen** y requieren gestión separada.
- Borra las llaves del usuario CI si no continuarás con el laboratorio.
- Configura tu propia alerta de facturación: los presupuestos de la práctica no envían avisos.

**Listo: un recorrido completo deja aprendizaje y evidencia, no solo un recurso encendido.** Este laboratorio existe para conectar código y consola, practicar decisiones de costo y permisos y darte una base que puedas repetir y hacer tuya.
