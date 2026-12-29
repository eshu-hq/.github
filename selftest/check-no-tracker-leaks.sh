#!/usr/bin/env bash
# Behavior and parity proof for scripts/check-no-tracker-leaks.sh and
# .github/workflows/check-no-tracker-leaks.yml.
# Run: bash selftest/check-no-tracker-leaks.sh (from the repo root).
set -euo pipefail

script="scripts/check-no-tracker-leaks.sh"
wf=".github/workflows/check-no-tracker-leaks.yml"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
pass=0
fail=0

ok() { echo "PASS: $1"; pass=$((pass + 1)); }
bad() { echo "FAIL: $1"; fail=$((fail + 1)); }

# 1. Extract embedded Python from both script and reusable workflow and verify parity.
sed -n "/<<'TRACKER_LEAKS_EOF'/,/^TRACKER_LEAKS_EOF\$/p" "$script" | sed '1d;$d' >"$work/script.py"
sed -n "/<<'TRACKER_LEAKS_EOF'/,/^ *TRACKER_LEAKS_EOF\$/p" "$wf" | sed '1d;$d' | sed 's/^          //' >"$work/wf.py"

if [ -s "$work/script.py" ] && [ -s "$work/wf.py" ] && diff -u "$work/script.py" "$work/wf.py" >"$work/parity.diff"; then
	ok "embedded Python scanner matches between script and reusable workflow"
else
	bad "embedded Python scanner drifted between script and reusable workflow"
	cat "$work/parity.diff" || true
fi

# 2. Workflow shape checks (pins, permissions, timeout, env-only input passing).
if grep -Eq 'actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1' "$wf"; then
	ok "workflow pins actions/checkout by 40-hex SHA"
else
	bad "workflow missing 40-hex SHA checkout pin"
fi
if grep -Eq '^    timeout-minutes: 5$' "$wf"; then
	ok "workflow sets timeout-minutes"
else
	bad "workflow missing timeout-minutes"
fi
if grep -Eq '^  contents: read$' "$wf"; then
	ok "workflow declares contents: read"
else
	bad "workflow missing contents: read"
fi
stray_inputs=$(grep -nE 'inputs\.(base-ref|head-ref|allow-paths-regex)' "$wf" | grep -vE '^[0-9]+: +(INPUT_BASE_REF|INPUT_HEAD_REF|ALLOW_PATHS_REGEX): ' || true)
if [ -z "$stray_inputs" ]; then
	ok "string inputs reach shell only via env:"
else
	bad "string inputs interpolated outside env:: $stray_inputs"
fi

# Helper: generate a minimal single-file unified diff adding one line.
make_diff() {
	local path="$1"
	local added="$2"
	cat <<DIFF
diff --git a/$path b/$path
index 0000000..1111111 100644
--- a/$path
+++ b/$path
@@ -0,0 +1,1 @@
+$added
DIFF
}

expect_red() {
	local desc="$1"
	local path="$2"
	local line="$3"
	local rc=0
	make_diff "$path" "$line" | bash "$script" --stdin >"$work/out" 2>&1 || rc=$?
	if [ "$rc" -eq 1 ]; then
		ok "RED (script): $desc"
	else
		bad "RED (script): $desc (exit=$rc)"
		cat "$work/out"
	fi
	rc=0
	make_diff "$path" "$line" | python3 "$work/wf.py" >"$work/out" 2>&1 || rc=$?
	if [ "$rc" -eq 1 ]; then
		ok "RED (workflow): $desc"
	else
		bad "RED (workflow): $desc (exit=$rc)"
		cat "$work/out"
	fi
}

expect_green() {
	local desc="$1"
	local path="$2"
	local line="$3"
	local rc=0
	make_diff "$path" "$line" | bash "$script" --stdin >"$work/out" 2>&1 || rc=$?
	if [ "$rc" -eq 0 ]; then
		ok "GREEN (script): $desc"
	else
		bad "GREEN (script): $desc (exit=$rc)"
		cat "$work/out"
	fi
	rc=0
	make_diff "$path" "$line" | python3 "$work/wf.py" >"$work/out" 2>&1 || rc=$?
	if [ "$rc" -eq 0 ]; then
		ok "GREEN (workflow): $desc"
	else
		bad "GREEN (workflow): $desc (exit=$rc)"
		cat "$work/out"
	fi
}

