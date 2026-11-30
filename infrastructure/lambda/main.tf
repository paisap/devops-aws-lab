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
  description = "Cantidad de funciones; el máximo permitido lo impone resource.json."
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

locals {
  deployment = "${var.environment}-${var.name}"
  # Prefijo lab- fijo: la política IAM de ci-roles depende de él (funciones lab-*, roles lab-fn-*).
  names = [for i in range(var.instance_count) : "lab-${var.name}-${i + 1}"]
  tags = {
    Lab        = "devops-multicloud-lab"
    Deployment = local.deployment
  }
}

# El ZIP va versionado (code.zip, generado con package.py y comprobado por scripts/test_lambda_zip.py): un plan
# guardado se aplica en otro runner y no puede depender de un archivo generado durante el plan.
locals {
  zip_path = "${path.module}/code.zip"
}

resource "aws_cloudwatch_log_group" "lab" {
  count             = var.instance_count
  name              = "/aws/lambda/${local.names[count.index]}"
  retention_in_days = 7
  tags              = local.tags
}

resource "aws_iam_role" "lab" {
  count = var.instance_count
  name  = "lab-fn-${var.name}-${count.index + 1}"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "lambda.amazonaws.com" }
  }] })
  tags = local.tags
}

# Solo escritura de logs (política administrada de AWS).
resource "aws_iam_role_policy_attachment" "logs" {
  count      = var.instance_count
  role       = aws_iam_role.lab[count.index].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_lambda_function" "lab" {
  count            = var.instance_count
  function_name    = local.names[count.index]
  filename         = local.zip_path
  source_code_hash = filebase64sha256(local.zip_path)
  role             = aws_iam_role.lab[count.index].arn
  runtime          = "python3.13"
  handler          = "index.handler"
  timeout          = 3
  memory_size      = 128
  tags             = local.tags
  depends_on       = [aws_iam_role_policy_attachment.logs, aws_cloudwatch_log_group.lab]
}

# Function URL pública (autorizada solo para las funciones lab-* y mientras dure el ciclo): solo la página «Hola mundo».
resource "aws_lambda_function_url" "lab" {
  count              = var.instance_count
  function_name      = aws_lambda_function.lab[count.index].function_name
  authorization_type = "NONE"
  depends_on         = [aws_lambda_permission.url, aws_lambda_permission.invoke]
}

resource "aws_lambda_permission" "url" {
  count                  = var.instance_count
  statement_id           = "FunctionURLAllowPublicAccess"
  function_name          = local.names[count.index]
  principal              = "*"
  action                 = "lambda:InvokeFunctionUrl"
  function_url_auth_type = "NONE"
  depends_on             = [aws_lambda_function.lab]
}

resource "aws_lambda_permission" "invoke" {
  count                    = var.instance_count
  statement_id             = "FunctionURLAllowInvokeAction"
  function_name            = local.names[count.index]
  principal                = "*"
  action                   = "lambda:InvokeFunction"
  invoked_via_function_url = true
  depends_on               = [aws_lambda_function.lab]
}

# Contrato del patrón genérico: instancias desplegadas (verify planifica con este valor).
output "instance_count" {
  value = length(aws_lambda_function.lab)
}

# Contrato opcional: infra.py imprime estas URL en apply y verify.
output "public_urls" {
  value = [for u in aws_lambda_function_url.lab : u.function_url]
}
