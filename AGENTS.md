# DevOps AWS Lab — reglas del proyecto

## Qué es

Laboratorio AWS con Terraform y GitHub Actions. Cada recurso se crea, verifica y destruye a demanda por el mismo flujo, lo opere una persona o un agente. Prioridades: seguridad, costo controlado, cambios pequeños y pruebas.

## Ciclo de cada tarea

1. Revisar rama y cambios con `git status -sb`; consultar `origin` antes de empezar trabajo nuevo. No sobrescribir cambios ajenos.
2. Usar una rama `feat/*`, `fix/*` o `chore/*`; para tareas retomadas, conservar su rama y carpeta. No hacer push a `main`, merge ni reescribir historial sin autorización.
3. Reutilizar scripts y workflows existentes; hacer el cambio mínimo. Cambios IAM requieren revisión de acciones, recursos y condiciones; la simulación con el rol real requiere autorización AWS aparte.
4. Ejecutar `bash scripts/test-local.sh`, actualizar guías y revisar secretos antes del commit. Push y PR solo según el alcance solicitado.
5. No confundir pruebas simuladas, dispatch aceptado o job omitido con éxito en AWS.

## Primer arranque

Si falta preparación, guiar un paso por vez y esperar cada resultado:
1. Ajustar [lab.env](lab.env): `LAB_REGION`, `STATE_REGION` y `STATE_BUCKET` opcional, sin secretos.
2. El usuario ejecuta `aws login` o SSO y `gh auth login`; no pedir ni manejar sus códigos de acceso. Ver [acceso local](docs/aws-local-access.md).
3. Con autorización de consulta, `AWS_PROFILE=<perfil> bash scripts/preparar-cuenta.sh`: explicar qué existe, qué falta y qué se crearía.
4. Tras aprobación, el propietario ejecuta `--apply` y escribe `APLICAR`. Una identidad CI existente no se modifica ni se le rotan claves.
5. Repetir el plan y resolver faltantes antes de iniciar la primera misión de [MEJORAS.md](MEJORAS.md).

Si `scripts/install-tools.sh` necesita sudo (lo detecta con `sudo -n true`), lo ejecuta el usuario en su propia terminal; el agente no lo intenta.

Sin configuración válida, sesión o herramientas, indicar qué falta; no improvisar otra ruta de despliegue. Detalle en [COMANDOS.md](COMANDOS.md).

## Modos de trabajo

- **GUIADO**, predeterminado para estudiantes: explicar cada paso, costo y resultado esperado; pedir aprobación y señalar qué mirar en la consola (servicio, región y recurso).
- **CONTROLADO**: las mismas aprobaciones, con explicaciones breves.
- **LIBRE**, solo si el propietario lo activa expresamente para una misión: permite el ciclo completo con tipos ya en `main`, nombres `lab-*`, `count` ≤ 2 y costo total estimado ≤ 0,10 USD/h. Retirar lo creado al terminar salvo indicación contraria. No incluye preparación IAM, recursos permanentes, operaciones en la consola ni merge. Detenerse ante dos fallos seguidos o al superar el límite.

