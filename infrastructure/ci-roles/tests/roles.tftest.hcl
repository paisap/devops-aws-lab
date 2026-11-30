mock_provider "aws" {}

variables {
  account_id           = "111111111111"
  state_bucket         = "example-state-bucket"
  source_principal_arn = "arn:aws:iam::111111111111:user/ci-example"
}

run "dynamodb_minimo" {
  command = plan
  assert {
    condition     = jsondecode(aws_iam_role.ci["dynamodb"].assume_role_policy).Statement[0].Principal.AWS == var.source_principal_arn && aws_iam_role.ci["dynamodb"].name == "infra-dynamodb-ci"
    error_message = "Confianza solo para el principal explícito y nombre acorde a resource.json."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["dynamodb"].policy).Statement :
    !contains(flatten([s.Action]), "*") && !anytrue([for a in flatten([s.Action]) : endswith(a, ":*")])])
    error_message = "Sin acciones comodín."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["dynamodb"].policy).Statement :
    s.Resource == "*" ? s.Sid == "EndpointDiscovery" : true])
    error_message = "Solo DescribeEndpoints puede usar Resource *."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.ci["dynamodb"].policy).Statement[2].Resource == "arn:aws:dynamodb:us-east-2:111111111111:table/lab-*"
    error_message = "Tablas limitadas al prefijo del laboratorio."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.ci["dynamodb"].policy).Statement[1].Resource == "arn:aws:s3:::example-state-bucket/cuentas/111111111111/*/dynamodb/*"
    error_message = "Estado limitado al prefijo dynamodb de la cuenta."
  }
}

run "bedrock_minimo" {
  command = plan
  assert {
    condition     = aws_iam_role.ci["bedrock"].name == "infra-bedrock-ci" && jsondecode(aws_iam_role.ci["bedrock"].assume_role_policy).Statement[0].Principal.AWS == var.source_principal_arn
    error_message = "Confianza solo para el principal explícito y nombre acorde a resource.json."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["bedrock"].policy).Statement :
    !anytrue([for a in flatten([s.Action]) : a == "*" || endswith(a, ":*")])])
    error_message = "Sin acciones comodín."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["bedrock"].policy).Statement :
    !contains(flatten([s.Resource]), "*") && !anytrue([for r in flatten([s.Resource]) : r == "arn:aws:bedrock:*:*:*"])])
    error_message = "Ningún Resource *."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["bedrock"].policy).Statement :
      !strcontains(jsonencode(s.Action), "bedrock:") ||
      try(s.Condition.StringEquals["aws:RequestTag/Lab"], "") == "devops-multicloud-lab" ||
      try(s.Condition.StringEquals["aws:ResourceTag/Lab"], "") == "devops-multicloud-lab" ||
      s.Sid == "ReadSourceProfile" || s.Sid == "CreateFromSourceModel" || s.Sid == "InvokeSourceModelOnlyViaLabProfiles"
    ])
    error_message = "Create, delete, tag, get e invoke de perfiles exigen la etiqueta Lab."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["bedrock"].policy).Statement :
    s.Sid == "CreateFromSourceModel" ? s.Condition.StringEquals["aws:RequestTag/Lab"] == "devops-multicloud-lab" : true])
    error_message = "Copiar el modelo base también exige la etiqueta en la petición."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["bedrock"].policy).Statement :
      s.Sid == "InvokeSourceModelOnlyViaLabProfiles" ? (length(s.Resource) == 4 && strcontains(s.Resource[0], ":inference-profile/us.amazon.nova-micro-v1:0") && alltrue([for r in s.Resource : strcontains(r, "nova-micro-v1:0")]) && contains(keys(s.Condition.ArnLike), "bedrock:InferenceProfileArn")) : true
    ])
    error_message = "Invocar el modelo base: solo Nova Micro, cuatro ARN (perfil de sistema y tres regiones) y solo vía perfiles del laboratorio."
  }
}

run "rechaza_principal_comodin" {
  command = plan
  variables {
    source_principal_arn = "*"
  }
  expect_failures = [var.source_principal_arn]
}

