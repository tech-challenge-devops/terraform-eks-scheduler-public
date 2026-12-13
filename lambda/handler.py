"""Desliga e liga o cluster EKS (chamada pelo EventBridge Scheduler).

stop:  zera o node group, encerra os nós do Karpenter e para os RDS.
check_idle: faz o "stop" se o cluster está ligado há tempo e sem tráfego no NLB.
start: devolve o node group ao tamanho original e inicia os RDS.
O plano de controle do EKS (e NAT, NLB) continua ligado e cobrando.
"""

import json
import os
import time
from datetime import datetime, timedelta, timezone

import boto3

eks = boto3.client("eks")
ec2 = boto3.client("ec2")
rds = boto3.client("rds")
tagging = boto3.client("resourcegroupstaggingapi")
cloudwatch = boto3.client("cloudwatch")

CLUSTER = os.environ["CLUSTER_NAME"]
NODEGROUP = os.environ["NODE_GROUP_NAME"]
MIN_SIZE = int(os.environ["NODE_MIN_SIZE"])
DESIRED_SIZE = int(os.environ["NODE_DESIRED_SIZE"])
MAX_SIZE = int(os.environ["NODE_MAX_SIZE"])
RDS_IDS = [i for i in os.environ.get("RDS_INSTANCE_IDS", "").split(",") if i]
TERMINATE_KARPENTER = os.environ.get("TERMINATE_KARPENTER_NODES", "true") == "true"
IDLE_MINUTES = int(os.environ.get("IDLE_MINUTES", "60"))
IDLE_FLOW_THRESHOLD = int(os.environ.get("IDLE_FLOW_THRESHOLD", "10"))
IDLE_LB_TAGS = json.loads(os.environ.get("IDLE_LB_TAGS", "{}"))


def set_nodegroup(min_size, desired, max_size):
    for _ in range(10):
        try:
            eks.update_nodegroup_config(
                clusterName=CLUSTER,
                nodegroupName=NODEGROUP,
                scalingConfig={"minSize": min_size, "desiredSize": desired, "maxSize": max_size},
            )
            print(f"node group {NODEGROUP}: min={min_size} desired={desired} max={max_size}")
            return
        except eks.exceptions.ResourceInUseException:
            # Já existe uma atualização em andamento: espera e tenta de novo.
            time.sleep(15)
    raise RuntimeError("node group ocupado por outra atualização")


def terminate_karpenter_nodes():
    pages = ec2.get_paginator("describe_instances").paginate(
        Filters=[
            {"Name": "tag:kubernetes.io/cluster/" + CLUSTER, "Values": ["owned"]},
            {"Name": "tag-key", "Values": ["karpenter.sh/nodepool"]},
            {"Name": "instance-state-name", "Values": ["pending", "running"]},
        ]
    )
    ids = [i["InstanceId"] for p in pages for r in p["Reservations"] for i in r["Instances"]]
    if ids:
        ec2.terminate_instances(InstanceIds=ids)
    print(f"nós do Karpenter encerrados: {ids}")


def each_rds(fn, wanted_status):
    errors = []
    for ident in RDS_IDS:
        try:
            status = rds.describe_db_instances(DBInstanceIdentifier=ident)["DBInstances"][0]["DBInstanceStatus"]
            if status == wanted_status:
                fn(DBInstanceIdentifier=ident)
                print(f"rds {ident}: {fn.__name__}")
            else:
                print(f"rds {ident}: estado '{status}', nada a fazer")
        except Exception as exc:  # noqa: BLE001 - segue para os outros e falha no final
            errors.append(f"{ident}: {exc}")
    return errors


def stop():
    set_nodegroup(0, 0, max(MAX_SIZE, 1))
    if TERMINATE_KARPENTER:
        # Espera o Karpenter sair junto com os nós do node group, para ele não
        # recriar nós, e repete a limpeza para pegar o que ele ainda tenha criado.
        time.sleep(90)
        terminate_karpenter_nodes()
        time.sleep(60)
        terminate_karpenter_nodes()
    return each_rds(rds.stop_db_instance, "available")


def start():
    errors = each_rds(rds.start_db_instance, "stopped")
    set_nodegroup(MIN_SIZE, DESIRED_SIZE, MAX_SIZE)
    return errors


def find_load_balancer_dimension():
    """Acha o NLB do Ingress pelas tags e devolve 'net/<nome>/<id>' (dimensão do CloudWatch)."""
    if not IDLE_LB_TAGS:
        return None
    resp = tagging.get_resources(
        TagFilters=[{"Key": k, "Values": [v]} for k, v in IDLE_LB_TAGS.items()],
        ResourceTypeFilters=["elasticloadbalancing:loadbalancer"],
    )
    arns = [r["ResourceARN"] for r in resp["ResourceTagMappingList"]]
    if len(arns) != 1:
        print(f"esperava 1 NLB com as tags {IDLE_LB_TAGS}, achei {len(arns)}")
        return None
    return arns[0].split("loadbalancer/", 1)[1]


def check_idle():
    """Desliga o cluster se ele já está ligado há IDLE_MINUTES e não teve uso nesse período."""
    ng = eks.describe_nodegroup(clusterName=CLUSTER, nodegroupName=NODEGROUP)["nodegroup"]
    if ng["scalingConfig"]["desiredSize"] == 0:
        print("cluster já está desligado")
        return []

    now = datetime.now(timezone.utc)
    window = timedelta(minutes=IDLE_MINUTES)
    if now - ng["modifiedAt"] < window:
        print("carência após ligar: ainda não dá para dizer que está ocioso")
        return []

    dimension = find_load_balancer_dimension()
    if dimension is None:
        print("NLB não encontrado: por segurança, não desliga")
        return []

    stats = cloudwatch.get_metric_statistics(
        Namespace="AWS/NetworkELB",
        MetricName="NewFlowCount",
        Dimensions=[{"Name": "LoadBalancer", "Value": dimension}],
        StartTime=now - window,
        EndTime=now,
        Period=300,
        Statistics=["Sum"],
    )
    flows = sum(p["Sum"] for p in stats["Datapoints"])
    print(f"conexões no NLB nos últimos {IDLE_MINUTES} min: {flows} (limite {IDLE_FLOW_THRESHOLD})")
    if flows > IDLE_FLOW_THRESHOLD:
        return []

    print("cluster ocioso: desligando")
    return stop()


def handler(event, context):
    action = (event or {}).get("action")
    actions = {"stop": stop, "start": start, "check_idle": check_idle}
    if action not in actions:
        raise ValueError(f"ação inválida: {action!r} (use 'stop', 'start' ou 'check_idle')")
    errors = actions[action]()
    if errors:
        raise RuntimeError("; ".join(errors))
    return {"action": action, "cluster": CLUSTER, "status": "ok"}
