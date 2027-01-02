#!/usr/bin/env bash
# Check repository documentation integrity:
#   1. Relative Markdown link integrity
#   2. doc.go coverage for non-test Go packages
#   3. Required repository documentation files (README.md, AGENTS.md,
#      docs/reference/telemetry.md)
#   4. manifest.yaml consistency (telemetry.metricsPrefix and doc/section
#      pointers) when manifest.yaml exists
#
# Usage:
#   scripts/docs-check.sh [ROOT_DIR]
#   scripts/docs-check.sh [--root DIR] [--skip-paths PATTERNS]
#                         [--no-readme] [--no-agents-md] [--no-telemetry-doc]
#                         [--no-doc-go] [--no-links] [--no-manifest]
#                         [--require-shared-deps-section]
#
# Environment (CLI flags override env; boolean defaults are true unless noted):
#   DOCS_CHECK_ROOT              Root directory to check (default: .).
#   REQUIRE_README               Require root README.md (default: true).
#   REQUIRE_AGENTS_MD            Require root AGENTS.md (default: true).
#   REQUIRE_TELEMETRY_DOC        Require docs/reference/telemetry.md (default: true).
#   REQUIRE_DOC_GO               Require doc.go in non-test Go packages (default: true).
#   CHECK_LINKS                  Check relative Markdown links (default: true).
#   CHECK_MANIFEST               Check manifest.yaml consistency if present (default: true).
#   REQUIRE_SHARED_DEPS_SECTION  Require Shared Dependencies section in AGENTS.md (default: false).
#   DOCS_CHECK_SKIP_PATHS        Comma- or newline-separated repo-relative prefixes/globs to skip.
#
# Exit codes:
#   0  All enabled checks passed.
#   1  One or more documentation checks failed.
#   2  Usage or configuration error.
set -euo pipefail

root="${DOCS_CHECK_ROOT:-.}"
require_readme="${REQUIRE_README:-true}"
require_agents_md="${REQUIRE_AGENTS_MD:-true}"
require_telemetry_doc="${REQUIRE_TELEMETRY_DOC:-true}"
require_doc_go="${REQUIRE_DOC_GO:-true}"
check_links="${CHECK_LINKS:-true}"
check_manifest="${CHECK_MANIFEST:-true}"
require_shared_deps_section="${REQUIRE_SHARED_DEPS_SECTION:-false}"
skip_paths="${DOCS_CHECK_SKIP_PATHS:-}"
root_set=0

usage() {
	sed -n '2,31p' "$0" | sed 's/^# \{0,1\}//'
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
	--no-readme)
		require_readme="false"
		shift
		;;
	--no-agents-md)
		require_agents_md="false"
		shift
		;;
	--no-telemetry-doc)
		require_telemetry_doc="false"
		shift
		;;
	--no-doc-go)
		require_doc_go="false"
		shift
		;;
	--no-links)
		check_links="false"
		shift
		;;
	--no-manifest)
		check_manifest="false"
		shift
		;;
	--require-shared-deps-section)
		require_shared_deps_section="true"
		shift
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
cat >"$checker" <<'DOCS_CHECK_EOF'
import fnmatch
import os
import re
import sys
import urllib.parse

DEFAULT_SKIP_DIRS = frozenset({".git", "vendor", "node_modules", "testdata"})
MARKDOWN_EXT_RE = re.compile(r"\.(?:md|mdx|markdown)$", re.IGNORECASE)
URI_SCHEME_RE = re.compile(r"^[A-Za-z][A-Za-z0-9+.-]*:")
FENCE_OPEN_RE = re.compile(r"^[ ]{0,3}(`{3,}|~{3,})(.*)$")
REF_LINK_DEF_RE = re.compile(
    r"""^[ ]{0,3}\[(?!\^)[^\]]+\]:[ \t]*(?:<([^>\n]+)>|([^\s]+))(?:[ \t]+(?:"[^"]*"|'[^']*'|\([^)]*\)))?[ \t]*$"""
)
ATX_HEADING_RE = re.compile(r"^[ ]{0,3}#{1,6}[ \t]+(.+?)[ \t]*#*[ \t]*$")
SETEXT_UNDERLINE_RE = re.compile(r"^[ ]{0,3}(=+|-+)[ \t]*$")
METRICS_PREFIX_RE = re.compile(r"^[a-z][a-z0-9]*(?:_[a-z0-9]+)*_$")
YAML_KEY_RE = re.compile(r"^([ ]*)([A-Za-z0-9_-]+)[ \t]*:(.*)$")
URL_RE = re.compile(r"https?://\S+", re.IGNORECASE)
DOC_SECTION_PTR_RE = re.compile(
    r'(?<![A-Za-z0-9_./-])(README(?:\.md)?|[A-Za-z0-9_./-]+\.md)\s+section\s+(?:"([^"]+)"|\'([^\']+)\'|`([^`]+)`)',
    re.IGNORECASE,
)
DOC_ANCHOR_PTR_RE = re.compile(
    r"(?<![A-Za-z0-9_./-])([A-Za-z0-9_./-]+\.md)#([A-Za-z0-9_.-]+)"
)
DOC_FIELD_KEYS = frozenset(
    {"doc", "docs", "docpath", "docspath", "telemetrydoc", "documentation", "readme"}
)
SECTION_FIELD_KEYS = frozenset({"section", "docsection", "heading", "telemetrysection"})


