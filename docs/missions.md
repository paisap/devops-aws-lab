# Cinco misiones AWS

Practica en este orden: **DynamoDB → Bedrock → EC2 → Budgets → Lambda**.
La [cola](../MEJORAS.md) empieza pendiente; estas fichas son ejercicios, no un registro de despliegues.

## Recorrido común

Prepara tu cuenta con [COMANDOS.md](../COMANDOS.md#preparar-una-cuenta-nueva).
Cada ficha usa `plan` → **tu aprobación del plan y costo** → `apply` → `verify` → `plan-destroy` → **otra aprobación** → `destroy`.
Desde la web sigue [comandoshuman.md](../comandoshuman.md); desde el agente pide «crea un `<tipo>` llamado `<name>`».

`name` y `count` son inputs: hasta 3 recursos por despliegue, con nombres `lab-<name>-<n>`. Para practicar coexistencia, crea otro nombre, verifica ambos, retira uno, verifica el sobreviviente y retíralo. Repite el recorrido manualmente desde Actions.
Revisa [costos](aws-free-tier.md) antes de crear: la preparación persistente no desaparece al destruir una práctica.

## 1. DynamoDB — una tabla NoSQL

**Aprendes:** claves, capacidad bajo demanda y cifrado en reposo.

**Creas:** tablas con clave de partición `id` de texto, sin réplicas ni índices; tipo `dynamodb`, carpeta [infrastructure/dynamodb](../infrastructure/dynamodb/).

**Compruebas:** `verify` consulta cada tabla. En consola → DynamoDB → Tablas, región elegida, busca el nombre de tu práctica y estado `ACTIVE`. Escribir y leer un dato ficticio es opcional y requiere permisos de datos propios: el verify no lo hace.

**Retiras:** plan-destroy, aprobación y destroy; confirma ausencia de la tabla. Un error de permisos no demuestra ausencia.

**Costo:** casi cero vacía; almacenamiento y solicitudes se cobran por uso.

## 2. Bedrock — un perfil de inferencia

**Aprendes:** modelos como servicio, perfiles de aplicación y facturación por tokens.

**Creas:** perfiles que copian el perfil de sistema de Nova Micro; prefijo `us.` o `eu.` según región. Tipo `bedrock`, carpeta [infrastructure/bedrock](../infrastructure/bedrock/). Necesitas acceso al modelo en tu cuenta.

**Compruebas:** `verify` exige perfil `ACTIVE` y `APPLICATION`, y hace **tres invocaciones reales por perfil** (`converse`, `invoke-model`, `converse-stream`), cada una con respuesta de texto. `preparar-cuenta.sh` (paso «Bedrock», solo lectura) ahora avisa si alguna cuota de inferencia de Nova Micro (tokens por día, tokens y solicitudes por minuto cross-region) está en 0; si es así, pide aumento en Service Quotas o salta esta práctica. Comprueba tú también las cuotas en esa región: la disponibilidad y autorización del modelo no garantizan que las invocaciones estén permitidas por las cuotas. Un perfil puede estar `ACTIVE` y el modelo disponible, pero las llamadas responder con throttling por un límite de cuenta. En consola → Bedrock → perfiles de inferencia, revisa nombre y región.

**Retiras:** plan-destroy, aprobación y destroy. Desaparece el perfil de aplicación, no el modelo base.

**Costo:** crear el perfil, 0 USD; las tres llamadas cortas del verify se estiman en < 0,00003 USD por perfil, aproximadamente 10 tokens de entrada y hasta 10 de salida por llamada. Confirma la tarifa vigente antes de invocar.

## 3. EC2 — una máquina virtual sin SSH

**Aprendes:** cómputo, disco, red y acceso mediante Session Manager.

**Creas:** `t3.micro` Ubuntu 26.04 LTS, disco gp3 cifrado de 8 GB, rol SSM, sin puerto 22 ni clave SSH; tipo `ec2`, carpeta [infrastructure/ec2](../infrastructure/ec2/). Necesitas VPC por defecto en esa región.

**Compruebas:** `verify` espera instancia `running` y SSM `Online`. En consola → EC2 → Instancias, busca tu práctica. Puedes entrar con Session Manager siguiendo [COMANDOS.md](../COMANDOS.md) y comprobar `cat /etc/os-release`; sal con `exit`.

**Retiras:** plan-destroy, aprobación y destroy de instancia, disco, grupo de seguridad y rol del despliegue. No la dejes encendida al terminar.

**Costo:** ≈ 0,0165 USD/h por instancia (~0,40 USD/día) en `us-east-2`, incluyendo cómputo, IPv4 pública y disco. No incluye transferencia ni posibles extras de uso.

## 4. Budgets — seguimiento del costo

**Aprendes:** presupuesto mensual de cuenta y diferencia entre seguimiento y bloqueo de gasto.

**Creas:** presupuestos COST mensuales de 5 USD, **sin alertas**; tipo `cost-budget`, carpeta [infrastructure/cost-budget](../infrastructure/cost-budget/). Es un servicio global gestionado en `us-east-1`.

**Compruebas:** `verify` consulta cada presupuesto y exige `COST` y `MONTHLY`. En consola → Billing → Budgets, busca el nombre de la práctica y el importe.

**Retiras:** plan-destroy, aprobación y destroy; comprueba que desaparezca de la lista.

**Costo:** 0 USD para estos presupuestos de seguimiento. El importe de 5 USD no detiene recursos ni envía notificaciones en esta plantilla.

## 5. Lambda — «Hola mundo» por HTTPS

**Aprendes:** funciones sin servidor, paquete de código y Function URL.

**Creas:** funciones Python 3.13, 128 MB, timeout 3 s, logs con retención de 7 días; tipo `lambda`, carpeta [infrastructure/lambda](../infrastructure/lambda/). La URL es **pública**: autoriza esa exposición y usa solo contenido ficticio.

**Compruebas:** el run de apply o verify imprime la URL. Ábrela: debe mostrar «Hola mundo». El verify exige función `Active` y prueba HTTP 200 con ese texto. En consola → Lambda, región elegida, revisa función y URL.

**Retiras:** plan-destroy, aprobación y destroy; la URL deja de servir la página.

**Costo:** sin cómputo en reposo; solicitudes, duración, logs y transferencia pueden generar cargos. El nivel gratuito depende de las condiciones de tu cuenta y uso acumulado.
