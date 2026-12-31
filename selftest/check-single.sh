#!/bin/sh
# Shape proof for go-collector-ci v3: every v2/v3 contract point asserted by
# grep and embedded-script replay, so a regression turns this script (and the
# selftest lane) red.
# Run: bash selftest/check-single.sh (from the repo root).
set -eu
wf=".github/workflows/go-collector-ci.yml"
pass=0
fail=0
check() { # $1 = description, $2... = grep -E pattern (must match)
	desc="$1"; shift
	if grep -Eq "$@" "$wf"; then
		echo "PASS: $desc"
		pass=$((pass + 1))
	else
		echo "FAIL: $desc"
		fail=$((fail + 1))
	fi
}
check_absent() { # $1 = description, $2... = grep -E pattern (must NOT match)
	desc="$1"; shift
	if grep -Eq "$@" "$wf"; then
		echo "FAIL: $desc"
		fail=$((fail + 1))
	else
		echo "PASS: $desc"
		pass=$((pass + 1))
	fi
}
check_in_job() { # $1 = description, $2 = job name, $3 = ERE (must match inside that job block)
	desc="$1"; job="$2"; pat="$3"
	if awk -v job="$job" -v pat="$pat" '
		$0 == "  " job ":" {injob = 1; next}
		injob && /^  [a-z-]+:$/ {injob = 0}
		injob && ($0 ~ pat) {found = 1}
		END {exit !found}' "$wf"; then
		echo "PASS: $desc"
		pass=$((pass + 1))
	else
		echo "FAIL: $desc"
		fail=$((fail + 1))
	fi
}

# v2 path-gating inputs.
check "run-govulncheck input" "^      run-govulncheck:"
check "run-gosec input" "^      run-gosec:"
check "run-actionlint input" "^      run-actionlint:"
check "run-boundary input" "^      run-boundary:"
check "boundary-command input" "^      boundary-command:"
check "run-conformance input" "^      run-conformance:"
check "conformance-command input" "^      conformance-command:"
check "run-public-hygiene input" "^      run-public-hygiene:"
check "public-hygiene-skip-paths input" "^      public-hygiene-skip-paths:"
check "image-tag input" "^      image-tag:"
check "image-context input" "^      image-context:"
check "image-command input" "^      image-command:"
check "gosec-fail-on-findings input" "^      gosec-fail-on-findings:"
check "upload-sarif input" "^      upload-sarif:"
check "go-version-file input" "^      go-version-file:"
check_absent "go-version input removed" "^      go-version:"
check "golangci-lint-version input" "^      golangci-lint-version:"
check "govulncheck-version input" "^      govulncheck-version:"
check "gosec-version input" "^      gosec-version:"
check "actionlint-version input" "^      actionlint-version:"
check "actionlint-sha256 input" "^      actionlint-sha256:"

# No floating installs.
check_absent "no @latest installs" "@latest"

# govulncheck: pinned install, package scan.
check "govulncheck pinned install" 'go install golang.org/x/vuln/cmd/govulncheck@\$\{\{ inputs.govulncheck-version \}\}'
check "govulncheck package scan" 'govulncheck -scan package \./\.\.\.'

# gosec: pinned install, never blocking, artifact upload, opt-in fork-safe SARIF upload.
check "gosec pinned install" 'go install github.com/securego/gosec/v2/cmd/gosec@\$\{\{ inputs.gosec-version \}\}'
check "gosec never blocks the lane" '\|\| true'
check "gosec artifact upload" 'name: gosec-'
check_in_job "gosec opt-in codeql SARIF upload pinned by SHA" "gosec" 'github/codeql-action/upload-sarif@85fbd84f16fa50e45d9220231f4d97196476e3bf'
check_in_job "gosec SARIF upload gated on upload-sarif and non-PR" "gosec" "if: inputs[.]upload-sarif && github[.]event_name != 'pull_request'"
check_absent "no static security-events permission in workflow (preserves read-only callers)" '^[[:space:]]+security-events:'
check_absent "no top-level permissions block (gosec inherits caller permissions)" '^permissions:'

# upload-sarif defaults to boolean false.
if awk '
	$0 == "      upload-sarif:" { inin = 1; next }
	inin && /^      [a-z]/ { exit }
	inin && /default: / { d = $0; sub(/.*default: /, "", d) }
	inin && /type: / { t = $0; sub(/.*type: /, "", t) }
	END { exit !(d == "false" && t == "boolean") }' "$wf"; then
	echo "PASS: upload-sarif is a boolean input defaulting to false"
	pass=$((pass + 1))
else
	echo "FAIL: upload-sarif is a boolean input defaulting to false"
	fail=$((fail + 1))
fi

