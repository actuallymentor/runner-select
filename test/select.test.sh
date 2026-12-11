#!/usr/bin/env bash
# Selector cases. Run: test/select.test.sh   (needs bash, jq, python3 + PyYAML)
set -uo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
out=$tmp/out
python3 -c 'import sys, yaml; print(yaml.safe_load(open(".github/workflows/select.yml"))["jobs"]["pick"]["steps"][0]["run"])' > "$tmp/sel.sh"
pass=0 fail=0

t() {   # t <name> <expected "runs-on untrusted reason-prefix"> VAR=value ...
    local n=$1 want=$2 got; shift 2
    : > "$out"
    env GITHUB_OUTPUT="$out" GITHUB_STEP_SUMMARY=/dev/null FALLBACK=ubuntu-latest EVENT=push REPO=o/r HEAD_REPO= \
        VISIBILITY=public TRIGGERING_ACTOR= PR_AUTHOR= REF=refs/heads/main HEAD_REF= NO_TRIG= SEL="$tmp/sel.sh" "$@" bash -c 'TRIGGERING_ACTOR=${TRIGGERING_ACTOR:-$ACTOR}; [[ -n $NO_TRIG ]] && TRIGGERING_ACTOR=; export TRIGGERING_ACTOR; bash "$SEL"' > /dev/null
    got="$(sed -n 's/^runs-on=//p' "$out" | tail -1 | tr -d '"') $(grep -c '^untrusted=true' "$out") $(sed -n 's/^reason=//p' "$out" | tail -1)"
    if [[ $got == "$want"* ]]; then pass=$((pass+1)); echo "ok   $n: $got"
    else fail=$((fail+1)); echo "FAIL $n: got '$got', want '$want'"; fi
}

now=$(date +%s)
S="{\"v\":1,\"ts\":$now,\"label\":\"org-public\",\"ok\":true,\"allow\":[\"actuallymentor\"]}"
DOWN=${S/\"ok\":true/\"ok\":false}

t 1-me-ok "org-public 0 self-hosted" ACTOR=actuallymentor STATE="$S"
t 2-me-down "ubuntu-latest 0 fallback: runners unhealthy" ACTOR=ActuallyMentor STATE="$DOWN"
t 3-other-down "ubuntu-latest 1 fallback: vstam1 is not" ACTOR=vstam1 STATE="$DOWN"
t 4-other-stale "ubuntu-latest 1 fallback: vstam1 is not" ACTOR=vstam1 STATE="${S/$now/1}"
t 5-other-nostate "ubuntu-latest 1 fallback: no RUNNER" ACTOR=vstam1 STATE=
t 6-other-garbage "ubuntu-latest 1 fallback: state malformed" ACTOR=vstam1 STATE="not json"
t 7-renovate-ref "ubuntu-latest 1 fallback: dependency" ACTOR=actuallymentor REF=refs/heads/renovate/x STATE="$S"
t 8-renovate-bot "ubuntu-latest 1 fallback: dependency" ACTOR="renovate[bot]" STATE="$S"
t 9-dependabot-pr "ubuntu-latest 1 fallback: dependency" ACTOR=actuallymentor EVENT=pull_request HEAD_REPO=o/r HEAD_REF=dependabot/npm/x STATE="$S"
t 10-allow-string "ubuntu-latest 1 fallback: allowlist malformed" ACTOR=actuallymentor STATE="${S/\[\"actuallymentor\"\]/\"x\"}"
t 11-private "org-trusted 0 self-hosted" ACTOR=vstam1 VISIBILITY=private STATE="{\"v\":1,\"ts\":$now,\"label\":\"org-trusted\",\"ok\":true}"
t 12-array-state "ubuntu-latest 1 fallback: state malformed" ACTOR=vstam1 STATE='[1]'
t 13-other-trig "ubuntu-latest 1 fallback: thearvee is not" ACTOR=actuallymentor TRIGGERING_ACTOR=thearvee STATE="$S"
t 14-other-prauth "ubuntu-latest 1 fallback: vstam1 is not" ACTOR=actuallymentor EVENT=pull_request HEAD_REPO=o/r PR_AUTHOR=vstam1 STATE="$S"
t 15-no-trig "ubuntu-latest 1 fallback: actor unknown" ACTOR=actuallymentor NO_TRIG=1 STATE="$S"

t 16-space-login "ubuntu-latest 1 fallback: allowlist malformed" ACTOR=alice STATE="${S/\"actuallymentor\"/\"alice bob\"}"
t 17-private-nostate "ubuntu-latest 0 fallback: no RUNNER" ACTOR=vstam1 VISIBILITY=private STATE=
t 18-bot-login-ok "org-public 0 self-hosted" ACTOR="ci[bot]" STATE="${S/\"actuallymentor\"/\"ci[bot]\"}"
echo "$pass passed, $fail failed"
(( fail == 0 ))
