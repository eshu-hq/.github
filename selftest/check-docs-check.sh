#!/usr/bin/env bash
# Behavior, shape, and parity proof for scripts/docs-check.sh,
# .github/workflows/docs-check.yml, and the docs-check lanes wired into
# go-collector-ci.yml, go-multi-module-ci.yml, and deploy-ci.yml.
# Run: bash selftest/check-docs-check.sh (from the repo root).
set -euo pipefail

script="scripts/docs-check.sh"
wf_standalone=".github/workflows/docs-check.yml"
wf_collector=".github/workflows/go-collector-ci.yml"
wf_multimod=".github/workflows/go-multi-module-ci.yml"
wf_deploy=".github/workflows/deploy-ci.yml"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
pass=0
fail=0

ok() { echo "PASS: $1"; pass=$((pass + 1)); }
bad() { echo "FAIL: $1"; fail=$((fail + 1)); }

# 1. Extract embedded Python from script and all 4 workflows and verify exact parity.
sed -n "/<<'DOCS_CHECK_EOF'/,/^DOCS_CHECK_EOF\$/p" "$script" | sed '1d;$d' >"$work/script.py"
if [ -s "$work/script.py" ] && python3 -c "import ast; ast.parse(open('$work/script.py').read())"; then
	ok "script embedded Python extracts and parses cleanly"
else
	bad "script embedded Python failed to extract or parse"
fi

idx=0
for wf in "$wf_standalone" "$wf_collector" "$wf_multimod" "$wf_deploy"; do
	idx=$((idx + 1))
	out_py="$work/wf_${idx}.py"
	sed -n "/<<'DOCS_CHECK_EOF'/,/^ *DOCS_CHECK_EOF\$/p" "$wf" | sed '1d;$d' | sed 's/^          //' >"$out_py"
	if [ -s "$out_py" ] && diff -u "$work/script.py" "$out_py" >"$work/parity_${idx}.diff"; then
		ok "embedded Python matches between $script and $wf"
	else
		bad "embedded Python drifted between $script and $wf"
		cat "$work/parity_${idx}.diff" || true
	fi
done

# 2. Standalone docs-check.yml shape checks (pins, permissions, timeout, env-only inputs).
if grep -Eq 'actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1' "$wf_standalone"; then
	ok "docs-check.yml pins actions/checkout by 40-hex SHA"
else
	bad "docs-check.yml missing 40-hex SHA checkout pin"
fi
if grep -Eq '^    timeout-minutes: 5$' "$wf_standalone"; then
	ok "docs-check.yml sets timeout-minutes: 5"
else
	bad "docs-check.yml missing timeout-minutes: 5"
fi
if grep -Eq '^  contents: read$' "$wf_standalone"; then
	ok "docs-check.yml declares contents: read"
else
	bad "docs-check.yml missing contents: read"
fi
stray_standalone=$(grep -nE 'inputs\.(working-directory|require-readme|require-agents-md|require-shared-deps-section|require-telemetry-doc|require-doc-go|check-links|check-manifest|skip-paths)' "$wf_standalone" | grep -vE '^[0-9]+: +(DOCS_CHECK_ROOT|REQUIRE_README|REQUIRE_AGENTS_MD|REQUIRE_SHARED_DEPS_SECTION|REQUIRE_TELEMETRY_DOC|REQUIRE_DOC_GO|CHECK_LINKS|CHECK_MANIFEST|DOCS_CHECK_SKIP_PATHS): ' || true)
if [ -z "$stray_standalone" ]; then
	ok "docs-check.yml inputs reach shell only via env:"
else
	bad "docs-check.yml inputs interpolated outside env:: $stray_standalone"
fi

# 3. Wiring shape checks in go-collector-ci.yml, go-multi-module-ci.yml, and deploy-ci.yml.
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

check_bool_default_false() {
	local wf="$1" inp="$2" desc="$3"
	if awk -v n="$inp" '
		$0 == "      " n ":" { inin = 1; next }
		inin && /^      [a-z]/ { exit }
		inin && /default: / { d = $0; sub(/.*default: /, "", d) }
		inin && /type: / { t = $0; sub(/.*type: /, "", t) }
		END { exit !(d == "false" && t == "boolean") }' "$wf"; then
		ok "$desc"
	else
		bad "$desc"
	fi
}