# 3. RED cases — Markdown.
expect_red "short #NNNN ref in Markdown" "docs/guide.md" "See #13290 for details."
expect_red "two-digit #NN ref in Markdown" "README.md" "Tracked in #42."
expect_red "issue #N ref in Markdown" "docs/guide.md" "Fixed by issue #7."
expect_red "PR #N ref in Markdown" "docs/guide.md" "Landed in PR #19."
expect_red "eshu-hq/repo#N ref in Markdown" "profile/README.md" "See eshu-hq/eshu#13290."
expect_red "GitHub issues URL in Markdown" "README.md" "https://github.com/eshu-hq/eshu/issues/13290"
expect_red "GitHub pull URL in Markdown" "README.md" "https://github.com/eshu-hq/eshu/pull/42"
expect_red "Wave N ref in Markdown" "docs/plan.md" "Completed in Wave 3."
expect_red "Epic #N ref in Markdown" "docs/plan.md" "Part of Epic #101."
expect_red "Epic N ref in Markdown" "docs/plan.md" "Part of Epic 101."
expect_red "arbiter ACCEPT in Markdown" "docs/notes.md" "Status: arbiter ACCEPT."
expect_red "arbiter ruling in Markdown" "docs/notes.md" "Per arbiter ruling on caching."
expect_red "arbiter verdict in Markdown" "docs/notes.md" "See arbiter verdict."
expect_red "ruling aN in Markdown" "docs/notes.md" "Under ruling a12."
expect_red "codex review in Markdown" "docs/notes.md" "Passed codex review."
expect_red "No-Regression Evidence trailer in Markdown" "docs/notes.md" "No-Regression Evidence: none"
expect_red "No-Observability-Change trailer in non-allowlisted Markdown" "docs/notes.md" "No-Observability-Change: doc only"
expect_red "No-Observability-Change trailer in non-ledger observability doc" "docs/internal/observability/runbook.md" "no-observability-change: doc only"
expect_red "tracker leak still rejected in telemetry-coverage ledger" "docs/internal/observability/telemetry-coverage.md" "No-Observability-Change: doc only (see #1234)"
expect_red "org-repo ref still rejected in telemetry-coverage ledger" "docs/internal/observability/telemetry-coverage-v2.md" "See eshu-hq/eshu#13290."

# 4. RED cases — Go doc comments & inline comments.
expect_red "Go doc comment with org-repo ref" "pkg/foo.go" "// See eshu-hq/eshu#1234 for context."
expect_red "Go inline comment with PR ref" "pkg/foo.go" "x := 1 // PR #88"
expect_red "Go block comment line with arbiter verdict" "pkg/foo.go" " * arbiter verdict: keep"
expect_red "Go standalone comment with //nolint and tracker ref" "pkg/foo.go" "// See eshu-hq/eshu#1234 //nolint:errcheck"
expect_red "Go standalone //nolint comment with tracker ref" "pkg/foo.go" "//nolint:errcheck // #1234"
expect_red "Go inline comment with tracker ref before //nolint" "pkg/foo.go" "x := f() // See eshu-hq/eshu#1234 //nolint:errcheck"
expect_red "Go inline //nolint comment with #N leak" "pkg/foo.go" "x := f() //nolint:errcheck // #1234"
expect_red "Go inline //nolint comment with org-repo leak" "pkg/foo.go" "x := f() //nolint:errcheck See eshu-hq/eshu#1234"
expect_red "Go inline //nolint comment with Wave leak" "pkg/foo.go" "x := f() //nolint:errcheck // Wave 3"
expect_red "Go string containing //nolint before leaked comment" "pkg/foo.go" 'x := "foo //nolint:errcheck" // #1234'
expect_red "Markdown color hex with separate tracker ref still red" "docs/guide.md" "Use color: #000000; see #1234."

# 5. GREEN cases — allowlisted paths.
expect_green "CHANGELOG.md allowed" "CHANGELOG.md" "- Fixed crash (eshu-hq/eshu#13290, PR #42)"
expect_green "CHANGELOG-v1.md allowed" "docs/CHANGELOG-v1.md" "- Wave 2 release (#99)"
expect_green "releases/ allowed" "releases/v1.0.md" "Epic #10 shipped in PR #55"
expect_green "decisions/ allowed" "decisions/0001-cache.md" "arbiter ruling a4 accepted"
expect_green "adr/ allowed" "docs/adr/0001-init.md" "See issue #12"
expect_green "ADR filename allowed" "docs/architecture/ADR-0009-eks.md" "codex review noted #45"
expect_green "*_test.go allowed" "pkg/foo_test.go" "// Regression test for eshu-hq/eshu#1234"
expect_green "testdata/ allowed" "pkg/testdata/sample.md" "No-Regression Evidence: fixture"
expect_green "telemetry-coverage.md allows no-observability-change marker" "docs/internal/observability/telemetry-coverage.md" "no-observability-change: documentation-only update"
expect_green "telemetry-coverage-*.md allows No-Observability-Change marker" "docs/internal/observability/telemetry-coverage-ledger.md" "No-Observability-Change: schema comment only"

# 6. GREEN cases — Go non-comment code, //nolint, non-target files, URLs.
expect_green "Go bare //nolint directive allowed" "pkg/foo.go" "x := f() //nolint:errcheck"
expect_green "Go //nolint directive with non-tracker reason allowed" "pkg/foo.go" "x := f() //nolint:errcheck // intentional ignore"
expect_green "Go non-comment hex color allowed" "pkg/foo.go" 'const color = "#123456"'
expect_green "Markdown brand color hex allowed" "docs/guide.md" "Use brand color #123456 for headers."
expect_green "Markdown CSS property hex color allowed" "docs/guide.md" "color: #333; background: #000000;"
expect_green "Markdown backticked solid hex color allowed" "docs/guide.md" "Default ink is \`#111111\`."
expect_green "Go URL in string literal allowed" "pkg/foo.go" 'const u = "https://github.com/eshu-hq/eshu/issues/99"'
expect_green "Markdown HTML entity allowed" "docs/guide.md" "Use &#123; for brace."
expect_green "Markdown generic /issues link (no trailing slash) allowed" "SUPPORT.md" "Open https://github.com/eshu-hq/eshu/issues"
expect_green "Non-Markdown non-Go file ignored" "config/app.yaml" "note: #1234 Wave 2"
expect_green "Deleted/context lines ignored" "README.md" "clean line"