Dos atajos del modo LIBRE, válidos solo si el propietario los pide con esas palabras; activarlos cuenta como la autorización específica de Lambda (URL pública) y del `verify` de Bedrock, y no hace falta pedir excepciones a mano:
- **«despliega todo»**: los 5 tipos de [índice](#índice-de-tipos) con `name` `demo` y `count` 1, cada uno por `plan` → `apply` → `verify` con [ciclo.sh](scripts/ciclo.sh), sin destruir. Si un tipo ya está desplegado (`plan` con 0 cambios) pasar directo a `verify`. Si el `verify` de Bedrock falla por cuota o throttling, no reintentar: informarlo y seguir con los demás tipos; ese fallo no cuenta para la regla de dos fallos seguidos. Tras cada `verify` en verde, explicar en dos líneas, para alguien que no sabe AWS, qué se creó, dónde verlo en la consola (servicio, región y nombre) y qué demuestra, según la tabla «Qué vas a ver en tu consola» del [README](README.md#qué-vas-a-ver-en-tu-consola); si es Lambda, dar la URL pública. Al terminar, informar costo por hora y cómo retirarlo.
- **«destruye todo»**: orden inverso (Lambda, Budgets, EC2, Bedrock, DynamoDB), solo recursos `lab-<name>-*` del `name` indicado, cada uno por `plan-destroy` → `destroy`. Al final, una comprobación de solo lectura (`aws` cli con la sesión del propietario, o los runs de `ciclo.sh evidencia`) de que no queda nada de `lab-<name>-*`; el bucket de estado y los roles CI no se tocan.
Se aplican los mismos límites que al modo LIBRE (`count` ≤ 2, ≤ 0,10 USD/h, dos fallos seguidos o límite superado → detenerse) y el resto de reglas duras.

## Atender «crea/destruye un recurso»

1. Buscar el tipo en el índice. `name` y `count` son inputs, no cambios de código. El máximo actual es 3 por despliegue.
2. Comprobar preparación con `scripts/preparar-cuenta.sh` en plan, previa autorización de consulta. La aplicación IAM es una decisión separada.
3. Registrar tipo, región, configuración y commit propuestos. Consultar [costos](docs/aws-free-tier.md).
4. `plan` → **parada: costo estimado y sí explícito para ese plan** → `apply` → `verify` → `plan-destroy` → **parada: otro sí para ese plan** → `destroy`. Salvo el modo libre autorizado, una aprobación vale solo para un plan y una operación.
5. `apply` y `destroy` usan nombre y cantidad del plan; nunca inputs nuevos de cantidad. Si cambia `main`, repetir el plan. Conservar la referencia de la ejecución durante la sesión; tras una interrupción, consultarla antes de reintentar.
6. Bedrock `verify` invoca el modelo tres veces por perfil: informar su costo antes de lanzarlo. Lambda expone una URL pública: requiere autorización específica.
7. Un tipo nuevo sigue `infrastructure/<tipo>/main.tf`, `resource.json`, `tests/*.tftest.hcl` y, si hace falta, `hooks/verify.sh`. Copiar el patrón de [DynamoDB](infrastructure/dynamodb/), con variables de región, nombre y `instance_count`, etiquetas `Lab` y `Deployment` y output `instance_count`. Un rol acotado por tipo en [ci-roles](infrastructure/ci-roles/). Usar siempre [infra.py](scripts/infra.py) y [Infra](.github/workflows/infra.yml).
8. Si el tipo no encaja en el patrón y sus hooks, detenerse y preguntar. No crear operadores alternativos desde el chat.

## Estándar de EC2

«Crea una EC2» significa [infrastructure/ec2](infrastructure/ec2/): `t3.micro`, Ubuntu 26.04 LTS amd64 de Canonical, VPC por defecto, disco gp3 cifrado de 8 GB y rol de instancia para SSM. Sin puerto 22, clave SSH ni servidor web. Acceso con `aws ssm start-session`. Otro nombre o cantidad son inputs; cambiar AMI, tamaño o límites requiere revisión de código.

## Protocolo de misión

Una misión por sesión, la primera pendiente de la [cola](MEJORAS.md), siguiendo las [fichas educativas](docs/missions.md).
1. Revisar implementación y pruebas; si requiere cambios, revisión humana antes de operar desde `main`.
2. Preparar la cuenta y revisar el costo.
3. Completar el ciclo del primer despliegue hasta `verify`.
4. Crear otro nombre y verificar la coexistencia de ambos.
5. Planificar y autorizar cada retirada; verificar el sobreviviente antes de retirarlo.
6. El propietario repite el recorrido desde [la web de Actions](comandoshuman.md).
7. Solo marcar una casilla cuando se haya cumplido su criterio en esta copia.

Al terminar, informar qué se creó, dónde verlo, qué se comprobó, costo estimado, recursos restantes, cómo retirarlos y qué se aprendió. La cola inicial no contiene historial de otra cuenta.

## Índice de tipos

| Práctica | Carpeta | Límite por despliegue |
|---|---|---|
| DynamoDB | [dynamodb](infrastructure/dynamodb/) | 3 tablas bajo demanda |
| Bedrock | [bedrock](infrastructure/bedrock/) | 3 perfiles de Nova Micro |
| EC2 | [ec2](infrastructure/ec2/) | 3 instancias |
| Budgets | [cost-budget](infrastructure/cost-budget/) | 3 presupuestos de 5 USD, sin alertas |
| Lambda | [lambda](infrastructure/lambda/) | 3 funciones con URL pública |

Todos usan [ciclo.sh](scripts/ciclo.sh) / [Infra](.github/workflows/infra.yml). Preparación persistente: [bootstrap](infrastructure/bootstrap/) y [ci-roles](infrastructure/ci-roles/).

## Reglas duras

- No leer, imprimir ni versionar secretos, credenciales, claves privadas, estados Terraform ni datos personales. `lab.env` es configuración de ejemplo, no un almacén de secretos.
- No operar AWS sin la autorización correspondiente. No crear ni borrar recursos mediante clics en la consola.
- No usar Terraform local como ruta alternativa: operar con el script común; preparación de bootstrap y roles mediante `preparar-cuenta.sh`.
- Migrar un recurso vivo no debe recrearlo: revisar estado y exigir un plan sin cambios destructivos.
- No asumir costo cero en instancia, IPv4, disco, almacenamiento, invocaciones ni logs. Los presupuestos de esta práctica no envían alertas ni frenan el gasto.
- Crear o reactivar subagentes requiere aprobación explícita para esa tarea.
- Cada cambio debe ser portable a otra cuenta mediante configuración de ejemplo, sin datos del propietario.

## Formato de entrega

- **Cambio:** archivos y motivo.
- **Pruebas:** comandos y resultados, distinguiendo local de AWS.
- **Costo:** estimación y recursos que quedan, si hubo operaciones.
- **Git:** rama, commit y publicación realmente realizados.
- **Pendiente:** siguiente paso o bloqueo.
