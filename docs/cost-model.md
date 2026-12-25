# CGIP Cost Model

## Fargate pricing (ap-south-1)

| Resource | Per-hour | Per-second |
|---|---|---|
| vCPU | $0.04656 | $0.00001293 |
| Memory (GB) | $0.005112 | $0.00000142 |

Task size: 1 vCPU / 2 GB.

## Per-request estimate (services/worker/main.py)

    elapsed_s      = wall time from image download to result upload
    vcpu_seconds   = elapsed_s * TASK_VCPU (1.0)
    gb_seconds     = elapsed_s * TASK_GB   (2.0)
    estimated_cost = vcpu_seconds * 0.00001293 + gb_seconds * 0.00000142
                   = elapsed_s * 0.00001577

Observed test job (elapsed ~2.32s):
    vcpu_seconds   = 2.32
    estimated_cost = $0.0000366

## What this measures - and what it does NOT

estimated_cost is the compute cost of the elapsed time for that request.
It is a per-tenant attribution metric, not the bill contribution.

Real Fargate bill is dominated by idle time:
- Task 24/7: 86400s * 0.00001577/s = $1.36/day
- 100 req/day    -> $1.36 / 100     = $0.0136/req
- 10,000 req/day -> $1.36 / 10,000  = $0.000136/req

FinOps insight:
- CostPerRequest = "if 100% utilized, each request costs ~$0.00004"
- Actual per-request cost = total_bill / request_count
- Low traffic -> scale-to-zero or batching dominates savings
- High traffic -> Fargate cost dominated by throughput; attribution becomes accurate

## Cost per 1,000 inferences

From D4.6 batch (10 jobs):
- avg cost/request: see docs/evidence-day4.txt
- attribution cost per 1,000 inferences = avg_cost * 1000
- real-bill cost per 1,000 = ($1.36/day * 365) / (1000 * reqs_per_day) * 1000

## Non-Fargate per-request costs (negligible at this scale)

- API Gateway HTTP: $0.000001/req
- Lambda: free tier 1M/mo, then $0.0000002/req
- SQS: $0.0000004/req
- DynamoDB: ~$0.000001-0.000002/req

Sum ~ $0.000003-0.000004/req (10x smaller than Fargate at 2.3s inference)

## Cost reduction (post-MVP)

1. Scale to zero (ECS auto-scaling to 0 or Lambda for low traffic)
2. Batch processing (MaxNumberOfMessages=10, amortize model load)
3. Fargate Spot (~70% cheaper)
4. Model distillation (smaller model -> faster inference)
5. Cache predictions by image hash
