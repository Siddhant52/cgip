"""CGIP submit Lambda: JWT → conditional quota update → PENDING job → SQS."""
import json
import os
import uuid
from datetime import datetime, timezone, timedelta

import boto3
from botocore.exceptions import ClientError

JOBS_TABLE = os.environ["JOBS_TABLE"]
QUOTAS_TABLE = os.environ["QUOTAS_TABLE"]
QUEUE_URL = os.environ["QUEUE_URL"]
QUOTA_LIMIT = int(os.environ.get("QUOTA_LIMIT", "5"))

ddb = boto3.resource("dynamodb")
jobs_table = ddb.Table(JOBS_TABLE)
quotas_table = ddb.Table(QUOTAS_TABLE)
sqs = boto3.client("sqs")


def _response(status, body, extra_headers=None):
    headers = {"Content-Type": "application/json"}
    if extra_headers:
        headers.update(extra_headers)
    return {"statusCode": status, "headers": headers, "body": json.dumps(body)}


def _get_tenant(event):
    claims = (
        event.get("requestContext", {})
        .get("authorizer", {})
        .get("jwt", {})
        .get("claims", {})
    )
    return claims.get("custom:tenant_id")


def _today_utc():
    return datetime.now(timezone.utc).strftime("%Y-%m-%d")


def _seconds_until_midnight():
    now = datetime.now(timezone.utc)
    tomorrow = (now + timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
    return int((tomorrow - now).total_seconds())


def handler(event, context):
    tenant_id = _get_tenant(event)
    if not tenant_id:
        return _response(401, {"error": "missing tenant_id claim"})

    try:
        body = json.loads(event.get("body") or "{}")
    except json.JSONDecodeError:
        return _response(400, {"error": "invalid JSON body"})

    s3_key = body.get("s3_key")
    if not s3_key:
        return _response(400, {"error": "s3_key required"})

    # Idempotency: if Idempotency-Key header is present, use it as job_id.
    # If a job with that id already exists, return it without burning quota.
    headers = event.get("headers") or {}
    idem_key = headers.get("idempotency-key") or headers.get("Idempotency-Key")

    if idem_key:
        existing = jobs_table.get_item(Key={"job_id": idem_key}).get("Item")
        if existing:
            return _response(202, {
                "job_id": existing["job_id"],
                "status": existing.get("status", "PENDING"),
                "idempotent_replay": True,
            })

    job_id = idem_key or str(uuid.uuid4())

    # === THE STAR: conditional quota update (race-safe, no read-then-write) ===
    today = _today_utc()
    try:
        quotas_table.update_item(
            Key={"tenant_id": tenant_id, "day": today},
            UpdateExpression="ADD request_count :one",
            ConditionExpression="attribute_not_exists(request_count) OR request_count < :q",
            ExpressionAttributeValues={":one": 1, ":q": QUOTA_LIMIT},
        )
    except ClientError as e:
        if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
            return _response(
                429,
                {
                    "error": "daily quota exceeded",
                    "tenant_id": tenant_id,
                    "quota_limit": QUOTA_LIMIT,
                    "retry_after_seconds": _seconds_until_midnight(),
                },
                extra_headers={"Retry-After": str(_seconds_until_midnight())},
            )
        raise

    # Write PENDING job (TTL 24h)
    expires = int(datetime.now(timezone.utc).timestamp()) + 86400
    jobs_table.put_item(Item={
        "job_id": job_id,
        "tenant_id": tenant_id,
        "s3_key": s3_key,
        "status": "PENDING",
        "created_at": datetime.now(timezone.utc).isoformat(),
        "expires_at": expires,
    })

    # Enqueue for the worker
    sqs.send_message(
        QueueUrl=QUEUE_URL,
        MessageBody=json.dumps({
            "job_id": job_id,
            "tenant_id": tenant_id,
            "s3_key": s3_key,
        }),
    )

    return _response(202, {"job_id": job_id, "status": "PENDING"})
