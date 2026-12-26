# CGIP — Interview Stories (STAR format, real numbers)

## 1. "Deploy → break → diagnose → fix" (Reliability / Debugging)
**Situation:** Day 2, worker Fargate task picked up the first SQS job, ran inference, then crashed on `ddb.update_item`.
**Task:** Diagnose why the job never reached COMPLETE.
**Action:** Checked `/aws/ecs/cgip-dev-worker` logs → `Float types are not supported. Use Decimal types instead.` Wrapped `prediction/confidence/vcpu_seconds/estimated_cost` in `Decimal(str(round(...)))`, rebuilt image (cached layers, 6s), force-new-deployment, purged queue, re-sent.
**Result:** `[test-job-2] done: class=281 conf=0.479 vcpu_s=2.34 cost=$0.000037`; job COMPLETE; `CostPerRequest` metric in CloudWatch.

## 2. "Race-safe quota enforcement under load" (Backend / Concurrency)
**Situation:** Multiple concurrent requests from the same tenant must not exceed daily quota.
**Task:** Enforce quota without locks or read-then-write race conditions.
**Action:** Single DynamoDB `UpdateItem` with `UpdateExpression="ADD request_count :one"` and `ConditionExpression="attribute_not_exists(request_count) OR request_count < :q"`; on `ConditionalCheckFailedException` return HTTP 429 + `Retry-After` seconds to midnight UTC. Composite key `(tenant_id, day)` resets naturally at midnight.
**Result:** k6 load test sent 209 requests with quota=200 → exactly 200 accepted (202) and 9 blocked (429, 4.30%); avg 251ms, p95 405ms; DynamoDB counter read `request_count = 5` in unit tests. Idempotency-Key replay returned same job_id without burning quota.

## 3. "Least-privilege IAM proven, not claimed" (Security)
**Situation:** Fargate worker needs S3, SQS, DynamoDB, CloudWatch; common anti-pattern is `s3:*` / `Resource: "*"`.
**Task:** Scope worker permissions and prove it.
**Action:** Split `executionRole` (ECR pull + logs) and `taskRole` (S3 read uploads/models, write results; SQS consume; DynamoDB jobs; `cloudwatch:PutMetricData` with namespace condition `CGIP`). Used `aws iam simulate-principal-policy`.
**Result:** `s3:DeleteObject` on uploads → `implicitDeny`; `s3:GetObject` → `allowed`. Zero wildcard resources except the unavoidable `PutMetricData`.

## 4. "Keyless CI/CD with GitHub OIDC + 2026 immutable sub claim" (DevOps / CI)
**Situation:** Wanted `git push main` to build/push ECR + deploy ECS with no AWS access keys in GitHub.
**Task:** Configure OIDC trust policy.
**Action:** First run failed: `Not authorized to perform sts:AssumeRoleWithWebIdentity`. Root cause: GitHub's 2026 immutable `sub` format `repo:OWNER@ID/REPO@ID:ref:refs/heads/main`. Fetched owner/repo IDs via GitHub API, updated trust policy `StringLike` to support both classic and immutable formats.
**Result:** Workflow green: OIDC auth → ECR push `:v1` → ECS `--force-new-deployment` → `aws ecs wait services-stable`. Only role ARN stored as GitHub secret.

## 5. "FinOps: cost per request vs idle floor" (Cloud Economics)
**Situation:** Need to answer "what does one inference cost?" and "how do we prevent tenant overspend?"
**Task:** Attribute cost per tenant and expose the true economics.
**Action:** Worker records `vcpu_seconds` + `estimated_cost` per job (Fargate 1 vCPU/2 GB pricing) in DynamoDB and emits `CGIP/CostPerRequest` metric by `tenant_id`. Wrote `docs/cost-model.md` comparing attribution (~$0.0000374/req) vs 24/7 Fargate idle floor ($1.36/day).
**Result:** Cost per 1,000 inferences = **$0.0374** (115 processed in batch); documented bottleneck (single worker ~2.3s/job → needs queue-depth autoscaling/batching). Also proved alarms: DLQ depth ≥ 1 → ALARM (~5 min), API 5xx → ALARM (~2 min) via deliberate 500 (`[1,2,3]` body).

## 6. "Reproducibility proof" (IaC)
**Situation:** Manual console clicking doesn't prove IaC works.
**Task:** Prove full rebuild from code.
**Action:** `terraform destroy -auto-approve` → `terraform apply -auto-approve` from clean state.
**Result:** 31 resources rebuilt in **1m 20s** with fresh IDs, zero manual steps; later full stack (with API/ECS/OIDC) reached 57 resources destroyed cleanly using dev `force_destroy`/`force_delete`.
