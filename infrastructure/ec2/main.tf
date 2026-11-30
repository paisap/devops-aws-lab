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
  description = "Cantidad de instancias; el máximo permitido lo impone resource.json."
  type        = number
  default     = 1
  validation {
    condition     = var.instance_count >= 1 && var.instance_count == floor(var.instance_count)
    error_message = "La cantidad debe ser un entero >= 1."
  }
}

variable "instance_type" {
  description = "Tipo de instancia; la arquitectura de la AMI se deduce de él. t3.micro (amd64) es elegible en cuentas de cualquier fecha; t4g.micro (arm64) es más barato pero solo elegible en cuentas creadas desde 2025-07-15. Cambiar el valor por defecto es un cambio de tipo (PR)."
  type        = string
  default     = "t3.micro"
  validation {
    condition     = contains(["t4g.micro", "t3.micro"], var.instance_type)
    error_message = "Tipos admitidos: t4g.micro (arm64) o t3.micro (amd64)."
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
  arm64      = var.instance_type == "t4g.micro"
  ami_arch   = local.arm64 ? "arm64" : "x86_64" # valor del filtro architecture de EC2
  ami_suffix = local.arm64 ? "arm64" : "amd64"  # nombre de la imagen de Canonical
  vpc_id     = length(data.aws_vpcs.default.ids) == 1 ? one(data.aws_vpcs.default.ids) : ""
  # Todo se nombra por instancia: lab-<name>-<n> (el entorno va solo en tags y estado); el prefijo lab- es fijo (lo exige ci-roles).
  names = [for i in range(var.instance_count) : "lab-${var.name}-${i + 1}"]
}

# VPC por defecto de la región: no se crea red. Sin ella, el plan falla en la precondición del grupo de seguridad.
data "aws_vpcs" "default" {
  filter {
    name   = "is-default"
    values = ["true"]
  }
}

data "aws_subnets" "default" {
  count = local.vpc_id == "" ? 0 : 1
  filter {
    name   = "vpc-id"
    values = [local.vpc_id]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

# Ubuntu 26.04 LTS («resolute») de Canonical con la arquitectura del tipo de instancia (amd64 para t3.micro, arm64 para t4g.micro).
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-resolute-26.04-${local.ami_suffix}-server-*"]
  }
  filter {
    name   = "architecture"
    values = [local.ami_arch]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# Rol de instancia mínimo (uno por instancia): solo la política administrada de SSM (acceso por aws ssm start-session; sin SSH).
resource "aws_iam_role" "ssm" {
  count = var.instance_count
  name  = "${local.names[count.index]}-ssm"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "ssm" {
  count      = var.instance_count
  role       = aws_iam_role.ssm[count.index].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm" {
  count = var.instance_count
  name  = "${local.names[count.index]}-ssm"
  role  = aws_iam_role.ssm[count.index].name
  tags  = local.tags
}

# Sin ingreso alguno (ni puerto 22). Salida solo 443: el agente SSM necesita HTTPS hacia los endpoints de SSM.
resource "aws_security_group" "lab" {
  count       = var.instance_count
  name        = local.names[count.index]
  description = "Sin ingreso; salida HTTPS para SSM"
  vpc_id      = local.vpc_id

  egress {
    description = "HTTPS para el agente SSM"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = local.tags

  lifecycle {
    precondition {
      condition     = local.vpc_id != ""
      error_message = "La región ${var.region} no tiene una VPC por defecto. Este tipo no crea red: recréala una sola vez con «aws ec2 create-default-vpc» (el propietario, con aprobación) o cambia LAB_REGION."
    }
  }
}

# t3.micro (por defecto): elegible del Free Plan en cuentas de cualquier fecha; t4g.micro (arm64) es la alternativa más barata en cuentas desde 2025-07-15; no hay nada que escribir en disco ni clave SSH.
# La IPv4 pública (cobro por hora) es la salida a los endpoints de SSM sin NAT ni endpoints de VPC, que costarían más.
resource "aws_instance" "lab" {
  count                       = var.instance_count
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = sort(data.aws_subnets.default[0].ids)[0]
  vpc_security_group_ids      = [aws_security_group.lab[count.index].id]
  iam_instance_profile        = aws_iam_instance_profile.ssm[count.index].name
  associate_public_ip_address = true
  monitoring                  = false

  metadata_options {
    http_tokens = "required"
  }

  # T4g y T3 son «unlimited» por defecto, lo que puede cobrar CPU extra: se fuerza «standard».
  credit_specification {
    cpu_credits = "standard"
  }

  root_block_device {
    encrypted             = true
    volume_type           = "gp3"
    volume_size           = 8
    delete_on_termination = true
  }

  # volume_tags viaja en la petición RunInstances (la política IAM exige aws:RequestTag/Lab también en el disco);
  # las etiquetas de root_block_device se aplicarían después y RunInstances sería rechazado.
  volume_tags = local.tags

  tags = merge(local.tags, { Name = local.names[count.index] })

  lifecycle {
    # Una AMI nueva de Canonical no debe contar como deriva ni reemplazar una instancia viva.
    ignore_changes = [ami]
    precondition {
      condition     = length(data.aws_subnets.default[0].ids) > 0
      error_message = "La VPC por defecto de ${var.region} no tiene subredes por defecto."
    }
  }
}

# Contrato del patrón genérico: todo tipo expone cuántas instancias hay desplegadas; verify planifica con este valor.
output "instance_count" {
  value = length(aws_instance.lab)
}