def parse_bool(name: str, default: bool) -> bool:
    raw = os.environ.get(name)
    if raw is None or raw.strip() == "":
        return default
    val = raw.strip().lower()
    if val in ("true", "1", "yes"):
        return True
    if val in ("false", "0", "no"):
        return False
    print(f"error: invalid boolean for {name}: {raw!r}", file=sys.stderr)
    sys.exit(2)


def parse_skip_paths(raw: str) -> list[str]:
    patterns: list[str] = []
    for chunk in raw.splitlines():
        for item in chunk.split(","):
            cleaned = item.strip().replace("\\", "/")
            while cleaned.startswith("./"):
                cleaned = cleaned[2:]
            cleaned = cleaned.lstrip("/").rstrip("/")
            if cleaned:
                patterns.append(cleaned)
    return patterns


def is_skipped(rel_path: str, patterns: list[str]) -> bool:
    norm = rel_path.replace("\\", "/")
    while norm.startswith("./"):
        norm = norm[2:]
    norm = norm.lstrip("/").rstrip("/")
    if not norm or norm == ".":
        return False
    for pat in patterns:
        if norm == pat or norm.startswith(pat + "/") or fnmatch.fnmatch(norm, pat):
            return True
    return False


def strip_inline_code(line: str) -> str:
    out: list[str] = []
    i = 0
    n = len(line)
    while i < n:
        if line[i] == "`":
            j = i
            while j < n and line[j] == "`":
                j += 1
            run_len = j - i
            k = j
            closed = -1
            while k < n:
                if line[k] == "`":
                    m = k
                    while m < n and line[m] == "`":
                        m += 1
                    if m - k == run_len:
                        closed = m
                        break
                    k = m
                else:
                    k += 1
            if closed != -1:
                out.append(" " * (closed - i))
                i = closed
                continue
            out.append(line[i:j])
            i = j
        else:
            out.append(line[i])
            i += 1
    return "".join(out)


def is_escaped(text: str, idx: int) -> bool:
    bs = 0
    pos = idx - 1
    while pos >= 0 and text[pos] == "\\":
        bs += 1
        pos -= 1
    return (bs % 2) == 1


