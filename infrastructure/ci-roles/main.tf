# Bootstrap manual: un rol de CI por tipo de recurso de infrastructure/<tipo>/.
# Se aplica a mano con credenciales de administración (ver README, sección «Operador genérico»).
# Cada tipo nuevo añade una entrada en local.roles; su role_name debe coincidir con resource.json.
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

variable "account_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Cuenta esperada obligatoria."
  }
}

variable "region" {
  description = "Región del laboratorio (LAB_REGION): proveedor para IAM (global) y única región permitida a los roles."
  type        = string
  default     = "us-east-2"
}

variable "state_bucket" {
  description = "Bucket S3 del estado de Terraform (el mismo STATE_BUCKET de los environments)."
  type        = string
}

variable "source_principal_arn" {
  description = "Principal AWS explícito de la identidad CI existente (la misma confianza que rds-lab-ci); no usar * ni sesiones STS."
  type        = string
  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:(user|role)/", var.source_principal_arn))
    error_message = "Debe ser el ARN de un usuario o rol IAM."
  }
}

variable "table_prefix" {
  description = "Prefijo de las tablas DynamoDB del laboratorio (coincide con main.tf de infrastructure/dynamodb)."
  type        = string
  default     = "lab-"
}

variable "iam_prefix" {
  description = "Prefijo de los roles y perfiles de instancia del laboratorio (coincide con main.tf de infrastructure/ec2)."
  type        = string
  default     = "lab-"
}

variable "function_prefix" {
  description = "Prefijo de las funciones Lambda del laboratorio (coincide con infrastructure/lambda; no alcanza explore-aws-progress)."
  type        = string
  default     = "lab-"
}

variable "budget_prefix" {
  description = "Prefijo de los presupuestos del laboratorio (coincide con infrastructure/cost-budget)."
  type        = string
  default     = "lab-"
}

variable "ubuntu_owner_id" {
  description = "Cuenta de Canonical, dueña de las AMI de infrastructure/ec2 (junto con el alias «amazon» que AWS les asigna)."
  type        = string
  default     = "099720109477"
}

variable "bedrock_model_id" {
  description = "Modelo base del perfil de sistema; solo ese modelo puede invocarse."
  type        = string
  default     = "amazon.nova-micro-v1:0"
}

provider "aws" {
  region = var.region
}

