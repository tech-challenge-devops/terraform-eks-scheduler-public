variable "name" {
  description = "Prefixo dos recursos (ex.: tech-challenge-eks-dev)"
  type        = string
}

variable "cluster_name" {
  description = "Nome do cluster EKS que será desligado e ligado"
  type        = string
}

variable "node_group_name" {
  description = "Nome do Managed Node Group do cluster (output node_group_name do módulo terraform-eks-cluster)"
  type        = string
}

variable "node_min_size" {
  description = "Mínimo de nós do node group ao LIGAR o cluster"
  type        = number
}

variable "node_desired_size" {
  description = "Quantidade de nós do node group ao LIGAR o cluster"
  type        = number
}

variable "node_max_size" {
  description = "Máximo de nós do node group (mantido também ao desligar)"
  type        = number
}

variable "rds_instance_identifiers" {
  description = "Identificadores das instâncias RDS que serão paradas e iniciadas junto (RDS parado não cobra instância, só disco)"
  type        = list(string)
  default     = []
}

variable "terminate_karpenter_nodes" {
  description = "Encerra também os nós criados pelo Karpenter (EC2 com a tag karpenter.sh/nodepool deste cluster)"
  type        = bool
  default     = true
}

variable "enabled" {
  description = "Liga ou desliga as agendas (false mantém os recursos, mas pausa os horários)"
  type        = bool
  default     = true
}

variable "stop_schedule" {
  description = "Quando DESLIGAR, em formato EventBridge Scheduler. Padrão: 00h, todos os dias."
  type        = string
  default     = "cron(0 0 * * ? *)"
}

variable "start_schedule" {
  description = "Quando LIGAR, em formato EventBridge Scheduler. Padrão: 8h, todos os dias."
  type        = string
  default     = "cron(0 8 * * ? *)"
}

variable "timezone" {
  description = "Fuso horário das agendas"
  type        = string
  default     = "America/Sao_Paulo"
}

variable "idle_stop_enabled" {
  description = "Desliga o cluster também durante o dia quando ele não está sendo usado (veja idle_minutes)"
  type        = bool
  default     = true
}

variable "idle_check_rate" {
  description = "De quanto em quanto tempo verifica se o cluster está ocioso (formato rate() do EventBridge Scheduler)"
  type        = string
  default     = "rate(15 minutes)"
}

variable "idle_minutes" {
  description = "Minutos seguidos sem uso para considerar o cluster ocioso. Também é a carência após ligar: o cluster não é desligado por ociosidade antes disso."
  type        = number
  default     = 60

  validation {
    condition     = var.idle_minutes >= 15
    error_message = "idle_minutes deve ser de pelo menos 15."
  }
}

variable "idle_flow_threshold" {
  description = "Conexões (NewFlowCount do NLB) toleradas na janela de ociosidade. Acima disso o cluster conta como em uso. Varreduras de bots na internet geram poucas conexões; ajuste se necessário."
  type        = number
  default     = 10
}

variable "idle_load_balancer_tags" {
  description = "Tags que identificam o NLB do Ingress (criado pelo Kubernetes). A Lambda o encontra por elas e mede o tráfego. Ex.: { Name = \"tech-challenge-dev-ingress-nginx\" }. Sem o NLB encontrado, nada é desligado por ociosidade."
  type        = map(string)
  default     = {}
}

variable "log_retention_days" {
  description = "Dias de retenção dos logs da Lambda"
  type        = number
  default     = 14
}

variable "tags" {
  description = "Tags aplicadas em todos os recursos"
  type        = map(string)
  default     = {}
}

# Custo (AWS Budgets + Cost Anomaly Detection)
variable "budget_monthly_usd" {
  description = "Orçamento mensal em USD para o ambiente. 0 desliga o orçamento. Avisa por e-mail em 80% do gasto real, 100% do gasto real e quando a PREVISÃO do mês passar de 100%."
  type        = number
  default     = 0
}

variable "budget_tag_key" {
  description = "Chave da tag de custo que identifica os recursos do ambiente (ex.: Environment). A tag precisa estar ATIVADA em Billing > Cost allocation tags."
  type        = string
  default     = "Environment"
}

variable "budget_tag_value" {
  description = "Valor da tag de custo (ex.: dev)"
  type        = string
  default     = ""
}

variable "alert_emails" {
  description = "E-mails que recebem os alertas de orçamento e de anomalia de custo"
  type        = list(string)
  default     = []
}

variable "enable_anomaly_detection" {
  description = "Liga o Cost Anomaly Detection (gastos fora do padrão) para a tag do ambiente. Sem custo."
  type        = bool
  default     = true
}

variable "anomaly_monitor_type" {
  description = "DIMENSIONAL monitora o gasto por serviço AWS da conta (funciona em conta vinculada a uma Organization). CUSTOM monitora pela tag do ambiente, mas só a conta de gerenciamento da Organization pode criar."
  type        = string
  default     = "DIMENSIONAL"

  validation {
    condition     = contains(["DIMENSIONAL", "CUSTOM"], var.anomaly_monitor_type)
    error_message = "anomaly_monitor_type deve ser DIMENSIONAL ou CUSTOM."
  }
}

variable "anomaly_threshold_usd" {
  description = "Só avisa de anomalias com impacto de pelo menos este valor em USD"
  type        = number
  default     = 5
}