def extract_inline_link_targets(
    line: str, prev_unclosed_bracket: bool = False
) -> tuple[list[str], bool]:
    targets: list[str] = []
    cleaned = strip_inline_code(line)
    n = len(cleaned)
    i = 0
    while i < n:
        if cleaned[i] == "]" and not is_escaped(cleaned, i) and i + 1 < n and cleaned[i + 1] == "(":
            # Ensure a matching unescaped '[' precedes this ']' (on this line or wrapped from prior line).
            has_open = False
            depth = 0
            for j in range(i - 1, -1, -1):
                if cleaned[j] == "]" and not is_escaped(cleaned, j):
                    depth += 1
                elif cleaned[j] == "[" and not is_escaped(cleaned, j):
                    if depth == 0:
                        has_open = True
                        break
                    depth -= 1
            if not has_open and prev_unclosed_bracket and depth == 0:
                has_open = True
            if not has_open:
                i += 1
                continue
            pos = i + 2
            while pos < n and cleaned[pos] in " \t":
                pos += 1
            if pos >= n:
                break
            if cleaned[pos] == "<":
                end = pos + 1
                while end < n and (cleaned[end] != ">" or is_escaped(cleaned, end)):
                    end += 1
                if end < n:
                    targets.append(cleaned[pos + 1 : end].strip())
                    i = end + 1
                    continue
                i = pos + 1
                continue
            start = pos
            paren_depth = 0
            while pos < n:
                ch = cleaned[pos]
                if ch == "(" and not is_escaped(cleaned, pos):
                    paren_depth += 1
                elif ch == ")" and not is_escaped(cleaned, pos):
                    if paren_depth == 0:
                        break
                    paren_depth -= 1
                elif ch in " \t" and paren_depth == 0:
                    break
                pos += 1
            # Advance to closing ')' to confirm well-formed link syntax.
            close = pos
            while close < n and (cleaned[close] != ")" or is_escaped(cleaned, close)):
                close += 1
            if close < n:
                targets.append(cleaned[start:pos].strip())
                i = close + 1
                continue
        i += 1
    # Track whether this non-empty line ends with an unclosed '[' for wrapped links.
    if not cleaned.strip():
        next_unclosed = False
    else:
        open_count = 1 if prev_unclosed_bracket else 0
        for idx, ch in enumerate(cleaned):
            if ch == "[" and not is_escaped(cleaned, idx):
                open_count += 1
            elif ch == "]" and not is_escaped(cleaned, idx) and open_count > 0:
                open_count -= 1
        next_unclosed = open_count > 0
    return targets, next_unclosed


def is_within_root(candidate: str, root_real: str) -> bool:
    return candidate == root_real or candidate.startswith(root_real + os.sep)


def check_markdown_links(
    root_real: str, skip_patterns: list[str]
) -> list[tuple[str, int, str, str]]:
    findings: list[tuple[str, int, str, str]] = []
    for dirpath, dirnames, filenames in os.walk(root_real):
        rel_dir = os.path.relpath(dirpath, root_real).replace("\\", "/")
        pruned: list[str] = []
        for d in sorted(dirnames):
            if d in DEFAULT_SKIP_DIRS:
                continue
            child_rel = d if rel_dir == "." else f"{rel_dir}/{d}"
            if is_skipped(child_rel, skip_patterns):
                continue
            pruned.append(d)
        dirnames[:] = pruned

        for fname in sorted(filenames):
            if not MARKDOWN_EXT_RE.search(fname):
                continue
            rel_file = fname if rel_dir == "." else f"{rel_dir}/{fname}"
            if is_skipped(rel_file, skip_patterns):
                continue
            abs_file = os.path.join(dirpath, fname)
            try:
                with open(abs_file, "r", encoding="utf-8", errors="replace") as fh:
                    lines = fh.readlines()
            except OSError as exc:
                findings.append((rel_file, 1, "read-error", str(exc)))
                continue

            in_fence = False
            fence_char = ""
            fence_len = 0
            prev_unclosed = False
            for line_no, raw_line in enumerate(lines, start=1):
                line = raw_line.rstrip("\r\n")
                if in_fence:
                    close_re = re.compile(
                        r"^[ ]{0,3}" + re.escape(fence_char) + "{" + str(fence_len) + r",}[ \t]*$"
                    )
                    if close_re.match(line):
                        in_fence = False
                    prev_unclosed = False
                    continue
                fm = FENCE_OPEN_RE.match(line)
                if fm:
                    marker, rest = fm.group(1), fm.group(2)
                    if marker[0] != "`" or "`" not in rest:
                        in_fence = True
                        fence_char = marker[0]
                        fence_len = len(marker)
                        prev_unclosed = False
                        continue

                targets, prev_unclosed = extract_inline_link_targets(line, prev_unclosed)
                rm = REF_LINK_DEF_RE.match(line)
                if rm:
                    ref_target = (rm.group(1) or rm.group(2) or "").strip()
                    if ref_target:
                        targets.append(ref_target)

                for raw_target in targets:
                    if not raw_target:
                        continue
                    if raw_target.startswith("#") or raw_target.startswith("//"):
                        continue
                    if URI_SCHEME_RE.match(raw_target):
                        continue
                    path_part = raw_target.split("#", 1)[0].split("?", 1)[0]
                    path_part = urllib.parse.unquote(path_part).strip()
                    if not path_part:
                        continue
                    if path_part.startswith("/"):
                        candidate = os.path.normpath(
                            os.path.join(root_real, path_part.lstrip("/"))
                        )
                    else:
                        candidate = os.path.normpath(
                            os.path.join(os.path.dirname(abs_file), path_part)
                        )
                    if (
                        not is_within_root(candidate, root_real)
                        or not os.path.exists(candidate)
                        or not is_within_root(os.path.realpath(candidate), root_real)
                    ):
                        findings.append(
                            (
                                rel_file,
                                line_no,
                                "broken-link",
                                f"relative link {raw_target!r} does not resolve to an existing file or directory",
                            )
                        )
    return findings


