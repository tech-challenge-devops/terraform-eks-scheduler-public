locals {
  # Tags de todos os recursos do módulo. Project, Environment, Application e
  # CostCenter chegam por var.tags (definidas no terraform-eks-infra); Module e
  # Component identificam de onde o recurso vem, para rastrear e somar custos.
  tags = merge(var.tags, {
    Module    = "terraform-eks-scheduler"
    Component = "scheduler"
  })

  name = "${var.name}-scheduler"

  rds_arns = [
    for id in var.rds_instance_identifiers :
    "arn:aws:rds:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:db:${id}"
  ]
}
