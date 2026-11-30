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
        exit 1
    fi
fi

# Exigir una versión exacta de paquete disponible en el repositorio de Ubuntu.
if ! command -v aws >/dev/null 2>&1 && [[ -z "${AWSCLI_APT_VERSION:-}" ]]; then
    echo 'Defina AWSCLI_APT_VERSION con la versión exacta del paquete awscli (AWS CLI >= 2.32).' >&2
    exit 1
fi

if ! command -v terraform >/dev/null 2>&1 || ! command -v aws >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y curl gnupg ca-certificates
fi

if ! command -v aws >/dev/null 2>&1; then
    sudo apt-get install -y "awscli=${AWSCLI_APT_VERSION}"
    if ! aws_ok aws; then
        echo 'El paquete instalado no contiene AWS CLI >= 2.32.' >&2
        exit 1
    fi
fi

# python3: lo exigen scripts/ciclo.sh, infra.py y las pruebas locales.
if ! command -v python3 >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y python3
fi

# Node.js: lo exigen la prueba de la plantilla de Lambda (`node --test`, scripts/test-local.sh y CI).
if ! command -v node >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y nodejs
fi
if [[ ! $(node --version) =~ ^v([0-9]+)\. ]] || (( 10#${BASH_REMATCH[1]} < 18 )); then
    echo 'Node.js debe ser >= 18 (node --test).' >&2
    exit 1
fi

# Terraform desde el repositorio oficial de HashiCorp
if ! command -v terraform >/dev/null 2>&1; then
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT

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
node --version
python3 --version
