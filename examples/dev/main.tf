provider "aws" {
  region = "us-east-1"
}


# Exemplo: desliga o cluster às 20h e liga às 7h (segunda a sexta).
module "scheduler" {
  source = "../.."

  name         = "tech-challenge-eks-dev"
  cluster_name = "tech-challenge-eks-dev"

  node_group_name   = "tech-challenge-eks-dev-ng"
  node_min_size     = 2
  node_desired_size = 2
  node_max_size     = 4

  rds_instance_identifiers = ["tech-challenge-eks-dev-auth"]

  # Desliga também de dia se ficar 60 min sem tráfego no NLB do Ingress.
  idle_load_balancer_tags = { Name = "tech-challenge-ingress-nginx" }

  # Orçamento mensal de US$ 150 para os recursos com a tag Environment=dev.
  budget_monthly_usd = 150
  budget_tag_key     = "Environment"
  budget_tag_value   = "dev"
  alert_emails       = ["voce@exemplo.com"]

  tags = {
    Project     = "tech-challenge"
    Environment = "dev"
  }
}