def check_doc_go_coverage(
    root_real: str, skip_patterns: list[str]
) -> list[tuple[str, int, str, str]]:
    findings: list[tuple[str, int, str, str]] = []
    for dirpath, dirnames, filenames in os.walk(root_real):
        rel_dir = os.path.relpath(dirpath, root_real).replace("\\", "/")
        pruned: list[str] = []
        for d in sorted(dirnames):
            if d in DEFAULT_SKIP_DIRS:
                continue
            child_rel = d if rel_dir == "." else f"{rel_dir}/{d}"
            if is_skipped(child_rel, skip_patterns):
                continue
            pruned.append(d)
        dirnames[:] = pruned

        if rel_dir != "." and is_skipped(rel_dir, skip_patterns):
            continue

        non_test_go: list[str] = []
        for fname in sorted(filenames):
            if not fname.endswith(".go") or fname.endswith("_test.go"):
                continue
            rel_file = fname if rel_dir == "." else f"{rel_dir}/{fname}"
            if is_skipped(rel_file, skip_patterns):
                continue
            non_test_go.append(fname)

        if non_test_go:
            doc_go_path = os.path.join(dirpath, "doc.go")
            if not os.path.isfile(doc_go_path) or os.path.getsize(doc_go_path) == 0:
                target_label = "doc.go" if rel_dir == "." else f"{rel_dir}/doc.go"
                findings.append(
                    (
                        target_label,
                        1,
                        "doc-go",
                        f"non-test Go package directory {rel_dir!r} is missing non-empty doc.go",
                    )
                )
    return findings


def check_required_docs(
    root_real: str,
    require_readme: bool,
    require_agents_md: bool,
    require_telemetry_doc: bool,
) -> list[tuple[str, int, str, str]]:
    findings: list[tuple[str, int, str, str]] = []
    required: list[tuple[bool, str, str]] = [
        (require_readme, "README.md", "required root README.md is missing or empty"),
        (require_agents_md, "AGENTS.md", "required root AGENTS.md is missing or empty"),
        (
            require_telemetry_doc,
            "docs/reference/telemetry.md",
            "required docs/reference/telemetry.md is missing or empty",
        ),
    ]
    for enabled, rel_path, message in required:
        if not enabled:
            continue
        abs_path = os.path.join(root_real, rel_path)
        if not os.path.isfile(abs_path) or os.path.getsize(abs_path) == 0:
            findings.append((rel_path, 1, "required-doc", message))
    return findings


def normalize_heading_text(raw: str) -> str:
    text = re.sub(r"`([^`]*)`", r"\1", raw)
    text = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"[*_~]", "", text)
    return re.sub(r"\s+", " ", text).strip().lower()


def github_slug(raw: str) -> str:
    text = normalize_heading_text(raw)
    slug = re.sub(r"[^\w\s-]", "", text)
    slug = re.sub(r"\s+", "-", slug.strip())
    return slug


