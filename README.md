# DevOps AWS Lab

**Aprende a gestionar infraestructura en AWS con Terraform, GitHub Actions y aprobación humana.**

Un laboratorio para practicar el ciclo completo de la infraestructura: revisar un plan, crear recursos, comprobar su funcionamiento y retirarlos cuando termina la práctica. Pensado para personas que quieren aprender DevOps, tanto operando manualmente como con ayuda de un agente.

> **En preparación.** Este repositorio privado contiene, por ahora, únicamente esta bienvenida. El código y las guías se incorporarán tras revisar la copia del laboratorio original. Todavía no hay workflows ni comandos de despliegue disponibles aquí.

## Qué encontrarás

La organización prevista reúne:

- **Infraestructura como código:** ejemplos de EC2, DynamoDB, Lambda, Bedrock y presupuestos.
- **Un procedimiento común:** el mismo flujo para operar desde GitHub Actions o con asistencia de un agente.
- **Pruebas y evidencia:** distinguir lo validado en local de lo comprobado realmente en AWS.
- **Documentación para empezar desde cero:** configuración propia, preparación de cuenta y prácticas guiadas.
- **Un panel local:** apoyo visual para explorar el laboratorio, sin publicar información de tu cuenta.

## Empieza aquí

1. **Entiende el objetivo:** es un entorno de aprendizaje, no una plataforma lista para producción.
2. **Espera la guía de preparación:** no reutilices credenciales, buckets ni configuración de otra persona.
3. **Elige cómo trabajar:** desde la web de GitHub Actions, desde terminal o con un agente bajo supervisión.
4. **Completa cada práctica:** planificar, aprobar, crear, verificar y retirar; no dejar recursos olvidados.

Estos pasos describen el recorrido previsto. Las instrucciones ejecutables llegarán con el código.

## Cómo se usará

```mermaid
flowchart LR
    U[Persona / agente supervisado] --> G[GitHub Actions]
    G --> P[Plan Terraform]
    P --> A[Aprobación humana]
    A --> C[Crear infraestructura]
    C --> V[Verificar]
    V --> D[Plan de retirada]
    D --> H[Aprobación humana]
    H --> R[Destruir recursos de la práctica]
```

El código define qué se quiere desplegar; el plan permite revisar los cambios antes de autorizarlos. **Un commit no equivale a un despliegue**, y una prueba local no demuestra que un recurso funcione en AWS.

## Mapa de documentación previsto

| Archivo | Para qué servirá |
|---|---|
| `AGENTS.md` | Reglas permanentes, límites y modos de trabajo de los agentes. |
| `CLAUDE.md` | Referencia única a `AGENTS.md`. |
| `COMANDOS.md` | Comandos exactos y preparación de una cuenta nueva. |
| `comandoshuman.md` | Guía visual para operar desde la web de Actions. |
| `docs/missions.md` | Prácticas educativas y sus objetivos. |
| `docs/aws-free-tier.md` | Criterios de costos y límites del nivel gratuito. |
| `docs/resource-catalog.md` | Evidencia propia de recursos verificados, cuando exista. |

## Seguridad y costos

- Nunca subas credenciales, tokens, estados ni planes Terraform.
- Utiliza tu propia configuración y permisos limitados.
- Revisa el costo antes de crear recursos: **Free Tier no significa costo cero**.
- Un presupuesto avisa del gasto; no garantiza detenerlo.
- La creación, la exposición pública y la destrucción de recursos requieren aprobación explícita.
- La infraestructura persistente, como el almacenamiento de estado, necesita una gestión separada de las prácticas.

## Recomendación para tu primera práctica

Empieza con un recurso pequeño, una cantidad mínima y un presupuesto revisado. Aprende también a retirarlo y guarda la evidencia del ciclo antes de pasar al siguiente ejercicio.

---

Esta edición se prepara como una copia independiente: sin historial, configuración personal ni cambios en la lógica del laboratorio de origen. Su publicación pública queda pendiente de revisión.
