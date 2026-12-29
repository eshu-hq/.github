#!/usr/bin/env bash
# Check newly added lines in Markdown files and Go doc comments for internal
# tracker references and review-process shorthand.
#
# Allowed marker policy:
#   - History and test paths skip all rules: CHANGELOG*.md, releases/,
#     decisions/, adrs?/, adr[-_]*.md, *_test.go, testdata/.
#   - Telemetry coverage ledgers (docs/internal/observability/telemetry-coverage*.md)
#     are allowlisted specifically for the `no-observability-change:` marker
#     (non-runtime / doc-only rationale entries). Other tracker/process leaks
#     remain disallowed in those files, and `no-observability-change:` remains
#     disallowed in all other Markdown files and Go doc comments.
#
# Usage:
#   scripts/check-no-tracker-leaks.sh [--base REF] [--head REF]
#   scripts/check-no-tracker-leaks.sh --range REVSPEC
#   scripts/check-no-tracker-leaks.sh --staged
#   scripts/check-no-tracker-leaks.sh --stdin
#
# Environment:
#   BASE_REF           Default base ref when --base is omitted.
#   HEAD_REF           Default head ref when --head is omitted (default: HEAD).
#   ALLOW_PATHS_REGEX  Optional extra Python regex of repo-relative paths to skip.
#
# Exit codes:
#   0  No leaks found on newly added lines.
#   1  One or more leaks found.
#   2  Usage or git error.
set -euo pipefail

mode="diff"
base_ref="${BASE_REF:-}"
head_ref="${HEAD_REF:-HEAD}"
rev_range=""

usage() {
	sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
	case "$1" in
	--base)
		[ "$#" -ge 2 ] || { echo "error: --base requires a value" >&2; exit 2; }
		base_ref="$2"
		shift 2
		;;
	--head)
		[ "$#" -ge 2 ] || { echo "error: --head requires a value" >&2; exit 2; }
		head_ref="$2"
		shift 2
		;;
	--range)
		[ "$#" -ge 2 ] || { echo "error: --range requires a value" >&2; exit 2; }
		mode="range"
		rev_range="$2"
		shift 2
		;;
	--staged)
		mode="staged"
		shift
		;;
	--stdin)
		mode="stdin"
		shift
		;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		echo "error: unknown argument: $1" >&2
		usage >&2
		exit 2
		;;
	esac
done

