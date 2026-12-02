# Tu mapa para practicar AWS

Terraform, GitHub Actions y cinco prácticas en tu cuenta. Puedes entrar por la web o con Claude Code: todo pasa por el mismo [workflow Infra](../../.github/workflows/infra.yml).

## ¿Qué necesitas hoy?

| Si vienes a… | Empieza aquí |
|---|---|
| Preparar tu primera cuenta | [Antes del primer recurso](#antes-del-primer-recurso) |
| Elegir qué aprender | [Las cinco prácticas](#las-cinco-prácticas) |
| Operar desde la web | [Guía de Actions](../../comandoshuman.md) |
| Usar la terminal | [Comandos](../../COMANDOS.md#ciclo-por-terminal-o-agente) |
| Encontrar lo creado | [Dónde miro y qué compruebo](#dónde-miro-y-qué-compruebo) |
| Entender permisos y regiones | [Lo que conviene tener claro](#lo-que-conviene-tener-claro) |
| Terminar sin dejar la práctica encendida | [Cerrar también es aprender](#cerrar-también-es-aprender) |

## Antes del primer recurso

Vamos por partes. Necesitas **Ubuntu o Windows con WSL**, una cuenta AWS con identidad administradora **no root**, una cuenta GitHub y su CLI `gh`. Crea tu repositorio con **Use this template**, habilita Actions y clónalo.

1. Sigue [requisitos y acceso local](../aws-local-access.md). En la raíz ejecuta primero `bash scripts/install-tools.sh` y luego `bash scripts/test-local.sh`.
2. Ajusta [lab.env](../../lab.env) e inicia personalmente las sesiones AWS y GitHub.
3. Sigue [preparación de cuenta](../../COMANDOS.md#preparar-una-cuenta-nueva): plan, revisión de costo y permisos, aprobación y `--apply` por el propietario; después repite el plan.
4. Empieza por DynamoDB y continúa con la [cola de misiones](../../MEJORAS.md) y sus [fichas](../missions.md).

Actions necesita los secretos `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` **del usuario CI, no del administrador**, y `AWS_ACCOUNT_ID`. La preparación crea la base persistente: bucket de estado y roles CI. El [acceso local](../aws-local-access.md) detalla herramientas, sesiones y claves existentes.

¿Prefieres Claude Code? Desde la raíz del repositorio:

> Lee CLAUDE.md y guíame en modo GUIADO para preparar mi cuenta y hacer la primera misión pendiente de MEJORAS.md. Explícame el costo y espera mi aprobación antes de aplicar o destruir.

## Las cinco prácticas

| Práctica | Lo que te llevas | Costo orientativo, USD |
|---|---|---|
| **DynamoDB** | Una tabla NoSQL bajo demanda, sin administrar servidores. | Casi cero vacía; almacenamiento y solicitudes facturables. |
| **Bedrock** | Un perfil de aplicación para identificar el uso de Nova Micro. | Perfil: 0 de creación. `verify`: **3 invocaciones reales por perfil**, estimadas en < 0,00003 para las llamadas cortas. |
| **EC2** | Ubuntu 26.04 LTS amd64 en `t3.micro`, SSM y disco gp3 cifrado de 8 GB; sin SSH. | ≈ 0,0165/h por instancia en `us-east-2`, con IPv4 y disco; transferencia y extras aparte. |
| **Budgets** | Seguimiento mensual de costo de 5 USD. | Sin cargo para esta configuración; **sin alertas ni bloqueo de gasto**. |
| **Lambda** | «Hola mundo» mediante una Function URL pública. | Sin cómputo en reposo; solicitudes, ejecución, logs y transferencia facturables. |

Ojo con el costo: son [referencias del laboratorio](../aws-free-tier.md), no una cotización vigente ni una promesa de Free Tier. El bucket de estado también tiene costo propio. Autoriza expresamente la URL pública de Lambda y revisa el costo del verify de Bedrock antes de ejecutarlos.

## ¿Cómo paso de una idea a un recurso?

```text
plan → aprobar plan y costo → apply → verify
     → plan-destroy → aprobar retirada → destroy
```

Cada operación es una ejecución distinta. Conserva el ID del plan: `apply` y `destroy` utilizan sus datos. Si cambia `main` o caduca el artefacto del plan (un día), repite el plan y la aprobación. Tras una interrupción, revisa la ejecución existente antes de reintentar.

Las [instrucciones de terminal](../../COMANDOS.md) y [de Actions](../../comandoshuman.md) explican los campos y confirmaciones exactos. `ciclo.sh` requiere `gh` autenticado y Python 3, sin sesión AWS local. Las consultas con `aws` CLI y el acceso por `aws ssm start-session` sí necesitan una sesión AWS autorizada.

## Dónde miro y qué compruebo

Los recursos principales se llaman **`lab-<name>-1`**; si solicitas más, siguen `-2` y `-3`. `<name>` lo eliges tú, por ejemplo `demo`. Los runs de Actions muestran los nombres exactos.

### DynamoDB

**Consola:** DynamoDB → Tablas → región de `LAB_REGION`.

**Señal:** tabla Activa; `RESULTADO: dynamodb tabla … ACTIVE`.

**Recursos auxiliares:** ninguno. `destroy` retira la tabla tras plan y aprobación.

### Bedrock

**Consola:** Amazon Bedrock → Inference profiles → Application → región de `LAB_REGION`.

**Señal:** perfil Active; `RESULTADO: bedrock perfil … ACTIVE, 3/3 invocaciones OK`.

**Recursos auxiliares:** ninguno; los permisos de invocación están en los roles de preparación. Con plan y aprobación, `destroy` retira el perfil, no el modelo base.

### EC2

**Consola:** EC2 → Instancias → región de `LAB_REGION`; también Systems Manager → Fleet Manager.

**Señal:** En ejecución y SSM Online; `RESULTADO: ec2 … running, SSM Online`.

**Recursos auxiliares:** rol y perfil `lab-<name>-1-ssm`, grupo de seguridad `lab-<name>-1` sin puertos de entrada y disco de 8 GB. Usa VPC por defecto; no crea una red nueva. Plan, aprobación y `destroy` retiran instancia, disco, rol, perfil y grupo.

### Budgets

**Consola:** Billing and Cost Management → Budgets; es global.

**Señal:** presupuesto mensual de costo; `RESULTADO: cost-budget …`.

**Recursos auxiliares:** ninguno. Plan, aprobación y `destroy` retiran el presupuesto.

### Lambda

**Consola:** Lambda → Funciones → región de `LAB_REGION`.

**Señal:** la URL que imprime `apply` o `verify` responde «Hola mundo»; `RESULTADO: lambda URL pública HTTP 200 "Hola mundo"`.

**Recursos auxiliares:** rol `lab-fn-<name>-1` y grupo `/aws/lambda/lab-<name>-1` en CloudWatch → Grupos de registros, con retención de siete días. Plan, aprobación y `destroy` retiran función, URL, rol y logs.

## Lo que conviene tener claro

**¿Y si no veo nada?** Revisa primero la región, arriba a la derecha de la consola. Budgets es global; las otras prácticas aparecen en su región configurada.

**¿Qué región usa el código?** `LAB_REGION` vale `us-east-2` por defecto; una región en `resource.json` tiene prioridad. DynamoDB, EC2 y Lambda dependen de la disponibilidad regional. EC2 requiere VPC por defecto. Budgets fija `us-east-1`.

**¿Dónde admite Bedrock el origen?** [Módulo](../../infrastructure/bedrock/main.tf) y [roles](../../infrastructure/ci-roles/main.tf): `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-north-1`, `eu-south-1`, `eu-south-2`, `eu-west-1` y `eu-west-3`. El acceso al modelo y las cuotas dependen de tu cuenta.

**¿Una prueba verde demuestra AWS?** No: las pruebas locales usan proveedores simulados. Un dispatch aceptado o un job omitido tampoco demuestra éxito. Revisa la ejecución real y el recurso en la consola.

## Cerrar también es aprender

1. Planifica y aprueba la retirada de cada práctica antes de destruir.
2. Confirma en la consola que ya no quedan sus recursos; la URL pública de Lambda deja de existir.
3. Recuerda que **el bucket de estado y los roles CI persisten** y se gestionan aparte.
4. Borra las llaves del usuario CI si no seguirás usando el laboratorio.
5. Crea tu propia alerta de facturación: Budgets en esta práctica no envía avisos.

El propósito es sencillo: entender el camino del código a un recurso visible, decidir con criterio sobre costo y permisos, y poder repetirlo y hacerlo tuyo.
