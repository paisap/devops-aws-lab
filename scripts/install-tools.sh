#!/usr/bin/env bash
set -euo pipefail

# AWS CLI mínimo: el mismo que exige scripts/check-aws-login.sh para `aws login`.
aws_ok() {
    [[ $("$1" --version 2>&1) =~ ^aws-cli/([0-9]+)\.([0-9]+)\. ]] &&
        (( 10#${BASH_REMATCH[1]} == 2 && 10#${BASH_REMATCH[2]} >= 32 ))
}

# No sustituir instalaciones existentes de versión distinta.
if command -v terraform >/dev/null 2>&1; then
    if [[ "$(terraform version | head -n 1)" != "Terraform v1.17.2" ]]; then
        echo 'Terraform existente no es 1.17.2; no se modificará.' >&2
        exit 1
    fi
fi

if command -v aws >/dev/null 2>&1; then
    if ! aws_ok aws; then
        echo 'AWS CLI existente no es 2.x >= 2.32; no se modificará.' >&2
        echo 'Actualízala tú (https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html, "Update") o desinstala la anterior, y vuelve a ejecutar este script.' >&2
        exit 1
    fi
fi

# Qué falta por instalar; si hace falta sudo y no está disponible sin contraseña, no se intenta nada.
faltan=()
for t in terraform aws python3; do command -v "$t" >/dev/null 2>&1 || faltan+=("$t"); done
if (( ${#faltan[@]} )) && ! sudo -n true 2>/dev/null; then
    echo "Falta instalar: ${faltan[*]}. Hace falta sudo y no está disponible sin contraseña." >&2
    echo 'Ejecuta bash scripts/install-tools.sh en tu propia terminal (pide tu contraseña de sudo).' >&2
    exit 1
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

if ! command -v terraform >/dev/null 2>&1 || ! command -v aws >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y curl gnupg ca-certificates unzip
fi

if ! command -v aws >/dev/null 2>&1; then
    # Instalador oficial de AWS CLI v2 (zip de awscli.amazonaws.com según la arquitectura).
    case "$(uname -m)" in
        x86_64|aarch64) ;;
        *) echo "Arquitectura no soportada para AWS CLI v2: $(uname -m)" >&2; exit 1 ;;
    esac
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip" -o "$TMP/awscliv2.zip"
    unzip -q "$TMP/awscliv2.zip" -d "$TMP"
    sudo "$TMP/aws/install"
    if ! aws_ok aws; then
        echo 'El instalador oficial no dejó AWS CLI >= 2.32.' >&2
        exit 1
    fi
fi

# python3: lo exigen scripts/ciclo.sh, infra.py y las pruebas locales.
if ! command -v python3 >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y python3
fi

# Terraform desde el repositorio oficial de HashiCorp
if ! command -v terraform >/dev/null 2>&1; then
    curl -fsSL https://apt.releases.hashicorp.com/gpg \
      | gpg --dearmor > "$TMP/hashicorp.gpg"

    sudo install -m 0644 "$TMP/hashicorp.gpg" \
      /usr/share/keyrings/hashicorp-archive-keyring.gpg

    . /etc/os-release

    echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com ${UBUNTU_CODENAME} main" \
      | sudo tee /etc/apt/sources.list.d/hashicorp.list

    sudo apt-get update
    sudo apt-get install -y terraform=1.17.2-1
fi

echo "=== VERIFICACIÓN ==="
if [[ "$(terraform version | head -n 1)" != "Terraform v1.17.2" ]]; then
    echo 'La instalación no contiene Terraform 1.17.2.' >&2
    exit 1
fi
terraform version
aws --version
python3 --version
