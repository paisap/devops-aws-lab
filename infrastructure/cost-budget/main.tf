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
  description = "AWS Budgets es global y se atiende desde us-east-1."
  type        = string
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
  description = "Cantidad de presupuestos; el máximo permitido lo impone resource.json."
  type        = number
  default     = 1
  validation {
    condition     = var.instance_count >= 1 && var.instance_count <= 9 && var.instance_count == floor(var.instance_count)
    error_message = "La cantidad debe ser un entero entre 1 y 9 (un dígito: lo exige la política IAM)."
  }
}

variable "monthly_usd" {
  description = "Límite mensual en USD de cada presupuesto; cambiarlo es un PR."
  type        = number
  default     = 5
  validation {
    condition     = var.monthly_usd > 0
    error_message = "El importe debe ser positivo."
  }
}

provider "aws" {
  region = var.region
}

locals {
  deployment = "${var.environment}-${var.name}"
  tags = {
    Lab        = "devops-multicloud-lab"
    Deployment = local.deployment
  }
}

# Presupuesto de costo mensual de la cuenta, sin filtros y sin alertas: el patrón no transporta correos (secretos).
# Nombre lab-<name>-<n> con <n> de un dígito: la política IAM (lab-*-?) excluye así el presupuesto permanente lab-monthly-cost.
resource "aws_budgets_budget" "lab" {
  count        = var.instance_count
  name         = "lab-${var.name}-${count.index + 1}"
  budget_type  = "COST"
  time_unit    = "MONTHLY"
  limit_amount = tostring(var.monthly_usd)
  limit_unit   = "USD"
  cost_types { include_credit = false }
  tags = local.tags
}

output "instance_count" {
  value = length(aws_budgets_budget.lab)
}
