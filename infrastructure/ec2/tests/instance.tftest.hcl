mock_provider "aws" {
  mock_data "aws_vpcs" {
    defaults = { ids = ["vpc-0123456789abcdef0"] }
  }
  mock_data "aws_subnets" {
    defaults = { ids = ["subnet-0bbbbbbbbbbbbbbbb", "subnet-0aaaaaaaaaaaaaaaa"] }
  }
  mock_data "aws_ami" {
    defaults = { id = "ami-0123456789abcdef0" }
  }
}

variables {
  region      = "us-east-2"
  environment = "lab"
  name        = "demo"
}

run "cifrado_acceso_y_tags" {
  command = apply # key_name, user_data e ingreso solo son conocidos tras el apply simulado
  assert {
    condition     = alltrue([for i in aws_instance.lab : i.root_block_device[0].encrypted && i.metadata_options[0].http_tokens == "required"])
    error_message = "Disco cifrado e IMDSv2 obligatorio."
  }
  assert {
    condition     = alltrue([for i in aws_instance.lab : i.user_data == null])
    error_message = "Sin user_data: sin nginx ni perfiles."
  }
  assert {
    condition     = alltrue([for g in aws_security_group.lab : length(g.ingress) == 0 && alltrue([for r in g.egress : r.from_port == 443 && r.to_port == 443])])
    error_message = "Sin reglas de ingreso (ni el puerto 22); salida solo 443."
  }
  assert {
    condition     = alltrue([for i in aws_instance.lab : i.instance_type == "t3.micro" && i.credit_specification[0].cpu_credits == "standard" && !i.monitoring])
    error_message = "Tipo barato elegible, créditos standard y sin monitorización detallada (facturable)."
  }
  assert {
    condition     = alltrue([for i in aws_instance.lab : i.tags["Lab"] == "devops-multicloud-lab" && i.tags["Deployment"] == "lab-demo" && i.volume_tags["Lab"] == "devops-multicloud-lab"]) && aws_instance.lab[0].tags["Name"] == "lab-demo-1"
    error_message = "Tags Lab y Deployment obligatorios en instancia y disco."
  }
  assert {
    condition     = aws_security_group.lab[0].vpc_id == "vpc-0123456789abcdef0" && aws_instance.lab[0].subnet_id == "subnet-0aaaaaaaaaaaaaaaa"
    error_message = "Debe usar la VPC por defecto y su primera subred (orden estable)."
  }
}

run "alternativa_t4g_arm64" {
  command = plan
  variables {
    instance_type = "t4g.micro"
  }
  assert {
    condition     = aws_instance.lab[0].instance_type == "t4g.micro" && one([for f in data.aws_ami.ubuntu.filter : one(f.values) if f.name == "architecture"]) == "arm64" && one([for f in data.aws_ami.ubuntu.filter : one(f.values) if f.name == "name"]) == "ubuntu/images/hvm-ssd-gp3/ubuntu-resolute-26.04-arm64-server-*"
    error_message = "t4g.micro debe usar la AMI arm64 de Canonical."
  }
}

run "tipo_no_admitido_falla" {
  command = plan
  variables {
    instance_type = "m5.large"
  }
  expect_failures = [var.instance_type]
}

run "rol_de_instancia_minimo" {
  command = plan
  assert {
    condition     = aws_iam_role_policy_attachment.ssm[0].policy_arn == "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore" && aws_iam_role.ssm[0].name == "lab-demo-1-ssm" && aws_iam_instance_profile.ssm[0].name == "lab-demo-1-ssm" && aws_security_group.lab[0].name == "lab-demo-1"
    error_message = "El rol solo lleva la política administrada de SSM y el prefijo lab- es fijo."
  }
  assert {
    condition     = jsondecode(aws_iam_role.ssm[0].assume_role_policy).Statement[0].Principal.Service == "ec2.amazonaws.com"
    error_message = "Solo EC2 puede asumir el rol de instancia."
  }
}

run "cantidad_y_nombre_configurables" {
  command = plan
  variables {
    region         = "us-west-2"
    environment    = "dev"
    name           = "otra"
    instance_count = 3
  }
  assert {
    condition     = length(aws_instance.lab) == 3 && aws_instance.lab[2].tags["Name"] == "lab-otra-3" && aws_instance.lab[0].tags["Deployment"] == "dev-otra" && aws_iam_role.ssm[2].name == "lab-otra-3-ssm" && aws_security_group.lab[2].name == "lab-otra-3"
    error_message = "Cantidad, entorno y nombre deben salir de las variables."
  }
}

run "rechaza_cantidad_cero" {
  command = plan
  variables {
    instance_count = 0
  }
  expect_failures = [var.instance_count]
}

run "sin_vpc_por_defecto_falla_claro" {
  command = plan
  override_data {
    target = data.aws_vpcs.default
    values = { ids = [] }
  }
  expect_failures = [aws_security_group.lab]
}
