"""CGIP status Lambda: job record + presigned result URLs."""
import json
import os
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


def _response(status, body):
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body, cls=DecimalEncoder),
    }


def handler(event, context):
    job_id = (event.get("pathParameters") or {}).get("id")
    if not job_id:
        return _response(400, {"error": "job_id required"})

    item = jobs_table.get_item(Key={"job_id": job_id}).get("Item")
    if not item:
        return _response(404, {"error": "job not found"})

    # Tenant isolation: JWT tenant must match job's tenant.
    claims = (
        event.get("requestContext", {})
        .get("authorizer", {})
        .get("jwt", {})
        .get("claims", {})
    )
    tenant_id = claims.get("custom:tenant_id")
    if item.get("tenant_id") != tenant_id:
        # Do not leak existence of other tenants' jobs
        return _response(404, {"error": "job not found"})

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

    return _response(200, result)
