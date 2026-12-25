#!/usr/bin/env bash
# Usage: ./get_token.sh <username> <password>
set -euo pipefail

USERNAME="${1:?username required}"
PASSWORD="${2:?password required}"

POOL_ID="${USER_POOL_ID:?set USER_POOL_ID env var}"
CLIENT_ID="${USER_POOL_CLIENT_ID:?set USER_POOL_CLIENT_ID env var}"
REGION="${AWS_REGION:-ap-south-1}"

aws cognito-idp admin-initiate-auth \
  --user-pool-id "$POOL_ID" \
  --client-id "$CLIENT_ID" \
  --auth-flow ADMIN_USER_PASSWORD_AUTH \
  --auth-parameters USERNAME="$USERNAME",PASSWORD="$PASSWORD" \
  --region "$REGION" \
  --query 'AuthenticationResult.IdToken' \
  --output text