def extract_markdown_headings(abs_path: str) -> tuple[set[str], set[str]]:
    texts: set[str] = set()
    slugs: set[str] = set()
    slug_counts: dict[str, int] = {}
    with open(abs_path, "r", encoding="utf-8", errors="replace") as fh:
        lines = fh.readlines()

    in_fence = False
    fence_char = ""
    fence_len = 0
    prev_line = ""
    for raw_line in lines:
        line = raw_line.rstrip("\r\n")
        if in_fence:
            close_re = re.compile(
                r"^[ ]{0,3}" + re.escape(fence_char) + "{" + str(fence_len) + r",}[ \t]*$"
            )
            if close_re.match(line):
                in_fence = False
            prev_line = ""
            continue
        fm = FENCE_OPEN_RE.match(line)
        if fm:
            marker, rest = fm.group(1), fm.group(2)
            if marker[0] != "`" or "`" not in rest:
                in_fence = True
                fence_char = marker[0]
                fence_len = len(marker)
                prev_line = ""
                continue

        heading_raw = ""
        am = ATX_HEADING_RE.match(line)
        if am:
            heading_raw = am.group(1).strip()
        elif prev_line.strip() and SETEXT_UNDERLINE_RE.match(line):
            heading_raw = prev_line.strip()

        if heading_raw:
            norm = normalize_heading_text(heading_raw)
            base_slug = github_slug(heading_raw)
            texts.add(norm)
            count = slug_counts.get(base_slug, 0)
            slug_counts[base_slug] = count + 1
            slugs.add(base_slug if count == 0 else f"{base_slug}-{count}")
            prev_line = ""
        else:
            prev_line = line
    return texts, slugs


def strip_yaml_scalar(raw: str) -> str:
    val = raw.strip()
    if not val:
        return ""
    if val[0] in ("'", '"'):
        quote = val[0]
        end = 1
        while end < len(val):
            if val[end] == quote and (quote == "'" or not is_escaped(val, end)):
                return val[1:end].strip()
            end += 1
        return val[1:].strip()
    if " #" in val:
        val = val.split(" #", 1)[0]
    elif val.startswith("#"):
        return ""
    return val.strip()


