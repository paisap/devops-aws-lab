#!/usr/bin/env bash
set -euo pipefail

# Comprobación local: no abre perfiles ni invoca operaciones AWS.
if ! command -v aws >/dev/null 2>&1; then
    echo 'AWS CLI no está disponible.' >&2
    exit 1
fi

version=$(aws --version 2>&1)
if [[ ! $version =~ ^aws-cli/([0-9]+)\.([0-9]+)\.([0-9]+)([[:space:]]|$) ]]; then
    echo 'No se pudo interpretar la versión de AWS CLI.' >&2
    exit 1
fi
major=$((10#${BASH_REMATCH[1]}))
minor=$((10#${BASH_REMATCH[2]}))
patch=$((10#${BASH_REMATCH[3]}))
printf 'AWS CLI detectado: %d.%d.%d\n' "$major" "$minor" "$patch"
if (( major != 2 || minor < 32 )); then
    echo 'aws login requiere AWS CLI v2 desde 2.32.0.' >&2
    exit 1
fi
echo 'Versión compatible con aws login; autenticación y permisos no verificados.'