locals {
  state_arn = "arn:aws:s3:::${var.state_bucket}"

  # Perfil de sistema de Nova Micro por región de origen. Fuente: tarjeta del modelo (Amazon Bedrock User Guide,
  # model-card-amazon-nova-micro): solo existen los perfiles us. y eu.; el destino depende de la región de origen.
  # Sin entrada, no se crea el rol bedrock (el tipo bedrock falla con un mensaje claro).
  bedrock_us = ["us-east-1", "us-east-2", "us-west-2"]
  bedrock_eu = ["eu-central-1", "eu-north-1", "eu-west-1", "eu-west-3"]
  bedrock_geo = {
    "us-east-1"    = { prefix = "us", destinations = local.bedrock_us }
    "us-east-2"    = { prefix = "us", destinations = local.bedrock_us }
    "us-west-2"    = { prefix = "us", destinations = local.bedrock_us }
    "eu-central-1" = { prefix = "eu", destinations = local.bedrock_eu }
    "eu-north-1"   = { prefix = "eu", destinations = local.bedrock_eu }
    "eu-west-1"    = { prefix = "eu", destinations = local.bedrock_eu }
    "eu-west-3"    = { prefix = "eu", destinations = local.bedrock_eu }
    "eu-south-1"   = { prefix = "eu", destinations = concat(local.bedrock_eu, ["eu-south-1"]) }
    "eu-south-2"   = { prefix = "eu", destinations = concat(local.bedrock_eu, ["eu-south-2"]) }
  }
  bedrock_selected           = lookup(local.bedrock_geo, var.region, { prefix = "", destinations = [] })
  bedrock_system_profile_arn = "arn:aws:bedrock:${var.region}:${var.account_id}:inference-profile/${local.bedrock_selected.prefix}.${var.bedrock_model_id}"
  bedrock_model_arns         = [for r in local.bedrock_selected.destinations : "arn:aws:bedrock:${r}::foundation-model/${var.bedrock_model_id}"]

  roles_all = {
    bedrock = {
      role_name = "infra-bedrock-ci"
      statements = [
        {
          Sid      = "StateBucket"
          Effect   = "Allow"
          Action   = "s3:ListBucket"
          Resource = local.state_arn
          Condition = {
            StringLike = { "s3:prefix" = "cuentas/${var.account_id}/*/bedrock/*" }
          }
        },
        {
          Sid      = "StatePrefixBedrockOnly"
          Effect   = "Allow"
          Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
          Resource = "${local.state_arn}/cuentas/${var.account_id}/*/bedrock/*"
        },
        {
          # Crear y etiquetar: la etiqueta Lab es obligatoria en la petición (aws:RequestTag) y se exige también en el
          # perfil de sistema y el modelo copiados, que admiten aws:RequestTag según la Service Authorization Reference.
          Sid    = "CreateLabProfilesTagged"
          Effect = "Allow"
          Action = ["bedrock:CreateInferenceProfile", "bedrock:TagResource"]
          Resource = [
            "arn:aws:bedrock:${var.region}:${var.account_id}:application-inference-profile/*",
            local.bedrock_system_profile_arn,
          ]
          Condition = {
            StringEquals = { "aws:RequestedRegion" = var.region, "aws:RequestTag/Lab" = "devops-multicloud-lab" }
          }
        },
        {
          Sid      = "CreateFromSourceModel"
          Effect   = "Allow"
          Action   = "bedrock:CreateInferenceProfile"
          Resource = local.bedrock_model_arns
          Condition = {
            StringEquals = { "aws:RequestedRegion" = var.region, "aws:RequestTag/Lab" = "devops-multicloud-lab" }
          }
        },
        {
          # Después de crear, todo sobre un perfil de aplicación exige la etiqueta Lab en el recurso (aws:ResourceTag).
          Sid    = "ManageLabProfilesByTag"
          Effect = "Allow"
          Action = [
            "bedrock:DeleteInferenceProfile", "bedrock:GetInferenceProfile",
            "bedrock:ListTagsForResource", "bedrock:UntagResource", "bedrock:TagResource"
          ]
          Resource = "arn:aws:bedrock:${var.region}:${var.account_id}:application-inference-profile/*"
          Condition = {
            StringEquals = { "aws:RequestedRegion" = var.region, "aws:ResourceTag/Lab" = "devops-multicloud-lab" }
          }
        },
        {
          # Solo lectura del perfil de sistema que se copia (no admite etiquetas de recurso).
          Sid       = "ReadSourceProfile"
          Effect    = "Allow"
          Action    = "bedrock:GetInferenceProfile"
          Resource  = local.bedrock_system_profile_arn
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
        },
        {
          # Invocar (Converse e InvokeModel usan bedrock:InvokeModel; ConverseStream e InvokeModelWithResponseStream, bedrock:InvokeModelWithResponseStream) solo a través de perfiles etiquetados del laboratorio.
          Sid      = "InvokeLabProfilesByTag"
          Effect   = "Allow"
          Action   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
          Resource = "arn:aws:bedrock:${var.region}:${var.account_id}:application-inference-profile/*"
          Condition = {
            StringEquals = { "aws:RequestedRegion" = var.region, "aws:ResourceTag/Lab" = "devops-multicloud-lab" }
          }
        },
        {
          # El enrutamiento exige invocar también el perfil de sistema y el modelo en cada región de destino; solo cuando
          # la llamada llega por un perfil de aplicación (bedrock:InferenceProfileArn). Sin invocación directa del modelo.
          Sid      = "InvokeSourceModelOnlyViaLabProfiles"
          Effect   = "Allow"
          Action   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
          Resource = concat([local.bedrock_system_profile_arn], local.bedrock_model_arns)
          Condition = {
            ArnLike = { "bedrock:InferenceProfileArn" = "arn:aws:bedrock:${var.region}:${var.account_id}:application-inference-profile/*" }
          }
        }
      ]
    }
    ec2 = {
      role_name = "infra-ec2-ci"
      statements = [
        {
          Sid      = "StateBucket"
          Effect   = "Allow"
          Action   = "s3:ListBucket"
          Resource = local.state_arn
          Condition = {
            StringLike = { "s3:prefix" = "cuentas/${var.account_id}/*/ec2/*" }
          }
        },
        {
          Sid      = "StatePrefixEc2Only"
          Effect   = "Allow"
          Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
          Resource = "${local.state_arn}/cuentas/${var.account_id}/*/ec2/*"
        },
        {
          # Lecturas sin permisos a nivel de recurso (AWS exige Resource "*"): no modifican nada.
          Sid    = "DescribeReadOnly"
          Effect = "Allow"
          Action = [
            "ec2:DescribeInstances", "ec2:DescribeInstanceStatus", "ec2:DescribeInstanceTypes", "ec2:DescribeInstanceAttribute",
            "ec2:DescribeInstanceCreditSpecifications", "ec2:DescribeVolumes", "ec2:DescribeTags", "ec2:DescribeImages",
            "ec2:DescribeVpcs", "ec2:DescribeVpcAttribute", "ec2:DescribeSubnets", "ec2:DescribeSecurityGroups",
            "ec2:DescribeSecurityGroupRules", "ec2:DescribeNetworkInterfaces", "ec2:DescribeAvailabilityZones",
            "ec2:DescribeAccountAttributes", "ssm:DescribeInstanceInformation"
          ]
          Resource  = "*"
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
        },
        {
          # Lanzar: la instancia y sus discos nacen con la etiqueta Lab (aws:RequestTag).
          Sid      = "RunInstancesTagged"
          Effect   = "Allow"
          Action   = "ec2:RunInstances"
          Resource = ["arn:aws:ec2:${var.region}:${var.account_id}:instance/*", "arn:aws:ec2:${var.region}:${var.account_id}:volume/*"]
          Condition = {
            StringEquals = { "aws:RequestedRegion" = var.region, "aws:RequestTag/Lab" = "devops-multicloud-lab" }
          }
        },
        {
          # Recursos que se usan al lanzar: red y grupo de seguridad de la cuenta, y solo AMI de Canonical.
          Sid    = "RunInstancesUses"
          Effect = "Allow"
          Action = "ec2:RunInstances"
          Resource = [
            "arn:aws:ec2:${var.region}:${var.account_id}:network-interface/*",
            "arn:aws:ec2:${var.region}:${var.account_id}:subnet/*",
            "arn:aws:ec2:${var.region}:${var.account_id}:security-group/*"
          ]
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
        },
        {
          # AWS publica las AMI de Canonical con el alias de propietario «amazon» (describe-images: ImageOwnerAlias), y la
          # condición ec2:Owner evalúa ese alias, no el ID de cuenta (apply 46195174740, RunInstances sobre image/*).
          Sid       = "RunInstancesCanonicalImage"
          Effect    = "Allow"
          Action    = "ec2:RunInstances"
          Resource  = "arn:aws:ec2:${var.region}::image/*"
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region, "ec2:Owner" = ["amazon", var.ubuntu_owner_id] } }
        },
        {
          Sid      = "TagOnCreate"
          Effect   = "Allow"
          Action   = "ec2:CreateTags"
          Resource = ["arn:aws:ec2:${var.region}:${var.account_id}:*/*"]
          Condition = {
            StringEquals = { "aws:RequestedRegion" = var.region, "ec2:CreateAction" = ["RunInstances", "CreateSecurityGroup"] }
          }
        },
        {
          Sid    = "ManageLabInstancesByTag"
          Effect = "Allow"
          Action = [
            "ec2:TerminateInstances", "ec2:StopInstances", "ec2:StartInstances", "ec2:ModifyInstanceAttribute",
            "ec2:ModifyInstanceMetadataOptions", "ec2:ModifyInstanceCreditSpecification", "ec2:CreateTags", "ec2:DeleteTags"
          ]
          Resource  = "arn:aws:ec2:${var.region}:${var.account_id}:instance/*"
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region, "aws:ResourceTag/Lab" = "devops-multicloud-lab" } }
        },
        {
          # El grupo de seguridad se crea dentro de la VPC por defecto (que no lleva etiqueta del laboratorio).
          Sid       = "CreateSecurityGroupInVpc"
          Effect    = "Allow"
          Action    = "ec2:CreateSecurityGroup"
          Resource  = "arn:aws:ec2:${var.region}:${var.account_id}:vpc/*"
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
        },
        {
          Sid       = "CreateSecurityGroupTagged"
          Effect    = "Allow"
          Action    = "ec2:CreateSecurityGroup"
          Resource  = "arn:aws:ec2:${var.region}:${var.account_id}:security-group/*"
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region, "aws:RequestTag/Lab" = "devops-multicloud-lab" } }
        },
        {
          Sid    = "ManageLabSecurityGroupsByTag"
          Effect = "Allow"
          Action = [
            "ec2:DeleteSecurityGroup", "ec2:AuthorizeSecurityGroupEgress", "ec2:RevokeSecurityGroupEgress",
            "ec2:ModifySecurityGroupRules", "ec2:CreateTags", "ec2:DeleteTags"
          ]
          Resource  = "arn:aws:ec2:${var.region}:${var.account_id}:security-group/*"
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region, "aws:ResourceTag/Lab" = "devops-multicloud-lab" } }
        },
        {
          # Rol de instancia: solo roles lab-* (los roles infra-*-ci quedan fuera) y solo la política administrada de SSM.
          Sid    = "ManageLabRoles"
          Effect = "Allow"
          Action = [
            "iam:GetRole", "iam:DeleteRole", "iam:TagRole", "iam:UntagRole", "iam:ListRolePolicies",
            "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole", "iam:ListRoleTags"
          ]
          Resource = "arn:aws:iam::${var.account_id}:role/${var.iam_prefix}*"
        },
        {
          Sid       = "CreateLabRoleTagged"
          Effect    = "Allow"
          Action    = ["iam:CreateRole", "iam:TagRole"]
          Resource  = "arn:aws:iam::${var.account_id}:role/${var.iam_prefix}*"
          Condition = { StringEquals = { "aws:RequestTag/Lab" = "devops-multicloud-lab" } }
        },
        {
          Sid      = "AttachSsmPolicyOnly"
          Effect   = "Allow"
          Action   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
          Resource = "arn:aws:iam::${var.account_id}:role/${var.iam_prefix}*"
          Condition = {
            ArnEquals = { "iam:PolicyARN" = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore" }
          }
        },
        {
          Sid    = "ManageLabInstanceProfiles"
          Effect = "Allow"
          Action = [
            "iam:CreateInstanceProfile", "iam:DeleteInstanceProfile", "iam:GetInstanceProfile", "iam:AddRoleToInstanceProfile",
            "iam:RemoveRoleFromInstanceProfile", "iam:TagInstanceProfile", "iam:UntagInstanceProfile", "iam:ListInstanceProfileTags"
          ]
          Resource = "arn:aws:iam::${var.account_id}:instance-profile/${var.iam_prefix}*"
        },
        {
          Sid       = "PassLabRoleToEc2"
          Effect    = "Allow"
          Action    = "iam:PassRole"
          Resource  = "arn:aws:iam::${var.account_id}:role/${var.iam_prefix}*"
          Condition = { StringEquals = { "iam:PassedToService" = "ec2.amazonaws.com" } }
        }
      ]
    }
    cost-budget = {
      role_name = "infra-cost-budget-ci"
      statements = [
        {
          Sid      = "StateBucket"
          Effect   = "Allow"
          Action   = "s3:ListBucket"
          Resource = local.state_arn
          Condition = {
            StringLike = { "s3:prefix" = "cuentas/${var.account_id}/*/cost-budget/*" }
          }
        },
        {
          Sid      = "StatePrefixCostBudgetOnly"
          Effect   = "Allow"
          Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
          Resource = "${local.state_arn}/cuentas/${var.account_id}/*/cost-budget/*"
        },
        {
          # lab-*-? (un carácter final) deja fuera el presupuesto permanente lab-monthly-cost; el Deny lo blinda.
          Sid    = "LabBudgetsOnly"
          Effect = "Allow"
          Action = [
            "budgets:ViewBudget", "budgets:ModifyBudget",
            "budgets:TagResource", "budgets:UntagResource", "budgets:ListTagsForResource"
          ]
          Resource = "arn:aws:budgets::${var.account_id}:budget/${var.budget_prefix}*-?"
        },
        {
          Sid      = "NeverThePermanentBudget"
          Effect   = "Deny"
          Action   = "budgets:*"
          Resource = "arn:aws:budgets::${var.account_id}:budget/lab-monthly-cost"
        }
      ]
    }
    lambda = {
      role_name = "infra-lambda-ci"
      statements = [
        {
          Sid      = "StateBucket"
          Effect   = "Allow"
          Action   = "s3:ListBucket"
          Resource = local.state_arn
          Condition = {
            StringLike = { "s3:prefix" = "cuentas/${var.account_id}/*/lambda/*" }
          }
        },
        {
          Sid      = "StatePrefixLambdaOnly"
          Effect   = "Allow"
          Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
          Resource = "${local.state_arn}/cuentas/${var.account_id}/*/lambda/*"
        },
        {
          # Crear: la función nace con la etiqueta Lab (aws:RequestTag) y solo con nombre lab-*.
          Sid       = "CreateLabFunctionTagged"
          Effect    = "Allow"
          Action    = ["lambda:CreateFunction", "lambda:TagResource"]
          Resource  = "arn:aws:lambda:${var.region}:${var.account_id}:function:${var.function_prefix}*"
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region, "aws:RequestTag/Lab" = "devops-multicloud-lab" } }
        },
        {
          # Gestionar y leer funciones lab-* (el resto de funciones, p. ej. explore-aws-progress, queda fuera por nombre).
          Sid    = "ManageLabFunctions"
          Effect = "Allow"
          Action = [
            "lambda:GetFunction", "lambda:GetFunctionConfiguration", "lambda:GetFunctionCodeSigningConfig",
            "lambda:ListVersionsByFunction", "lambda:ListTags", "lambda:UpdateFunctionCode", "lambda:UpdateFunctionConfiguration",
            "lambda:DeleteFunction", "lambda:UntagResource", "lambda:TagResource", "lambda:GetPolicy", "lambda:GetRuntimeManagementConfig",
            "lambda:AddPermission", "lambda:RemovePermission",
            "lambda:CreateFunctionUrlConfig", "lambda:GetFunctionUrlConfig", "lambda:UpdateFunctionUrlConfig", "lambda:DeleteFunctionUrlConfig"
          ]
          Resource  = "arn:aws:lambda:${var.region}:${var.account_id}:function:${var.function_prefix}*"
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
        },
        {
          Sid    = "LabLogGroups"
          Effect = "Allow"
          Action = [
            "logs:CreateLogGroup", "logs:DeleteLogGroup", "logs:PutRetentionPolicy", "logs:DeleteRetentionPolicy",
            "logs:TagResource", "logs:UntagResource", "logs:ListTagsForResource", "logs:ListTagsLogGroup", "logs:TagLogGroup"
          ]
          Resource  = ["arn:aws:logs:${var.region}:${var.account_id}:log-group:/aws/lambda/${var.function_prefix}*", "arn:aws:logs:${var.region}:${var.account_id}:log-group:/aws/lambda/${var.function_prefix}*:*"]
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
        },
        {
          # DescribeLogGroups lista por prefijo y no se acota a un grupo: solo lectura de metadatos en la región.
          # Se aceptan las dos formas de ARN que AWS documenta para esta acción.
          Sid       = "DescribeLogGroups"
          Effect    = "Allow"
          Action    = "logs:DescribeLogGroups"
          Resource  = ["arn:aws:logs:${var.region}:${var.account_id}:log-group:*", "arn:aws:logs:${var.region}:${var.account_id}:log-group::log-stream:"]
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
        },
        {
          # Rol de ejecución: solo lab-fn-* y solo la política administrada de logs de Lambda.
          Sid    = "ManageLabFunctionRoles"
          Effect = "Allow"
          Action = [
            "iam:GetRole", "iam:DeleteRole", "iam:TagRole", "iam:UntagRole", "iam:ListRolePolicies",
            "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole", "iam:ListRoleTags"
          ]
          Resource = "arn:aws:iam::${var.account_id}:role/${var.iam_prefix}fn-*"
        },
        {
          Sid       = "CreateLabFunctionRoleTagged"
          Effect    = "Allow"
          Action    = ["iam:CreateRole", "iam:TagRole"]
          Resource  = "arn:aws:iam::${var.account_id}:role/${var.iam_prefix}fn-*"
          Condition = { StringEquals = { "aws:RequestTag/Lab" = "devops-multicloud-lab" } }
        },
        {
          Sid      = "AttachLambdaLogsPolicyOnly"
          Effect   = "Allow"
          Action   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
          Resource = "arn:aws:iam::${var.account_id}:role/${var.iam_prefix}fn-*"
          Condition = {
            ArnEquals = { "iam:PolicyARN" = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole" }
          }
        },
        {
          Sid       = "PassLabRoleToLambda"
          Effect    = "Allow"
          Action    = "iam:PassRole"
          Resource  = "arn:aws:iam::${var.account_id}:role/${var.iam_prefix}fn-*"
          Condition = { StringEquals = { "iam:PassedToService" = "lambda.amazonaws.com" } }
        }
      ]
    }
    dynamodb = {
      role_name = "infra-dynamodb-ci"
      statements = [
        {
          Sid      = "StateBucket"
          Effect   = "Allow"
          Action   = "s3:ListBucket"
          Resource = local.state_arn
          Condition = {
            StringLike = { "s3:prefix" = "cuentas/${var.account_id}/*/dynamodb/*" }
          }
        },
        {
          Sid      = "StatePrefixDynamodbOnly"
          Effect   = "Allow"
          Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
          Resource = "${local.state_arn}/cuentas/${var.account_id}/*/dynamodb/*"
        },
        {
          Sid    = "LabTablesOnly"
          Effect = "Allow"
          Action = [
            "dynamodb:CreateTable", "dynamodb:DeleteTable", "dynamodb:DescribeTable", "dynamodb:UpdateTable",
            "dynamodb:DescribeContinuousBackups", "dynamodb:DescribeTimeToLive", "dynamodb:ListTagsOfResource",
            "dynamodb:TagResource", "dynamodb:UntagResource"
          ]
          Resource  = "arn:aws:dynamodb:${var.region}:${var.account_id}:table/${var.table_prefix}*"
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
        },
        {
          # dynamodb:DescribeEndpoints no admite permisos a nivel de recurso: AWS exige Resource "*".
          # Es de solo lectura y no toca tablas; el criterio «ningún *» aplica a las acciones sobre tablas.
          Sid       = "EndpointDiscovery"
          Effect    = "Allow"
          Action    = "dynamodb:DescribeEndpoints"
          Resource  = "*"
          Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
        }
      ]
    }
  }

  # El rol bedrock solo existe en regiones con perfil de sistema de Nova Micro (ver bedrock_geo).
  roles = { for k, r in local.roles_all : k => r if k != "bedrock" || local.bedrock_selected.prefix != "" }

  trust = {
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = var.source_principal_arn }
      Action    = "sts:AssumeRole"
    }]
  }
}

resource "aws_iam_role" "ci" {
  for_each             = local.roles
  name                 = each.value.role_name
  description          = "CI del laboratorio para infrastructure/${each.key}"
  assume_role_policy   = jsonencode(local.trust)
  max_session_duration = 3600
  tags = {
    Lab  = "devops-multicloud-lab"
    Tipo = each.key
  }
}

resource "aws_iam_role_policy" "ci" {
  for_each = local.roles
  name     = "deploy"
  role     = aws_iam_role.ci[each.key].id
  policy   = jsonencode({ Version = "2012-10-17", Statement = each.value.statements })
}

# Permiso que debe añadirse (aparte y con aprobación) a la identidad CI existente, sin sustituir sus políticas.
output "source_permissions" {
  value = {
    for k, r in local.roles : k => jsonencode({
      Version   = "2012-10-17"
      Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Resource = "arn:aws:iam::${var.account_id}:role/${r.role_name}" }]
    })
  }
}

output "role_names" {
  value = { for k, r in local.roles : k => r.role_name }
}
