#!/usr/bin/env bash
# Check public-facing repository surfaces for internal sprint/epic codes,
# raw issue or pull request numbers, and internal AI-session shorthand.
#
# Scanned paths:
#   - README.md and any **/README.md
#   - docs/public/**
#   - docs/dashboards/**
#   - .github/workflows/**
#
# Exempt paths:
#   - CHANGELOG*.md (case-insensitive)
#   - releases/** and **/releases/**
#   - RELEASE_NOTES*.md (case-insensitive) and *release-notes* (case-insensitive)
#   - .git/**, vendor/**, node_modules/**, testdata/**
#   - Any comma- or newline-separated prefixes/globs in PUBLIC_HYGIENE_SKIP_PATHS
#
# Usage:
#   scripts/public-hygiene.sh [ROOT_DIR]
#   scripts/public-hygiene.sh [--root DIR] [--skip-paths PATTERNS]
#
# Environment (CLI flags override env):
#   PUBLIC_HYGIENE_ROOT        Root directory to scan (default: .).
#   PUBLIC_HYGIENE_SKIP_PATHS  Comma- or newline-separated repo-relative prefixes/globs to skip.
#
# Exit codes:
#   0  No public-surface hygiene violations found.
#   1  One or more violations found.
#   2  Usage or configuration error.
set -euo pipefail

root="${PUBLIC_HYGIENE_ROOT:-.}"
skip_paths="${PUBLIC_HYGIENE_SKIP_PATHS:-}"
root_set=0

usage() {
	sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
	case "$1" in
	--root)
		[ "$#" -ge 2 ] || { echo "error: --root requires a value" >&2; exit 2; }
		root="$2"
		root_set=1
		shift 2
		;;
	--skip-paths)
		[ "$#" -ge 2 ] || { echo "error: --skip-paths requires a value" >&2; exit 2; }
		skip_paths="$2"
		shift 2
		;;
	-h | --help)
		usage
		exit 0
		;;
	-*)
		echo "error: unknown argument: $1" >&2
		usage >&2
		exit 2
		;;
	*)
		if [ "$root_set" -eq 1 ]; then
			echo "error: unexpected positional argument: $1" >&2
			usage >&2
			exit 2
		fi
		root="$1"
		root_set=1
		shift
		;;
	esac
done

checker="$(mktemp)"
trap 'rm -f "${checker:-}"' EXIT
cat >"$checker" <<'PUBLIC_HYGIENE_EOF'
import fnmatch
import os
import re
import sys

DEFAULT_SKIP_DIRS = frozenset({".git", "vendor", "node_modules", "testdata"})

EXEMPT_PATH_PATTERNS = (
    re.compile(r"(^|/)CHANGELOG[^/]*\.md$", re.IGNORECASE),
    re.compile(r"(^|/)releases(?:/|$)"),
    re.compile(r"(^|/)RELEASE_NOTES[^/]*\.md$", re.IGNORECASE),
    re.compile(r"release-notes", re.IGNORECASE),
    re.compile(r"(^|/)(?:\.git|vendor|node_modules|testdata)(?:/|$)"),
)

HYGIENE_RULES = (
    (
        "sprint-code",
        re.compile(r"\b(?:B-\d+|C-\d+|PR-[A-Z]\d+|R-\d+|Epic [A-Z])\b"),
    ),
    ("ifa-phase", re.compile(r"\bIf[aá]\s+P\d+\b", re.IGNORECASE)),
    ("gate-term", re.compile(r"\bOd[uù]\b", re.IGNORECASE)),
    ("raw-issue-ref", re.compile(r"(?<!&)#\d{3,5}(?![0-9A-Za-z])")),
    ("wave-jargon", re.compile(r"\bWave\s+\d+\b", re.IGNORECASE)),
    ("arbiter-jargon", re.compile(r"\barbiter\s+ruling\b", re.IGNORECASE)),
    (
        "review-round-jargon",
        re.compile(r"\breview\s+round\s+\d+\b", re.IGNORECASE),
    ),
    ("census-jargon", re.compile(r"\bT0\s+census\b", re.IGNORECASE)),
    (
        "no-regression-trailer",
        re.compile(r"No-Regression\s+Evidence:", re.IGNORECASE),
    ),
)

CSS_HEX_COLOR_RE = re.compile(
    r"(?i)(?:(?:\b(?:(?:background|border|outline|accent|caret|text-decoration|brand|font|stop|flood|lighting)-)?color|"
    r"\bfixedcolor\b|"
    r"\b(?:background|bg|fill|stroke|border|outline|hex)\b)[\"'`]?\s*[:=]?\s*[\"'`]?|"
    r"\b(?:style|data-color)\s*=\s*[\"'`][^\"'`]*?)"
    r"(?P<hex>#(?:\d{6}|\d{4}|\d{3}))(?![0-9A-Za-z])"
    r"|(?P<solid_hex>(?<=[`\"'=])#(?:0{6}|1{6}|2{6}|3{6}|4{6}|5{6}|6{6}|7{6}|8{6}|9{6})(?![0-9A-Za-z]))"
)


