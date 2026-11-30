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
  description = "Cantidad de tablas; el máximo permitido lo impone resource.json."
  type        = number
  default     = 1
  validation {
    condition     = var.instance_count >= 1 && var.instance_count == floor(var.instance_count)
    error_message = "La cantidad debe ser un entero >= 1."
  }
}

provider "aws" {
  region = var.region
}

# El entorno va solo en los tags y en la ruta del estado, no en el nombre de la tabla.
locals {
  deployment = "${var.environment}-${var.name}"
  tags = {
    Lab        = "devops-multicloud-lab"
    Deployment = local.deployment
  }
}

# Sin bloque server_side_encryption: DynamoDB cifra siempre en reposo con una clave
# propiedad de AWS, sin cargo ni KMS. Una clave administrada o propia añadiría costo y permisos.
resource "aws_dynamodb_table" "lab" {
  count                       = var.instance_count
  name                        = "lab-${var.name}-${count.index + 1}" # prefijo lab- fijo: la política IAM de ci-roles depende de él
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "id"
  deletion_protection_enabled = false # laboratorio: debe poder retirarse

  attribute {
    name = "id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = false
  }

  tags = local.tags
}

# Contrato del patrón genérico: todo tipo expone cuántas instancias hay desplegadas; verify planifica con este valor.
output "instance_count" {
  value = length(aws_dynamodb_table.lab)
}