check_bool_default_false "$wf_standalone" "require-shared-deps-section" "docs-check.yml: require-shared-deps-section defaults to boolean false"
check_in_job "$wf_standalone" "docs-check" '^ +REQUIRE_SHARED_DEPS_SECTION: [$][{][{] inputs[.]require-shared-deps-section [}][}]$' "docs-check.yml: wires REQUIRE_SHARED_DEPS_SECTION env"

for wf in "$wf_collector" "$wf_multimod" "$wf_deploy"; do
	name="$(basename "$wf")"
	check_bool_default_true "$wf" "run-docs-check" "$name: run-docs-check defaults to boolean true"
	check_bool_default_true "$wf" "require-readme" "$name: require-readme defaults to boolean true"
	check_bool_default_true "$wf" "require-agents-md" "$name: require-agents-md defaults to boolean true"
	check_bool_default_false "$wf" "require-shared-deps-section" "$name: require-shared-deps-section defaults to boolean false"
	check_bool_default_true "$wf" "require-telemetry-doc" "$name: require-telemetry-doc defaults to boolean true"
	check_bool_default_true "$wf" "require-doc-go" "$name: require-doc-go defaults to boolean true"
	check_in_job "$wf" "docs-check" '^ +REQUIRE_SHARED_DEPS_SECTION: [$][{][{] inputs[.]require-shared-deps-section [}][}]$' "$name: wires REQUIRE_SHARED_DEPS_SECTION env"
	if grep -Eq '^      docs-check-skip-paths:' "$wf"; then
		ok "$name: docs-check-skip-paths input declared"
	else
		bad "$name: docs-check-skip-paths input missing"
	fi
	check_in_job "$wf" "docs-check" '^    if: inputs[.]run-docs-check$' "$name: docs-check gated directly on inputs.run-docs-check (runs on docs-only PRs)"
	check_in_job "$wf" "docs-check" '^    timeout-minutes: 5$' "$name: docs-check sets timeout-minutes: 5"
	check_in_job "$wf" "docs-check" '^      contents: read$' "$name: docs-check declares contents: read"
	check_in_job "$wf" "ci-complete" 'docs-check' "$name: ci-complete needs docs-check"
	stray=$(grep -nE 'inputs\.(require-readme|require-agents-md|require-shared-deps-section|require-telemetry-doc|require-doc-go|docs-check-skip-paths)' "$wf" | grep -vE '^[0-9]+: +(REQUIRE_README|REQUIRE_AGENTS_MD|REQUIRE_SHARED_DEPS_SECTION|REQUIRE_TELEMETRY_DOC|REQUIRE_DOC_GO|DOCS_CHECK_SKIP_PATHS): ' || true)
	if [ -z "$stray" ]; then
		ok "$name: docs-check inputs reach shell only via env:"
	else
		bad "$name: docs-check inputs interpolated outside env:: $stray"
	fi
done

# go-multi-module-ci docs-check must NOT depend on changes (so docs-only PRs always run it).
if awk '
	$0 == "  docs-check:" { injob = 1; next }
	injob && /^  [a-z-]+:$/ { injob = 0 }
	injob && /^    needs:/ { found = 1 }
	END { exit found }' "$wf_multimod"; then
	ok "go-multi-module-ci.yml: docs-check does not depend on changes filter"
else
	bad "go-multi-module-ci.yml: docs-check unexpectedly depends on changes"
fi

# go-collector-ci and deploy-ci expose docs-check-result output wired to lane-results.
for wf in "$wf_collector" "$wf_deploy"; do
	name="$(basename "$wf")"
	if grep -Eq '^      docs-check-result:' "$wf" && grep -Eq 'jobs\.lane-results\.outputs\.docs-check-result' "$wf"; then
		ok "$name: workflow_call exposes docs-check-result from lane-results"
	else
		bad "$name: missing docs-check-result output wiring"
	fi
