# 🧪 Un laboratorio de AWS que puedes hacer tuyo

**Deja de leer sobre la nube y monta la tuya.** Con Terraform y GitHub Actions creas recursos reales en **tu propia cuenta de AWS**, los ves en la consola, confirmas que funcionan y los destruyes. Todo queda registrado y no se mueve nada sin tu aprobación.

```mermaid
flowchart LR
  A["📋 Plan en GitHub"] --> B{"¿Apruebas?"}
  B -- sí --> C["☁️ Recurso real en tu consola"]
  C --> D["✅ Verify"]
  D --> E["📋 Plan de retirada"]
  E --> F{"¿Apruebas?"}
  F -- sí --> G["🧹 Destroy"]
```

Un solo [workflow Infra](.github/workflows/infra.yml) maneja las cinco prácticas. Puedes empezar por una y seguir con la siguiente cuando quieras.

> 💸 **¿Cuenta de AWS nueva? Practica con crédito de AWS.** AWS da a las cuentas nuevas 100 USD al registrarse y hasta otros **100 USD** por completar actividades de *Explore AWS* (20 USD cada una: EC2, Lambda, Bedrock y Budgets, entre otras). Este laboratorio te deja ensayar esos mismos servicios, ver cada uno funcionando y destruirlo, y así llegas a esas actividades sabiendo lo que haces. **No está garantizado:** las actividades se completan y las reconoce AWS desde la consola (widget *Explore AWS*), solo valen para cuentas nuevas y los créditos caducan a los 12 meses. Revisa las [condiciones vigentes](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/free-tier-plans-activities.html).

---

## 🎯 Las cinco prácticas

| Práctica | Qué montas | Costo orientativo (USD) |
|---|---|---|
| 🗄️ **DynamoDB** | Una tabla NoSQL bajo demanda, sin servidor | Casi cero mientras está vacía. El almacenamiento y las lecturas/escrituras se cobran por uso. |
| 🤖 **Bedrock** | Un perfil de inferencia propio del modelo Nova Micro, para medir su uso | Crear el perfil cuesta 0. **Cada `verify` hace 3 invocaciones reales por perfil**: < 0,00003 por perfil. |
| 🖥️ **EC2** | Un servidor Ubuntu pequeño al que entras por Session Manager, **sin SSH** | ≈ 0,0165/h por instancia en `us-east-2` (incluye IPv4 y disco de 8 GB). **Destrúyelo al terminar.** |
| 💰 **Budgets** | Un presupuesto mensual de 5 USD | 0. Solo hace seguimiento: **no envía alertas ni bloquea el gasto**. |
| ⚡ **Lambda** | Una función con URL pública que responde «Hola mundo» | Nada en reposo. Las solicitudes, la ejecución, los logs y la transferencia pueden generar cargos. |

> ⚠️ Son estimaciones, no garantía de gratuidad. El bucket de estado tiene su propio costo. Detalle en [Fichas de práctica](docs/missions.md) y [Costos y Free Tier](docs/aws-free-tier.md).

---

## ✅ Requisitos

Revisa esto antes de empezar:

- [ ] **Ubuntu** o **Windows con WSL**.
- [ ] **Cuenta de AWS con un usuario IAM administrador que no sea root.** El script rechaza root ([scripts/preparar-cuenta.sh:48](scripts/preparar-cuenta.sh#L48)).
  - ¿Cuenta nueva? Entra con root, crea un usuario IAM con `AdministratorAccess` y acceso a la consola, y **activa MFA en root**. Después de eso no vuelves a usar root.
- [ ] **Cuenta de GitHub** con `git` y la CLI `gh` instalados.
- [ ] **Un agente de IA** (recomendado): [Claude Code](https://claude.com/claude-code) u OpenCode, instalado y con la sesión iniciada.

Los detalles de herramientas y del acceso local están en [requisitos y acceso local](docs/aws-local-access.md).

---

## 🚀 Arranque recomendado: con un agente de IA

**Por qué es mejor así:** toda la lógica está en el repo ([AGENTS.md](AGENTS.md)). El agente instala las herramientas, corre las pruebas, te explica el plan y el costo, y **espera tu aprobación** antes de crear o borrar algo. No tienes que memorizar comandos y tú tomas las decisiones.

Solo tres pasos son tuyos y ningún agente los hace por ti:

| # | Lo haces tú | Por qué |
|---|---|---|
| 1 | `gh auth login` | Tu sesión de GitHub |
| 2 | `aws login` | Tu sesión de AWS (con el usuario administrador, nunca root) |
| 3 | Correr `--apply` y escribir **APLICAR** | Crea permisos IAM en tu cuenta: lo decide una persona |

### En 3 pasos

**1.** Inicia sesión en GitHub:

```bash
gh auth login
```

**2.** Crea una carpeta de trabajo y abre tu agente ahí:

```bash
mkdir ~/lab && cd ~/lab
```

**3.** Pega este mensaje en el agente:

> Crea mi copia del laboratorio con `gh repo create mi-lab --template paisap/devops-aws-lab --private --clone`. Entra en la carpeta, lee AGENTS.md y guíame en modo GUIADO: instala las herramientas, corre las pruebas locales, espera a que yo haga aws login, corre preparar-cuenta.sh en plan y explícame qué va a crear y cuánto cuesta. Yo corro --apply y escribo APLICAR. Después pregúntame si quiero "despliega todo" o ir misión por misión.

Desde ahí tienes dos caminos:

- **Misión por misión:** empieza por DynamoDB y sigue la [cola de misiones](MEJORAS.md).
- **Todo de una vez:** usa los atajos 👇

### ⚡ Atajos

| Dile al agente | Qué hace |
|---|---|
| **«despliega todo»** | Crea las 5 prácticas con el nombre `demo` (una de cada una), las verifica y **las deja vivas** para que las revises en la consola. Arranca sin pedir aprobación por cada una. |
| **«destruye todo»** | Las retira en orden inverso (solo `lab-<name>-*`) y al final hace una comprobación de solo lectura. |

> 💡 Usar esas palabras cuenta como autorización para la URL pública de Lambda y para las 3 invocaciones del verify de Bedrock. **EC2 cobra por hora mientras siga viva**, así que no olvides el «destruye todo».

### 🎛️ Modos del agente

Los tres están definidos en [AGENTS.md](AGENTS.md):

- **GUIADO** (predeterminado): te explica cada paso y espera tu sí.
- **CONTROLADO**: no crea ni borra nada sin tu sí para cada plan.
- **LIBRE**: avanza sin pedirte permiso, con límites de costo y cantidad, y destruye lo que creó al terminar. Para usarlo:

> Prepara todo hasta el plan de preparar-cuenta.sh; yo corro --apply. Luego, en modo libre: despliega todo, verifica, destruye todo y entrégame el reporte. No me preguntes nada más.

---

## 🖐️ ¿Prefieres hacerlo a mano?

Perfecto, el resultado es el mismo. La preparación se hace **una sola vez por cuenta**:

1. **Crea tu copia.** Desde una carpeta donde no exista una con ese nombre:
   ```bash
   gh repo create mi-lab --template paisap/devops-aws-lab --private --clone
   cd mi-lab
   bash scripts/install-tools.sh
   bash scripts/test-local.sh
   ```
   Si falla, mira [Crear una copia desde la terminal](COMANDOS.md#crear-una-copia-desde-la-terminal). Tu copia necesita **Actions habilitadas**.
2. **Prepara tu cuenta.** Revisa [lab.env](lab.env), inicia tus sesiones de AWS y GitHub y sigue [Preparar una cuenta nueva](COMANDOS.md#preparar-una-cuenta-nueva): plan → lo revisas → `--apply` → escribes **APLICAR**.
   Actions usa `AWS_ACCESS_KEY_ID` y `AWS_SECRET_ACCESS_KEY` **del usuario CI, no del administrador**, más `AWS_ACCOUNT_ID` ([infra.yml:76–78](.github/workflows/infra.yml#L76-L78)).
3. **Opera desde la web de GitHub Actions** 👉 **[comandoshuman.md](comandoshuman.md)**. Es la guía visual paso a paso: lanzas el plan, lo apruebas, verificas y destruyes, todo con clics en Actions.
4. ¿Prefieres la terminal? Todos los comandos exactos están en [COMANDOS.md](COMANDOS.md).

Empieza por **DynamoDB**: es la más barata y la más rápida de comprobar.

---

## 🔍 Dónde verlo en tu consola

Todo lo que crea el laboratorio se llama **`lab-<name>-1`** (`-2`, `-3` si pides más de uno). `<name>` es el nombre que eliges al lanzar, por ejemplo `demo`.

> 🌎 **¿No ves nada? Revisa la región primero.** Todo vive en la región de `LAB_REGION` (por defecto `us-east-2`), que eliges arriba a la derecha en la consola. La excepción es **Budgets, que es global**.

| Práctica | Dónde lo encuentras | Qué más crea | Cómo sabes que funciona |
|---|---|---|---|
| DynamoDB | DynamoDB → Tablas → `lab-<name>-1` | Nada más. | Estado **Activa** · `RESULTADO: dynamodb tabla … ACTIVE` |
| Bedrock | Amazon Bedrock → Inference profiles → Application → `lab-<name>-1` | Nada más (el permiso de invocación está en los roles de preparación). | Estado **Active** · `RESULTADO: bedrock perfil … 3/3 invocaciones OK` |
| EC2 | EC2 → Instancias → `lab-<name>-1` | Rol y perfil de instancia para SSM (`lab-<name>-1-ssm`) y un grupo de seguridad `lab-<name>-1` **sin puertos de entrada**. | **En ejecución** + **Online** en Systems Manager → Fleet Manager · `RESULTADO: ec2 … running, SSM Online` |
| Budgets | Billing and Cost Management → Budgets → `lab-<name>-1` | Nada más. | Aparece como presupuesto mensual de costo · `RESULTADO: cost-budget …` |
| Lambda | Lambda → Funciones → `lab-<name>-1` | Rol de ejecución `lab-fn-<name>-1` y grupo de logs `/aws/lambda/lab-<name>-1` (7 días) en CloudWatch. | Abres la URL que imprime `apply`/`verify` y ves **«Hola mundo»** · `RESULTADO: lambda URL pública HTTP 200` |

Los nombres exactos aparecen en los runs de Actions.

---

## 🧹 Al terminar

1. **Destruye cada práctica** con su plan de retirada y tu aprobación, o di **«destruye todo»**.
2. **Comprueba en la consola** que no quedó nada `lab-<name>-*`.
3. **Borra las llaves del usuario CI** si ya no vas a usar el laboratorio.

**Lo que se borra y lo que queda:**

- ✅ `destroy` borra el recurso y todo lo que creó con él: la URL pública de Lambda deja de existir, y EC2 se lleva su instancia, su rol, su perfil y su grupo de seguridad.
- 📌 **La preparación se queda**: el bucket de estado y los roles CI siguen ahí y se gestionan aparte.
- 🔑 `scripts/ciclo.sh` solo necesita `gh` autenticado. Las comprobaciones con `aws` cli (la revisión final o `aws ssm start-session`) sí necesitan una sesión de AWS local.

> 🔔 **Crea tu propia alerta de facturación.** Los presupuestos de esta práctica no envían avisos.

---

## 🌎 Regiones

- `LAB_REGION` usa `us-east-2` por defecto. Si una práctica trae región en su `resource.json`, esa tiene prioridad.
- DynamoDB, EC2 y Lambda usan esa configuración y dependen de lo que esté disponible en la región. **EC2 requiere la VPC por defecto.**
- Budgets usa siempre `us-east-1` porque es un servicio global.
- Bedrock admite estas regiones de origen ([módulo](infrastructure/bedrock/main.tf) y [roles](infrastructure/ci-roles/main.tf)): `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-north-1`, `eu-south-1`, `eu-south-2`, `eu-west-1` y `eu-west-3`. El acceso al modelo y las cuotas dependen de tu cuenta.

---

## 🔮 Imagina lo que puedes montar

Cuando domines las cinco piezas, empieza a combinarlas. Tres ideas para tu propia copia. **No vienen incluidas**: cada una pide un cambio de código y revisar los permisos IAM, que es justo una buena misión propia (el patrón está en [AGENTS.md](AGENTS.md)).

- ⚡🗄️ **Tu propia API sin servidor.** Una función Lambda con URL pública que guarda y lee datos en una tabla DynamoDB: un contador de visitas, una lista de tareas o un acortador de enlaces.
- 🖥️ **Un Linux desechable para experimentar.** Levanta una EC2, entra con Session Manager sin abrir un solo puerto, prueba lo que quieras (un servicio, un script, un curso) y destrúyela al terminar. Pagas solo las horas que la usas.
- 🤖💰 **Una IA con el gasto a la vista.** Un perfil de Bedrock con Nova Micro para tu propio asistente, junto a un presupuesto de Budgets que sigue el costo. Recuerda que el presupuesto **no envía alertas ni frena el gasto**: tú lo revisas.

---

## 💡 Por qué existe

- Para aprender siguiendo el camino que va **del código a un recurso que puedes ver**.
- Para practicar **decisiones de costo y permisos**, no solo comandos.
- Para que lo repitas, lo cambies y **lo hagas tuyo**.