# upload SARIF runs after finding count to summary and before fail on findings.
sarif_order=$(awk '
	$0 == "  gosec:" { injob = 1; next }
	injob && /^  [a-z-]+:$/ { injob = 0 }
	injob && /^      - / {
		n++
		if (index($0, "name: finding count to summary")) c = n
		if (index($0, "name: upload SARIF to Security tab")) u = n
		if (index($0, "name: fail on findings")) f = n
	}
	END { print (c > 0 && u > c && f > u) ? "ok" : "bad" }' "$wf")
if [ "$sarif_order" = "ok" ]; then
	echo "PASS: gosec upload SARIF runs after count check and before fail-on-findings"
	pass=$((pass + 1))
else
	echo "FAIL: gosec upload SARIF step order is wrong ($sarif_order)"
	fail=$((fail + 1))
fi

# Every non-gosec job pins least-privilege permissions.
for job in lint test race shell image boundary conformance govulncheck actionlint docs-check public-hygiene; do
	check_in_job "$job job declares contents: read" "$job" '^      contents: read$'
done
for job in ci-complete lane-results; do
	check_in_job "$job job declares empty permissions" "$job" '^    permissions: [{][}]$'
done

# boundary, conformance, public-hygiene, and actionlint lanes exist and gate.
check "boundary job" '^  boundary:'
check "conformance job" '^  conformance:'
check "public-hygiene job" '^  public-hygiene:'
check "actionlint job" '^  actionlint:'
check "actionlint sha256 gate" 'sha256sum -c'

# Lane skip conditions, anchored per job: deleting a gate must fail.
check_in_job "lint gated on run-lint" "lint" 'if: inputs\.run-lint'
check_in_job "test gated on run-test" "test" 'if: inputs\.run-test'
check_in_job "race gated on run-race" "race" 'if: inputs\.run-race'
check_in_job "shell gated on run-shell" "shell" 'if: inputs\.run-shell'
check_in_job "image gated on run-image" "image" 'if: inputs\.run-image'
check_in_job "boundary gated on hook" "boundary" "if: inputs\.run-boundary && inputs\.boundary-command != ''"
check_in_job "conformance gated on hook" "conformance" "if: inputs\.run-conformance && inputs\.conformance-command != ''"
check_in_job "govulncheck gated on run-govulncheck" "govulncheck" 'if: inputs\.run-govulncheck'
check_in_job "gosec gated on run-gosec" "gosec" 'if: inputs\.run-gosec'
check_in_job "actionlint gated on run-actionlint" "actionlint" 'if: inputs\.run-actionlint'
check_in_job "public-hygiene gated on run-public-hygiene" "public-hygiene" '^    if: inputs\.run-public-hygiene$'

# image hooks.
check "image tag plumbing" 'inputs.image-tag'
check "image context plumbing" 'inputs.image-context'
check "image command hook" 'inputs.image-command'

# Timeout parity, anchored per job: a per-lane regression must fail.
check_in_job "lint timeout 15" "lint" 'timeout-minutes: 15'
check_in_job "image timeout 15" "image" 'timeout-minutes: 15'
check_in_job "conformance timeout 10" "conformance" 'timeout-minutes: 10'
check_in_job "gosec timeout 30" "gosec" 'timeout-minutes: 30'
check_in_job "public-hygiene timeout 5" "public-hygiene" 'timeout-minutes: 5'

# v7 action pins throughout; old pins gone.
check "checkout v7 pin" 'actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1'
check "setup-go v7 pin" 'actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5'
check "upload-artifact v7 pin" 'actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9'
check "shellcheck 2.0.0 pin" 'action-shellcheck@00cae500b08a931fb5698e11e79bfbd38e612a38'
check_absent "old checkout pin gone" 'actions/checkout@11d5960a326750d5838078e36cf38b85af677262'
check_absent "old setup-go pin gone" 'actions/setup-go@40f1582b2485089dde7abd97c1529aa768e1baff'
check_absent "old upload-artifact pin gone" 'actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02'
check_absent "old shellcheck pin gone" 'action-shellcheck@00b27aa7cb85167568cb48a3838b75f4265f2bca'

# ci-complete covers the new lanes.
check "ci-complete needs boundary, conformance, docs-check, public-hygiene" 'boundary, conformance, govulncheck, gosec, actionlint, docs-check, public-hygiene'

# v3 caller-observable per-lane outputs via always-succeeding lane-results job.
check "workflow_call outputs block" '^    outputs:$'
for out in lint-result test-result race-result shell-result image-result boundary-result conformance-result govulncheck-result gosec-result actionlint-result docs-check-result public-hygiene-result ci-complete-result; do
	check "workflow_call output $out" "^      $out:"
	check "workflow_call output $out wired to lane-results" 'value: [$][{][{] jobs[.]lane-results[.]outputs[.]'"$out"' [}][}]'
done
check "lane-results job exists" '^  lane-results:$'
check_in_job "lane-results always runs" "lane-results" '^    if: always[(][)]$'
check_in_job "lane-results needs all lanes and ci-complete" "lane-results" 'boundary, conformance, govulncheck, gosec, actionlint, ci-complete'
check_in_job "lane-results needs docs-check and public-hygiene" "lane-results" 'docs-check, public-hygiene,'

# Replay the real lane-results Python publisher against a RED payload where
# govulncheck, gosec, and ci-complete failed and shell was skipped.
lr_work="$(mktemp -d)"
trap 'rm -rf "$lr_work"' EXIT
sed -n "/<<'LANE_RESULTS_EOF'/,/^ *LANE_RESULTS_EOF\$/p" "$wf" | sed '1d;$d' | sed 's/^          //' > "$lr_work/pub.py"
if [ -s "$lr_work/pub.py" ] && \
	NEEDS_JSON='{"lint":{"result":"success"},"test":{"result":"success"},"race":{"result":"success"},"shell":{"result":"skipped"},"image":{"result":"skipped"},"boundary":{"result":"success"},"conformance":{"result":"success"},"govulncheck":{"result":"failure"},"gosec":{"result":"failure"},"actionlint":{"result":"success"},"docs-check":{"result":"success"},"public-hygiene":{"result":"success"},"ci-complete":{"result":"failure"}}' \
	GITHUB_OUTPUT="$lr_work/out.env" \
	python3 "$lr_work/pub.py" >/dev/null && \
	grep -Fxq "conformance-result=success" "$lr_work/out.env" && \
	grep -Fxq "public-hygiene-result=success" "$lr_work/out.env" && \
	grep -Fxq "docs-check-result=success" "$lr_work/out.env" && \
	grep -Fxq "govulncheck-result=failure" "$lr_work/out.env" && \
	grep -Fxq "gosec-result=failure" "$lr_work/out.env" && \
	grep -Fxq "ci-complete-result=failure" "$lr_work/out.env" && \
	grep -Fxq "shell-result=skipped" "$lr_work/out.env" && \
	grep -Fxq "lint-result=success" "$lr_work/out.env"; then
	echo "PASS: lane-results publisher exits 0 and emits per-lane results on failure"
	pass=$((pass + 1))
else
	echo "FAIL: lane-results publisher failed RED replay"
	fail=$((fail + 1))
fi

# Opt-in Postgres bootstrap: additive inputs, all defaulting to empty.
check "postgres-image input" "^      postgres-image:"
check "postgres-user input" "^      postgres-user:"
check "postgres-password input" "^      postgres-password:"
check "postgres-db input" "^      postgres-db:"
check "postgres-extra-databases input" "^      postgres-extra-databases:"
# Per-lane go test timeouts: additive string inputs (behavior: check-timeouts.sh).
check "test-timeout input" "^      test-timeout:"
check "race-test-timeout input" "^      race-test-timeout:"

check_in_job "test bootstrap gated on postgres-image" "test" "if: inputs[.]postgres-image != ''"
check_in_job "race bootstrap gated on postgres-image" "race" "if: inputs[.]postgres-image != ''"
check_in_job "test bootstrap passes image via env" "test" 'PG_IMAGE: [$][{][{] inputs[.]postgres-image [}][}]'
check_in_job "race bootstrap passes image via env" "race" 'PG_IMAGE: [$][{][{] inputs[.]postgres-image [}][}]'
# Inputs reach the shell only through env: (no interpolation into script text).
stray=$(grep -E 'inputs\.postgres-' "$wf" | grep -Ev "^ +(PG_[A-Z_]+|POSTGRES_PASSWORD): |if: inputs\.postgres-image != ''" || true)
if [ -z "$stray" ]; then
	echo "PASS: postgres inputs only referenced via env: and if:"
	pass=$((pass + 1))
else
	echo "FAIL: postgres input interpolated elsewhere:"
	echo "$stray"
	fail=$((fail + 1))
fi

# cgo-cflags input: additive string input, empty default = toolchain default.
check "cgo-cflags input" "^      cgo-cflags:"
check_in_job "lint vet receives cgo-cflags" "lint" 'CGO_CFLAGS: [$][{][{] inputs[.]cgo-cflags [}][}]'
check_in_job "test build receives cgo-cflags" "test" 'CGO_CFLAGS: [$][{][{] inputs[.]cgo-cflags [}][}]'
check_in_job "race receives cgo-cflags" "race" 'CGO_CFLAGS: [$][{][{] inputs[.]cgo-cflags [}][}]'
check_in_job "govulncheck receives cgo-cflags" "govulncheck" 'CGO_CFLAGS: [$][{][{] inputs[.]cgo-cflags [}][}]'
check_in_job "gosec receives cgo-cflags" "gosec" 'CGO_CFLAGS: [$][{][{] inputs[.]cgo-cflags [}][}]'
check_in_job "boundary receives cgo-cflags" "boundary" 'CGO_CFLAGS: [$][{][{] inputs[.]cgo-cflags [}][}]'
check_in_job "conformance receives cgo-cflags" "conformance" 'CGO_CFLAGS: [$][{][{] inputs[.]cgo-cflags [}][}]'
# Inputs reach the shell only through env: (no interpolation into script text).
stray=$(grep -E 'inputs\.cgo-cflags' "$wf" | grep -Ev "CGO_CFLAGS: " || true)
if [ -z "$stray" ]; then
	echo "PASS: cgo-cflags input only referenced via env:"
	pass=$((pass + 1))
else
	echo "FAIL: cgo-cflags input interpolated elsewhere:"
	echo "$stray"
	fail=$((fail + 1))
fi

echo "single shape proof: $pass PASS, $fail FAIL"
test "$fail" -eq 0
