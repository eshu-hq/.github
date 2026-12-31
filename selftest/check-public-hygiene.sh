#!/usr/bin/env bash
# Behavior, shape, and parity proof for scripts/public-hygiene.sh,
# .github/workflows/public-hygiene.yml, and the public-hygiene lanes wired
# into go-collector-ci.yml and go-multi-module-ci.yml.
# Run: bash selftest/check-public-hygiene.sh (from the repo root).
set -euo pipefail

script="scripts/public-hygiene.sh"
wf_standalone=".github/workflows/public-hygiene.yml"
wf_collector=".github/workflows/go-collector-ci.yml"
wf_multimod=".github/workflows/go-multi-module-ci.yml"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
pass=0
fail=0

ok() { echo "PASS: $1"; pass=$((pass + 1)); }
bad() { echo "FAIL: $1"; fail=$((fail + 1)); }

# 1. Extract embedded Python from script and all 3 workflows and verify exact parity.
sed -n "/<<'PUBLIC_HYGIENE_EOF'/,/^PUBLIC_HYGIENE_EOF\$/p" "$script" | sed '1d;$d' >"$work/script.py"
if [ -s "$work/script.py" ] && python3 -c "import ast; ast.parse(open('$work/script.py').read())"; then
	ok "script embedded Python extracts and parses cleanly"
else
	bad "script embedded Python failed to extract or parse"
fi

idx=0
for wf in "$wf_standalone" "$wf_collector" "$wf_multimod"; do
	idx=$((idx + 1))
	out_py="$work/wf_${idx}.py"
	sed -n "/<<'PUBLIC_HYGIENE_EOF'/,/^ *PUBLIC_HYGIENE_EOF\$/p" "$wf" | sed '1d;$d' | sed 's/^          //' >"$out_py"
	if [ -s "$out_py" ] && diff -u "$work/script.py" "$out_py" >"$work/parity_${idx}.diff"; then
		ok "embedded Python matches between $script and $wf"
	else
		bad "embedded Python drifted between $script and $wf"
		cat "$work/parity_${idx}.diff" || true
	fi
done

# 2. Standalone public-hygiene.yml shape checks (pins, permissions, timeout, env-only inputs).
if grep -Eq 'actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1' "$wf_standalone"; then
	ok "public-hygiene.yml pins actions/checkout by 40-hex SHA"
else
	bad "public-hygiene.yml missing 40-hex SHA checkout pin"
fi
if grep -Eq '^    timeout-minutes: 5$' "$wf_standalone"; then
	ok "public-hygiene.yml sets timeout-minutes: 5"
else
	bad "public-hygiene.yml missing timeout-minutes: 5"
fi
if grep -Eq '^  contents: read$' "$wf_standalone"; then
	ok "public-hygiene.yml declares contents: read"
else
	bad "public-hygiene.yml missing contents: read"
fi
stray_standalone=$(grep -nE 'inputs\.(working-directory|skip-paths)' "$wf_standalone" | grep -vE '^[0-9]+: +(PUBLIC_HYGIENE_ROOT|PUBLIC_HYGIENE_SKIP_PATHS): ' || true)
if [ -z "$stray_standalone" ]; then
	ok "public-hygiene.yml inputs reach shell only via env:"
else
	bad "public-hygiene.yml inputs interpolated outside env:: $stray_standalone"
fi

# 3. Wiring shape checks in go-collector-ci.yml and go-multi-module-ci.yml.
check_in_job() {
	local wf="$1" job="$2" pat="$3" desc="$4"
	if awk -v job="$job" -v pat="$pat" '
		$0 == "  " job ":" { injob = 1; next }
		injob && /^  [a-z-]+:$/ { injob = 0 }
		injob && ($0 ~ pat) { found = 1 }
		END { exit !found }' "$wf"; then
		ok "$desc"
	else
		bad "$desc"
	fi
}

