# ---------------------------------------------------------------------------
# Controle de custo do ambiente, pela própria AWS.
#   - AWS Budgets: orçamento mensal por tag, com alerta de gasto real e de
#     PREVISÃO (estimativa do mês até o fim).
#   - Cost Anomaly Detection: avisa quando o gasto foge do padrão.
# Os dois filtram pela tag de custo (budget_tag_key = budget_tag_value), que
# precisa estar ativada em Billing > Cost allocation tags (leva até 24 h).
# ---------------------------------------------------------------------------
locals {
  budget_enabled  = var.budget_monthly_usd > 0 && var.budget_tag_value != "" && length(var.alert_emails) > 0
  anomaly_enabled = var.enable_anomaly_detection && var.budget_tag_value != "" && length(var.alert_emails) > 0
}

resource "aws_budgets_budget" "monthly" {
  count = local.budget_enabled ? 1 : 0

  name         = "${local.name}-mensal"
  budget_type  = "COST"
  limit_amount = tostring(var.budget_monthly_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  cost_filter {
    name   = "TagKeyValue"
    values = ["user:${var.budget_tag_key}$${var.budget_tag_value}"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = var.alert_emails
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = var.alert_emails
  }

  # Estimativa: a AWS projeta o gasto até o fim do mês e avisa antes de estourar.
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = var.alert_emails
  }

  tags = merge(local.tags, { Name = "${local.name}-mensal" })
}

resource "aws_ce_anomaly_monitor" "this" {
  count = local.anomaly_enabled ? 1 : 0

  name         = "${local.name}-anomalias"
  monitor_type = var.anomaly_monitor_type

  # DIMENSIONAL (serviços AWS) funciona em qualquer conta, inclusive vinculada a
  # uma Organization. CUSTOM (por tag) só pode ser criado na conta de gerenciamento.
  monitor_dimension = var.anomaly_monitor_type == "DIMENSIONAL" ? "SERVICE" : null

  monitor_specification = var.anomaly_monitor_type == "CUSTOM" ? jsonencode({
    Tags = {
      Key          = var.budget_tag_key
      Values       = [var.budget_tag_value]
      MatchOptions = ["EQUALS"]
    }
  }) : null

  tags = merge(local.tags, { Name = "${local.name}-anomalias" })
}

resource "aws_ce_anomaly_subscription" "this" {
  count = local.anomaly_enabled ? 1 : 0

  name             = "${local.name}-anomalias"
  frequency        = "DAILY"
  monitor_arn_list = [aws_ce_anomaly_monitor.this[0].arn]

  dynamic "subscriber" {
    for_each = var.alert_emails
    content {
      type    = "EMAIL"
      address = subscriber.value
    }
  }

  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      match_options = ["GREATER_THAN_OR_EQUAL"]
      values        = [tostring(var.anomaly_threshold_usd)]
    }
  }

  tags = merge(local.tags, { Name = "${local.name}-anomalias" })
}
