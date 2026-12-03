# Propuestas para presentar el laboratorio

## Nueva propuesta para revisión

**[V5 · Tu cuenta. Tu infraestructura. Una base para seguir construyendo.](README-v5.md)**

Revisión acotada: toma el README de `origin/main` y cambia solo la apertura para presentar una base de infraestructura propia y extensible. Desde «Cinco prácticas» conserva el contenido de main; únicamente adapta las rutas de enlaces para que funcionen dentro de esta carpeta.

## Propuesta anterior: V4

**[V4 · Un laboratorio de AWS que puedes hacer tuyo](README-v4.md)**

La nueva versión abre con un recorrido concreto en EC2: revisar el plan, aprobar, entrar a Ubuntu por SSM y retirar los recursos. Acerca **Use this template** y la preparación al inicio, presenta las cinco prácticas en tres columnas y conecta web, terminal y agente con el mismo flujo.

Las versiones V1–V4 quedan como antecedentes de la exploración; todavía no hay una alternativa seleccionada para reemplazar el README principal.

## Exploración anterior

Propuestas para conversar y elegir, todavía no para publicar. El [README principal](../../README.md) sigue siendo la entrada vigente.

| Propuesta | Experiencia | Para quién |
|---|---|---|
| [V1 · Hagámoslo paso a paso](README-v1.md) | Recorrido de principio a fin, con las prácticas en fichas cortas. | Quien quiere aprender acompañado, sin perderse entre enlaces. |
| [V2 · ¿Qué necesitas hoy?](README-v2.md) | Entrada por preguntas; catálogo compacto y mapa de consulta. | Quien alterna entre aprender, operar y resolver dudas. |
| [V3 · Del código a la evidencia](README-v3.md) | Bitácora: cada etapa tiene una decisión y un resultado comprobable. | Quien quiere entender el contrato técnico y revisar el trabajo. |

Las tres conservan preparación, cinco prácticas, costos orientativos, ubicación en consola, verificación, retirada y base persistente. Cambian el recorrido de lectura, no el funcionamiento. Los enlaces son relativos a esta carpeta; al llevar una propuesta a la raíz habrá que ajustarlos.

## Acuerdo editorial

- Trabajar solo en `README.md`, `COMANDOS.md`, `comandoshuman.md`, `docs/` y recursos visuales asociados. Consultar la implementación sin modificar `scripts/`, `infrastructure/`, `.github/` ni `AGENTS.md`.
- Mantener una sola rama: `astra/documentation-lab`. Antes de cada tarea, revisar Git, consultar `origin` e incorporar los cambios recientes de `main` conservando el trabajo ajeno. No usar force push ni reescribir el historial; consultar si un conflicto no permite conservar ambos trabajos.
- Crear propuestas, diagramas y SVG locales, hacer comprobaciones locales no destructivas y commits en esta rama sin pedir permiso por cada ajuste creativo.
- Conservar instrucciones y funcionalidades documentadas. Usar lenguaje claro y cercano, con un toque colombiano suave: «vamos por partes», «ojo con el costo», «listo». Sin llenar cada párrafo de muletillas.
- Comprobar afirmaciones, comandos, permisos, enlaces y procedimientos contra el código. No inventar funcionalidades, resultados, métricas ni evidencias. Distinguir estimaciones de costos de tarifas vigentes comprobadas.
- Diseñar para GitHub, móvil y temas claro y oscuro, sin dependencias externas innecesarias ni sacrificar información operativa.
- No consultar Internet, desplegar infraestructura ni modificar funcionalidades sin autorización. La sincronización Git solicitada forma parte de esta tarea.
- No sustituir el README principal hasta que el propietario elija. Después, perfeccionar la alternativa elegida, verificarla, retirar las descartadas de la versión destinada a publicación y preparar un único PR consolidado. La integración en `main` y la publicación requieren aprobación explícita.
- Al terminar, dejar el árbol de trabajo limpio e informar cambios, pruebas realmente ejecutadas, rama, commit, publicación y pendientes.

## Base de revisión

Estas propuestas parten de `main` en `14034d5`. Las referencias de costos proceden de [los criterios del laboratorio](../aws-free-tier.md); no son una cotización actualizada ni gasto observado.

| Afirmación | Fuente de implementación |
|---|---|
| Cinco operaciones; job restringido a `main`; plan conservado un día | [Infra](../../.github/workflows/infra.yml) |
| Terminal con `gh`, Python 3 y plan identificado por run | [ciclo.sh](../../scripts/ciclo.sh) |
| Preparación con identidad no root y secretos CI | [preparar-cuenta.sh](../../scripts/preparar-cuenta.sh) |
| EC2, SSM, disco y red | [Módulo EC2](../../infrastructure/ec2/main.tf) |
| Nova Micro, regiones y tres invocaciones | [Módulo Bedrock](../../infrastructure/bedrock/main.tf) y [verify](../../infrastructure/bedrock/hooks/verify.sh) |
| URL pública, rol y logs de siete días | [Módulo Lambda](../../infrastructure/lambda/main.tf) |
| Resultados de cada práctica | Hooks de [DynamoDB](../../infrastructure/dynamodb/hooks/verify.sh), [EC2](../../infrastructure/ec2/hooks/verify.sh), [Budgets](../../infrastructure/cost-budget/hooks/verify.sh) y [Lambda](../../infrastructure/lambda/hooks/verify.sh) |

## Antes de elegir

Lee una versión como si acabaras de llegar: ¿sabes dónde empezar, qué cuesta, cómo comprobarlo y cómo retirarlo? Después revisa la profundidad técnica en sus enlaces. No hay badges de éxito ni resultados de despliegue: esto es una propuesta documental.

## Comprobaciones de la entrega inicial (V1–V3)

- Revisión local de los cuatro documentos: 61 enlaces y anclas locales válidos, bloques de código cerrados y sin patrones de claves AWS, claves privadas ni IDs de cuenta.
- `bash scripts/test-local.sh`, con `TMPDIR=/tmp/opencode` y `TF_LOCAL_PROVIDER_DIR` apuntando a un espejo local vacío para evitar descargas: **52 tests Python aprobados** y `fmt` de bootstrap aprobado. La suite se detuvo en `init` de bootstrap por falta del proveedor `hashicorp/aws`; la validación Terraform completa queda pendiente.
- Sin operaciones AWS ni comprobaciones de tarifas en Internet. Las señales de `verify` se contrastaron con el código, no con una cuenta desplegada.
- Markdown nativo, sin imágenes remotas ni estilos que dependan del tema. Se sustituyó la tabla operativa ancha por fichas; falta revisión visual en GitHub, móvil y ambos temas antes de publicar.
