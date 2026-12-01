# Guía visual: operar un recurso desde GitHub Actions

GitHub → **Actions** → **Infra** → **Run workflow**. Cada operación es una ejecución distinta.
Ejemplo con `bedrock` y el nombre de práctica `demo`; cambia `directory` y `name` para otro recurso.

```mermaid
flowchart LR
    A[plan] --> B{{Tu aprobación y costo}}
    B --> C[apply]
    C --> D[verify]
    D --> E[plan-destroy]
    E --> F{{Tu aprobación}}
    F --> G[destroy]
```

Antes, completa [la preparación de cuenta](COMANDOS.md#preparar-una-cuenta-nueva). El workflow debe estar en `main`; en otra rama el job se omite. `plan` y `plan-destroy` consultan AWS sin aplicar cambios. **`verify` también puede generar uso facturable**, en particular invocaciones del modelo.

## Paso 1 — plan

En **Run workflow**, selecciona `main` y rellena:

| Input | Valor |
|---|---|
| `directory` | `infrastructure/bedrock` |
| `name` | `demo` |
| `operation` | `plan` |
| `count` | `1` (vacío usa `resource.json`) |
| `confirmation`, `plan_run_id` | Vacíos |

Abre la ejecución → job **operate** → **Ejecutar la operación**. Revisa creación del perfil, cantidad y commit. Copia el número final de la URL de esa ejecución: será tu `plan_run_id`.

**Decide antes de seguir:** crear el perfil no tiene cargo; verificarlo sí invoca el modelo. Aprueba ese plan y ese costo.

## Paso 2 — apply

Nuevo **Run workflow**, siempre en `main`, con el mismo `directory` y `name`:

| Input | Valor |
|---|---|
| `operation` | `apply` |
| `confirmation` | `APLICAR:bedrock/demo` |
| `plan_run_id` | El número del plan aprobado |
| `count` | Vacío |

Espera al éxito de **operate**, no solo a que se acepte el formulario. Si `main` avanzó o caducó el artefacto, repite el plan y su aprobación.

## Paso 3 — verify

Mismo directorio y nombre, `operation=verify`; los demás campos vacíos.
Bedrock comprueba el perfil y hace **tres invocaciones reales por perfil**: `converse`, `invoke-model` y `converse-stream`. Estimación para las llamadas cortas: < 0,00003 USD por perfil; revisa [costos](docs/aws-free-tier.md).

En tu consola AWS, región elegida → Bedrock → perfiles de inferencia: busca el nombre de tu práctica. Rojo en Actions indica fallo o deriva: revisa el log antes de continuar.

## Paso 4 — plan-destroy

Mismo directorio y nombre, `operation=plan-destroy`; el resto vacío. Revisa qué se eliminará y copia el número de **esta nueva ejecución**.

**Decide de nuevo:** aprobar una creación no autoriza su retirada.

## Paso 5 — destroy

Mismo directorio y nombre:

| Input | Valor |
|---|---|
| `operation` | `destroy` |
| `confirmation` | `DESTRUIR:bedrock/demo` |
| `plan_run_id` | El número del plan de retirada |
| `count` | Vacío |

Comprueba éxito y estado vacío; el perfil debe desaparecer de tu consola. El modelo base no se elimina.

## Qué cambia con otro tipo

| Tipo | `directory` | Aplicar | Destruir |
|---|---|---|---|
| DynamoDB | `infrastructure/dynamodb` | `APLICAR:dynamodb/<name>` | `DESTRUIR:dynamodb/<name>` |
| Bedrock | `infrastructure/bedrock` | `APLICAR:bedrock/<name>` | `DESTRUIR:bedrock/<name>` |
| EC2 | `infrastructure/ec2` | `APLICAR:ec2/<name>` | `DESTRUIR:ec2/<name>` |
| Budgets | `infrastructure/cost-budget` | `APLICAR:cost-budget/<name>` | `DESTRUIR:cost-budget/<name>` |
| Lambda | `infrastructure/lambda` | `APLICAR:lambda/<name>` | `DESTRUIR:lambda/<name>` |

Sustituye `<name>` por tu nombre de despliegue. Lambda publica una URL accesible a cualquiera: aprueba esa exposición antes del apply. Los costos y comprobaciones de cada tipo están en [las fichas](docs/missions.md).

## Si algo sale mal

| Señal | Acción |
|---|---|
| No aparece Run workflow | Comprueba que el workflow esté en `main`, Actions esté habilitado y tengas permiso. |
| Job omitido | Comprueba la rama: debe ser `main`. |
| Commit distinto o artefacto vencido | Repite el plan y la aprobación. |
| Confirmación rechazada | Revisa mayúsculas, tipo y nombre exactos. |
| Fallo en apply o verify | Investiga la ejecución y posibles recursos parciales antes de reintentar. |
| Operaciones simultáneas del mismo nombre | Espera: se serializan por tipo y nombre. |
