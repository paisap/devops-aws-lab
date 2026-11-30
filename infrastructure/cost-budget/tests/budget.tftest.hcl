mock_provider "aws" {}

variables {
  region      = "us-east-1"
  environment = "lab"
  name        = "demo"
}

run "invariantes" {
  command = plan
  assert {
    condition = alltrue([for b in aws_budgets_budget.lab : b.limit_amount == "5" && b.limit_unit == "USD" &&
    b.budget_type == "COST" && b.time_unit == "MONTHLY" && length(b.cost_filter) == 0 && !b.cost_types[0].include_credit])
    error_message = "Presupuesto de costo mensual de 5 USD, sin filtros y sin créditos."
  }
  assert {
    condition     = aws_budgets_budget.lab[0].name == "lab-demo-1" && alltrue([for b in aws_budgets_budget.lab : length(b.notification) == 0])
    error_message = "Nombre lab-<name>-<n> (nunca lab-monthly-cost) y sin notificaciones."
  }
  assert {
    condition     = alltrue([for b in aws_budgets_budget.lab : b.tags["Lab"] == "devops-multicloud-lab" && b.tags["Deployment"] == "lab-demo"])
    error_message = "Tags Lab y Deployment obligatorios."
  }
}

run "cantidad_configurable" {
  command = plan
  variables {
    name           = "otra"
    instance_count = 3
  }
  assert {
    condition     = length(aws_budgets_budget.lab) == 3 && aws_budgets_budget.lab[2].name == "lab-otra-3"
    error_message = "La cantidad y el nombre deben ser configurables."
  }
}

run "rechaza_diez" {
  command = plan
  variables { instance_count = 10 }
  expect_failures = [var.instance_count]
}
