# Real blockers hit during build (and fixes)

1. PowerShell vs bash heredocs -> switched to Ubuntu WSL.
2. First WSL distro was docker-desktop (no bash/apt/git) -> used Ubuntu distro.
3. Permission denied in infra/ (root-owned on /mnt/c) -> recreated folders as siddhant.
4. GH007 private email in commits -> noreply email + `git commit --amend --reset-author`.
5. tfplan accidentally committed -> `git rm --cached`, added `tfplan` to .gitignore.
6. Day 2: DynamoDB `Float types are not supported` -> `Decimal(str(round(...)))`.
7. Day 2/3: ECR emptied by terraform destroy -> push worker image after fresh apply.
8. Day 3: Fargate `CannotPullContainerError` -> re-pushed ECR v1 + force-new-deployment.
9. Docker 29.x containerd push timeout -> retried push (resumed layers).
10. Day 4: SQS/alarm metric lag ~3 min -> polled until Max=1.0; alarm ALARM at 13:43:52.
11. Day 4: HTTP API v2 metrics are 5xx/4xx + need detailed_metrics_enabled=true.
12. Day 5: GitHub OIDC immutable sub claim -> added repo:OWNER@ID/REPO@ID:ref:refs/heads/main.
13. Day 5: PAT lacked workflow scope -> new classic PAT with repo + workflow.
14. k6: 9/209 429s because quota_limit=200 -> proved quota enforcement under load.