run_scan() {
	local scanner
	scanner="$(mktemp)"
	trap 'rm -f "${scanner:-}"' RETURN
	cat >"$scanner" <<'TRACKER_LEAKS_EOF'
import os
import re
import sys

ALLOWED_PATH_PATTERNS = (
    re.compile(r"(^|/)CHANGELOG[^/]*\.md$", re.IGNORECASE),
    re.compile(r"(^|/)releases/"),
    re.compile(r"(^|/)decisions/"),
    re.compile(r"(^|/)adrs?/", re.IGNORECASE),
    re.compile(r"(^|/)adr[-_][^/]*\.md$", re.IGNORECASE),
    re.compile(r"(^|/)\d+[-_]adr[-_][^/]*\.md$", re.IGNORECASE),
    re.compile(r"_test\.go$"),
    re.compile(r"(^|/)testdata/"),
)

extra_allow = os.environ.get("ALLOW_PATHS_REGEX", "")
try:
    EXTRA_ALLOW_RE = re.compile(extra_allow) if extra_allow else None
except re.error as exc:
    print(f"error: invalid ALLOW_PATHS_REGEX: {exc}", file=sys.stderr)
    sys.exit(2)

MARKDOWN_EXT_RE = re.compile(r"\.(?:md|mdx|markdown)$", re.IGNORECASE)
HUNK_RE = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@")

LEAK_RULES = (
    ("org-repo-ref", re.compile(r"\beshu-hq/[A-Za-z0-9._-]+#\d+\b")),
    ("github-tracker-url", re.compile(r"github\.com/eshu-hq/[A-Za-z0-9._-]+/(?:issues|pull)/", re.IGNORECASE)),
    ("issue-ref", re.compile(r"\bissue\s+#\d+\b", re.IGNORECASE)),
    ("pr-ref", re.compile(r"\bpr\s+#\d+\b", re.IGNORECASE)),
    ("wave-ref", re.compile(r"\bwave\s+\d+\b", re.IGNORECASE)),
    ("epic-ref", re.compile(r"\bepic\s+#?\d+\b", re.IGNORECASE)),
    ("arbiter-ref", re.compile(r"\barbiter\s+(?:accept|ruling|verdict)\b", re.IGNORECASE)),
    ("ruling-ref", re.compile(r"\bruling\s+a\d+\b", re.IGNORECASE)),
    ("codex-review", re.compile(r"\bcodex\s+review\b", re.IGNORECASE)),
    ("no-regression-trailer", re.compile(r"no-regression\s+evidence:", re.IGNORECASE)),
    ("no-observability-trailer", re.compile(r"no-observability-change:", re.IGNORECASE)),
    ("short-issue-ref", re.compile(r"(?<!&)#\d{2,6}(?![0-9A-Za-z])")),
)

RULE_ALLOWED_PATHS = {
    # Telemetry coverage ledgers legitimately record `no-observability-change:`
    # rationales for doc-only/non-runtime changes; other leak rules still apply.
    "no-observability-trailer": (
        re.compile(r"(^|/)docs/internal/observability/telemetry-coverage[^/]*\.md$"),
    ),
}


def is_allowed_path(path: str) -> bool:
    if any(p.search(path) for p in ALLOWED_PATH_PATTERNS):
        return True
    if EXTRA_ALLOW_RE and EXTRA_ALLOW_RE.search(path):
        return True
    return False


def is_in_scope(path: str) -> bool:
    if not path or is_allowed_path(path):
        return False
    return bool(MARKDOWN_EXT_RE.search(path)) or path.endswith(".go")


NOLINT_DIRECTIVE_RE = re.compile(r"^\s*nolint:[A-Za-z0-9_,:-]+(?:\s|$)")
CSS_HEX_COLOR_RE = re.compile(
    r"(?i)(?:(?:\b(?:(?:background|border|outline|accent|caret|text-decoration|brand|font)-)?color|"
    r"\b(?:background|bg|fill|stroke|border|outline|hex)\b)\s*[:=]?\s*[`\"']?|"
    r"\b(?:style|data-color)\s*=\s*[`\"'][^`\"']*?)"
    r"(?P<hex>#(?:\d{6}|\d{3}))(?![0-9A-Za-z])"
    r"|(?P<solid_hex>(?<=[`\"'=])#(?:0{6}|1{6}|2{6}|3{6}|4{6}|5{6}|6{6}|7{6}|8{6}|9{6})(?![0-9A-Za-z]))"
)


def strip_css_hex_colors(text: str) -> str:
    """Drop all-digit CSS hex color tokens so short-issue-ref does not flag them."""
    def _replace(match: re.Match[str]) -> str:
        group = "hex" if match.group("hex") is not None else "solid_hex"
        start, end = match.span(group)
        offset = match.start()
        full = match.group(0)
        return full[: start - offset] + full[end - offset :]

    return CSS_HEX_COLOR_RE.sub(_replace, text)


def extract_go_comment(line: str) -> str:
    """Return comment text from a Go source line, or empty string if none."""
    stripped = line.lstrip()
    if stripped.startswith("//"):
        return stripped[2:]
    if stripped.startswith("/*") or stripped.startswith("*"):
        return stripped
    in_double = False
    in_single = False
    in_raw = False
    escaped = False
    i = 0
    n = len(line)
    while i < n:
        ch = line[i]
        if in_double:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_double = False
        elif in_single:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == "'":
                in_single = False
        elif in_raw:
            if ch == "`":
                in_raw = False
        else:
            if ch == '"':
                in_double = True
            elif ch == "'":
                in_single = True
            elif ch == "`":
                in_raw = True
            elif ch == "/" and i + 1 < n and line[i + 1] == "/":
                comment = line[i + 2:]
                if line[:i].strip():
                    comment = NOLINT_DIRECTIVE_RE.sub("", comment, count=1)
                return comment
            elif ch == "/" and i + 1 < n and line[i + 1] == "*":
                return line[i:]
        i += 1
    return ""


def scan_diff(stream) -> list[tuple[str, int, str, str]]:
    findings: list[tuple[str, int, str, str]] = []
    current_path = ""
    line_no = 0
    in_scope = False

    for raw in stream:
        line = raw.rstrip("\r\n")
        if line.startswith("diff --git "):
            current_path = ""
            in_scope = False
            continue
        if line.startswith("+++ "):
            target = line[4:]
            if target == "/dev/null":
                current_path = ""
                in_scope = False
            else:
                if target.startswith("b/"):
                    target = target[2:]
                current_path = target
                in_scope = is_in_scope(current_path)
            continue
        if line.startswith("@@ "):
            m = HUNK_RE.match(line)
            if m:
                line_no = int(m.group(1))
            continue
        if not in_scope:
            continue
        if line.startswith("+"):
            content = line[1:]
            is_go = current_path.endswith(".go")
            check_text = extract_go_comment(content) if is_go else content
            if check_text:
                for rule, pattern in LEAK_RULES:
                    if any(p.search(current_path) for p in RULE_ALLOWED_PATHS.get(rule, ())):
                        continue
                    target_text = (
                        strip_css_hex_colors(check_text)
                        if rule == "short-issue-ref" and not is_go
                        else check_text
                    )
                    hit = pattern.search(target_text)
                    if hit:
                        findings.append((current_path, line_no, rule, hit.group(0)))
                        break
            line_no += 1
    return findings


findings = scan_diff(sys.stdin)
if findings:
    in_gha = os.environ.get("GITHUB_ACTIONS") == "true"
    for path, line_no, rule, matched in findings:
        msg = f"{path}:{line_no}: [{rule}] disallowed tracker/process reference {matched!r}"
        print(msg, file=sys.stderr)
        if in_gha:
            print(f"::error file={path},line={line_no}::[{rule}] disallowed tracker/process reference {matched!r}")
    sys.exit(1)

print("check-no-tracker-leaks: clean")
TRACKER_LEAKS_EOF
	ALLOW_PATHS_REGEX="${ALLOW_PATHS_REGEX:-}" python3 "$scanner"
}

case "$mode" in
stdin)
	run_scan
	;;
staged)
	git -c core.quotepath=false diff -M --cached --unified=0 --no-color --diff-filter=ACMR | run_scan
	;;
range)
	git -c core.quotepath=false diff -M --unified=0 --no-color --diff-filter=ACMR "$rev_range" | run_scan
	;;
diff)
	if [ -z "$base_ref" ]; then
		if git rev-parse --verify --quiet origin/main >/dev/null; then
			base_ref="origin/main"
		elif git rev-parse --verify --quiet HEAD~1 >/dev/null; then
			base_ref="HEAD~1"
		else
			echo "error: no base ref found; pass --base REF or use --stdin/--staged" >&2
			exit 2
		fi
	fi
	git -c core.quotepath=false diff -M --unified=0 --no-color --diff-filter=ACMR "${base_ref}...${head_ref}" | run_scan
	;;
esac
