# Un laboratorio de AWS que puedes hacer tuyo

**Tu cuenta. Tu infraestructura. Una base para seguir construyendo.**

Imagina abrir GitHub, revisar un plan y aprobar la creación de tu propio servidor Ubuntu. Después entras a su terminal y compruebas que está funcionando. Lo que antes era una carpeta con código ahora es infraestructura real en tu cuenta de AWS.

Este laboratorio te entrega un punto de partida para construir tu propio entorno en la nube: **Terraform describe los recursos y GitHub Actions automatiza su despliegue, verificación y retirada**. Puedes seguir el recorrido desde la web, la terminal o con Claude Code, manteniendo en tus manos las decisiones de costo y permisos.

Empiezas con **cinco misiones: una base de datos, un perfil para usar IA, un servidor, un presupuesto y una función con URL pública**. Pero el aprendizaje no termina en esos cinco recursos: te llevas un patrón de infraestructura como código que puedes estudiar, repetir y extender con nuevos tipos, sus pruebas y sus permisos.

**Empieza pequeño. Entiende cada paso. Hazlo tuyo.**

**[Use this template → crea tu copia](https://github.com/paisap/devops-aws-lab/generate)** · **[Prepara tu cuenta](../../COMANDOS.md#preparar-una-cuenta-nueva)** · **[Conoce las cinco misiones](../missions.md)**

> **¿Y los US$100 en créditos?** Si tu cuenta muestra una oferta para obtener créditos completando actividades, revisa allí el importe, los requisitos y la vigencia. Estas cinco misiones son prácticas educativas: todavía no hay evidencia suficiente en el repositorio para afirmar que completarlas permita reclamar US$100. El beneficio lo determina AWS; el laboratorio no concede ni reclama créditos.

**Plan en GitHub → tu aprobación → recurso real en tu consola → verificación → plan de retirada → tu aprobación → destrucción.**

El mismo [workflow Infra](../../.github/workflows/infra.yml) sirve para las cinco prácticas.

## Cinco misiones para empezar a construir

| Qué puedes hacer | Cómo compruebas que funcionó | Qué genera costo |
|---|---|---|
| **DynamoDB · Tu primera base de datos.** Crea una tabla NoSQL bajo demanda. | `verify` exige estado `ACTIVE`; encuéntrala en DynamoDB → Tablas. La verificación no escribe ni lee datos de prueba. | Almacenamiento y solicitudes; casi cero vacía, sin garantía de gratuidad. |
| **Bedrock · Tu entrada a la IA.** Crea un perfil de aplicación de Nova Micro para identificar su uso. | Comprueba el perfil y hace **tres invocaciones reales por perfil**: `converse`, `invoke-model` y `converse-stream`. | Crear el perfil no tiene cargo. Las llamadas cortas del verify se estiman en **< US$0,00003 por perfil**. |
| **EC2 · Tu servidor Ubuntu.** Crea una `t3.micro` con Ubuntu 26.04 LTS y acceso por Session Manager, sin SSH. | Instancia `running` y SSM `Online`; puedes abrir una sesión con un perfil autorizado. | ≈ **US$0,0165/h** por instancia en `us-east-2`, con cómputo, IPv4 y disco. Transferencia y extras aparte. |
| **Budgets · Aprende a mirar el gasto.** Crea un presupuesto mensual de US$5. | Comprueba que exista y sea `COST` y `MONTHLY`; revísalo en Billing → Budgets. | Sin cargo para esta configuración de seguimiento. **No envía alertas ni bloquea el gasto.** |
| **Lambda · Tu primera respuesta por HTTPS.** Publica un «Hola mundo» con Function URL. | Función `Active` y HTTP 200 con «Hola mundo». `apply` y `verify` muestran la URL. | Solicitudes, ejecución, logs y transferencia; la URL pública puede recibir tráfico ajeno. |

Las cifras son [estimaciones del laboratorio](../aws-free-tier.md), no tarifas actuales comprobadas ni promesas de Free Tier. El bucket de estado también tiene costo propio. Autoriza la exposición pública de Lambda y revisa el costo del verify de Bedrock antes de ejecutarlos.

## Antes del primer despliegue

Necesitas **Ubuntu o Windows con WSL**, tu cuenta GitHub con Actions habilitado y una identidad AWS administradora **no root** para la preparación. En una cuenta nueva, crea el usuario IAM administrador desde root y activa MFA en root.

1. **Crea tu copia y clónala.** Usa el botón **Use this template** o sigue [la preparación desde la terminal](../../COMANDOS.md#crear-una-copia-desde-la-terminal).
2. **Prepara las herramientas.** Revisa [acceso local](../aws-local-access.md). Necesitas Git, GitHub CLI, Python 3, Terraform **1.17.2** y AWS CLI v2; `aws login` requiere **2.32 o posterior**.
3. **Instala y comprueba desde tu terminal:**

   ```bash
   bash scripts/install-tools.sh
   bash scripts/test-local.sh
   ```

   Si el instalador necesita sudo, ejecútalo tú en tu terminal. Las pruebas locales usan proveedores simulados; no despliegan infraestructura ni demuestran permisos reales en AWS.

4. **Configura [lab.env](../../lab.env)** e inicia personalmente las sesiones AWS y GitHub. También puedes usar IAM Identity Center si ya está configurado.
5. **Completa la [preparación de cuenta](../../COMANDOS.md#preparar-una-cuenta-nueva):** plan, revisión de costo y permisos, aprobación y `--apply` por el propietario, escribiendo `APLICAR`. Repite el plan para confirmar que no hay faltantes.

La preparación configura el bucket de estado cifrado, versionado y privado, la identidad CI, los roles por tipo y el environment `infra-lab`. Actions usa `AWS_ACCESS_KEY_ID` y `AWS_SECRET_ACCESS_KEY` **del usuario CI, no del administrador**, más `AWS_ACCOUNT_ID`. La autenticación actual utiliza claves IAM en GitHub Secrets y asunción de roles, no OIDC; si la identidad CI existe, la preparación no crea ni rota sus claves.

## De un plan a tu servidor: el ciclo completo

El itinerario educativo comienza con [DynamoDB](../missions.md). EC2 permite visualizar el recorrido completo: crear, entrar y retirar.

El módulo usa la VPC por defecto de la región y crea una `t3.micro` Ubuntu 26.04 LTS amd64, disco gp3 cifrado de 8 GB, rol y perfil SSM y grupo de seguridad sin puertos de entrada. No crea una red nueva ni usa clave SSH, puerto 22 o servidor web.

**Primero, el plan.** Con la cuenta preparada:

```bash
bash scripts/ciclo.sh plan ec2 demo 1
```

Abre el run y revisa recursos, región, cantidad, commit y costo. Conserva su ID y aprueba ese plan antes de continuar. Ejecuta cada paso por separado; los marcadores entre `<...>` se sustituyen:

```bash
bash scripts/ciclo.sh apply <plan_run_id>
bash scripts/ciclo.sh verify ec2 demo
```

Busca `lab-demo-1` en EC2 → Instancias, en tu región. `verify` comprueba `running` y SSM `Online`; puede esperar unos siete minutos. La señal esperada es `RESULTADO: ec2 … running, SSM Online`.

**Después, tu terminal.** Con Session Manager Plugin y un perfil AWS autorizado, sustituye el ID y ajusta la región si corresponde:

```bash
aws ssm start-session --profile mi-lab --target <instance-id> --region us-east-2
```

Dentro de Ubuntu, ejecuta `cat /etc/os-release` y sal con `exit`.

**Por último, la retirada.** No dejes el servidor encendido al terminar:

```bash
bash scripts/ciclo.sh plan-destroy ec2 demo
```

Revisa el nuevo plan y aprueba la retirada por separado. Usa el ID de **ese plan de destrucción**:

```bash
bash scripts/ciclo.sh destroy <plan_run_id>
```

Comprueba el resultado en Actions y la consola. Se retiran instancia, disco, grupo de seguridad, perfil y rol del despliegue.

## La misma operación, tres maneras de recorrerla

- **Web:** GitHub → Actions → Infra → Run workflow. La [guía visual](../../comandoshuman.md) explica los inputs y confirmaciones.
- **Terminal:** [ciclo.sh](../../scripts/ciclo.sh) identifica la ejecución que dispara y espera su resultado. Requiere `gh` autenticado y Python 3, sin sesión AWS local; las consultas con AWS CLI y el acceso SSM sí necesitan una.
- **Claude Code:** desde la raíz de tu copia:

  > Lee CLAUDE.md y guíame en modo GUIADO para preparar mi cuenta y hacer la primera misión pendiente de MEJORAS.md. Explícame el costo y espera mi aprobación antes de aplicar o destruir.

El workflow opera desde **`main`**. `apply` y `destroy` toman tipo, nombre y cantidad del plan aprobado. Si cambia `main` o vence su artefacto —se conserva un día—, repite el plan y la aprobación. Tras una interrupción, consulta el run existente antes de reintentar.

## Una base que puedes extender con criterio

Lo reutilizable es el recorrido: módulos Terraform, configuración por tipo, verificaciones y un operador común. Para añadir otro tipo, sigue el patrón de [DynamoDB](../../infrastructure/dynamodb/): módulo, `resource.json`, pruebas, hook de verificación si hace falta y permisos CI acotados.

Los nombres separan despliegues. El estado remoto se organiza así:

```text
cuentas/<cuenta>/<región>/<entorno>/<tipo>/<nombre>/terraform.tfstate
```

Puedes practicar con otro nombre, verificar la coexistencia de ambos y retirarlos por separado. El límite actual es **tres recursos por despliegue**; esta base extensible no implementa autoescalado ni capacidad ilimitada. Cambiar tipos o límites requiere revisar código y permisos.

Los recursos principales se llaman `lab-<name>-1`, `-2` y `-3`. Mira los nombres exactos en los runs. `LAB_REGION` usa `us-east-2` por defecto; una región en `resource.json` tiene prioridad. Budgets es global y fija `us-east-1`.

Bedrock admite como origen `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-north-1`, `eu-south-1`, `eu-south-2`, `eu-west-1` y `eu-west-3`. Disponibilidad, acceso al modelo y cuotas dependen de la cuenta. Un perfil activo no garantiza que puedas invocarlo: revisa los avisos de preparación y la [ficha de Bedrock](../missions.md#2-bedrock--un-perfil-de-inferencia).

## Terminar bien también cuenta

Cada retirada necesita su plan y aprobación. Verifica que desaparezcan los recursos de la práctica: un job omitido, un dispatch aceptado o un error de permisos no demuestra éxito ni ausencia.

Destruir Lambda retira función, URL pública, rol y logs. Destruir Bedrock retira el perfil, no el modelo base. **La preparación permanece:** bucket de estado y sus versiones, identidad CI y roles de preparación se gestionan aparte; S3 puede seguir generando cargos.

Si no continuarás usando el laboratorio, elimina las claves del usuario CI mediante una gestión autorizada. Configura tu propia alerta de facturación: el presupuesto de la práctica no envía avisos.

Las pruebas locales comprueban código con simulaciones. Las comprobaciones en AWS requieren ejecuciones reales de tu copia y sus resultados de `verify`. Este README describe lo esperado; no acredita un despliegue ni una recompensa promocional.

## Abre el código y sigue construyendo

- [Preparación y comandos](../../COMANDOS.md) · [Guía de Actions](../../comandoshuman.md)
- [Acceso, autenticación y permisos](../aws-local-access.md)
- [Cinco misiones](../missions.md) · [Cola de aprendizaje](../../MEJORAS.md)
- [Costos, Free Tier y créditos](../aws-free-tier.md)
- [Infra](../../.github/workflows/infra.yml) · [Operador común](../../scripts/infra.py) · [Módulos Terraform](../../infrastructure/)

**Empiezas con cinco misiones. Te llevas una base para construir las siguientes.**
