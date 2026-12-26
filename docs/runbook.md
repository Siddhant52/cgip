# CGIP Operations Runbook

## 1. Bring up / deploy
    cd infra && terraform apply -auto-approve

If ECR was recreated empty after destroy, push worker image:
    cd ../services/worker
    ECR=$(cd ../../infra && terraform output -raw ecr_repo_url)
    aws ecr get-login-password --region ap-south-1 | docker login --username AWS --password-stdin ${ECR%/*}
    docker build --platform linux/amd64 -t worker:local .
    docker tag worker:local $ECR:v1 && docker push $ECR:v1
    cd ../../infra
    aws ecs update-service --cluster $(terraform output -raw ecs_cluster_name) --service $(terraform output -raw ecs_service_name) --force-new-deployment --region ap-south-1

Verify: ECS Running: 1, logs /aws/ecs/cgip-dev-worker show `CGIP worker starting...` + `Model loaded.`

## 2. Rollback
- CI path: `git revert <bad-commit>` and push.
- ECS service has deployment circuit breaker (enable=true, rollback=true).
- Manual rollback:
    aws ecs update-service --cluster $(terraform output -raw ecs_cluster_name) --service $(terraform output -raw ecs_service_name) --task-definition cgip-dev-worker:<previous-rev> --force-new-deployment --region ap-south-1

## 3. DLQ investigation and replay
Alarm `cgip-dev-dlq-not-empty` fires when DLQ depth >= 1.
1. Inspect: aws sqs receive-message --queue-url $(terraform output -raw dlq_url) --max-number-of-messages 10 --region ap-south-1
2. Check logs: aws logs tail /aws/ecs/cgip-dev-worker --since 30m
3. Fix root cause, then run scripts/replay-dlq.sh.
4. Purge if needed: aws sqs purge-queue --queue-url $(terraform output -raw dlq_url)

## 4. Cost spike investigation
- Dashboard cgip-dev-overview: CostPerRequest Sum + VcpuSeconds by tenant.
- Query per tenant:
    aws cloudwatch get-metric-statistics --namespace CGIP --metric-name CostPerRequest --dimensions Name=tenant_id,Value=<tenant> --start-time <iso> --end-time <iso> --period 300 --statistics Sum SampleCount --region ap-south-1
- Real bill vs attribution: see docs/cost-model.md. Fargate idle floor = $1.36/day per task.

## 5. Emergency kill switch
- Set quota_limit = 0 in terraform.tfvars and terraform apply (blocks new jobs with 429).
- Or stop worker: aws ecs update-service --cluster ... --service ... --desired-count 0.

## 6. Teardown
    cd infra && terraform destroy -auto-approve

Confirm no billable resources:
    aws ecs list-clusters --region ap-south-1
    aws sqs list-queues --region ap-south-1
    aws s3 ls | grep cgip-dev || echo "none"

Bootstrap kept: cgip-tfstate-sid2026, cgip-tflock.
