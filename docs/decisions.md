# Architecture Decision Records (ADRs)

## ADR-1: ECS Fargate over Lambda for inference worker
Context: MobileNetV2 + torch CPU + Grad-CAM needs ~360 MB content image, model load ~20-30s, inference ~2.3s.
Decision: Long-running ECS Fargate task (1 vCPU / 2 GB) polling SQS.
Consequences: Warm model in memory (no cold start per request); predictable per-second cost; idle cost $1.36/day. Next: scale-to-zero or batching.

## ADR-2: SQS + DLQ between API and worker
Context: Inference is slower than API response budget; bursts must not drop requests.
Decision: API enqueues and returns 202; worker long-polls. Redrive after 3 receives -> DLQ.
Consequences: Backpressure, retries, DLQ alarm. At-least-once delivery handled by idempotent job_id updates.

## ADR-3: Conditional DynamoDB update for quota
Context: Concurrent requests from same tenant must not exceed quota.
Decision: Single UpdateItem with ADD request_count :one and ConditionExpression="attribute_not_exists(request_count) OR request_count < :q".
Consequences: Race-free without locks. Over quota -> 429 + Retry-After. Composite key (tenant_id, day) resets naturally at midnight UTC.

## ADR-4: Public subnets + public IP on Fargate (no NAT Gateway)
Context: Dev budget; NAT Gateway costs ~$32/month.
Decision: Fargate tasks in public subnets with assign_public_ip = true, worker SG egress-only.
Consequences: Saves ~$32/mo. Prod: private subnets + NAT or VPC endpoints.

## ADR-5: Cognito User Pool with custom:tenant_id claim
Context: Tenant identity must come from auth layer, not request body.
Decision: Cognito custom attribute custom:tenant_id; JWT authorizer on API GW; Lambdas read requestContext.authorizer.jwt.claims.
Consequences: Tenant cannot spoof identity. Status Lambda compares item.tenant_id to claim -> 404 cross-tenant.

## ADR-6: GitHub OIDC with classic + immutable sub claims
Context: July 2026 GitHub default sub claim for new repos is repo:OWNER@ID/REPO@ID:ref:refs/heads/main.
Decision: Trust policy StringLike matches both classic and immutable sub formats.
Consequences: No long-lived AWS keys in GitHub; role scoped to ECR push + ECS UpdateService/DescribeServices.

## ADR-7: Dev-only force_destroy (S3) + force_delete (ECR)
Context: Nightly terraform destroy blocked by non-empty buckets/repos after test runs.
Decision: force_destroy = true on 3 buckets, force_delete = true on ECR repo (dev only).
Consequences: Clean nightly teardown. Prod: keep false to protect non-empty data.

## ADR-8: Mutable :v1 tag in CI/CD + force-new-deployment
Context: Terraform task definition references :v1; CI/CD ships new code without Terraform drift.
Decision: GitHub Actions rebuilds/pushes :v1, then ecs update-service --force-new-deployment + wait services-stable.
Consequences: Simple dev flow. Prod: immutable SHA tags + CodeDeploy.

## ADR-9: HTTP API v2 metrics names (5xx/4xx) + detailed_metrics_enabled
Context: API GW v2 emits 5xx/4xx (lowercase) and requires detailed_metrics_enabled=true on stage.
Decision: Enabled detailed_metrics_enabled; alarm/dashboard use 5xx/4xx.
Consequences: Alarm fired correctly on deliberate 500.