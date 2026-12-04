#!/usr/bin/env bash
#
# Integration test: applies the module with the real AWS provider against a moto server and checks what
# the emulated IAM API stored. It covers the first apply, switching content scanning off and on again, a
# clean plan after every apply, and destroy.
#
# Moto does not evaluate IAM policies, so "can this role read X" is covered by the offline checks in
# tests/policy.tftest.hcl instead.
#
# Usage: tests/integration/run.sh
# Needs terraform, python3, the AWS CLI, and either `moto_server` (pip install 'moto[server]') or `uvx`.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
WORK="$(mktemp -d)"
MOTO_VERSION="5.2.6"
ROLE="FencerScannerRole"
ACCOUNT="123456789012"

PORT="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
ENDPOINT="http://127.0.0.1:${PORT}"

cleanup() {
  [ -n "${MOTO_PID:-}" ] && kill "$MOTO_PID" 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
export MOTO_IAM_LOAD_MANAGED_POLICIES=true

# A `moto_server` on PATH only counts when it runs: a moto installed without the server extra fails on import.
if moto_server --help >/dev/null 2>&1; then
  moto_server -H 127.0.0.1 -p "$PORT" >"$WORK/moto.log" 2>&1 &
elif command -v uvx >/dev/null 2>&1; then
  uvx --from "moto[server]==${MOTO_VERSION}" moto_server -H 127.0.0.1 -p "$PORT" >"$WORK/moto.log" 2>&1 &
else
  echo "Install moto with the server extra: pip install 'moto[server]==${MOTO_VERSION}'" >&2
  exit 1
fi
MOTO_PID=$!

for _ in $(seq 1 60); do
  curl -s -o /dev/null "$ENDPOINT/moto-api/" && break
  sleep 1
done
curl -s -o /dev/null "$ENDPOINT/moto-api/" || { echo "moto did not start" >&2; cat "$WORK/moto.log" >&2; exit 1; }

# The fixture points at the module with a relative path; the copy in a temp directory points at it absolutely.
mkdir "$WORK/fixture"
sed "s#source = \"../../..\"#source = \"$ROOT\"#" "$HERE/fixture/main.tf" >"$WORK/fixture/main.tf"
cd "$WORK/fixture"
terraform init -input=false -no-color >/dev/null

iam() { aws iam "$@" --endpoint-url "$ENDPOINT"; }

apply() {
  terraform apply -auto-approve -input=false -no-color -var "endpoint=$ENDPOINT" -var "content_scanning=$1" >"$WORK/apply.log" 2>&1 \
    || { cat "$WORK/apply.log" >&2; exit 1; }
  # A second plan with no changes proves the module does not fight its own state.
  terraform plan -detailed-exitcode -input=false -no-color -var "endpoint=$ENDPOINT" -var "content_scanning=$1" >"$WORK/plan.log" 2>&1 \
    || { echo "plan after apply (content_scanning=$1) is not clean" >&2; cat "$WORK/plan.log" >&2; exit 1; }
}

attached() {
  iam list-attached-role-policies --role-name "$ROLE" --query 'AttachedPolicies[].PolicyName' --output json \
    | python3 -c 'import json, sys; print(",".join(sorted(json.load(sys.stdin))))'
}

policy_matches_file() {
  local name="$1" file="$2" arn version
  arn="arn:aws:iam::${ACCOUNT}:policy/${name}"
  version="$(iam get-policy --policy-arn "$arn" --query Policy.DefaultVersionId --output text)"
  iam get-policy-version --policy-arn "$arn" --version-id "$version" --query PolicyVersion.Document --output json >"$WORK/stored.json"
  python3 - "$WORK/stored.json" "$ROOT/$file" <<'PY'
import json
import sys

stored = json.load(open(sys.argv[1]))
expected = json.load(open(sys.argv[2]))
if stored != expected:
    sys.exit(f"stored policy differs from {sys.argv[2]}")
PY
}

expect() {
  if [ "$2" != "$3" ]; then
    echo "FAIL: $1" >&2
    echo "  expected: $3" >&2
    echo "  actual:   $2" >&2
    exit 1
  fi
  echo "ok: $1"
}

BOTH="AWSSecurityHubReadOnlyAccess,FencerAdditionalViewPrivileges,FencerContentScanPrivileges,SecurityAudit,ViewOnlyAccess"
CONFIG_ONLY="AWSSecurityHubReadOnlyAccess,FencerAdditionalViewPrivileges,SecurityAudit,ViewOnlyAccess"

echo "== apply with defaults"
apply true
expect "role ARN output" "$(terraform output -raw role_arn)" "arn:aws:iam::${ACCOUNT}:role/${ROLE}"
expect "five policies are attached" "$(attached)" "$BOTH"
policy_matches_file FencerAdditionalViewPrivileges policy.json && echo "ok: configuration policy is policy.json"
policy_matches_file FencerContentScanPrivileges content_policy.json && echo "ok: content policy is content_policy.json"
iam get-role --role-name "$ROLE" --query Role.AssumeRolePolicyDocument --output json >"$WORK/trust.json"
python3 - "$WORK/trust.json" <<'PY'
import json
import sys

trust = json.load(open(sys.argv[1]))
assert len(trust["Statement"]) == 1, "one trust statement"
statement = trust["Statement"][0]
assert statement["Effect"] == "Allow", statement
assert statement["Action"] == "sts:AssumeRole", statement
assert statement["Principal"] == {"AWS": "arn:aws:iam::000000000000:role/fencer-scanner"}, statement
assert statement.get("Condition") == {"StringEquals": {"sts:ExternalId": "integration-external-id"}}, statement
print("ok: only the Fencer principal can assume the role, and only with the external ID")
PY

echo "== switch content scanning off"
apply false
expect "only the configuration policies stay attached" "$(attached)" "$CONFIG_ONLY"
if iam get-policy --policy-arn "arn:aws:iam::${ACCOUNT}:policy/FencerContentScanPrivileges" >/dev/null 2>&1; then
  echo "FAIL: the content policy still exists after content scanning was switched off" >&2
  exit 1
fi
echo "ok: the content policy is deleted, not just detached"
policy_matches_file FencerAdditionalViewPrivileges policy.json && echo "ok: configuration policy is untouched"

echo "== switch content scanning back on"
apply true
expect "all five policies are attached again" "$(attached)" "$BOTH"
policy_matches_file FencerContentScanPrivileges content_policy.json && echo "ok: content policy is recreated from content_policy.json"

echo "== destroy"
terraform destroy -auto-approve -input=false -no-color -var "endpoint=$ENDPOINT" -var "content_scanning=true" >"$WORK/destroy.log" 2>&1 \
  || { cat "$WORK/destroy.log" >&2; exit 1; }
if iam get-role --role-name "$ROLE" >/dev/null 2>&1; then
  echo "FAIL: the role still exists after destroy" >&2
  exit 1
fi
echo "ok: destroy removes the role"

echo "Integration test passed."
