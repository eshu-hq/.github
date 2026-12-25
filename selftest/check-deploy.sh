#!/usr/bin/env bash
# Shape and behavior proof for .github/workflows/deploy-ci.yml
# (unblocking eshu-hq/eshu-deploy#3). Asserts stable job names, inputs, pins,
# permissions, timeouts, and replays the real schema-ref guard, ci-complete
# aggregator, and lane-results publisher against seeded RED/GREEN payloads.
# Run: bash selftest/check-deploy.sh (from the repo root).
set -euo pipefail

wf=".github/workflows/deploy-ci.yml"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
pass=0
fail=0

ok() { echo "PASS: $1"; pass=$((pass + 1)); }
bad() { echo "FAIL: $1"; fail=$((fail + 1)); }

check() { # $1 = description, $2 = ERE
	if grep -Eq -- "$2" "$wf"; then ok "$1"; else bad "$1"; fi
}
check_in_job() { # $1 = description, $2 = job name, $3 = ERE
	if awk -v job="$2" -v pat="$3" '
		$0 == "  " job ":" { injob = 1; next }
		injob && /^  [a-z-]+:$/ { injob = 0 }
		injob && ($0 ~ pat) { found = 1 }
		END { exit !found }' "$wf"; then ok "$1"; else bad "$1"; fi
}

# Stable job names matching eshu-deploy/.github/workflows/ci.yml.
for job in lint charts compose manifests go role-grants-live ci-complete lane-results; do
	check "$job job exists" "^  $job:"
	check_in_job "$job runs on ubuntu-24.04" "$job" '^    runs-on: ubuntu-24[.]04$'
done

# Lane skip gates.
for lane in lint charts compose manifests go role-grants-live; do
	check_in_job "$lane gated on run-$lane" "$lane" "^    if: inputs[.]run-$lane$"
	check "run-$lane input declared" "^      run-$lane:"
	check "$lane-command input declared" "^      $lane-command:"
	check_in_job "$lane declares contents: read" "$lane" '^      contents: read$'
done

# Version/pin inputs.
for inp in versions-file python-version yamllint-version shellcheck-version shellcheck-sha256 helm-version postgres-image schema-repository schema-ref schema-go-module schema-bootstrap-package; do
	check "$inp input declared" "^      $inp:"
done

# Aggregation jobs run with empty permissions.
for job in ci-complete lane-results; do
	check_in_job "$job declares empty permissions" "$job" '^    permissions: [{][}]$'
	check_in_job "$job runs with if: always()" "$job" '^    if: always[(][)]$'
done

# Timeout parity with eshu-deploy.
for pair in lint:15 charts:10 compose:15 manifests:15 go:10 role-grants-live:15 ci-complete:5 lane-results:5; do
	j="${pair%%:*}" m="${pair##*:}"
	check_in_job "$j timeout-minutes is $m" "$j" "^    timeout-minutes: $m$"
done

# Pinned actions (40-hex SHAs).
check "checkout v7.0.1 pin" 'actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1'
check "setup-python v6.3.0 pin" 'actions/setup-python@ece7cb06caefa5fff74198d8649806c4678c61a1'
check "setup-helm v5.0.0 pin" 'azure/setup-helm@dda3372f752e03dde6b3237bc9431cdc2f7a02a2'
check "setup-go v7.1.0 pin" 'actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5'

# versions-file and schema-ref inputs reach bash via env:, not template interpolation.
stray_vf=$(grep -nE 'inputs\.versions-file' "$wf" | grep -vE '^[0-9]+: +VERSIONS_FILE: ' || true)
if [ -z "$stray_vf" ]; then ok "versions-file only referenced via env:"; else bad "versions-file interpolated elsewhere: $stray_vf"; fi

stray_sr=$(grep -nE 'inputs\.schema-ref' "$wf" | grep -vE '^[0-9]+: +(SCHEMA_REF|ref): ' || true)
if [ -z "$stray_sr" ]; then ok "schema-ref only referenced via env: and checkout ref:"; else bad "schema-ref interpolated elsewhere: $stray_sr"; fi

# workflow_call outputs wired to lane-results.
check "workflow_call outputs block" '^    outputs:$'
for out in lint-result charts-result compose-result manifests-result go-result role-grants-live-result ci-complete-result; do
	check "workflow_call output $out" "^      $out:"
	check "workflow_call output $out wired to lane-results" 'value: [$][{][{] jobs[.]lane-results[.]outputs[.]'"$out"' [}][}]'
done