# Deleted line with leak must pass.
del_diff=$'diff --git a/README.md b/README.md\n--- a/README.md\n+++ b/README.md\n@@ -1,1 +0,0 @@\n-See eshu-hq/eshu#13290 and PR #42'
if printf '%s\n' "$del_diff" | bash "$script" --stdin >"$work/out" 2>&1; then
	ok "GREEN (script): deleted lines ignored"
else
	bad "GREEN (script): deleted lines ignored"
	cat "$work/out"
fi

# ALLOW_PATHS_REGEX extra allowlist.
if make_diff "internal/archive/notes.md" "See #1234" | ALLOW_PATHS_REGEX='^internal/archive/' bash "$script" --stdin >"$work/out" 2>&1; then
	ok "GREEN (script): ALLOW_PATHS_REGEX skips matching path"
else
	bad "GREEN (script): ALLOW_PATHS_REGEX skips matching path"
	cat "$work/out"
fi
rc=0
make_diff "docs/guide.md" "clean" | ALLOW_PATHS_REGEX='([' bash "$script" --stdin >"$work/out" 2>&1 || rc=$?
if [ "$rc" -eq 2 ]; then
	ok "EXIT 2 (script): invalid ALLOW_PATHS_REGEX returns exit 2"
else
	bad "EXIT 2 (script): invalid ALLOW_PATHS_REGEX returns exit 2 (exit=$rc)"
	cat "$work/out"
fi
rc=0
make_diff "docs/guide.md" "clean" | ALLOW_PATHS_REGEX='([' python3 "$work/wf.py" >"$work/out" 2>&1 || rc=$?
if [ "$rc" -eq 2 ]; then
	ok "EXIT 2 (workflow): invalid ALLOW_PATHS_REGEX returns exit 2"
else
	bad "EXIT 2 (workflow): invalid ALLOW_PATHS_REGEX returns exit 2 (exit=$rc)"
	cat "$work/out"
fi

# 7. Real git repo test (verifies --base / --head and --staged end-to-end).
repo="$work/repo"
mkdir -p "$repo"
(
	cd "$repo"
	git init -q
	git config user.email "test@example.com"
	git config user.name "Test"
	printf 'initial\n' >README.md
	git add README.md
	git commit -q -m "init"
	git branch -M main
	git checkout -q -b feature
	printf 'clean change\n' >>README.md
	git add README.md
	git commit -q -m "clean"
)
if (cd "$repo" && bash "$OLDPWD/$script" --base main --head HEAD >"$work/out" 2>&1); then
	ok "git diff mode passes clean branch"
else
	bad "git diff mode passes clean branch"
	cat "$work/out"
fi
(
	cd "$repo"
	printf 'leaked PR #999\n' >>README.md
	git add README.md
)
rc=0
(cd "$repo" && bash "$OLDPWD/$script" --staged >"$work/out" 2>&1) || rc=$?
if [ "$rc" -eq 1 ]; then
	ok "git --staged mode catches newly added leak"
else
	bad "git --staged mode catches newly added leak (exit=$rc)"
	cat "$work/out"
fi
# Reset staged leak, commit a multi-line file, then rename+append leak.
(
	cd "$repo"
	git reset -q HEAD README.md
	git checkout -q -- README.md
	seq 1 20 | sed 's/^/line /' >docs_old.md
	git add docs_old.md
	git commit -q -m "add docs_old"
	git mv docs_old.md docs_new.md
	printf 'See eshu-hq/eshu#13290\n' >>docs_new.md
	git add docs_new.md
)
rc=0
(cd "$repo" && bash "$OLDPWD/$script" --staged >"$work/out" 2>&1) || rc=$?
if [ "$rc" -eq 1 ]; then
	ok "git --staged mode catches leak in renamed+modified file"
else
	bad "git --staged mode catches leak in renamed+modified file (exit=$rc)"
	cat "$work/out"
fi
# Also verify workflow fails closed when no base ref can be resolved.
if grep -q 'echo "error: no base ref available; pass base-ref input" >&2' "$wf" && ! grep -q 'no base ref available; skipping' "$wf" && grep -q 'diff -M --unified=0 --no-color --diff-filter=ACMR' "$wf"; then
	ok "workflow fails closed on missing base ref and scans renames"
else
	bad "workflow missing fail-closed base-ref or rename filter"
fi

echo "tracker-leaks proof: $pass PASS, $fail FAIL"
test "$fail" -eq 0
