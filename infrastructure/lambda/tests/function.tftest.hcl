mock_provider "aws" {}

variables {
  region      = "us-east-2"
  environment = "lab"
  name        = "demo"
}

run "invariantes" {
  command = plan
  assert {
    condition = alltrue([for f in aws_lambda_function.lab : f.runtime == "python3.13" && f.timeout <= 10 && f.memory_size == 128 &&
    f.tags["Lab"] == "devops-multicloud-lab" && f.tags["Deployment"] == "lab-demo"]) && aws_lambda_function.lab[0].function_name == "lab-demo-1"
    error_message = "Función lab-<name>-<n>, tiempo y memoria mínimos y tags Lab y Deployment."
  }
  assert {
    condition     = alltrue([for u in aws_lambda_function_url.lab : u.authorization_type == "NONE"]) && alltrue([for p in aws_lambda_permission.invoke : p.invoked_via_function_url]) && alltrue([for p in aws_lambda_permission.url : p.function_url_auth_type == "NONE"])
    error_message = "Function URL pública y permisos acotados a la URL (invoked_via_function_url)."
  }
  assert {
    condition     = alltrue([for g in aws_cloudwatch_log_group.lab : g.retention_in_days == 7 && g.tags["Lab"] == "devops-multicloud-lab"]) && alltrue([for r in aws_iam_role.lab : startswith(r.name, "lab-fn-") && r.tags["Lab"] == "devops-multicloud-lab"])
    error_message = "Logs con retención de 7 días y roles lab-fn-* con tag Lab."
  }
  assert {
    condition     = alltrue([for a in aws_iam_role_policy_attachment.logs : a.policy_arn == "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"])
    error_message = "El rol de ejecución solo tiene la política administrada de logs."
  }
}

run "cantidad_configurable" {
  command = plan
  variables {
    name           = "otra"
    instance_count = 3
  }
  assert {
    condition     = length(aws_lambda_function.lab) == 3 && aws_lambda_function.lab[2].function_name == "lab-otra-3"
    error_message = "La cantidad y el nombre son variables."
  }
}

run "nombre_invalido" {
  command = plan
  variables { name = "Mal-Nombre" }
  expect_failures = [var.name]
}
