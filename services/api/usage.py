"""CGIP usage Lambda: per-tenant usage, quota and cost summary."""
import json
import os
from datetime import datetime, timezone
from decimal import Decimal

import boto3

QUOTAS_TABLE = os.environ["QUOTAS_TABLE"]
QUOTA_LIMIT = int(os.environ.get("QUOTA_LIMIT", "5"))

ddb = boto3.resource("dynamodb")
quotas = ddb.Table(QUOTAS_TABLE)


class DecimalEncoder(json.JSONEncoder):
    def default(self, obj):
        if isinstance(obj, Decimal):
            return float(obj)
        return super().default(obj)


def _response(status, body):
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body, cls=DecimalEncoder),
    }


def handler(event, context):
    claims = (
        event.get("requestContext", {})
        .get("authorizer", {})
        .get("jwt", {})
        .get("claims", {})
    )
    tenant_id = claims.get("custom:tenant_id")
    if not tenant_id:
        return _response(401, {"error": "missing tenant_id claim"})

    today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    item = quotas.get_item(Key={"tenant_id": tenant_id, "day": today}).get("Item") or {}

    used = int(item.get("request_count", 0))
    total_cost = float(item.get("total_cost", 0))

    return _response(200, {
        "tenant_id": tenant_id,
        "day": today,
        "quota_limit": QUOTA_LIMIT,
        "requests_used": used,
        "requests_remaining": max(0, QUOTA_LIMIT - used),
        "total_cost_usd": round(total_cost, 8),
    })