check_bool_default_true() {
	local wf="$1" inp="$2" desc="$3"
	if awk -v n="$inp" '
		$0 == "      " n ":" { inin = 1; next }
		inin && /^      [a-z]/ { exit }
		inin && /default: / { d = $0; sub(/.*default: /, "", d) }
		inin && /type: / { t = $0; sub(/.*type: /, "", t) }
		END { exit !(d == "true" && t == "boolean") }' "$wf"; then
		ok "$desc"
	else
		bad "$desc"
	fi
}

for wf in "$wf_collector" "$wf_multimod"; do
	name="$(basename "$wf")"
	check_bool_default_true "$wf" "run-public-hygiene" "$name: run-public-hygiene defaults to boolean true"
	if grep -Eq '^      public-hygiene-skip-paths:' "$wf"; then
		ok "$name: public-hygiene-skip-paths input declared"
	else
		bad "$name: public-hygiene-skip-paths input missing"
	fi
	check_in_job "$wf" "public-hygiene" '^    if: inputs[.]run-public-hygiene$' "$name: public-hygiene gated directly on inputs.run-public-hygiene (runs on docs-only PRs)"
	check_in_job "$wf" "public-hygiene" '^    timeout-minutes: 5$' "$name: public-hygiene sets timeout-minutes: 5"
	check_in_job "$wf" "public-hygiene" '^      contents: read$' "$name: public-hygiene declares contents: read"
	check_in_job "$wf" "ci-complete" 'public-hygiene' "$name: ci-complete needs public-hygiene"
	stray=$(grep -nE 'inputs\.public-hygiene-skip-paths' "$wf" | grep -vE '^[0-9]+: +PUBLIC_HYGIENE_SKIP_PATHS: ' || true)
	if [ -z "$stray" ]; then
		ok "$name: public-hygiene inputs reach shell only via env:"
	else
		bad "$name: public-hygiene inputs interpolated outside env:: $stray"
	fi
done

# go-multi-module-ci public-hygiene must NOT depend on changes (docs-only PRs always run it).
if awk '
	$0 == "  public-hygiene:" { injob = 1; next }
	injob && /^  [a-z-]+:$/ { injob = 0 }
	injob && /^    needs:/ { found = 1 }
	END { exit found }' "$wf_multimod"; then
	ok "go-multi-module-ci.yml: public-hygiene does not depend on changes filter"
else
	bad "go-multi-module-ci.yml: public-hygiene unexpectedly depends on changes"
fi

# go-collector-ci exposes public-hygiene-result output wired to lane-results.
if grep -Eq '^      public-hygiene-result:' "$wf_collector" && grep -Eq 'jobs\.lane-results\.outputs\.public-hygiene-result' "$wf_collector"; then
	ok "go-collector-ci.yml: workflow_call exposes public-hygiene-result from lane-results"
else
	bad "go-collector-ci.yml: missing public-hygiene-result output wiring"
fi