def normalize_rel_path(rel_path: str) -> str:
    norm = rel_path.replace("\\", "/")
    while norm.startswith("./"):
        norm = norm[2:]
    return norm.lstrip("/").rstrip("/")


def parse_skip_paths(raw: str) -> list[str]:
    patterns: list[str] = []
    for chunk in raw.splitlines():
        for item in chunk.split(","):
            cleaned = normalize_rel_path(item.strip())
            if cleaned:
                patterns.append(cleaned)
    return patterns


def is_skipped(rel_path: str, patterns: list[str]) -> bool:
    norm = normalize_rel_path(rel_path)
    if not norm or norm == ".":
        return False
    for pat in patterns:
        if norm == pat or norm.startswith(pat + "/") or fnmatch.fnmatch(norm, pat):
            return True
    return False


def is_exempt(rel_path: str) -> bool:
    norm = normalize_rel_path(rel_path)
    return any(p.search(norm) for p in EXEMPT_PATH_PATTERNS)


def is_in_scope(rel_path: str, skip_patterns: list[str]) -> bool:
    norm = normalize_rel_path(rel_path)
    if not norm or norm == ".":
        return False
    if is_exempt(norm) or is_skipped(norm, skip_patterns):
        return False
    basename = norm.rsplit("/", 1)[-1]
    if basename.lower() == "readme.md":
        return True
    if norm.startswith("docs/public/"):
        return True
    if norm.startswith("docs/dashboards/"):
        return True
    if norm.startswith(".github/workflows/"):
        return True
    return False


def strip_css_hex_colors(text: str) -> str:
    """Drop all-digit CSS/SVG hex color tokens so raw-issue-ref does not flag them."""

    def _replace(match: re.Match[str]) -> str:
        group = "hex" if match.group("hex") is not None else "solid_hex"
        start, end = match.span(group)
        offset = match.start()
        full = match.group(0)
        return full[: start - offset] + full[end - offset :]

    prev = text
    for _ in range(8):
        updated = CSS_HEX_COLOR_RE.sub(_replace, prev)
        if updated == prev:
            break
        prev = updated
    return prev


def scan_repo(
    root_real: str, skip_patterns: list[str]
) -> list[tuple[str, int, str, str]]:
    findings: list[tuple[str, int, str, str]] = []
    for dirpath, dirnames, filenames in os.walk(root_real):
        rel_dir = os.path.relpath(dirpath, root_real).replace("\\", "/")
        pruned: list[str] = []
        for d in sorted(dirnames):
            if d in DEFAULT_SKIP_DIRS or d == "releases":
                continue
            child_rel = d if rel_dir == "." else f"{rel_dir}/{d}"
            if is_skipped(child_rel, skip_patterns):
                continue
            pruned.append(d)
        dirnames[:] = pruned

        for fname in sorted(filenames):
            rel_file = fname if rel_dir == "." else f"{rel_dir}/{fname}"
            if not is_in_scope(rel_file, skip_patterns):
                continue
            abs_file = os.path.join(dirpath, fname)
            try:
                with open(abs_file, "rb") as fh:
                    raw_bytes = fh.read()
            except OSError as exc:
                findings.append((rel_file, 1, "read-error", str(exc)))
                continue
            if b"\x00" in raw_bytes[:8192]:
                continue
            lines = raw_bytes.decode("utf-8", errors="replace").splitlines()
            for line_no, line in enumerate(lines, start=1):
                for rule, pattern in HYGIENE_RULES:
                    target = (
                        strip_css_hex_colors(line)
                        if rule == "raw-issue-ref"
                        else line
                    )
                    hit = pattern.search(target)
                    if hit:
                        findings.append(
                            (
                                rel_file,
                                line_no,
                                rule,
                                f"disallowed public-surface reference {hit.group(0)!r}",
                            )
                        )
                        break
    return findings


def main() -> int:
    root = os.environ.get("PUBLIC_HYGIENE_ROOT", ".") or "."
    if not os.path.isdir(root):
        print(f"error: root directory does not exist: {root}", file=sys.stderr)
        return 2
    root_real = os.path.realpath(root)
    skip_patterns = parse_skip_paths(os.environ.get("PUBLIC_HYGIENE_SKIP_PATHS", ""))

    findings = scan_repo(root_real, skip_patterns)
    if findings:
        in_gha = os.environ.get("GITHUB_ACTIONS") == "true"
        for path, line_no, rule, message in findings:
            print(f"{path}:{line_no}: [{rule}] {message}", file=sys.stderr)
            if in_gha:
                print(f"::error file={path},line={line_no}::[{rule}] {message}")
        return 1

    print("public-hygiene: clean")
    return 0


sys.exit(main())
PUBLIC_HYGIENE_EOF

PUBLIC_HYGIENE_ROOT="$root" \
PUBLIC_HYGIENE_SKIP_PATHS="$skip_paths" \
python3 "$checker"
