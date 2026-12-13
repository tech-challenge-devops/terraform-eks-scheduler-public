data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# Lambda que desliga/liga o cluster. O EventBridge Scheduler a chama nos
# horários definidos, com {"action": "stop"} ou {"action": "start"}.
# ---------------------------------------------------------------------------
data "archive_file" "lambda" {
  type        = "zip"
  source_file = "${path.module}/lambda/handler.py"
  output_path = "${path.module}/lambda/handler.zip"
}

resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${local.name}"
  retention_in_days = var.log_retention_days

  tags = merge(local.tags, { Name = "${local.name}-logs" })
}

resource "aws_lambda_function" "this" {
  function_name    = local.name
  role             = aws_iam_role.lambda.arn
  runtime          = "python3.12"
  architectures    = ["arm64"] # Graviton
  handler          = "handler.handler"
  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256
  timeout          = 300
  memory_size      = 128

  environment {
    variables = {
      CLUSTER_NAME              = var.cluster_name
      NODE_GROUP_NAME           = var.node_group_name
      NODE_MIN_SIZE             = tostring(var.node_min_size)
      NODE_DESIRED_SIZE         = tostring(var.node_desired_size)
      NODE_MAX_SIZE             = tostring(var.node_max_size)
      RDS_INSTANCE_IDS          = join(",", var.rds_instance_identifiers)
      TERMINATE_KARPENTER_NODES = tostring(var.terminate_karpenter_nodes)
      IDLE_MINUTES              = tostring(var.idle_minutes)
      IDLE_FLOW_THRESHOLD       = tostring(var.idle_flow_threshold)
      IDLE_LB_TAGS              = jsonencode(var.idle_load_balancer_tags)
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda]

  tags = merge(local.tags, { Name = local.name })
}

# ---------------------------------------------------------------------------
# Agendas (EventBridge Scheduler)
# ---------------------------------------------------------------------------
resource "aws_scheduler_schedule" "stop" {
  name                         = "${local.name}-stop"
  description                  = "Desliga o cluster ${var.cluster_name}"
  group_name                   = "default"
  schedule_expression          = var.stop_schedule
  schedule_expression_timezone = var.timezone
  state                        = var.enabled ? "ENABLED" : "DISABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.this.arn
    role_arn = aws_iam_role.scheduler.arn
    input    = jsonencode({ action = "stop" })

    retry_policy {
      maximum_retry_attempts = 2
    }
  }
}

resource "aws_scheduler_schedule" "start" {
  name                         = "${local.name}-start"
  description                  = "Liga o cluster ${var.cluster_name}"
  group_name                   = "default"
  schedule_expression          = var.start_schedule
  schedule_expression_timezone = var.timezone
  state                        = var.enabled ? "ENABLED" : "DISABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.this.arn
    role_arn = aws_iam_role.scheduler.arn
    input    = jsonencode({ action = "start" })

    retry_policy {
      maximum_retry_attempts = 2
    }
  }
}

# Verificação de ociosidade: se não houver uso por idle_minutes, desliga o cluster.
resource "aws_scheduler_schedule" "idle" {
  count = var.idle_stop_enabled ? 1 : 0

  name                = "${local.name}-idle-check"
  description         = "Desliga o cluster ${var.cluster_name} se ele estiver sem uso"
  group_name          = "default"
  schedule_expression = var.idle_check_rate
  state               = var.enabled ? "ENABLED" : "DISABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.this.arn
    role_arn = aws_iam_role.scheduler.arn
    input    = jsonencode({ action = "check_idle" })

    retry_policy {
      maximum_retry_attempts = 0
    }
  }
}