# Helper to build a clean baseline repo with all 4 scanned scopes populated.
make_clean_repo() {
	local dir="$1"
	rm -rf "$dir"
	mkdir -p \
		"$dir/sub" \
		"$dir/docs/public/concepts" \
		"$dir/docs/dashboards" \
		"$dir/.github/workflows" \
		"$dir/docs/internal" \
		"$dir/releases" \
		"$dir/docs/public/releases" \
		"$dir/vendor/pkg" \
		"$dir/node_modules/pkg" \
		"$dir/testdata/fixtures"

	cat >"$dir/README.md" <<'EOF'
# Sample Repository

Plain English overview of the component.
Supports the IFA Conformance Platform and uses color: #333, background: #123456,
and HTML entities like &#123; plus short refs like #12 or hex #123abc.
EOF
	cat >"$dir/sub/README.md" <<'EOF'
# Subpackage

Clean nested README with SVG <rect fill="#1234" stroke="#333" />.
EOF
	cat >"$dir/docs/public/concepts/guide.md" <<'EOF'
# Public Guide

<span style="border: 1px solid #333; color: #1234">Styled badge</span>
EOF
	cat >"$dir/docs/dashboards/overview.json" <<'EOF'
{
  "title": "Service Overview",
  "color": "#333",
  "fixedColor": "#1234",
  "accent": "#123456"
}
EOF
	cat >"$dir/.github/workflows/ci.yml" <<'EOF'
name: ci
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - run: echo ok
EOF
	# Non-public path: banned tokens here must NOT trigger public-hygiene.
	cat >"$dir/docs/internal/plan.md" <<'EOF'
Internal planning: B-12, Wave 2, #1234, arbiter ruling, T0 census.
EOF
	# Exempt history / vendor / testdata paths: banned tokens here must NOT fail.
	printf 'Released B-12, Wave 2, #1234, Epic B, Odù\n' >"$dir/CHANGELOG.md"
	printf 'Historical #1234 and Wave 3\n' >"$dir/docs/public/CHANGELOG-v1.md"
	printf 'Release notes for B-12 and #12345\n' >"$dir/releases/v1.0.md"
	printf 'Nested release notes for PR-A1 and #1234\n' >"$dir/docs/public/releases/v1.0.md"
	printf 'Release README with Wave 2 and #1234\n' >"$dir/releases/README.md"
	printf 'Release notes with C-3 and #1234\n' >"$dir/docs/public/RELEASE_NOTES_v1.md"
	printf 'Release notes with R-7 and #1234\n' >"$dir/docs/public/v1-release-notes.md"
	printf 'Vendored README with #1234 and Wave 1\n' >"$dir/vendor/pkg/README.md"
	printf 'Node README with #1234 and Epic B\n' >"$dir/node_modules/pkg/README.md"
	printf 'Testdata README with #1234 and B-12\n' >"$dir/testdata/fixtures/README.md"
	# Binary file under docs/public/ must be skipped cleanly.
	printf '\x89PNG\r\n\x1a\n\x00\x00\x00B-12 #1234 Wave 2\x00' >"$dir/docs/public/logo.png"
}

expect_red() {
	local desc="$1" rel_path="$2" content="$3" want_rule="$4"
	local dir="$work/case"
	make_clean_repo "$dir"
	mkdir -p "$dir/$(dirname "$rel_path")"
	printf '%s\n' "$content" >"$dir/$rel_path"

	local rc=0
	bash "$script" --root "$dir" >"$work/out" 2>&1 || rc=$?
	if [ "$rc" -eq 1 ] && grep -Fq "[$want_rule]" "$work/out"; then
		ok "RED (script): $desc [$want_rule]"
	else
		bad "RED (script): $desc (want exit=1 and [$want_rule], got exit=$rc)"
		cat "$work/out"
	fi

	rc=0
	PUBLIC_HYGIENE_ROOT="$dir" python3 "$work/wf_1.py" >"$work/out" 2>&1 || rc=$?
	if [ "$rc" -eq 1 ] && grep -Fq "[$want_rule]" "$work/out"; then
		ok "RED (workflow): $desc [$want_rule]"
	else
		bad "RED (workflow): $desc (want exit=1 and [$want_rule], got exit=$rc)"
		cat "$work/out"
	fi
}

# 4. Baseline clean repo with exemptions + CSS/SVG/JSON hex colors -> GREEN.
clean_dir="$work/clean"
make_clean_repo "$clean_dir"
if bash "$script" --root "$clean_dir" >"$work/out" 2>&1; then
	ok "GREEN (script): clean repo with exemptions and CSS/SVG hex colors passes"
else
	bad "GREEN (script): clean repo should pass"
	cat "$work/out"
fi
if PUBLIC_HYGIENE_ROOT="$clean_dir" python3 "$work/wf_1.py" >"$work/out" 2>&1; then
	ok "GREEN (workflow): clean repo with exemptions and CSS/SVG hex colors passes"
else
	bad "GREEN (workflow): clean repo should pass"
	cat "$work/out"
fi

