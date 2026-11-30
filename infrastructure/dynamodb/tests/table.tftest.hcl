mock_provider "aws" {}

variables {
  region      = "us-east-2"
  environment = "lab"
  name        = "demo"
}

run "facturacion_cifrado_y_tags" {
  command = plan
  assert {
    condition     = alltrue([for t in aws_dynamodb_table.lab : t.billing_mode == "PAY_PER_REQUEST"])
    error_message = "La facturación debe ser PAY_PER_REQUEST (sin capacidad aprovisionada)."
  }
  assert {
    condition     = alltrue([for t in aws_dynamodb_table.lab : length(t.server_side_encryption) == 0 && !t.point_in_time_recovery[0].enabled])
    error_message = "Cifrado en reposo con clave propiedad de AWS (sin KMS) y sin PITR facturable."
  }
  assert {
    condition     = alltrue([for t in aws_dynamodb_table.lab : t.deletion_protection_enabled == false])
    error_message = "El laboratorio debe poder retirar la tabla."
  }
  assert {
    condition     = aws_dynamodb_table.lab[0].name == "lab-demo-1" && alltrue([for t in aws_dynamodb_table.lab : startswith(t.name, "lab-")])
    error_message = "El nombre debe ser lab-<name>-<n>: el prefijo lab- es fijo (lo exige la política IAM) y el entorno no forma parte."
  }
  assert {
    condition     = alltrue([for t in aws_dynamodb_table.lab : t.tags["Lab"] == "devops-multicloud-lab" && t.tags["Deployment"] == "lab-demo"])
    error_message = "Tags Lab y Deployment obligatorios."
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
    condition     = length(aws_dynamodb_table.lab) == 3 && aws_dynamodb_table.lab[2].name == "lab-otra-3" && aws_dynamodb_table.lab[0].tags["Deployment"] == "dev-otra"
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
