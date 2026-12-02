# AWS, hagámoslo paso a paso

Un laboratorio para aprender Terraform y GitHub Actions en tu propia cuenta. Creas un recurso, lo encuentras en la consola, compruebas que funciona y aprendes a retirarlo. Desde la web o con Claude Code, el recorrido usa el mismo [workflow Infra](../../.github/workflows/infra.yml).

**Primero entiendes el plan. Después decides.** Vamos por partes:

```text
Plan → tu aprobación del plan y costo → crear → verificar
     → plan de retirada → tu nueva aprobación → destruir
```

## 1. Deja lista tu mesa de trabajo

Necesitas Ubuntu o Windows con WSL, una cuenta AWS con una identidad administradora **no root**, GitHub y su CLI `gh`. Crea tu copia con **Use this template**, habilita Actions y clónala.

1. Revisa [herramientas y acceso local](../aws-local-access.md). Desde la raíz, ejecuta `bash scripts/install-tools.sh` y luego `bash scripts/test-local.sh`.
2. Ajusta [lab.env](../../lab.env): región de prácticas y configuración del estado. Inicia personalmente tus sesiones AWS y GitHub; no compartas códigos ni credenciales.
3. Sigue [la preparación de cuenta](../../COMANDOS.md#preparar-una-cuenta-nueva): consulta el plan, revisa costo y permisos, aprueba y ejecuta `--apply` como propietario. Repite el plan para comprobar faltantes.

La preparación deja un bucket de estado y roles CI. Actions usa `AWS_ACCESS_KEY_ID` y `AWS_SECRET_ACCESS_KEY` **del usuario CI, no del administrador**, más `AWS_ACCOUNT_ID`. Los detalles de [autenticación](../aws-local-access.md#preparación-y-autenticación-de-actions) explican los permisos y la gestión de claves existentes.

Las pruebas locales no demuestran un despliegue real ni permisos efectivos en AWS. Si el resumen dice `OK PARCIAL`, hay comprobaciones pendientes.

## 2. Empieza por una tabla

La primera práctica es **DynamoDB**. Elige tu entrada:

- **Desde GitHub:** [guía paso a paso de Actions](../../comandoshuman.md).
- **Desde la terminal:** [comandos del ciclo](../../COMANDOS.md#ciclo-por-terminal-o-agente).
- **Con Claude Code:** desde la raíz, usa esta petición:

> Lee CLAUDE.md y guíame en modo GUIADO para preparar mi cuenta y hacer la primera misión pendiente de MEJORAS.md. Explícame el costo y espera mi aprobación antes de aplicar o destruir.

El ciclo por terminal necesita `gh` autenticado y Python 3; no requiere una sesión AWS local. Consultar con `aws` CLI o entrar por `aws ssm start-session` sí requiere una sesión AWS autorizada.

## 3. Recorre las cinco prácticas

Los recursos principales se llaman `lab-<name>-1`, con `-2` y `-3` si solicitas más. Tú eliges `<name>`, por ejemplo `demo`. Los nombres exactos aparecen en las ejecuciones de Actions.

### DynamoDB · Tu primera tabla

Una base de datos NoSQL sin administrar servidores. En **DynamoDB → Tablas**, región de `LAB_REGION`, busca `lab-<name>-1`. No crea recursos auxiliares.

**Comprueba:** tabla activa; `verify` imprime `RESULTADO: dynamodb tabla … ACTIVE`.

**Costo:** casi cero vacía; almacenamiento y solicitudes se cobran por uso.

**Retira:** plan de retirada, aprobación y `destroy`.

### Bedrock · Una entrada a Nova Micro

Un perfil de aplicación con nombre propio para identificar el uso del modelo. En **Amazon Bedrock → Inference profiles → Application**, región de `LAB_REGION`, busca `lab-<name>-1`. No crea el modelo; el permiso de invocación pertenece a los roles de preparación.

**Comprueba:** perfil activo; `verify` hace **tres invocaciones reales por perfil** y emite `RESULTADO: bedrock perfil … ACTIVE, 3/3 invocaciones OK`.

**Costo:** crear el perfil no tiene cargo; las tres llamadas cortas se estiman en **< 0,00003 USD por perfil**. Revisa el costo antes de verificar.

**Retira:** plan, aprobación y `destroy` del perfil; el modelo base sigue existiendo.

### EC2 · Ubuntu sin llaves SSH

Una `t3.micro` con Ubuntu 26.04 LTS amd64, disco gp3 cifrado de 8 GB y acceso por Session Manager. Necesita VPC por defecto. En **EC2 → Instancias**, región de `LAB_REGION`, busca `lab-<name>-1`.

También crea rol y perfil SSM `lab-<name>-1-ssm`, y grupo de seguridad `lab-<name>-1` sin puertos de entrada. No usa puerto 22 ni clave SSH.

**Comprueba:** instancia en ejecución y **Systems Manager → Fleet Manager → Online**; `verify` emite `RESULTADO: ec2 … running, SSM Online`.

**Costo:** ≈ **0,0165 USD/h por instancia en `us-east-2`**, incluyendo cómputo, IPv4 y disco; transferencia y extras van aparte.

**Retira:** plan, aprobación y `destroy` de instancia, disco, rol, perfil y grupo. Ojo con dejarla encendida al terminar.

### Budgets · Mirar el gasto no es frenarlo

Un presupuesto mensual de costo de **5 USD**, sin recursos auxiliares. En **Billing and Cost Management → Budgets**, busca `lab-<name>-1`. Es global: no depende de la región que muestre la consola.

**Comprueba:** presupuesto mensual de costo; `verify` imprime `RESULTADO: cost-budget …`.

**Costo:** sin cargo para esta configuración de seguimiento. **No envía alertas ni bloquea el gasto.**

**Retira:** plan, aprobación y `destroy`.

### Lambda · Tu «Hola mundo» en la web

Una función con URL pública. **Autoriza esa exposición antes de crearla.** En **Lambda → Funciones**, región de `LAB_REGION`, busca `lab-<name>-1`.

También crea el rol `lab-fn-<name>-1` y el grupo `/aws/lambda/lab-<name>-1` en **CloudWatch → Grupos de registros**, con retención de siete días.

**Comprueba:** abre la URL que imprime `apply` o `verify`; debe mostrar «Hola mundo». El hook emite `RESULTADO: lambda URL pública HTTP 200 "Hola mundo"`.

**Costo:** sin cómputo en reposo; solicitudes, ejecución, logs y transferencia pueden generar cargos, incluido tráfico ajeno.

**Retira:** plan, aprobación y `destroy` de función, URL, rol y logs. La URL deja de existir.

Consulta las [fichas educativas](../missions.md) y continúa la [cola de misiones](../../MEJORAS.md). Incluyen practicar dos nombres, verificar su coexistencia y retirarlos por separado.

## 4. Ubícate en la región correcta

¿No aparece el recurso? Revisa primero la región arriba a la derecha. DynamoDB, EC2, Bedrock y Lambda usan la región resuelta para la práctica; Budgets es global.

`LAB_REGION` usa `us-east-2` por defecto. Una región en `resource.json` tiene prioridad. DynamoDB, EC2 y Lambda dependen de la disponibilidad regional; EC2 requiere VPC por defecto. Budgets fija `us-east-1`.

Bedrock admite estas regiones de origen en [su módulo](../../infrastructure/bedrock/main.tf) y [los roles](../../infrastructure/ci-roles/main.tf): `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-north-1`, `eu-south-1`, `eu-south-2`, `eu-west-1` y `eu-west-3`. El acceso al modelo y las cuotas dependen de tu cuenta.

## 5. Cierra el recorrido

- Revisa y aprueba un plan de retirada por práctica; después ejecuta `destroy`.
- Confirma en la consola que desaparecieron los recursos de esa práctica. Una ejecución aceptada o un job omitido no demuestra éxito.
- **El bucket de estado y los roles CI permanecen** y se gestionan aparte; S3 tiene costo propio.
- Borra las llaves del usuario CI si no seguirás usando el laboratorio.
- Crea tu propia alerta de facturación: el presupuesto de la práctica no avisa.

Las cifras anteriores son [estimaciones del diseño](../aws-free-tier.md), no tarifas actuales comprobadas ni garantías de gratuidad. Revisa las condiciones de tu cuenta antes de operar.

**Listo: la idea es que puedas explicar lo que creaste, cuánto podría costar y cómo retirarlo.** Aprender el camino del código al recurso, practicar decisiones de permisos y costos, y repetirlo hasta hacerlo tuyo.