def check_manifest(
    root_real: str, skip_patterns: list[str]
) -> list[tuple[str, int, str, str]]:
    manifest_rel = "manifest.yaml"
    manifest_abs = os.path.join(root_real, manifest_rel)
    if not os.path.isfile(manifest_abs) or is_skipped(manifest_rel, skip_patterns):
        return []

    findings: list[tuple[str, int, str, str]] = []
    try:
        with open(manifest_abs, "r", encoding="utf-8", errors="replace") as fh:
            lines = fh.readlines()
    except OSError as exc:
        return [(manifest_rel, 1, "read-error", str(exc))]

    # 1. Parse YAML indentation blocks for telemetry.metricsPrefix and doc fields.
    stack: list[tuple[int, str]] = []
    found_telemetry = False
    telemetry_line = 0
    found_prefix = False
    prefix_val = ""
    prefix_line = 0

    # Track YAML doc/section sibling fields per mapping path.
    block_docs: dict[tuple[str, ...], list[tuple[int, str]]] = {}
    block_sections: dict[tuple[str, ...], list[tuple[int, str]]] = {}
    doc_pointers: list[tuple[int, str, str]] = []

    comment_block_start = 0
    comment_parts: list[str] = []

    def flush_comment_block() -> None:
        nonlocal comment_block_start, comment_parts
        if not comment_parts:
            return
        joined = " ".join(comment_parts)
        cleaned = URL_RE.sub("", joined)
        for m in DOC_SECTION_PTR_RE.finditer(cleaned):
            doc_ref = m.group(1)
            if doc_ref.lower() == "readme":
                doc_ref = "README.md"
            sec = m.group(2) or m.group(3) or m.group(4) or ""
            doc_pointers.append((comment_block_start, doc_ref, sec))
        for m in DOC_ANCHOR_PTR_RE.finditer(cleaned):
            doc_pointers.append((comment_block_start, m.group(1), m.group(2)))
        comment_block_start = 0
        comment_parts = []

    for line_no, raw_line in enumerate(lines, start=1):
        line = raw_line.rstrip("\r\n")
        stripped = line.lstrip(" ")
        if not stripped:
            flush_comment_block()
            continue
        if stripped.startswith("#"):
            if not comment_parts:
                comment_block_start = line_no
            comment_parts.append(stripped[1:].strip())
            continue

        flush_comment_block()

        # Also check inline comments on YAML lines for doc/section pointers.
        if "#" in line:
            in_q = ""
            for idx, ch in enumerate(line):
                if in_q:
                    if ch == in_q and (in_q == "'" or not is_escaped(line, idx)):
                        in_q = ""
                else:
                    if ch in ("'", '"'):
                        in_q = ch
                    elif ch == "#" and (idx == 0 or line[idx - 1] in " \t"):
                        comment_block_start = line_no
                        comment_parts = [line[idx + 1 :].strip()]
                        flush_comment_block()
                        break

        km = YAML_KEY_RE.match(line)
        if not km:
            continue
        indent = len(km.group(1))
        key = km.group(2)
        raw_val = km.group(3)
        scalar = strip_yaml_scalar(raw_val)

        while stack and stack[-1][0] >= indent:
            stack.pop()
        parent_path = tuple(k for _, k in stack)

        if key == "telemetry" and parent_path in (("spec",), ()):
            found_telemetry = True
            telemetry_line = line_no
            # Handle inline flow mapping like `telemetry: {metricsPrefix: foo_}`.
            if scalar.startswith("{") and scalar.endswith("}"):
                im = re.search(r"\bmetricsPrefix\s*:\s*([^,}\s]+)", scalar)
                if im:
                    found_prefix = True
                    prefix_val = strip_yaml_scalar(im.group(1))
                    prefix_line = line_no

        if key == "metricsPrefix" and parent_path in (("spec", "telemetry"), ("telemetry",)):
            found_prefix = True
            prefix_val = scalar
            prefix_line = line_no

        if scalar:
            cleaned_scalar = URL_RE.sub("", scalar)
            for am in DOC_ANCHOR_PTR_RE.finditer(cleaned_scalar):
                doc_pointers.append((line_no, am.group(1), am.group(2)))
            key_lower = key.lower()
            if key_lower in DOC_FIELD_KEYS and not URI_SCHEME_RE.match(scalar):
                doc_base = scalar.split("#", 1)[0].strip()
                doc_frag = scalar.split("#", 1)[1].strip() if "#" in scalar else ""
                if doc_base.lower() == "readme":
                    doc_base = "README.md"
                if doc_base.lower().endswith(".md"):
                    block_docs.setdefault(parent_path, []).append((line_no, doc_base))
                    doc_pointers.append((line_no, doc_base, doc_frag))
            elif key_lower in SECTION_FIELD_KEYS:
                block_sections.setdefault(parent_path, []).append((line_no, scalar))
        else:
            stack.append((indent, key))

    flush_comment_block()

    # Pair any YAML sibling doc + section fields in the same mapping block.
    for path_key, sec_entries in block_sections.items():
        docs_in_block = block_docs.get(path_key, [])
        if docs_in_block:
            target_doc = docs_in_block[0][1]
            for sec_line, sec_val in sec_entries:
                doc_pointers.append((sec_line, target_doc, sec_val))

    if not found_prefix or not prefix_val:
        err_line = prefix_line or telemetry_line or 1
        reason = (
            "telemetry.metricsPrefix is missing or empty"
            if found_telemetry
            else "manifest.yaml is missing telemetry.metricsPrefix"
        )
        findings.append((manifest_rel, err_line, "manifest-telemetry", reason))
    elif not METRICS_PREFIX_RE.match(prefix_val):
        findings.append(
            (
                manifest_rel,
                prefix_line,
                "manifest-telemetry",
                f"telemetry.metricsPrefix {prefix_val!r} must be lowercase snake_case ending with '_'",
            )
        )

    # Deduplicate while preserving order.
    seen_ptrs: set[tuple[int, str, str]] = set()
    heading_cache: dict[str, tuple[set[str], set[str]]] = {}
    for ptr_line, target_doc, target_section in doc_pointers:
        key_tuple = (ptr_line, target_doc, target_section)
        if key_tuple in seen_ptrs:
            continue
        seen_ptrs.add(key_tuple)

        candidate = os.path.normpath(os.path.join(root_real, target_doc.lstrip("/")))
        if not is_within_root(candidate, root_real) or not os.path.isfile(candidate):
            findings.append(
                (
                    manifest_rel,
                    ptr_line,
                    "manifest-doc",
                    f"doc pointer {target_doc!r} does not resolve to an existing file",
                )
            )
            continue

        if target_section:
            if candidate not in heading_cache:
                heading_cache[candidate] = extract_markdown_headings(candidate)
            texts, slugs = heading_cache[candidate]
            want_text = normalize_heading_text(target_section)
            want_slug = github_slug(target_section)
            if want_text not in texts and want_slug not in slugs and target_section.lower() not in slugs:
                findings.append(
                    (
                        manifest_rel,
                        ptr_line,
                        "manifest-doc-section",
                        f"doc pointer {target_doc!r} has no section heading matching {target_section!r}",
                    )
                )

    return findings


