"""Presigned S3 PUT URL for browser direct upload."""
import json
import os
import uuid
from datetime import datetime, timezone

import boto3

UPLOADS_BUCKET = os.environ["UPLOADS_BUCKET"]
s3 = boto3.client("s3")


def _response(status, body):
    return {"statusCode": status, "headers": {"Content-Type": "application/json"}, "body": json.dumps(body)}


def handler(event, context):
    claims = (event.get("requestContext", {}).get("authorizer", {}).get("jwt", {}).get("claims", {}))
    tenant_id = claims.get("custom:tenant_id")
    if not tenant_id:
        return _response(401, {"error": "missing tenant_id claim"})

    try:
        body = json.loads(event.get("body") or "{}")
    except json.JSONDecodeError:
        return _response(400, {"error": "invalid JSON"})

    ext = body.get("ext", "jpg").lower().lstrip(".")
    if ext not in ("jpg", "jpeg", "png"):
        return _response(400, {"error": "ext must be jpg/jpeg/png"})

    ts = datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S")
    s3_key = f"ui-uploads/{tenant_id}/{ts}-{uuid.uuid4().hex[:8]}.{ext}"
    content_type = "image/png" if ext == "png" else "image/jpeg"

    url = s3.generate_presigned_url(
        "put_object",
        Params={"Bucket": UPLOADS_BUCKET, "Key": s3_key, "ContentType": content_type},
        ExpiresIn=300,
    )
    return _response(200, {"upload_url": url, "s3_key": s3_key, "content_type": content_type})
