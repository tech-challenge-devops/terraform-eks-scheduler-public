# terraform-eks-scheduler

Módulo Terraform que **desliga e liga o cluster EKS por agenda** e acompanha o **custo** do ambiente,
usando só serviços da AWS (EventBridge Scheduler, Lambda, AWS Budgets e Cost Anomaly Detection).

## O que ele faz

| Quando                                   | O que acontece                                                                                           |
| ---------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| **Noite** (`stop_schedule`, 00h, todos os dias) | Zera o node group, encerra os nós do Karpenter e para as instâncias RDS.                                 |
| **Manhã** (`start_schedule`, 8h, todos os dias) | Devolve o node group ao tamanho original e inicia os RDS. Pods e Karpenter voltam sozinhos.              |
| **De dia, se ocioso** (`idle_*`)         | A cada 15 min mede as conexões no NLB do Ingress. Sem uso por `idle_minutes` (60), faz o mesmo que à noite. |

Fuso padrão: `America/Sao_Paulo`. A ociosidade só é avaliada depois de `idle_minutes` desde que o cluster
ligou (carência), e **nunca desliga se o NLB não for encontrado** (fail-safe).

### O que continua cobrando com o cluster desligado

O **plano de controle do EKS** (~US$ 0,10/h), o **NAT Gateway**, o **NLB**, discos do RDS e o Route 53.
Só nós EC2 e instâncias RDS deixam de cobrar. Para zerar tudo, use o _destroy_ do `terraform-eks-infra`.

### Como religar fora do horário

O cluster **não acorda sozinho** quando alguém acessa. Para ligar na hora:

```bash
aws lambda invoke --function-name <lambda_function_name> \
  --payload '{"action":"start"}' --cli-binary-format raw-in-base64-out /dev/stdout
```

Ações aceitas: `start`, `stop`, `check_idle`. Os logs ficam em `/aws/lambda/<nome>-scheduler`.
O RDS parado volta sozinho após 7 dias (regra da AWS); a agenda noturna o para de novo.

## Custo (AWS Budgets + Cost Anomaly Detection)

Com `budget_monthly_usd > 0`, `budget_tag_value` e `alert_emails` preenchidos:

- **AWS Budgets**: orçamento mensal filtrado pela tag do ambiente. Avisa por e-mail em **80 %** e **100 %**
  do gasto real e quando a **previsão** do mês (estimativa da AWS) passar de **100 %**.
- **Cost Anomaly Detection**: avisa por e-mail (resumo diário) quando o gasto foge do padrão e o impacto
  passa de `anomaly_threshold_usd`. Por padrão monitora **por serviço AWS** (`anomaly_monitor_type = "DIMENSIONAL"`),
  o único tipo que uma conta vinculada a uma Organization pode criar. O tipo `CUSTOM` (por tag) só
  funciona na conta de gerenciamento.

A tag (`budget_tag_key`, ex.: `Environment`) precisa estar **ativada** em
_Billing > Cost allocation tags_ (os valores aparecem até 24 h depois). Para ver a estimativa a qualquer
momento: _Cost Explorer_ > filtro **Tag** > chave do ambiente > _Forecast_.

## Uso

```hcl
module "scheduler" {
  source = "git::https://github.com/tech-challenge-devops/terraform-eks-scheduler-public.git?ref=v1.0.0"

  name            = "tech-challenge-eks-dev"
  cluster_name    = "tech-challenge-eks-dev"
  node_group_name = split(":", module.eks.node_group_id)[1]

  node_min_size     = 2
  node_desired_size = 2
  node_max_size     = 4

  rds_instance_identifiers = ["tech-challenge-eks-dev-auth"]
  idle_load_balancer_tags  = { Name = "togglemaster-dev-ingress-nginx" }

  budget_monthly_usd = 150
  budget_tag_key     = "Environment"
  budget_tag_value   = "dev"
  alert_emails       = ["voce@exemplo.com"]

  tags = { Project = "tech-challenge", Environment = "dev" }
}
```

Exemplo completo em [`examples/dev`](examples/dev).

## Variáveis principais

| Variável                                                | Descrição                                                    | Padrão                        |
| ------------------------------------------------------- | ------------------------------------------------------------ | ----------------------------- |
| `name`, `cluster_name`, `node_group_name`               | Identificam o cluster e o node group                         | (obrigatórias)                |
| `node_min_size` / `node_desired_size` / `node_max_size` | Tamanho do node group ao **ligar**                           | (obrigatórias)                |
| `rds_instance_identifiers`                              | RDS parados e iniciados junto                                | `[]`                          |
| `terminate_karpenter_nodes`                             | Encerra também os nós do Karpenter                           | `true`                        |
| `stop_schedule` / `start_schedule` / `timezone`         | Horários (EventBridge Scheduler)                             | 00h / 8h, todos os dias, São Paulo   |
| `idle_stop_enabled` / `idle_minutes`                    | Desligar de dia se ocioso                                    | `true` / `60`                 |
| `idle_flow_threshold`                                   | Conexões toleradas na janela (varreduras de bots)            | `10`                          |
| `idle_load_balancer_tags`                               | Tags do NLB do Ingress (a Lambda o acha por elas)            | `{}` (sem NLB = não desliga)  |
| `budget_monthly_usd`, `budget_tag_key`/`_value`         | Orçamento mensal por tag (0 = desligado)                     | `0`, `Environment`, `""`      |
| `alert_emails`, `enable_anomaly_detection`              | Destinatários e detecção de anomalia                         | `[]`, `true`                  |
| `enabled`                                               | `false` pausa todas as agendas sem destruir nada             | `true`                        |

## Permissões

A Lambda só pode: atualizar **este** node group, listar instâncias, encerrar instâncias **deste cluster
criadas pelo Karpenter** (condição por tag), parar/iniciar os RDS informados e ler métricas do CloudWatch.
Quem aplica o Terraform precisa de `lambda`, `scheduler`, `logs`, `budgets`, `ce` e IAM (veja
`docs/iam-terraform-policy.json` no `terraform-eks-infra`).

## Tags

Todos os recursos recebem `var.tags` + `Module=terraform-eks-scheduler`, `Component=scheduler` e `Name`.
