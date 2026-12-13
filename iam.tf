# --- Papel da Lambda: só o necessário para este cluster ---------------------
data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  name               = "${local.name}-lambda"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json

  tags = merge(local.tags, { Name = "${local.name}-lambda" })
}

data "aws_iam_policy_document" "lambda" {
  statement {
    sid     = "NodeGroup"
    actions = ["eks:UpdateNodegroupConfig", "eks:DescribeNodegroup"]
    resources = [
      "arn:aws:eks:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:nodegroup/${var.cluster_name}/${var.node_group_name}/*"
    ]
  }

  statement {
    sid       = "ListarInstancias"
    actions   = ["ec2:DescribeInstances"]
    resources = ["*"]
  }

  dynamic "statement" {
    for_each = var.idle_stop_enabled ? [1] : []
    content {
      sid       = "MedirUsoDoNLB"
      actions   = ["tag:GetResources", "cloudwatch:GetMetricStatistics"]
      resources = ["*"]
    }
  }

  dynamic "statement" {
    for_each = var.terminate_karpenter_nodes ? [1] : []
    content {
      sid       = "EncerrarNosDoKarpenter"
      actions   = ["ec2:TerminateInstances"]
      resources = ["arn:aws:ec2:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:instance/*"]
      condition {
        test     = "StringEquals"
        variable = "ec2:ResourceTag/kubernetes.io/cluster/${var.cluster_name}"
        values   = ["owned"]
      }
      condition {
        test     = "Null"
        variable = "ec2:ResourceTag/karpenter.sh/nodepool"
        values   = ["false"]
      }
    }
  }

  dynamic "statement" {
    for_each = length(var.rds_instance_identifiers) > 0 ? [1] : []
    content {
      sid       = "RDS"
      actions   = ["rds:StopDBInstance", "rds:StartDBInstance", "rds:DescribeDBInstances"]
      resources = local.rds_arns
    }
  }
}

resource "aws_iam_role_policy" "lambda" {
  name   = "${local.name}-lambda"
  role   = aws_iam_role.lambda.id
  policy = data.aws_iam_policy_document.lambda.json
}

resource "aws_iam_role_policy_attachment" "lambda_logs" {
  role       = aws_iam_role.lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# --- Papel do Scheduler: só pode chamar esta Lambda --------------------------
data "aws_iam_policy_document" "scheduler_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "${local.name}-scheduler"
  assume_role_policy = data.aws_iam_policy_document.scheduler_assume.json

  tags = merge(local.tags, { Name = "${local.name}-scheduler" })
}

data "aws_iam_policy_document" "scheduler" {
  statement {
    actions   = ["lambda:InvokeFunction"]
    resources = [aws_lambda_function.this.arn]
  }
}

resource "aws_iam_role_policy" "scheduler" {
  name   = "${local.name}-scheduler"
  role   = aws_iam_role.scheduler.id
  policy = data.aws_iam_policy_document.scheduler.json
}