# Replay the real validate schema-ref pin step.
awk '
	$0 == "  role-grants-live:" { injob = 1; next }
	injob && /^  [a-z-]+:$/ { injob = 0; instep = 0; inrun = 0 }
	injob && /^      - / { instep = ($0 == "      - name: validate schema-ref pin"); inrun = 0; next }
	instep && /^        run: \|$/ { inrun = 1; next }
	inrun && /^          / { sub(/^          /, ""); print; next }
	inrun && /^$/ { print ""; next }
	inrun { inrun = 0 }
' "$wf" >"$work/schema-ref.sh"

if [ -s "$work/schema-ref.sh" ]; then
	ok "role-grants-live carries validate schema-ref pin step"
	if SCHEMA_REF="495ec0002259b803b345587b56195fd5782e33f3" bash -e "$work/schema-ref.sh" >"$work/out" 2>&1; then
		ok "schema-ref guard accepts 40-hex commit SHA"
	else
		bad "schema-ref guard accepts 40-hex commit SHA"
		cat "$work/out"
	fi
	for badref in '' 'main' 'v1.0.0' '495ec00' '495EC0002259B803B345587B56195FD5782E33F3' '495ec0002259b803b345587b56195fd5782e33fz'; do
		if SCHEMA_REF="$badref" bash -e "$work/schema-ref.sh" >"$work/out" 2>&1; then
			bad "schema-ref guard rejects [$badref]"
		elif grep -Fq "::error::schema-ref" "$work/out"; then
			ok "schema-ref guard rejects [$badref] loudly"
		else
			bad "schema-ref guard rejects [$badref] without ::error::"
		fi
	done
else
	bad "role-grants-live carries validate schema-ref pin step"
fi

# Replay the real ci-complete aggregator against RED, GREEN-with-skips, and ALL-skipped payloads.
awk "/<<'EOF'/{flag=1; next} flag && /^ *EOF\$/{flag=0} flag" "$wf" | sed 's/^          //' >"$work/agg.py"
if [ -s "$work/agg.py" ]; then
	ok "ci-complete aggregator extracted"
	if NEEDS_JSON='{"lint":{"result":"success"},"charts":{"result":"failure"},"compose":{"result":"skipped"},"manifests":{"result":"skipped"},"go":{"result":"skipped"},"role-grants-live":{"result":"skipped"}}' python3 "$work/agg.py" >/dev/null 2>&1; then
		bad "ci-complete fails a red payload"
	else
		ok "ci-complete fails a red payload"
	fi
	if NEEDS_JSON='{"lint":{"result":"success"},"charts":{"result":"skipped"},"compose":{"result":"skipped"},"manifests":{"result":"skipped"},"go":{"result":"skipped"},"role-grants-live":{"result":"skipped"}}' python3 "$work/agg.py" >/dev/null 2>&1; then
		ok "ci-complete passes green-with-skips"
	else
		bad "ci-complete passes green-with-skips"
	fi
	if NEEDS_JSON='{"lint":{"result":"skipped"},"charts":{"result":"skipped"},"compose":{"result":"skipped"},"manifests":{"result":"skipped"},"go":{"result":"skipped"},"role-grants-live":{"result":"skipped"}}' python3 "$work/agg.py" >/dev/null 2>&1; then
		ok "ci-complete passes all-skipped (docs-only PR)"
	else
		bad "ci-complete passes all-skipped (docs-only PR)"
	fi
else
	bad "ci-complete aggregator extracted"
fi

# Replay the real lane-results publisher against a RED payload.
sed -n "/<<'LANE_RESULTS_EOF'/,/^ *LANE_RESULTS_EOF\$/p" "$wf" | sed '1d;$d' | sed 's/^          //' >"$work/pub.py"
if [ -s "$work/pub.py" ] && \
	NEEDS_JSON='{"lint":{"result":"success"},"charts":{"result":"failure"},"compose":{"result":"skipped"},"manifests":{"result":"success"},"go":{"result":"success"},"role-grants-live":{"result":"failure"},"ci-complete":{"result":"failure"}}' \
	GITHUB_OUTPUT="$work/out.env" \
	python3 "$work/pub.py" >/dev/null && \
	grep -Fxq "charts-result=failure" "$work/out.env" && \
	grep -Fxq "role-grants-live-result=failure" "$work/out.env" && \
	grep -Fxq "ci-complete-result=failure" "$work/out.env" && \
	grep -Fxq "compose-result=skipped" "$work/out.env" && \
	grep -Fxq "lint-result=success" "$work/out.env"; then
	ok "lane-results publisher exits 0 and emits per-lane results on failure"
else
	bad "lane-results publisher failed RED replay"
fi

echo "deploy shape proof: $pass PASS, $fail FAIL"
test "$fail" -eq 0