done

# Helper to create a valid baseline repository fixture in a temp dir.
make_valid_repo() {
	local dir="$1"
	rm -rf "$dir"
	mkdir -p "$dir/docs/reference" "$dir/docs/guides" "$dir/pkg/alpha" "$dir/pkg/testonly" "$dir/testdata/broken"
	cat >"$dir/README.md" <<'EOF'
# Sample Repo

See [Telemetry reference](docs/reference/telemetry.md#metrics) and [Guide](./docs/guides/setup.md?ref=1).
Ignore external links like [GitHub](https://example.com/missing.md), [Mail](mailto:ops@example.com),
and [Same-file anchor](#operator-signals).

Inline code `[ignored](does-not-exist.md)` and ``[also ignored](nope.md)`` must not fail.

```markdown
[fenced link](nonexistent/file.md)
```

~~~text
[tilde fenced link](also-missing.md)
~~~

## Operator signals

Metrics are documented in [telemetry](docs/reference/telemetry.md).
EOF
	cat >"$dir/AGENTS.md" <<'EOF'
# Agents

Read [README](README.md).
EOF
	cat >"$dir/docs/reference/telemetry.md" <<'EOF'
# Telemetry

## Metrics

Prefix: `eshu_dp_sample_collector_`.

See [Setup](../guides/setup.md) and [root README](/README.md).
EOF
	cat >"$dir/docs/guides/setup.md" <<'EOF'
# Setup

[ref-link]: ../reference/telemetry.md

See [Telemetry][ref-link].
EOF
	cat >"$dir/pkg/alpha/doc.go" <<'EOF'
// Package alpha provides sample behavior.
package alpha
EOF
	cat >"$dir/pkg/alpha/alpha.go" <<'EOF'
package alpha

func Value() int { return 1 }
EOF
	cat >"$dir/pkg/testonly/only_test.go" <<'EOF'
package testonly
EOF
	# testdata/ intentionally has broken link and Go file without doc.go; must be skipped.
	printf '[broken](missing.md)\n' >"$dir/testdata/broken/fixture.md"
	printf 'package broken\n' >"$dir/testdata/broken/fixture.go"
}

run_expect() {
	local want_rc="$1" desc="$2" dir="$3"
	shift 3
	local rc=0
	bash "$script" --root "$dir" "$@" >"$work/out" 2>&1 || rc=$?
	if [ "$rc" -eq "$want_rc" ]; then
		ok "$desc (exit=$rc)"
	else
		bad "$desc (want exit=$want_rc, got exit=$rc)"
		cat "$work/out"
	fi
}

# 4. Valid repo fixture -> PASS (both script and workflow embedded Python).
repo="$work/valid"
make_valid_repo "$repo"
run_expect 0 "GREEN: valid full repo passes" "$repo"
if DOCS_CHECK_ROOT="$repo" python3 "$work/wf_1.py" >"$work/out" 2>&1; then
	ok "GREEN (workflow Python): valid full repo passes"
else
	bad "GREEN (workflow Python): valid full repo passes"
	cat "$work/out"
fi

# Valid docs-only PR fixture (no Go files at all, only docs + valid relative links) -> PASS.
docs_only="$work/docs-only"
mkdir -p "$docs_only/docs/reference"
printf '# Docs Repo\n\nSee [Telemetry](docs/reference/telemetry.md).\n' >"$docs_only/README.md"
printf '# Agents\n' >"$docs_only/AGENTS.md"
printf '# Telemetry\n' >"$docs_only/docs/reference/telemetry.md"
run_expect 0 "GREEN: valid docs-only repo fixture passes" "$docs_only"

# 5. Broken relative Markdown links -> FAIL.
broken_link="$work/broken-link"
make_valid_repo "$broken_link"
printf '\nSee [Missing](docs/does-not-exist.md#section).\n' >>"$broken_link/README.md"
run_expect 1 "RED: broken relative Markdown link fails" "$broken_link"
if grep -Fq '[broken-link]' "$work/out"; then
	ok "RED: broken link diagnostic carries [broken-link] tag"
else
	bad "RED: broken link diagnostic missing [broken-link] tag"
	cat "$work/out"
fi

# Broken link escaping repo root -> FAIL.
escape_link="$work/escape-link"
make_valid_repo "$escape_link"
printf '\nSee [Escape](../../../etc/hosts).\n' >>"$escape_link/docs/guides/setup.md"
run_expect 1 "RED: relative link escaping repo root fails" "$escape_link"

# Broken reference-style link -> FAIL.
ref_link="$work/ref-link"
make_valid_repo "$ref_link"
printf '\n[badref]: ./no-such-file.md\n' >>"$ref_link/docs/guides/setup.md"
run_expect 1 "RED: broken reference-style link fails" "$ref_link"

# Broken wrapped multi-line link -> FAIL.
wrapped_link="$work/wrapped-link"
make_valid_repo "$wrapped_link"
printf '\nSee [wrapped\nlink text](docs/no-such-guide.md).\n' >>"$wrapped_link/README.md"
run_expect 1 "RED: broken wrapped multi-line link fails" "$wrapped_link"

# 6. Missing doc.go in a non-test Go package -> FAIL.
no_doc_go="$work/no-doc-go"
make_valid_repo "$no_doc_go"
mkdir -p "$no_doc_go/internal/worker"
printf 'package worker\n' >"$no_doc_go/internal/worker/worker.go"
run_expect 1 "RED: missing doc.go in non-test Go package fails" "$no_doc_go"
if grep -Fq '[doc-go]' "$work/out"; then
	ok "RED: missing doc.go diagnostic carries [doc-go] tag"
else
	bad "RED: missing doc.go diagnostic missing [doc-go] tag"
	cat "$work/out"
fi

# Opt-out via --no-doc-go and via DOCS_CHECK_SKIP_PATHS -> PASS.
run_expect 0 "GREEN: --no-doc-go opts out of doc.go check" "$no_doc_go" --no-doc-go
run_expect 0 "GREEN: --skip-paths skips internal/worker for doc.go" "$no_doc_go" --skip-paths "internal/worker"

# 7. Missing required docs -> FAIL, and opt-out env/CLI flags -> PASS.
no_tel="$work/no-telemetry"
make_valid_repo "$no_tel"
rm -f "$no_tel/docs/reference/telemetry.md"
# Also remove links to telemetry.md so only required-doc is under test.
printf '# Sample\n\n## Operator signals\n' >"$no_tel/README.md"
printf '# Setup\n' >"$no_tel/docs/guides/setup.md"
run_expect 1 "RED: missing docs/reference/telemetry.md fails when required" "$no_tel"
if REQUIRE_TELEMETRY_DOC=false bash "$script" --root "$no_tel" >"$work/out" 2>&1; then
	ok "GREEN: REQUIRE_TELEMETRY_DOC=false opts out cleanly"
else
	bad "GREEN: REQUIRE_TELEMETRY_DOC=false should pass"
	cat "$work/out"
fi

no_agents="$work/no-agents"
make_valid_repo "$no_agents"
rm -f "$no_agents/AGENTS.md"
run_expect 1 "RED: missing AGENTS.md fails when required" "$no_agents"
if REQUIRE_AGENTS_MD=false bash "$script" --root "$no_agents" >"$work/out" 2>&1; then
	ok "GREEN: REQUIRE_AGENTS_MD=false opts out cleanly"
else
	bad "GREEN: REQUIRE_AGENTS_MD=false should pass"
	cat "$work/out"
fi

no_readme="$work/no-readme"
make_valid_repo "$no_readme"
rm -f "$no_readme/README.md"
printf '# Agents\n' >"$no_readme/AGENTS.md"
printf '# Telemetry\n' >"$no_readme/docs/reference/telemetry.md"
run_expect 1 "RED: missing README.md fails when required" "$no_readme"
if REQUIRE_README=false bash "$script" --root "$no_readme" >"$work/out" 2>&1; then
	ok "GREEN: REQUIRE_README=false opts out cleanly"
else
	bad "GREEN: REQUIRE_README=false should pass"
	cat "$work/out"
fi

# Invalid boolean returns exit 2.
rc=0
REQUIRE_TELEMETRY_DOC=maybe bash "$script" --root "$repo" >"$work/out" 2>&1 || rc=$?
if [ "$rc" -eq 2 ]; then
	ok "EXIT 2: invalid boolean env returns exit 2"
else
	bad "EXIT 2: invalid boolean env returned exit $rc"
	cat "$work/out"
fi

# 8. manifest.yaml consistency checks.
# 8a. Valid manifest.yaml with valid metricsPrefix + resolving section pointer -> PASS.
man_ok="$work/manifest-ok"
make_valid_repo "$man_ok"
cat >"$man_ok/manifest.yaml" <<'EOF'
apiVersion: eshu.dev/v1alpha1
kind: ComponentPackage
metadata:
  id: dev.eshu.collector.sample
  version: 0.1.0
spec:
  componentType: collector
  telemetry:
    # Declared only: see the
    # README section "Operator signals" and docs/reference/telemetry.md#metrics.
    metricsPrefix: eshu_dp_sample_collector_
EOF
run_expect 0 "GREEN: valid manifest.yaml passes" "$man_ok"

# 8b. manifest.yaml missing telemetry.metricsPrefix -> FAIL.
man_missing="$work/manifest-missing-prefix"
make_valid_repo "$man_missing"
cat >"$man_missing/manifest.yaml" <<'EOF'
apiVersion: eshu.dev/v1alpha1
kind: ComponentPackage
metadata:
  id: dev.eshu.collector.sample
spec:
  componentType: collector
EOF
run_expect 1 "RED: manifest.yaml missing telemetry.metricsPrefix fails" "$man_missing"
if grep -Fq '[manifest-telemetry]' "$work/out"; then
	ok "RED: missing metricsPrefix carries [manifest-telemetry] tag"
else
	bad "RED: missing metricsPrefix missing [manifest-telemetry] tag"
	cat "$work/out"
fi

# 8c. manifest.yaml malformed metricsPrefix (uppercase / kebab / missing trailing _) -> FAIL.
for bad_prefix in 'Eshu_Dp_' 'eshu-dp-bad_' 'eshu_dp_no_trailing' 'eshu__double_' '123_bad_'; do
	man_bad="$work/manifest-bad-prefix"
	make_valid_repo "$man_bad"
	cat >"$man_bad/manifest.yaml" <<EOF
apiVersion: eshu.dev/v1alpha1
kind: ComponentPackage
spec:
  telemetry:
    metricsPrefix: ${bad_prefix}
EOF
	run_expect 1 "RED: malformed metricsPrefix [$bad_prefix] fails" "$man_bad"
done

# 8d. manifest.yaml pointing to nonexistent "Operator signals" section (loki bug) -> FAIL.
man_bad_sec="$work/manifest-bad-section"
make_valid_repo "$man_bad_sec"
printf '# Loki Collector\n\nNo signals heading here.\n' >"$man_bad_sec/README.md"
cat >"$man_bad_sec/manifest.yaml" <<'EOF'
apiVersion: eshu.dev/v1alpha1
kind: ComponentPackage
spec:
  telemetry:
    # Declared only: the collector emits no metric under this prefix. See the
    # README section "Operator signals".
    metricsPrefix: eshu_dp_loki_collector_
EOF
run_expect 1 "RED: manifest.yaml pointing to nonexistent README section 'Operator signals' fails" "$man_bad_sec"
if grep -Fq '[manifest-doc-section]' "$work/out"; then
	ok "RED: missing section pointer carries [manifest-doc-section] tag"
else
	bad "RED: missing section pointer missing [manifest-doc-section] tag"
	cat "$work/out"
fi

# 8e. manifest.yaml pointing to nonexistent doc file -> FAIL.
man_bad_doc="$work/manifest-bad-doc"
make_valid_repo "$man_bad_doc"
cat >"$man_bad_doc/manifest.yaml" <<'EOF'
apiVersion: eshu.dev/v1alpha1
kind: ComponentPackage
spec:
  telemetry:
    # See docs/reference/missing.md#metrics
    metricsPrefix: eshu_dp_sample_collector_
EOF
run_expect 1 "RED: manifest.yaml pointing to nonexistent doc file fails" "$man_bad_doc"
if grep -Fq '[manifest-doc]' "$work/out"; then
	ok "RED: nonexistent doc pointer carries [manifest-doc] tag"
else
	bad "RED: nonexistent doc pointer missing [manifest-doc] tag"
	cat "$work/out"
fi

# 8f. Dot-prefixed skip-paths (e.g. .claude) and GFM footnotes / prose labels -> PASS.
dot_skip="$work/dot-skip-and-footnotes"
make_valid_repo "$dot_skip"
mkdir -p "$dot_skip/.claude/rules"
printf '# Broken internal rule\n\nSee [missing](does-not-exist.md).\n' >"$dot_skip/.claude/rules/broken.md"
cat >>"$dot_skip/README.md" <<'EOF'

Footnote reference[^1] and prose below.

[^1]: Footnote explanation with spaces that is not a relative link.
[NOTE]: Not a link reference definition either.
EOF
run_expect 0 "GREEN: dot-prefixed --skip-paths (.claude) and GFM footnotes pass" "$dot_skip" \
	--skip-paths ".claude"

# 8g. Symlink escaping repository root -> FAIL (pins realpath containment branch).
sym_esc="$work/symlink-escape"
make_valid_repo "$sym_esc"
outside_target="$work/outside-secret.md"
printf '# Outside\n' >"$outside_target"
ln -s "$outside_target" "$sym_esc/docs/escape-target.md"
printf '\nSee [escaped](docs/escape-target.md).\n' >>"$sym_esc/README.md"
run_expect 1 "RED: relative link to symlink escaping repo root fails" "$sym_esc"
if grep -Fq '[broken-link]' "$work/out"; then
	ok "RED: symlink escape carries [broken-link] tag"
else
	bad "RED: symlink escape missing [broken-link] tag"
	cat "$work/out"
fi

# 8h. Opt-in --require-shared-deps-section: default-off passes; RED on missing
# section, empty heading-only section, HTML-commented heading/body, unanchored
# token, sibling section reference, fenced-code heading, or missing AGENTS.md;
# GREEN for separate Shared Dependencies (eshu-sdk) and Anti-Duplication (eshu-parser)
# fixtures plus REQUIRE_SHARED_DEPS_SECTION=true env var.
sd_missing="$work/shared-deps-missing"
make_valid_repo "$sd_missing"
run_expect 0 "GREEN: missing Shared Dependencies section passes by default (opt-in)" "$sd_missing"
run_expect 1 "RED: missing Shared Dependencies section fails with --require-shared-deps-section" \
	"$sd_missing" --require-shared-deps-section
if grep -Fq '[agents-shared-deps]' "$work/out"; then
	ok "RED: missing Shared Dependencies section carries [agents-shared-deps] tag"
else
	bad "RED: missing Shared Dependencies section missing [agents-shared-deps] tag"
	cat "$work/out"
fi

sd_heading_only="$work/shared-deps-heading-only"
make_valid_repo "$sd_heading_only"
cat >>"$sd_heading_only/AGENTS.md" <<'EOF'

## Shared Dependencies & Anti-Duplication (eshu-sdk & eshu-parser)
EOF
run_expect 1 "RED: heading-only Shared Dependencies section without body fails" \
	"$sd_heading_only" --require-shared-deps-section

sd_commented="$work/shared-deps-commented"
make_valid_repo "$sd_commented"
cat >>"$sd_commented/AGENTS.md" <<'EOF'

<!--
## Shared Dependencies (eshu-sdk)

Use eshu-sdk.
-->
EOF
run_expect 1 "RED: HTML-commented Shared Dependencies section fails" \
	"$sd_commented" --require-shared-deps-section

sd_commented_body="$work/shared-deps-commented-body"
make_valid_repo "$sd_commented_body"
cat >>"$sd_commented_body/AGENTS.md" <<'EOF'

## Shared Dependencies

<!-- eshu-sdk -->
EOF
run_expect 1 "RED: Shared Dependencies section with only HTML-commented ref fails" \
	"$sd_commented_body" --require-shared-deps-section

sd_unanchored="$work/shared-deps-unanchored"
make_valid_repo "$sd_unanchored"
cat >>"$sd_unanchored/AGENTS.md" <<'EOF'

## Shared Dependencies

Use fake-eshu-sdk-clone instead.
EOF
run_expect 1 "RED: unanchored substring fake-eshu-sdk-clone fails" \
	"$sd_unanchored" --require-shared-deps-section

sd_sibling="$work/shared-deps-sibling"
make_valid_repo "$sd_sibling"
cat >>"$sd_sibling/AGENTS.md" <<'EOF'

## Shared Dependencies

Do not duplicate shared helpers locally.

## Other Section

This repo uses eshu-sdk elsewhere.
EOF
run_expect 1 "RED: eshu-sdk only in a later sibling section fails" \
	"$sd_sibling" --require-shared-deps-section

sd_fenced="$work/shared-deps-fenced"
make_valid_repo "$sd_fenced"
cat >>"$sd_fenced/AGENTS.md" <<'EOF'

```markdown
## Shared Dependencies

Use eshu-sdk.
```
EOF
run_expect 1 "RED: Shared Dependencies heading inside fenced code block fails" \
	"$sd_fenced" --require-shared-deps-section

sd_no_agents="$work/shared-deps-no-agents"
make_valid_repo "$sd_no_agents"
rm -f "$sd_no_agents/AGENTS.md"
run_expect 1 "RED: missing AGENTS.md fails --require-shared-deps-section even with --no-agents-md" \
	"$sd_no_agents" --no-agents-md --require-shared-deps-section
if grep -Fq '[agents-shared-deps]' "$work/out"; then
	ok "RED: missing AGENTS.md carries [agents-shared-deps] tag"
else
	bad "RED: missing AGENTS.md missing [agents-shared-deps] tag"
	cat "$work/out"
fi

sd_valid_sdk="$work/shared-deps-valid-sdk"
make_valid_repo "$sd_valid_sdk"
cat >>"$sd_valid_sdk/AGENTS.md" <<'EOF'

## Shared Dependencies

Consume `github.com/eshu-hq/eshu-sdk/collector` as needed.
EOF
run_expect 0 "GREEN: Shared Dependencies section referencing eshu-sdk passes" \
	"$sd_valid_sdk" --require-shared-deps-section

sd_valid_parser="$work/shared-deps-valid-parser"
make_valid_repo "$sd_valid_parser"
cat >>"$sd_valid_parser/AGENTS.md" <<'EOF'

## Anti-Duplication

Consume `github.com/eshu-hq/eshu-parser` behind CGO as needed.
EOF
run_expect 0 "GREEN: Anti-Duplication section referencing eshu-parser passes" \
	"$sd_valid_parser" --require-shared-deps-section

if REQUIRE_SHARED_DEPS_SECTION=true bash "$script" "$sd_missing" >"$work/out" 2>&1; then
	bad "RED: REQUIRE_SHARED_DEPS_SECTION=true env var unexpectedly passed"
else
	ok "RED: REQUIRE_SHARED_DEPS_SECTION=true env var fails on missing section"
fi
if REQUIRE_SHARED_DEPS_SECTION=true bash "$script" "$sd_valid_sdk" >"$work/out" 2>&1; then
	ok "GREEN: REQUIRE_SHARED_DEPS_SECTION=true env var passes on valid section"
else
	bad "GREEN: REQUIRE_SHARED_DEPS_SECTION=true env var failed"
	cat "$work/out"
fi

# Literal inline `<!--` before a fenced block must not corrupt fence tracking.
sd_inline_comment_bypass="$work/shared-deps-inline-comment-bypass"
make_valid_repo "$sd_inline_comment_bypass"
cat >>"$sd_inline_comment_bypass/AGENTS.md" <<'EOF'

Do not leave `<!--` markers in docs.

```markdown
-->
## Shared Dependencies

Use eshu-sdk.
```
EOF
run_expect 1 "RED: inline backtick <!-- before fenced example cannot bypass gate" \
	"$sd_inline_comment_bypass" --require-shared-deps-section

sd_inline_comment_valid="$work/shared-deps-inline-comment-valid"
make_valid_repo "$sd_inline_comment_valid"
cat >>"$sd_inline_comment_valid/AGENTS.md" <<'EOF'

Do not leave `<!--` markers in docs.

```markdown
example -->
```

## Shared Dependencies

Use `github.com/eshu-hq/eshu-sdk/collector`.
EOF
run_expect 0 "GREEN: inline backtick <!-- before fenced block does not hide real section" \
	"$sd_inline_comment_valid" --require-shared-deps-section

# Fenced unclosed HTML comment before a real Shared Dependencies section + trailing comment -> GREEN.
sd_fenced_unclosed_comment="$work/shared-deps-fenced-unclosed-comment"
make_valid_repo "$sd_fenced_unclosed_comment"
cat >>"$sd_fenced_unclosed_comment/AGENTS.md" <<'EOF'

## Shared Dependencies

```html
<!-- example unclosed comment inside fence
```

Use `github.com/eshu-hq/eshu-sdk/collector`.

<!-- closed later -->
EOF
run_expect 0 "GREEN: fenced unclosed HTML comment does not swallow later eshu-sdk reference" \
	"$sd_fenced_unclosed_comment" --require-shared-deps-section

# Setext headings: sibling setext heading closes section; valid setext heading passes.
sd_setext_leak="$work/shared-deps-setext-leak"
make_valid_repo "$sd_setext_leak"
cat >>"$sd_setext_leak/AGENTS.md" <<'EOF'

## Shared Dependencies

No module named here.

Other Section
-------------

Uses eshu-sdk in another section.
EOF
run_expect 1 "RED: Setext H2 closes Shared Dependencies section before later eshu-sdk mention" \
	"$sd_setext_leak" --require-shared-deps-section

sd_setext_valid="$work/shared-deps-setext-valid"
make_valid_repo "$sd_setext_valid"
cat >>"$sd_setext_valid/AGENTS.md" <<'EOF'

Shared Dependencies & Anti-Duplication
--------------------------------------

Consume `github.com/eshu-hq/eshu-sdk/otel` as needed.
EOF
run_expect 0 "GREEN: valid Setext H2 Shared Dependencies section passes" \
	"$sd_setext_valid" --require-shared-deps-section

# Child subheading alone (no prose body) must fail.
sd_child_heading_only="$work/shared-deps-child-heading-only"
make_valid_repo "$sd_child_heading_only"
cat >>"$sd_child_heading_only/AGENTS.md" <<'EOF'

## Shared Dependencies

### eshu-sdk
EOF
run_expect 1 "RED: child subheading containing eshu-sdk without body prose fails" \
	"$sd_child_heading_only" --require-shared-deps-section

# Earlier unrelated Anti-Duplication heading does not block a valid later Shared Dependencies section.
sd_second_section="$work/shared-deps-second-section"
make_valid_repo "$sd_second_section"
cat >>"$sd_second_section/AGENTS.md" <<'EOF'

## Test Anti-Duplication

Share table helpers in tests.

## Shared Dependencies

Consume `github.com/eshu-hq/eshu-sdk/collector` as needed.
EOF
run_expect 0 "GREEN: earlier unrelated Anti-Duplication heading does not shadow valid Shared Dependencies section" \
	"$sd_second_section" --require-shared-deps-section

# 9. Dogfood: this repository (.github) passes with org-repo opt-outs.
run_expect 0 "GREEN: eshu-hq/.github itself passes link and README checks" "." \
	--no-agents-md --no-telemetry-doc --no-doc-go

echo "docs-check proof: $pass PASS, $fail FAIL"
test "$fail" -eq 0
