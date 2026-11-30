mock_provider "aws" {}

variables {
  region      = "us-east-2"
  environment = "lab"
  name        = "demo"
}

run "nombre_origen_y_tags" {
  command = plan
  assert {
    condition     = aws_bedrock_inference_profile.lab[0].name == "lab-demo-1" && alltrue([for p in aws_bedrock_inference_profile.lab : startswith(p.name, "lab-")])
    error_message = "El nombre debe ser lab-<name>-<n>; el entorno no forma parte."
  }
  assert {
    condition     = alltrue([for p in aws_bedrock_inference_profile.lab : endswith(p.model_source[0].copy_from, ":inference-profile/us.amazon.nova-micro-v1:0")])
    error_message = "Debe copiar un perfil de inferencia del sistema (sin capacidad aprovisionada)."
  }
  assert {
    condition     = alltrue([for p in aws_bedrock_inference_profile.lab : p.tags["Lab"] == "devops-multicloud-lab" && p.tags["Deployment"] == "lab-demo"])
    error_message = "Tags Lab y Deployment obligatorios."
  }
}

run "cantidad_y_nombre_configurables" {
  command = plan
  variables {
    environment    = "dev"
    name           = "otra"
    instance_count = 3
  }
  assert {
    condition     = length(aws_bedrock_inference_profile.lab) == 3 && aws_bedrock_inference_profile.lab[2].name == "lab-otra-3" && aws_bedrock_inference_profile.lab[0].tags["Deployment"] == "dev-otra"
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

run "rechaza_modelo_invalido" {
  command = plan
  variables {
    source_model_id = "cualquiera"
  }
  expect_failures = [var.source_model_id]
}

run "perfil_eu_en_europa" {
  command = plan
  variables {
    region = "eu-west-1"
  }
  assert {
    condition     = alltrue([for p in aws_bedrock_inference_profile.lab : endswith(p.model_source[0].copy_from, ":inference-profile/eu.amazon.nova-micro-v1:0")])
    error_message = "En una región europea debe copiar el perfil eu.amazon.nova-micro-v1:0."
  }
}

run "region_sin_mapa_falla_claro" {
  command = plan
  variables {
    region = "sa-east-1"
  }
  expect_failures = [aws_bedrock_inference_profile.lab]
}
