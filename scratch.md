# Day 1 build notes

## Blockers hit and how I solved them

1. **Windows PowerShell rejected bash syntax** (`<< 'EOF'`, `touch`, `find`)
   - Cause: heredocs/commands are bash, not PowerShell
   - Fix: switched to WSL Ubuntu terminal in VS Code

2. **First WSL distro was `docker-desktop`** (minimal, no bash/apt/git)
   - Cause: `docker-desktop` is an Alpine-based internal distro
   - Fix: switched to Ubuntu WSL distro (`wsl -d Ubuntu`), where `siddhant` user has aws-cli, terraform, git, docker

3. **`Permission denied` writing `backend.tf` in `infra/`**
   - Cause: folders were created as root in the minimal distro (Windows DrvFs ignores Linux chown)
   - Fix: `sudo rm -rf` root-owned folders, recreated as `siddhant`

4. **`.gitignore` permission denied** — same root ownership
   - Fix: `sudo rm -f .gitignore`, `git checkout -- .gitignore` to restore as siddhant, re-appended

5. **GH007: push rejected (private email in commit)**
   - Cause: GitHub "block command line pushes that expose my email" setting
   - Fix: `git config user.email "237064492+Siddhant52@users.noreply.github.com"`, `git commit --amend --no-edit --reset-author`

6. **`tfplan` accidentally committed** (binary plan file)
   - Fix: `git rm --cached infra/tfplan`, added `tfplan` (no extension) to `.gitignore`

7. **Terraform deprecation warning: `dynamodb_table` in backend**
   - Kept working on TF 1.17.3; will migrate to `use_lockfile = true` post-MVP

## What D1.13 verified
- `terraform destroy -auto-approve` → removed all 31 cgip-dev resources
- `terraform apply -auto-approve` → recreated all 31 in **1m 20s** with fresh resource IDs
- Proof that the full foundation is reproducible from code, zero manual console steps
