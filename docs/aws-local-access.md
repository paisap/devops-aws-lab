# Acceso AWS local

Usa una identidad **no root**. El usuario inicia sesión personalmente, con MFA cuando corresponda; no comparte códigos, enlaces de autorización ni credenciales en el chat o repositorio.

## Herramientas y sesión

Para preparar la cuenta necesitas Git, GitHub CLI (`gh`), Python 3, Terraform 1.17.2 y AWS CLI v2. `aws login` requiere CLI ≥ 2.32 y permisos de inicio de sesión, como `SignInLocalDevelopmentAccess` según la guía oficial. Los permisos para recursos son adicionales.

`scripts/ciclo.sh` no usa `gh run list --event` (versiones antiguas del paquete del sistema no lo reconocen): `infra.yml` solo se dispara por `workflow_dispatch` y basta el título exacto del run. Aun así, si `gh` es muy antiguo, actualízalo desde una fuente oficial. Si el script informa que no encontró un run después de enviar el dispatch, inspecciona los runs existentes antes de volver a enviarlo: el workflow podría haberse iniciado aunque la consulta local haya fallado.

```bash
bash scripts/check-aws-login.sh
# Solo comprueba la versión local, no autentica ni consulta AWS.
aws login --profile mi-lab
# Si el navegador no abre en WSL, usa la opción --remote.
gh auth login
```

Con IAM Identity Center existente, usa `aws configure sso --profile mi-lab` y `aws sso login --profile mi-lab`. No crees identidades ni cambies la organización como parte implícita del login.

Comprueba en privado la cuenta y el ARN con `aws sts get-caller-identity --profile mi-lab`, comparándolos con los esperados. El nombre del perfil no garantiza permisos ni cuenta correcta. Revisa la precedencia de credenciales sin publicar sus valores ni usar `--debug`.

La caché de login contiene credenciales: no leerla ni versionarla. Para cerrar una sesión de login, usa `aws logout --profile mi-lab`.

## Preparación y autenticación de Actions

Sigue [COMANDOS.md](../COMANDOS.md#preparar-una-cuenta-nueva): primero plan de preparación y después, con aprobación, apply por el propietario. Para esa preparación se necesitan permisos de administración; son distintos de los roles acotados usados por CI.

La implementación utiliza una identidad IAM con clave en GitHub Secrets y un rol por tipo. No configura OIDC. Si la identidad no existe, el script crea una clave y la envía directamente a Secrets; si existe, no crea ni rota claves y señala secretos faltantes.

- Secretos de repositorio: `AWS_ACCOUNT_ID`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`.
- Variables del environment `infra-lab`: `STATE_BUCKET`, `STATE_REGION`, `LAB_REGION`.
- Environment y workflow restringidos a `main`; sin claves SSH para EC2.

Restringe quién modifica workflows y accede a Secrets. Una confirmación escrita no sustituye los permisos de GitHub ni una revisión independiente; las posibilidades de protección de environments dependen de tu plan de GitHub. Una clave persistente puede utilizarse fuera de Actions: ante exposición, desactívala, investiga y rótala con autorización.

## Instalar o actualizar herramientas

Comprueba `type -a aws`, `aws --version` y `gh --version` antes de instalar; varias instalaciones pueden competir en `PATH` y el paquete `gh` del sistema puede estar desactualizado. Revisa [install-tools.sh](../scripts/install-tools.sh) y las versiones que fija. Para otra versión, sigue las guías oficiales de [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) y [GitHub CLI](https://github.com/cli/cli/blob/trunk/docs/install_linux.md), y verifica firma o checksum y procedencia antes de ejecutar el instalador.

EC2 se accede por SSM, sin puerto 22 ni clave privada. Para `aws ssm start-session` instala Session Manager Plugin y usa un perfil autorizado. Los pasos están en [COMANDOS.md](../COMANDOS.md).

## Fuentes oficiales

- [AWS login](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sign-in.html).
- [IAM Identity Center](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sso.html).
- [Precedencia de autenticación](https://docs.aws.amazon.com/cli/latest/userguide/cli-chap-authentication.html).
- [Instalación y firma del CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html).
- [Session Manager Plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html).
