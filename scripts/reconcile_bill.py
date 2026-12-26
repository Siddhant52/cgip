#!/usr/bin/env python3
"""Reconcile real AWS bill (Cost Explorer) vs attributed cost (DynamoDB quotas)."""
import json
import os
from datetime import datetime, timedelta, timezone

import boto3

REGION = os.environ.get("AWS_REGION", "ap-south-1")
QUOTAS_TABLE = os.environ.get("QUOTAS_TABLE", "cgip-dev-quotas")

ce = boto3.client("ce", region_name="us-east-1")  # CE is global (us-east-1)
ddb = boto3.resource("dynamodb", region_name=REGION).Table(QUOTAS_TABLE)


def attributed_costs():
    """Scan quotas table for today: sum requests & attributed cost per tenant."""
    today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    resp = ddb.scan()
    items = [i for i in resp.get("Items", []) if i.get("day") == today]
    by_tenant = {}
    for it in items:
        tid = it["tenant_id"]
        by_tenant[tid] = {
            "requests": int(it.get("request_count", 0)),
            "cost": float(it.get("total_cost", 0)),
        }
    total_requests = sum(v["requests"] for v in by_tenant.values())
    total_attributed = sum(v["cost"] for v in by_tenant.values())
    return today, by_tenant, total_requests, total_attributed


def actual_bill(days=7):
    """Get real unblended AWS cost for services used by CGIP."""
    end = datetime.now(timezone.utc).date() + timedelta(days=1)
    start = end - timedelta(days=days)
    services = [
        "Amazon Elastic Container Service",
        "AWS Lambda",
        "Amazon DynamoDB",
        "Amazon Simple Storage Service",
        "Amazon Simple Queue Service",
        "Amazon API Gateway",
        "Amazon CloudWatch",
        "Amazon Cognito",
        "Amazon Elastic Container Registry",
    ]
    try:
        resp = ce.get_cost_and_usage(
            TimePeriod={"Start": start.isoformat(), "End": end.isoformat()},
            Granularity="DAILY",
            Metrics=["UnblendedCost"],
            Filter={"Dimensions": {"Key": "SERVICE", "Values": services}},
            GroupBy=[{"Type": "DIMENSION", "Key": "SERVICE"}],
        )
        by_svc = {}
        total = 0.0
        for day in resp.get("ResultsByTime", []):
            for g in day.get("Groups", []):
                svc = g["Keys"][0]
                amt = float(g["Metrics"]["UnblendedCost"]["Amount"])
                by_svc[svc] = by_svc.get(svc, 0.0) + amt
                total += amt
        return total, by_svc, resp.get("ResultsByTime", [])
    except Exception as e:
        return None, {"error": str(e)}, []


def main():
    today, by_tenant, total_req, total_attr = attributed_costs()
    print(f"=== Attributed usage ({today}) ===")
    for tid, v in by_tenant.items():
        print(f"  {tid}: requests={v['requests']}  attributed_cost=${v['cost']:.8f}")
    print(f"  TOTAL attributed: requests={total_req}  cost=${total_attr:.8f}")

    actual_total, by_svc, _ = actual_bill(days=7)
    print("\n=== Real AWS bill (last 7 days, CGIP services, UnblendedCost) ===")
    if actual_total is None:
        print("  Cost Explorer unavailable:", by_svc.get("error"))
        print("  (Note: Cost Explorer API requires billing access and 24h data lag.)")
    else:
        for svc, amt in sorted(by_svc.items(), key=lambda x: -x[1]):
            print(f"  {svc}: ${amt:.6f}")
        print(f"  TOTAL actual (7d): ${actual_total:.6f}")
        # Idle floor for 1 running Fargate task: 86400s * $0.00001577/s
        idle_floor_7d = 7 * 86400 * 0.00001577
        print(f"\n=== Comparison ===")
        print(f"  Actual AWS (7d):        ${actual_total:.6f}")
        print(f"  Fargate idle floor (7d): ${idle_floor_7d:.6f}")
        print(f"  Attributed (today):     ${total_attr:.8f} ({total_req} requests)")
        if total_req > 0:
            print(f"  Attributed cost per 1k: ${(total_attr / total_req) * 1000:.4f}")


if __name__ == "__main__":
    main()