SHARED_DEP_REF_RE = re.compile(r"(?<![A-Za-z0-9_-])(?:eshu-sdk|eshu-parser)(?![A-Za-z0-9_-])")
HTML_COMMENT_RE = re.compile(r"<!--.*?-->", re.DOTALL)


def strip_html_comments_preserving_fences(raw_text: str) -> list[str]:
    """Strip HTML comments outside fenced code blocks and inline code spans,
    preserving line count so line numbers remain accurate."""
    lines = raw_text.splitlines()
    out: list[str] = []
    in_fence = False
    fence_char = ""
    fence_len = 0
    in_comment = False

    for line in lines:
        if in_fence:
            close_re = re.compile(
                r"^[ ]{0,3}" + re.escape(fence_char) + "{" + str(fence_len) + r",}[ \t]*$"
            )
            if close_re.match(line):
                in_fence = False
            out.append(line)
            continue

        if not in_comment:
            fm = FENCE_OPEN_RE.match(line)
            if fm:
                marker, rest = fm.group(1), fm.group(2)
                if marker[0] != "`" or "`" not in rest:
                    in_fence = True
                    fence_char = marker[0]
                    fence_len = len(marker)
                    out.append(line)
                    continue

        # Process HTML comments on this line while respecting inline backtick spans.
        buf: list[str] = []
        i = 0
        n = len(line)
        while i < n:
            if in_comment:
                end = line.find("-->", i)
                if end == -1:
                    i = n
                else:
                    in_comment = False
                    i = end + 3
            elif line[i] == "`":
                j = i
                while j < n and line[j] == "`":
                    j += 1
                run_len = j - i
                k = j
                closed = -1
                while k < n:
                    if line[k] == "`":
                        m = k
                        while m < n and line[m] == "`":
                            m += 1
                        if m - k == run_len:
                            closed = m
                            break
                        k = m
                    else:
                        k += 1
                if closed != -1:
                    buf.append(line[i:closed])
                    i = closed
                else:
                    buf.append(line[i:j])
                    i = j
            elif line.startswith("<!--", i):
                in_comment = True
                i += 4
            else:
                buf.append(line[i])
                i += 1
        out.append("".join(buf))
    return out


def check_shared_deps_section(root_real: str) -> list[tuple[str, int, str, str]]:
    agents_rel = "AGENTS.md"
    agents_abs = os.path.join(root_real, agents_rel)
    if not os.path.isfile(agents_abs) or os.path.getsize(agents_abs) == 0:
        return [
            (
                agents_rel,
                1,
                "agents-shared-deps",
                "AGENTS.md is missing or empty; add a '## Shared Dependencies & Anti-Duplication (eshu-sdk & eshu-parser)' section",
            )
        ]

    try:
        with open(agents_abs, "r", encoding="utf-8", errors="replace") as fh:
            raw_text = fh.read()
    except OSError as exc:
        return [(agents_rel, 1, "read-error", str(exc))]

    lines = strip_html_comments_preserving_fences(raw_text)

    # Collect all matching sections (supporting both ATX and Setext headings)
    # without appending heading/subheading lines to section_body.
    in_fence = False
    fence_char = ""
    fence_len = 0
    sections: list[tuple[int, list[str]]] = []
    cur_line = 0
    cur_level = 0
    cur_body: list[str] = []

    def close_section() -> None:
        nonlocal cur_line, cur_level, cur_body
        if cur_line:
            sections.append((cur_line, cur_body))
            cur_line = 0
            cur_level = 0
            cur_body = []

    def handle_heading(line_no: int, level: int, heading_text: str) -> None:
        nonlocal cur_line, cur_level, cur_body
        norm = normalize_heading_text(heading_text)
        if cur_line:
            if level <= cur_level:
                close_section()
            else:
                # Child subheading inside the active section: do not count as body text.
                return
        if not cur_line and ("shared dependencies" in norm or "anti-duplication" in norm):
            cur_line = line_no
            cur_level = level
            cur_body = []

    n = len(lines)
    idx = 0
    while idx < n:
        line_no = idx + 1
        line = lines[idx]
        if in_fence:
            close_re = re.compile(
                r"^[ ]{0,3}" + re.escape(fence_char) + "{" + str(fence_len) + r",}[ \t]*$"
            )
            if close_re.match(line):
                in_fence = False
            if cur_line:
                cur_body.append(line)
            idx += 1
            continue

        fm = FENCE_OPEN_RE.match(line)
        if fm:
            marker, rest = fm.group(1), fm.group(2)
            if marker[0] != "`" or "`" not in rest:
                in_fence = True
                fence_char = marker[0]
                fence_len = len(marker)
                if cur_line:
                    cur_body.append(line)
                idx += 1
                continue

        am = re.match(r"^[ ]{0,3}(#{1,6})[ \t]+(.+?)[ \t]*#*[ \t]*$", line)
        if am:
            handle_heading(line_no, len(am.group(1)), am.group(2).strip())
            idx += 1
            continue

        # Check Setext heading (non-empty text line followed by === or --- underline).
        if line.strip() and idx + 1 < n and SETEXT_UNDERLINE_RE.match(lines[idx + 1]):
            underline = lines[idx + 1].strip()
            level = 1 if underline.startswith("=") else 2
            handle_heading(line_no, level, line.strip())
            idx += 2
            continue

        if cur_line:
            cur_body.append(line)
        idx += 1

    close_section()

    if not sections:
        return [
            (
                agents_rel,
                1,
                "agents-shared-deps",
                "AGENTS.md is missing a '## Shared Dependencies & Anti-Duplication (eshu-sdk & eshu-parser)' section documenting current shared modules, as-needed eshu-sdk/* and eshu-parser usage, and repo boundary exclusions",
            )
        ]

    for _, body_lines in sections:
        body_text = "\n".join(body_lines).strip()
        if body_text and SHARED_DEP_REF_RE.search(body_text):
            return []

    return [
        (
            agents_rel,
            sections[0][0],
            "agents-shared-deps",
            "AGENTS.md Shared Dependencies section body must reference canonical shared modules (eshu-sdk and/or eshu-parser)",
        )
    ]


