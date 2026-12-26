"""Cognito Post-Confirmation trigger: auto-assign custom:tenant_id."""
import json

import boto3

cognito = boto3.client("cognito-idp")


def _normalize_attrs(raw):
    """Cognito trigger sends userAttributes as dict; Admin APIs use list of Name/Value."""
    if isinstance(raw, list):
        return {a["Name"]: a["Value"] for a in raw if "Name" in a}
    if isinstance(raw, dict):
        return raw
    return {}


def handler(event, context):
    user_pool_id = event["userPoolId"]
    username = event.get("userName") or "unknown"
    attrs = _normalize_attrs(event.get("request", {}).get("userAttributes", {}))

    sub = attrs.get("sub", username)
    tenant_id = attrs.get("custom:tenant_id") or f"t-{sub[:8]}"

    try:
        cognito.admin_update_user_attributes(
            UserPoolId=user_pool_id,
            Username=username,
            UserAttributes=[{"Name": "custom:tenant_id", "Value": tenant_id}],
        )
        print(json.dumps({"event": "onboarding", "username": username, "tenant_id": tenant_id}))
    except Exception as e:
        print(json.dumps({"event": "onboarding", "username": username, "error": str(e)}))

    return event
