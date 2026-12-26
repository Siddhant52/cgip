#!/usr/bin/env bash
set -euo pipefail
REGION="${AWS_REGION:-ap-south-1}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INFRA="$ROOT/infra"
API_URL=$(cd "$INFRA" && terraform output -raw api_url)
export USER_POOL_ID=$(cd "$INFRA" && terraform output -raw user_pool_id)
export USER_POOL_CLIENT_ID=$(cd "$INFRA" && terraform output -raw user_pool_client_id)
UPLOADS=$(cd "$INFRA" && terraform output -raw uploads_bucket)
[ -f /tmp/sample.jpg ] || curl -L -s -o /tmp/sample.jpg "https://upload.wikimedia.org/wikipedia/commons/4/4d/Cat_November_2010-1a.jpg"
KEY="demo-$(date +%s)/input.jpg"
aws s3 cp /tmp/sample.jpg "s3://$UPLOADS/$KEY" --region "$REGION" >/dev/null
TOKEN=$("$ROOT/scripts/get_token.sh" tenant-a 'TenantA123!')
echo "Token minted (len ${#TOKEN})"
RESP=$(curl -s -X POST "$API_URL/jobs" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d "{\"s3_key\":\"$KEY\"}")
echo "Submit: $RESP"
JOB_ID=$(echo "$RESP" | python3 -c "import sys,json; print(json.load(sys.stdin)['job_id'])")
for i in $(seq 1 20); do
  sleep 3
  POLL=$(curl -s "$API_URL/jobs/$JOB_ID" -H "Authorization: Bearer $TOKEN")
  STATUS=$(echo "$POLL" | python3 -c "import sys,json; print(json.load(sys.stdin).get('status'))")
  echo "[$i] status=$STATUS"
  [ "$STATUS" = "COMPLETE" ] && { echo "$POLL" | python3 -m json.tool; break; }
done