def main() -> int:
    root = os.environ.get("DOCS_CHECK_ROOT", ".") or "."
    if not os.path.isdir(root):
        print(f"error: root directory does not exist: {root}", file=sys.stderr)
        return 2
    root_real = os.path.realpath(root)

    require_readme = parse_bool("REQUIRE_README", True)
    require_agents_md = parse_bool("REQUIRE_AGENTS_MD", True)
    require_telemetry_doc = parse_bool("REQUIRE_TELEMETRY_DOC", True)
    require_doc_go = parse_bool("REQUIRE_DOC_GO", True)
    do_links = parse_bool("CHECK_LINKS", True)
    do_manifest = parse_bool("CHECK_MANIFEST", True)
    require_shared_deps = parse_bool("REQUIRE_SHARED_DEPS_SECTION", False)
    skip_patterns = parse_skip_paths(os.environ.get("DOCS_CHECK_SKIP_PATHS", ""))

    findings: list[tuple[str, int, str, str]] = []
    findings.extend(
        check_required_docs(
            root_real, require_readme, require_agents_md, require_telemetry_doc
        )
    )
    if do_links:
        findings.extend(check_markdown_links(root_real, skip_patterns))
    if require_doc_go:
        findings.extend(check_doc_go_coverage(root_real, skip_patterns))
    if do_manifest:
        findings.extend(check_manifest(root_real, skip_patterns))
    if require_shared_deps:
        findings.extend(check_shared_deps_section(root_real))

    if findings:
        in_gha = os.environ.get("GITHUB_ACTIONS") == "true"
        for path, line_no, rule, message in findings:
            print(f"{path}:{line_no}: [{rule}] {message}", file=sys.stderr)
            if in_gha:
                print(f"::error file={path},line={line_no}::[{rule}] {message}")
        return 1

    print("docs-check: clean")
    return 0


sys.exit(main())
DOCS_CHECK_EOF

DOCS_CHECK_ROOT="$root" \
REQUIRE_README="$require_readme" \
REQUIRE_AGENTS_MD="$require_agents_md" \
REQUIRE_TELEMETRY_DOC="$require_telemetry_doc" \
REQUIRE_DOC_GO="$require_doc_go" \
CHECK_LINKS="$check_links" \
CHECK_MANIFEST="$check_manifest" \
REQUIRE_SHARED_DEPS_SECTION="$require_shared_deps_section" \
DOCS_CHECK_SKIP_PATHS="$skip_paths" \
python3 "$checker"
