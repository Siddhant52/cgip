"""Cognito Post-Confirmation trigger: auto-assign custom:tenant_id."""
import json

import boto3

cognito = boto3.client("cognito-idp")


def handler(event, context):
    user_pool_id = event["userPoolId"]  # comes from Cognito event, no env var needed
    username = event["userName"]
    attrs = {a["Name"]: a["Value"] for a in event.get("request", {}).get("userAttributes", [])}
    sub = attrs.get("sub", username)
    tenant_id = attrs.get("custom:tenant_id") or f"t-{sub[:8]}"

    try:
        cognito.admin_update_user_attributes(
            UserPoolId=user_pool_id,
            Username=username,
            UserAttributes=[{"Name": "custom:tenant_id", "Value": tenant_id}],
        )
    except Exception as e:
        print(json.dumps({"event": "onboarding", "username": username, "error": str(e)}))

    print(json.dumps({"event": "onboarding", "username": username, "tenant_id": tenant_id}))
    return event
