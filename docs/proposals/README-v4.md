# Un laboratorio de AWS que puedes hacer tuyo

Revisas un plan en GitHub, apruebas el despliegue y abres una sesión en tu propio servidor Ubuntu. Compruebas qué se creó, entiendes qué genera costo y, cuando terminas, retiras los recursos con otro plan.

Ese es el recorrido de este laboratorio: **aprender Terraform y GitHub Actions construyendo en tu cuenta**, desde una tabla DynamoDB hasta una función con dirección web pública.

**[Use this template → crea tu copia](https://github.com/paisap/devops-aws-lab/generate)** · **[Prepara tu cuenta antes de desplegar](../../COMANDOS.md#preparar-una-cuenta-nueva)**

Para empezar necesitas **Ubuntu o Windows con WSL, una cuenta AWS con identidad administradora no root y una cuenta GitHub**. Tu copia debe tener Actions habilitado. La [guía de acceso local](../aws-local-access.md) explica las herramientas y la autenticación.

## Primero, deja lista tu cuenta

Desde la raíz de tu copia:

```bash
bash scripts/install-tools.sh
bash scripts/test-local.sh
```

La preparación requiere Git, GitHub CLI, Python 3, Terraform **1.17.2** y AWS CLI v2. Para `aws login`, necesitas AWS CLI **2.32 o posterior**; también puedes usar IAM Identity Center si ya está configurado.

Después:

1. Ajusta [lab.env](../../lab.env): `LAB_REGION`, `STATE_REGION` y, opcionalmente, `STATE_BUCKET`.
2. Inicia personalmente tus sesiones de AWS y GitHub. No compartas códigos ni credenciales.
3. Sigue la [preparación de cuenta](../../COMANDOS.md#preparar-una-cuenta-nueva): consulta el plan, revisa permisos y costo, y autoriza los cambios.
4. El propietario ejecuta `--apply` y escribe `APLICAR`. Repite el plan para comprobar que no quedan faltantes.

La preparación configura un bucket de estado cifrado, versionado y privado, una identidad CI, roles por tipo y el environment `infra-lab`.

Actions utiliza `AWS_ACCESS_KEY_ID` y `AWS_SECRET_ACCESS_KEY` **del usuario CI, no del administrador**, además de `AWS_ACCOUNT_ID`. La implementación usa claves IAM en GitHub Secrets y asunción de roles; no configura OIDC. Si la identidad CI ya existe, la preparación no crea ni rota sus claves.

## Un recorrido completo: tu servidor Ubuntu

EC2 permite ver el ciclo de principio a fin. Si estás siguiendo el itinerario educativo, la [primera misión es DynamoDB](../missions.md); aquí usamos el servidor para contar cómo funciona el laboratorio.

Vas a crear:

- Una instancia **`t3.micro` con Ubuntu 26.04 LTS amd64**.
- Un disco **gp3 cifrado de 8 GB**.
- Un rol y un perfil de instancia para Systems Manager.
- Un grupo de seguridad **sin puertos de entrada**.

Necesitas una **VPC por defecto** en la región. El módulo no crea una red nueva. El acceso es por Session Manager: sin puerto 22, clave SSH ni servidor web.

### 1. Mira qué va a cambiar

Con la cuenta preparada y `gh` autenticado:

```bash
bash scripts/ciclo.sh plan ec2 demo 1
```

Abre el run de Actions. Revisa recursos, región, nombre, cantidad y commit. Conserva su identificador.

En `us-east-2`, la estimación del laboratorio es **≈ US$0,0165/h por instancia**, incluyendo cómputo, IPv4 pública y disco. Transferencia y otros extras van aparte. Es una referencia, no una tarifa vigente comprobada.

**Aprueba ese plan y su costo antes de continuar.**

### 2. Aplica y comprueba

Ejecuta cada comando por separado. Sustituye `<plan_run_id>` por el identificador del plan aprobado:

```bash
bash scripts/ciclo.sh apply <plan_run_id>
bash scripts/ciclo.sh verify ec2 demo
```

Busca `lab-demo-1` en **EC2 → Instancias**, en la región elegida. La verificación comprueba que esté `running` y que SSM aparezca `Online`; puede esperar unos siete minutos.

La señal esperada del hook es:

```text
RESULTADO: ec2 … running, SSM Online
```

### 3. Entra a tu servidor

Con Session Manager Plugin instalado y un perfil AWS autorizado, sustituye `<instance-id>` por el ID de tu instancia. Si elegiste otra región, ajusta también el comando:

```bash
aws ssm start-session --profile mi-lab --target <instance-id> --region us-east-2
```

Dentro del servidor:

```bash
cat /etc/os-release
exit
```

Ahora puedes conectar el código con algo concreto: una máquina en tu cuenta, un sistema operativo y una sesión que acabas de abrir.

### 4. Cierra el ciclo

```bash
bash scripts/ciclo.sh plan-destroy ec2 demo
```

Revisa lo que se eliminará y **autoriza la retirada por separado**. Usa el identificador de este nuevo plan:

```bash
bash scripts/ciclo.sh destroy <plan_run_id>
```

Se retiran instancia, disco, grupo de seguridad, perfil y rol del despliegue. Comprueba el resultado en Actions y en tu consola.

**Aprender a retirarlo también es parte de aprender a crearlo.**

## Cinco prácticas, un mismo recorrido

| Qué puedes hacer | Cómo compruebas que funcionó | Qué genera costo |
|---|---|---|
| **DynamoDB:** crear una tabla NoSQL bajo demanda. | `verify` consulta cada tabla y exige `ACTIVE`. Puedes verla en DynamoDB → Tablas. No escribe ni lee datos de prueba. | Almacenamiento y solicitudes. Una tabla vacía tiene costo cercano a cero, no gratuidad garantizada. |
| **Bedrock:** crear un perfil de aplicación de Nova Micro. | Comprueba el perfil y ejecuta tres llamadas reales: `converse`, `invoke-model` y `converse-stream`. | Crear el perfil no tiene cargo; las invocaciones consumen tokens. Las tres llamadas cortas se estiman en **< US$0,00003 por perfil**. |
| **EC2:** abrir una sesión en tu servidor Ubuntu mediante SSM. | Instancia `running` y SSM `Online`; puedes entrar con Session Manager. | Cómputo, IPv4 y disco: **≈ US$0,0165/h** por instancia en `us-east-2`; transferencia y extras aparte. |
| **Budgets:** crear un presupuesto mensual de seguimiento de US$5. | `verify` comprueba que exista y sea `COST` y `MONTHLY`. Aparece en Billing → Budgets. | Sin cargo para esta configuración. **No envía alertas ni bloquea el gasto.** |
| **Lambda:** publicar un «Hola mundo» con Function URL. | Comprueba función `Active` y respuesta HTTP 200 con «Hola mundo». La URL aparece en `apply` y `verify`. | Solicitudes, ejecución, logs y transferencia, incluido tráfico ajeno. Sin cómputo en reposo. |

**Lambda requiere autorización para exponer su URL pública. Bedrock requiere revisar el costo de sus invocaciones antes de verificar.**

Los nombres principales siguen `lab-<name>-1`, hasta `-3` según la cantidad. Lambda también crea un rol y logs con retención de siete días. Consulta el detalle en las [fichas de práctica](../missions.md).

## Elige cómo recorrerlo

Las tres entradas utilizan el mismo [workflow Infra](../../.github/workflows/infra.yml):

- **Desde la web:** GitHub → Actions → Infra → Run workflow. La [guía visual](../../comandoshuman.md) explica cada campo y confirmación.
- **Desde la terminal:** `scripts/ciclo.sh` dispara la operación, identifica su run y espera el resultado. Necesita `gh` autenticado y Python 3; no requiere una sesión AWS local.
- **Con un agente:** desde la raíz, pídele:

  > Lee las instrucciones del repositorio y guíame en modo GUIADO para preparar mi cuenta y hacer la primera misión pendiente de MEJORAS.md. Explícame el costo y espera mi aprobación antes de aplicar o destruir.

Las consultas mediante AWS CLI y el acceso por SSM sí necesitan una sesión AWS autorizada.

### El plan es la referencia

El workflow opera desde **`main`**. `apply` y `destroy` usan tipo, nombre y cantidad del plan aprobado; no reciben una cantidad nueva.

- Conserva el `plan_run_id` y la referencia de ejecución.
- Si cambia `main`, repite el plan y la aprobación.
- El artefacto del plan se conserva **un día**; si caduca, genera otro.
- Tras una interrupción, revisa el run existente antes de reintentar.
- Un formulario aceptado o un job omitido no demuestra éxito en AWS.

El estado remoto se organiza por cuenta, región, entorno, tipo y nombre:

```text
cuentas/<cuenta>/<región>/<entorno>/<tipo>/<nombre>/terraform.tfstate
```

Otro nombre permite practicar un despliegue independiente. Las [misiones](../missions.md) enseñan a comprobar dos despliegues, retirar uno y verificar el sobreviviente.

## Región, créditos y costos: lo que conviene tener claro

`LAB_REGION` usa `us-east-2` por defecto; una región en `resource.json` tiene prioridad. **Budgets es global** y fija `us-east-1`. Si no encuentras otro recurso en la consola, revisa primero la región.

Bedrock admite como origen `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-north-1`, `eu-south-1`, `eu-south-2`, `eu-west-1` y `eu-west-3`. El acceso al modelo y las cuotas dependen de tu cuenta.

**Este laboratorio no concede créditos ni garantiza completar actividades promocionales de AWS.** La elegibilidad, vigencia y cobertura de cualquier beneficio dependen de las condiciones de tu cuenta. Tener créditos no convierte los recursos en gratuitos permanentemente.

Revisa [costos y Free Tier](../aws-free-tier.md) antes de operar. Configura tu propia alerta de facturación: los presupuestos de esta práctica no envían avisos.

## Qué se prueba y qué permanece

`bash scripts/test-local.sh` ejecuta suites Python y comprobaciones Terraform con proveedores simulados. **Eso valida comportamiento local, no permisos efectivos, facturación ni despliegues reales.**

La comprobación en AWS corresponde a las ejecuciones reales de tu copia, sus resultados de `verify` y la revisión de los recursos. Las señales descritas en este README son resultados esperados, no evidencia de una ejecución en tu cuenta.

Al destruir una práctica:

- Se retiran sus recursos gestionados; en Lambda también desaparecen la URL pública y los logs del despliegue.
- **Permanecen el bucket de estado, sus versiones, la identidad CI y los roles de preparación.** Se gestionan aparte y S3 puede seguir generando cargos.
- Si no continuarás usando el laboratorio, elimina las claves del usuario CI mediante una gestión autorizada.

## Hazlo tuyo, entendiendo cómo funciona

Empieza por una práctica. Repite el recorrido. Después abre la implementación y conecta cada decisión con el código:

- [Preparación y comandos](../../COMANDOS.md)
- [Recorrido desde GitHub Actions](../../comandoshuman.md)
- [Acceso, autenticación y permisos](../aws-local-access.md)
- [Misiones educativas](../missions.md) y [cola de trabajo](../../MEJORAS.md)
- [Costos y Free Tier](../aws-free-tier.md)
- [Workflow Infra](../../.github/workflows/infra.yml), [operador común](../../scripts/infra.py) y [módulos Terraform](../../infrastructure/)

**La idea no es que copies un despliegue. Es que puedas explicar qué creaste, cómo sabes que funciona, cuánto podría costar y cómo retirarlo.**