run "ec2_minimo" {
  command = plan
  assert {
    condition     = aws_iam_role.ci["ec2"].name == "infra-ec2-ci" && jsondecode(aws_iam_role.ci["ec2"].assume_role_policy).Statement[0].Principal.AWS == var.source_principal_arn
    error_message = "Confianza solo para el principal explícito y nombre acorde a resource.json."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["ec2"].policy).Statement :
    !anytrue([for a in flatten([s.Action]) : a == "*" || endswith(a, ":*")])])
    error_message = "Sin acciones comodín."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["ec2"].policy).Statement :
    contains(flatten([s.Resource]), "*") ? s.Sid == "DescribeReadOnly" : true])
    error_message = "Solo las lecturas Describe pueden usar Resource *."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["ec2"].policy).Statement :
    s.Sid == "DescribeReadOnly" ? alltrue([for a in flatten([s.Action]) : startswith(a, "ec2:Describe") || a == "ssm:DescribeInstanceInformation"]) : true])
    error_message = "El statement con Resource * solo contiene lecturas."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["ec2"].policy).Statement :
    s.Sid == "AttachSsmPolicyOnly" ? s.Condition.ArnEquals["iam:PolicyARN"] == "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore" : true])
    error_message = "Solo se puede adjuntar la política administrada de SSM."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["ec2"].policy).Statement :
      !strcontains(jsonencode(s.Action), "iam:") || alltrue([for r in flatten([s.Resource]) : strcontains(r, ":role/lab-") || strcontains(r, ":instance-profile/lab-")])
    ])
    error_message = "IAM solo sobre roles y perfiles de instancia con prefijo lab- (nunca infra-*-ci)."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["ec2"].policy).Statement :
    s.Sid == "PassLabRoleToEc2" ? s.Condition.StringEquals["iam:PassedToService"] == "ec2.amazonaws.com" : true])
    error_message = "PassRole solo hacia EC2."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["ec2"].policy).Statement :
    s.Sid == "RunInstancesTagged" ? s.Condition.StringEquals["aws:RequestTag/Lab"] == "devops-multicloud-lab" : true])
    error_message = "Lanzar instancias exige la etiqueta Lab en la petición."
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["ec2"].policy).Statement :
    s.Sid == "RunInstancesCanonicalImage" ? (contains(s.Condition.StringEquals["ec2:Owner"], "amazon") && contains(s.Condition.StringEquals["ec2:Owner"], "099720109477")) : true])
    error_message = "La imagen se acepta por el alias amazon que AWS da a las AMI de Canonical y por su ID de cuenta."
  }
  assert {
    condition     = jsondecode(aws_iam_role_policy.ci["ec2"].policy).Statement[1].Resource == "arn:aws:s3:::example-state-bucket/cuentas/111111111111/*/ec2/*"
    error_message = "Estado limitado al prefijo ec2 de la cuenta."
  }
}

run "bedrock_europa" {
  command = plan
  variables {
    region = "eu-west-1"
  }
  assert {
    condition = alltrue([for s in jsondecode(aws_iam_role_policy.ci["bedrock"].policy).Statement :
      s.Sid == "InvokeSourceModelOnlyViaLabProfiles" ? (length(s.Resource) == 5 && strcontains(s.Resource[0], "arn:aws:bedrock:eu-west-1:111111111111:inference-profile/eu.amazon.nova-micro-v1:0") && alltrue([for r in slice(s.Resource, 1, 5) : strcontains(r, "foundation-model/amazon.nova-micro-v1:0")])) : true
    ])
    error_message = "En eu-west-1: perfil eu. y los cuatro destinos de la tarjeta del modelo."
  }
}

run "sin_perfil_de_sistema_no_hay_rol_bedrock" {
  command = plan
  variables {
    region = "sa-east-1"
  }
  assert {
    condition     = !contains(keys(aws_iam_role.ci), "bedrock") && contains(keys(aws_iam_role.ci), "dynamodb")
    error_message = "Sin perfil de sistema en la región no se crea el rol bedrock; los demás sí."
  }
}
