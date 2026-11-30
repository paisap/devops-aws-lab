terraform {
  required_version = "= 1.17.2"
  backend "s3" {
    encrypt      = true
    use_lockfile = true
  }
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "region" {
  type = string
}

variable "environment" {
  type = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,9}$", var.environment))
    error_message = "Entorno: 2 a 10 caracteres alfanuméricos minúsculos."
  }
}

variable "name" {
  type = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,19}$", var.name))
    error_message = "Nombre: 2 a 20 caracteres alfanuméricos minúsculos."
  }
}

variable "instance_count" {
  description = "Cantidad de perfiles de inferencia; el máximo permitido lo impone resource.json."
  type        = number
  default     = 1
  validation {
    condition     = var.instance_count >= 1 && var.instance_count == floor(var.instance_count)
    error_message = "La cantidad debe ser un entero >= 1."
  }
}

variable "source_model_id" {
  description = "Modelo barato cuyo perfil de inferencia del sistema se copia; el prefijo (us./eu.) sale de la región. Cambiarlo es un cambio de tipo (PR)."
  type        = string
  default     = "amazon.nova-micro-v1:0"
  validation {
    condition     = can(regex("^[a-z0-9.-]+:[0-9]+$", var.source_model_id))
    error_message = "Debe ser el ID de un modelo, p. ej. amazon.nova-micro-v1:0."
  }
}

provider "aws" {
  region = var.region
}

data "aws_caller_identity" "current" {}

locals {
  # Prefijo del perfil de sistema por región de origen. Fuente: tarjeta del modelo Nova Micro (Amazon Bedrock User Guide,
  # model-card-amazon-nova-micro): solo existen los perfiles us. y eu. (no hay apac.). ci-roles lleva el mismo mapa.
  geo_prefix = {
    "us-east-1"    = "us"
    "us-east-2"    = "us"
    "us-west-2"    = "us"
    "eu-central-1" = "eu"
    "eu-north-1"   = "eu"
    "eu-south-1"   = "eu"
    "eu-south-2"   = "eu"
    "eu-west-1"    = "eu"
    "eu-west-3"    = "eu"
  }
  source_profile_id = "${lookup(local.geo_prefix, var.region, "")}.${var.source_model_id}"
  deployment        = "${var.environment}-${var.name}"
  tags = {
    Lab        = "devops-multicloud-lab"
    Deployment = local.deployment
  }
}

# Un perfil de inferencia de aplicación es solo un alias etiquetable de un modelo: crearlo no tiene cargo.
# El costo existe únicamente al invocar el modelo (por token); este tipo nunca invoca ni habilita acceso a modelos.
# No hay cifrado ni facturación que configurar: no almacena datos ni capacidad aprovisionada.
resource "aws_bedrock_inference_profile" "lab" {
  count       = var.instance_count
  name        = "lab-${var.name}-${count.index + 1}" # prefijo lab- fijo
  description = "Perfil de laboratorio ${local.deployment}"

  model_source {
    copy_from = "arn:aws:bedrock:${var.region}:${data.aws_caller_identity.current.account_id}:inference-profile/${local.source_profile_id}"
  }

  lifecycle {
    precondition {
      condition     = contains(keys(local.geo_prefix), var.region)
      error_message = "Nova Micro no tiene perfil de inferencia del sistema para la región ${var.region}. Regiones admitidas: ${join(", ", sort(keys(local.geo_prefix)))}. Define LAB_REGION con una de ellas."
    }
  }

  tags = local.tags
}

# Contrato del patrón genérico: todo tipo expone cuántas instancias hay desplegadas; verify planifica con este valor.
output "instance_count" {
  value = length(aws_bedrock_inference_profile.lab)
}