# 5. Seeded RED proofs covering every banned pattern.
expect_red "sprint code B-12" "README.md" "Shipped in B-12." "sprint-code"
expect_red "sprint code C-3" "README.md" "Tracked under C-3." "sprint-code"
expect_red "sprint code PR-A1" "docs/public/concepts/guide.md" "Landed in PR-A1." "sprint-code"
expect_red "sprint code R-7" "docs/public/concepts/guide.md" "Ref R-7." "sprint-code"
expect_red "sprint code Epic B" "README.md" "Part of Epic B." "sprint-code"
expect_red "Ifa phase Ifa P1" "README.md" "Milestone Ifa P1 complete." "ifa-phase"
expect_red "Ifa phase accented Ifá P2" "docs/public/concepts/guide.md" "See Ifá P2 notes." "ifa-phase"
expect_red "Odu jargon accented Odù" "README.md" "Mapped to Odù gate." "gate-term"
expect_red "Odu jargon ASCII Odu" "sub/README.md" "Mapped to Odu gate." "gate-term"
expect_red "raw issue #123" "README.md" "Fixed in #123." "raw-issue-ref"
expect_red "raw issue #1234" "docs/public/concepts/guide.md" "See #1234 for context." "raw-issue-ref"
expect_red "raw issue #12345" "docs/dashboards/overview.json" '{"description": "Panel for #12345"}' "raw-issue-ref"
expect_red "repo-qualified eshu#1234" ".github/workflows/ci.yml" "# tracked in eshu#1234" "raw-issue-ref"
expect_red "CSS color alongside raw issue ref" "README.md" "Use color: #333; see #1234." "raw-issue-ref"
expect_red "AI jargon Wave 2" "README.md" "Completed in Wave 2." "wave-jargon"
expect_red "AI jargon arbiter ruling" "docs/public/concepts/guide.md" "Per arbiter ruling on scope." "arbiter-jargon"
expect_red "AI jargon review round 3" "sub/README.md" "Updated after review round 3." "review-round-jargon"
expect_red "AI jargon T0 census" "docs/public/concepts/guide.md" "Counted in T0 census." "census-jargon"
expect_red "AI jargon No-Regression Evidence:" "README.md" "No-Regression Evidence: unit tests" "no-regression-trailer"

# 6. Verify GITHUB_ACTIONS=true emits ::error annotation.
gha_dir="$work/gha"
make_clean_repo "$gha_dir"
printf 'Broken ref B-12\n' >>"$gha_dir/README.md"
rc=0
GITHUB_ACTIONS=true bash "$script" --root "$gha_dir" >"$work/out" 2>&1 || rc=$?
if [ "$rc" -eq 1 ] && grep -Fq "::error file=README.md,line=" "$work/out"; then
	ok "GHA annotation emitted on violation"
else
	bad "GHA annotation missing on violation (exit=$rc)"
	cat "$work/out"
fi

# 7. Verify --skip-paths / PUBLIC_HYGIENE_SKIP_PATHS works.
if bash "$script" --root "$gha_dir" --skip-paths "README.md" >"$work/out" 2>&1; then
	ok "GREEN: --skip-paths skips configured path"
else
	bad "GREEN: --skip-paths should skip README.md"
	cat "$work/out"
fi

# 8. Invalid root returns exit 2.
rc=0
bash "$script" --root "$work/does-not-exist" >"$work/out" 2>&1 || rc=$?
if [ "$rc" -eq 2 ]; then
	ok "EXIT 2: missing root directory returns exit 2"
else
	bad "EXIT 2: missing root directory returned exit $rc"
	cat "$work/out"
fi

# 9. Dogfood: this repository (.github) passes with zero skip paths!
if bash "$script" --root "." >"$work/out" 2>&1; then
	ok "GREEN: eshu-hq/.github itself passes public-hygiene cleanly"
else
	bad "GREEN: eshu-hq/.github failed public-hygiene"
	cat "$work/out"
fi

echo "public-hygiene proof: $pass PASS, $fail FAIL"
test "$fail" -eq 0
