#!/usr/bin/env bash
set -euo pipefail
REGION="${AWS_REGION:-ap-south-1}"
INFRA="$(cd "$(dirname "$0")/../infra" && pwd)"
DLQ_URL=$(cd "$INFRA" && terraform output -raw dlq_url)
JOBS_URL=$(cd "$INFRA" && terraform output -raw jobs_queue_url)

while true; do
  RESP=$(aws sqs receive-message --queue-url "$DLQ_URL" --max-number-of-messages 10 --wait-time-seconds 2 --region "$REGION" --output json)
  COUNT=$(echo "$RESP" | python3 -c "import sys,json; print(len(json.load(sys.stdin).get('Messages',[])))")
  [ "$COUNT" -eq 0 ] && { echo "DLQ empty."; break; }
  echo "$RESP" | python3 -c "
import sys,json
for m in json.load(sys.stdin).get('Messages',[]):
    print(m['Body']+'|'+m['ReceiptHandle'])
" | while IFS='|' read -r BODY RH; do
    aws sqs send-message --queue-url "$JOBS_URL" --message-body "$BODY" --region "$REGION" >/dev/null
    aws sqs delete-message --queue-url "$DLQ_URL" --receipt-handle "$RH" --region "$REGION" >/dev/null
    echo "Replayed 1 message."
  done
done
