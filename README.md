# runner-select

Reusable workflow: self-hosted runner when it's healthy, GitHub-hosted otherwise. Any doubt means hosted. Needs no secrets, holds no secrets.

## Use

```yaml
jobs:
  runner:
    uses: actuallymentor/runner-select/.github/workflows/select.yml@v1
    permissions: {}          # the selector needs no token

  build:
    needs: runner
    runs-on: ${{ fromJSON(needs.runner.outputs.runs-on || '"ubuntu-latest"') }}
    steps:
      - run: echo "picked ${{ needs.runner.outputs.reason }}"
```

- One `runner` job per workflow; every job `needs` it.
- Keep the `|| '"ubuntu-latest"'` guard: jobs gated with `always()` / `!cancelled()` still run when the selector job was lost, and get the hosted label instead of an empty one.
- Jobs that **require** self-hosted (GPU, big RAM, private network) pin the label but still go hosted for untrusted runs:
  `runs-on: ${{ needs.runner.outputs.untrusted == 'true' && 'ubuntu-latest' || 'my-label' }}`
- Re-runs: "Re-run failed jobs" reuses the old pick (and `untrusted`, even for a different re-runner; the runner guard still decides). After an outage use "Re-run all jobs".

| Input | Default | |
| --- | --- | --- |
| `fallback` | `ubuntu-latest` | Hosted label when self-hosted is not eligible |

| Output | |
| --- | --- |
| `runs-on` | JSON string, use with `fromJSON()` |
| `reason` | e.g. `self-hosted: state 12s old`, `fallback: state stale (7 min old)` |
| `untrusted` | `true` when the run may not use self-hosted at all (fork, bot, trigger, allowlist), not just unhealthy runners |

## How it decides

The runner host writes the repo variable `RUNNER_SELECT_STATE`:

```json
{"v":1,"ts":1765290000,"label":"org-trusted","ok":true}
{"v":1,"ts":1765290000,"label":"org-public","ok":true,"allow":["actuallymentor"]}
```

`allow` is optional. When present, only those logins (case-insensitive) may select self-hosted.

Self-hosted only if **all** hold, else `fallback`:

| Check | Fallback reason |
| --- | --- |
| Actor, triggering actor and PR author are not `dependabot[bot]`/`renovate[bot]`, branch not `dependabot/*`/`renovate/*` | `dependency-update bots run hosted` |
| PR head is this repo (no forks); on public repos only `push`, `pull_request`, `schedule`, `workflow_dispatch`, `merge_group`, `release`, `repository_dispatch`, `create`, `delete` | `pull request from outside this repo`, `untrusted trigger` |
| Variable present, valid JSON, `v == 1` (public repos: also `untrusted`, the allowlist is unknown) | `no RUNNER_SELECT_STATE variable`, `state malformed` |
| `ok == true` | `runners unhealthy` |
| `allow` absent, or actor, triggering actor and PR author all on it (checked before health, so `untrusted` holds when runners are down) | `<login> is not on this repo's self-hosted allowlist`, `allowlist malformed` |
| `-60s < age < 300s` | `state stale`, `state from the future` |
| Label `^[A-Za-z0-9._-]{1,64}$`, not a hosted/generic label | `label invalid`, `label reserved` |

The selector step can crash and the job still passes with the fallback, because the fallback is written first. If the selector **job** is lost (outage, timeout), dependent jobs are skipped, visibly.

Tests: `test/select.test.sh` (bash, jq, python3 + PyYAML).

## Limits

- **Routing, not access control.** Anyone who can edit a workflow can set `runs-on` directly. Isolation comes from runner groups and repo-level runner sets.
- **Picked, then queued.** If the runners die between pick and pickup, the job waits on the self-hosted label. GitHub cancels it after ≥ 24 h. There's no automatic re-route, because every safe-looking one risks running a job twice.
- Costs one hosted job (≈ 1 min, `ubuntu-slim`) per run on private repos.

## Onboarding a repo

1. On the runner host: `runner-status add <owner>/<repo> <label>`.
2. Add the repo to the `actuallymentor-runner-status` GitHub App installation for that owner.
3. Paste the snippet above into the workflow.
4. New owner (org) only: allow `actuallymentor/runner-select/*` in the org's Actions policy, and keep the hosted budget above $0.

## Versioning

`@v1` is protected by a tag ruleset: only the repo owner can move or delete it. Fixes move `v1`; breaking changes get `v2`.
