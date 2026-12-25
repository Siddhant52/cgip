"""CGIP status Lambda: job record + presigned result URLs."""
import json
import os
import time
from decimal import Decimal

import boto3

JOBS_TABLE = os.environ["JOBS_TABLE"]
RESULTS_BUCKET = os.environ["RESULTS_BUCKET"]

ddb = boto3.resource("dynamodb")
jobs_table = ddb.Table(JOBS_TABLE)
s3 = boto3.client("s3")


class DecimalEncoder(json.JSONEncoder):
    def default(self, obj):
        if isinstance(obj, Decimal):
            return float(obj)
        return super().default(obj)


def log(fields):
    print(json.dumps(fields, default=str))


def _response(status, body):
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body, cls=DecimalEncoder),
    }


def handler(event, context):
    t0 = time.time()
    request_id = getattr(context, "aws_request_id", "-")
    job_id = (event.get("pathParameters") or {}).get("id")
    claims = (
        event.get("requestContext", {})
        .get("authorizer", {})
        .get("jwt", {})
        .get("claims", {})
    )
    tenant_id = claims.get("custom:tenant_id")

    def done(status, body, **extra):
        rec = {
            "event": "status",
            "request_id": request_id,
            "tenant_id": tenant_id,
            "job_id": job_id,
            "status_code": status,
            "latency_ms": int((time.time() - t0) * 1000),
        }
        rec.update(extra)
        log(rec)
        return _response(status, body)

    if not job_id:
        return done(400, {"error": "job_id required"})

    item = jobs_table.get_item(Key={"job_id": job_id}).get("Item")
    if not item:
        return done(404, {"error": "job not found"}, found=False)

    if item.get("tenant_id") != tenant_id:
        return done(404, {"error": "job not found"}, found=False, tenant_mismatch=True)

    result = {
        "job_id": item["job_id"],
        "status": item.get("status"),
        "tenant_id": item.get("tenant_id"),
    }

    if item.get("status") == "COMPLETE":
        pred_key = item.get("result_prediction_key")
        cam_key = item.get("result_cam_key")
        if pred_key:
            result["prediction_url"] = s3.generate_presigned_url(
                "get_object",
                Params={"Bucket": RESULTS_BUCKET, "Key": pred_key},
                ExpiresIn=300,
            )
        if cam_key:
            result["cam_url"] = s3.generate_presigned_url(
                "get_object",
                Params={"Bucket": RESULTS_BUCKET, "Key": cam_key},
                ExpiresIn=300,
            )
        result["prediction"] = item.get("prediction")
        result["confidence"] = item.get("confidence")
        result["vcpu_seconds"] = item.get("vcpu_seconds")
        result["estimated_cost"] = item.get("estimated_cost")
        result["completed_at"] = item.get("completed_at")

    return done(200, result, job_status=result["status"])
