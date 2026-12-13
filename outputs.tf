output "lambda_function_name" {
  description = "Nome da Lambda. Para testar à mão: aws lambda invoke --function-name <nome> --payload '{\"action\":\"stop\"}' --cli-binary-format raw-in-base64-out out.json"
  value       = aws_lambda_function.this.function_name
}

output "stop_schedule_name" {
  description = "Nome da agenda que desliga"
  value       = aws_scheduler_schedule.stop.name
}

output "start_schedule_name" {
  description = "Nome da agenda que liga"
  value       = aws_scheduler_schedule.start.name
}

output "log_group_name" {
  description = "Grupo de logs da Lambda"
  value       = aws_cloudwatch_log_group.lambda.name
}

output "idle_schedule_name" {
  description = "Nome da agenda que verifica ociosidade (null se idle_stop_enabled = false)"
  value       = var.idle_stop_enabled ? aws_scheduler_schedule.idle[0].name : null
}

output "budget_name" {
  description = "Nome do orçamento mensal (null se desligado)"
  value       = local.budget_enabled ? aws_budgets_budget.monthly[0].name : null
}

output "cost_explorer_url" {
  description = "Cost Explorer: filtre por Tag > chave do ambiente para ver o gasto e a previsão"
  value       = "https://us-east-1.console.aws.amazon.com/cost-management/home#/cost-explorer"
}
