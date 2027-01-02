# eshu-hq/.github

Shared reusable Go CI for Eshu collectors and `eshu-sdk` (versioned, pinned).

This repository is the organization's shared-defaults home. It carries the
[organization profile](profile/README.md) that GitHub shows for `eshu-hq`,
the community-health defaults every repository inherits, the shared lint
config, and the reusable CI workflows that collectors, the SDK, and the
deploy repo call instead of copying lane bodies. For product documentation,
start at [docs.geteshu.com](https://docs.geteshu.com/); for the org tour,
read the [organization profile](profile/README.md).

```mermaid
flowchart TB
  Repo["eshu-hq/.github (this repository)"]
  Repo --> Defaults["Shared defaults: profile README, community-health files, issue and PR templates, lint config"]
  Repo --> Single["go-collector-ci.yml: single-module Go CI"]
  Repo --> Multi["go-multi-module-ci.yml: multi-module Go CI"]
  Repo --> Deploy["deploy-ci.yml: deploy lane CI"]
  Repo --> Guards["docs-check.yml, public-hygiene.yml, and check-no-tracker-leaks.yml: doc and hygiene guards"]
  Repo --> Proof["selftest suites and live caller workflows prove every reusable lane"]
  Single --> Callers["Caller repositories pin a peeled commit SHA and keep only path filters plus hooks"]
  Multi --> Callers
  Deploy --> Callers
  Guards --> Callers
  Defaults --> Org["Organization landing page, inherited community-health defaults, and shared lint config"]
```

- Reusable lanes: `.github/workflows/go-collector-ci.yml` (`workflow_call`).
- Org lint config: `.golangci.yml` (golangci-lint v2.12.2; govet,
  staticcheck — subsumes gosimple in v2 — ineffassign, unused, errcheck;
  formatter gofumpt).
- Stable job names (frozen): `lint`, `test`, `race`, `shell`, `image`,
  `boundary`, `conformance`, `govulncheck`, `gosec`, `actionlint`,
  `docs-check`, `public-hygiene`, `ci-complete`.
  Only `ci-complete` is required.
- Rules: whole-repo lint to zero, no baselines; one exclusion = one reason +
  one linked issue; `COVERAGE_FLOOR` only rises; 500-line cap via `wc -l`.

Caller (each collector `ci.yml`): paths-filter `changes` job, then

```yaml
jobs:
  go-ci:
    uses: eshu-hq/.github/.github/workflows/go-collector-ci.yml@<peeled-SHA> # v3
    with:
      coverage-floor: 90.5
      go-version-file: go.mod
      run-image: true
      image-tag: my-collector:ci
```

v3 parity hooks over v2 (all 10 stable job/context
names unchanged):

- **Caller-observable per-lane results (`workflow_call.outputs`)**:
  `go-collector-ci.yml` exports `lint-result`, `test-result`, `race-result`,
  `shell-result`, `image-result`, `boundary-result`, `conformance-result`,
  `govulncheck-result`, `gosec-result`, `actionlint-result`,
  `docs-check-result`, `public-hygiene-result`, and `ci-complete-result` via
  an always-succeeding `lane-results` job (depends on `ci-complete` so it
  never delays the required `ci-complete` check). Because `lane-results` exits
  0 even when a scan lane and `ci-complete` fail, a caller's scheduled job can
  file or update per-scan findings issues with no inline scan bodies:

```yaml
jobs:
  go-ci:
    uses: eshu-hq/.github/.github/workflows/go-collector-ci.yml@<peeled-SHA> # v3
    permissions:
      contents: read
      security-events: write # only needed when upload-sarif is true
    with:
      upload-sarif: true
      gosec-fail-on-findings: ${{ github.event_name == 'schedule' }}

  scheduled-findings:
    needs: [go-ci]
    if: failure() && github.event_name == 'schedule'
    runs-on: ubuntu-latest
    permissions:
      contents: read
      issues: write
    env:
      GH_TOKEN: ${{ github.token }}
      GOVULNCHECK_RESULT: ${{ needs.go-ci.outputs.govulncheck-result }}
      GOSEC_RESULT: ${{ needs.go-ci.outputs.gosec-result }}
    steps:
      - name: file or update per-scan findings issues
        run: |
          for scan in govulncheck gosec; do
            val=$([ "$scan" = govulncheck ] && printf '%s' "$GOVULNCHECK_RESULT" || printf '%s' "$GOSEC_RESULT")
            [ "$val" = failure ] || continue
            title="[security] scheduled ${scan} findings"
            body="Scheduled ${scan} lane failed on ${{ github.sha }} (run ${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }})."
            open=$(gh issue list --search "$title in:title" --state open --json number --jq '.[0].number')
            if [ -n "$open" ] && [ "$open" != "null" ]; then
              gh issue comment "$open" --body "$body"
            else
              gh issue create --title "$title" --label security --body "$body"
            fi
          done
```

- **Opt-in Security-tab SARIF upload (`upload-sarif`)**: boolean input,
  default `false`. When `true`, `gosec` uploads `gosec.sarif` via
  SHA-pinned `github/codeql-action/upload-sarif` (category
  `gosec-<module>`) after verifying the SARIF is non-empty and before
  `gosec-fail-on-findings` can fail the lane. Fork-safe: the step is gated
  on `inputs.upload-sarif && github.event_name != 'pull_request'`, and
  `gosec` omits job-level `permissions:` while every other lane pins
  `contents: read` (or `{}`), so read-only callers that keep `upload-sarif`
  at `false` pass workflow validation without granting `security-events:
  write`.
- **Optional SDK conformance gate (`conformance`)**: boolean input
  `run-conformance` (default `true`, set by caller path filters for Go and
  fixture changes) plus string input `conformance-command` (default empty,
  which skips the lane). When both are set, the `conformance` job checks out
  the repository, sets up Go via `go-version-file`, passes `cgo-cflags` as
  `CGO_CFLAGS`, and runs `conformance-command` in `working-directory` with a
  10-minute timeout and `contents: read` permissions. Its outcome is wired
  into `ci-complete`, `lane-results`, and `workflow_call.outputs.conformance-result`.
- **Minor v1/in-repo deltas (`git diff --check`, coverage summary)**:
  - `git diff --check`: `lint` already enforces `golangci-lint fmt --diff`
    and `go mod tidy -diff` for Go code; repos that also want whitespace
    and conflict-marker checks across non-Go files can include
    `git diff --check` in `boundary-command` (or a caller job) without
    re-inlining Go lanes.
  - Coverage summary: `race` appends `go tool cover -func=coverage.out |
    tail -n 30` to `$GITHUB_STEP_SUMMARY` and uploads `coverage-<module>`
    (`coverage.out`, 14-day retention) so callers needing a per-package
    breakdown can derive it from the uploaded profile without duplicating
    the race run.

v2 inputs over v1: `go-version-file` (replaces the `go-version`
default); `run-govulncheck`, `run-gosec`, `run-actionlint`,
`run-boundary` path gates; `boundary-command` hook (empty skips);
`image-tag`, `image-context`, `image-command` hooks;
`gosec-fail-on-findings` (fail the gosec lane on findings, on any event;
default false is advisory; the SARIF and log upload even when it fails;
an empty SARIF fails the lane either way); exact tool pins
(`golangci-lint-version`, `govulncheck-version`, `gosec-version`,
`actionlint-version` + `actionlint-sha256`). Callers pin the peeled
commit SHA with a version comment, never the mutable tag.

SDK callers pass `working-directory` per module (`collector`, `factschema`).

- Multi-module matrix entrypoint:
  `.github/workflows/go-multi-module-ci.yml` (`workflow_call`, tag `v2`).
  One call gates N modules with per-module `lint`/`test`/`race` matrix lanes
  plus `generate-check`, `shell`, `govulncheck`, `gosec`, `consumer-compat`,
  `actionlint`, and skip-aware `ci-complete`. Reference semantics: the SDK
  inline `ci.yml` (path-filter skip behavior, `GOWORK=off`, per-module
  `go-version-file` setup, org tool pins). Repo-specific hooks:
  `generate-check-command`, `consumer-compat-command` + `satellite-ref`,
  `tidy-check-command`, `file-cap-command`, `coverage-floors`.

```yaml
jobs:
  go-ci:
    uses: eshu-hq/.github/.github/workflows/go-multi-module-ci.yml@4d01ab90baf5dd77c21cc1ee6bdf701332613449 # v2
    with:
      modules: '["collector", "factschema"]'
      coverage-floors: '{"collector": "85.0", "factschema": "48.3"}'
      generate-check-modules: '["factschema"]'
      satellite-repository: eshu-hq/eshu-collector-kubernetes-live
      satellite-ref: 2ec5ade94f2ccee4401e6c7767b1b5bc4347469d
```

- Selftest: `selftest/check-multi-module.sh` seeds the real embedded
  classifier with RED/GREEN file lists (wired as `multimodule-shape` in
  `selftest.yml`); `selftest-multimodule-caller.yml` executes the reusable
  against `selftest/modules/{alpha,beta}` on every PR and push.

- Opt-in Postgres for `test`/`race` (single-module entrypoint). GitHub job
  `services:` cannot be toggled by an input, so a `postgres bootstrap
  (opt-in)` step runs `docker run` before the tests when `postgres-image` is
  set (empty default = off, lanes unchanged). Inputs: `postgres-image`,
  `postgres-user` (default `postgres`), `postgres-password` (required when
  on; CI-only throwaway), `postgres-db` (default the user),
  `postgres-extra-databases` (comma-separated, created with `CREATE
  DATABASE`). Names must match `^[A-Za-z_][A-Za-z0-9_]*$`. The server listens
  on `localhost:5432`; readiness is a bounded (60 s) TCP `pg_isready` loop
  that dumps container logs on failure. Proofs: `selftest/check-postgres.sh`
  (stub-docker behavior) and `selftest-postgres-caller.yml` (live).

```yaml
    with:
      postgres-image: postgres:18
      postgres-user: claimplane_test
      postgres-password: claimplane_test
      postgres-db: claimplane_test_store
      postgres-extra-databases: claimplane_test_server,claimplane_test_coordinator
```

- `CGO_CFLAGS` for every Go-compiling lane step (single-module entrypoint).
  Reusable-call jobs cannot carry `env:`, so callers whose module closure
  compiles vendored C that only builds under an older C standard pass input
  `cgo-cflags` (default empty = toolchain default, lanes unchanged), applied
  as `CGO_CFLAGS` on the lint vet/lint/fmt, test build/test, race, govulncheck
  scan, gosec scan, and boundary steps. Motivating case: a BSD `bsearch.h`
  vendored under `go-sitter-forest/perl` colliding with the C23 generic
  `bsearch` on newer runners, fixed with `cgo-cflags: '-std=gnu17'`. Proofs:
  `selftest/check-single.sh` (input + per-lane env shape) and
  `selftest-cgo-caller.yml` (live: boundary asserts the value arrived).
  `go-multi-module-ci.yml` is unchanged.

- `go test -timeout` for `test` and `race` (single-module and multi-module
  entrypoints). Go's own default is 10 minutes per test binary, and a race
  run on a slow runner can pass it. Inputs on both `go-collector-ci.yml` and
  `go-multi-module-ci.yml`: `test-timeout` (default `9m`) and
  `race-test-timeout` (default `13m`).
  - `go-collector-ci.yml`: `test` job limit is 10m; `race` job limit is 25m,
    and the validate step rejects `race-test-timeout` above `21m` (4m room).
  - `go-multi-module-ci.yml`: `test` job limit is 15m; `race` job limit is
    20m, and the validate step rejects `race-test-timeout` above `16m` (4m
    room).
  Checkout, setup-go, any optional Postgres bootstrap, the race compile, and
  the coverage upload run outside `-timeout`, so keeping 4 minutes of room
  lets a hang usually end in Go's goroutine dump instead of an opaque job
  cancel (on a cold cache the setup and compile time can still eat the room
  and fire the job cancel first). In each workflow, `job_limit_min` in the
  race validate step must equal the race job's `timeout-minutes`;
  `selftest/check-timeouts.sh` fails when they differ. Format: a whole number
  plus `s`, `m` or `h`; the validate step (second step of the lane, after
  checkout and before setup-go) fails on anything else. Callers that set
  nothing get the defaults. Proof: `selftest/check-timeouts.sh`.

```yaml
    with:
      race-test-timeout: 20m # single-module (max 21m); multi-module max is 16m
```

- Deploy-lane reusable workflow: `.github/workflows/deploy-ci.yml`
  (`workflow_call`). Owns the deploy
  lane bodies behind stable job names (`lint`, `charts`, `compose`,
  `manifests`, `go`, `role-grants-live`, `ci-complete`) plus per-lane
  `workflow_call.outputs` (`lint-result`, `charts-result`, `compose-result`,
  `manifests-result`, `go-result`, `role-grants-live-result`,
  `ci-complete-result`) via an always-succeeding `lane-results` job.
  Callers keep their path-filter `changes` job and any `issues: write`
  scheduled-findings job in-repo while calling `deploy-ci.yml` pinned by
  peeled commit SHA. Inputs: boolean lane gates (`run-lint`, `run-charts`,
  `run-compose`, `run-manifests`, `run-go`, `run-role-grants-live`), tool
  and source pins (`versions-file`, `python-version`, `yamllint-version`,
  `shellcheck-version`, `shellcheck-sha256`, `helm-version`,
  `postgres-image`, `schema-repository`, `schema-ref`, `schema-go-module`,
  `schema-bootstrap-package`), and per-lane `*-command` hooks (defaulting to
  `bash scripts/ci/<lane>.sh`). Proofs: `selftest/check-deploy.sh`,
  `selftest-deploy-caller.yml` (live skip-all + outputs proof), and the
  `actionlint` job in `selftest.yml`.

```yaml
jobs:
  deploy-ci:
    needs: [changes]
    uses: eshu-hq/.github/.github/workflows/deploy-ci.yml@<peeled-SHA>
    with:
      run-lint: ${{ github.event_name != 'pull_request' || needs.changes.outputs.misc == 'true' }}
      run-charts: ${{ github.event_name != 'pull_request' || needs.changes.outputs.charts == 'true' }}
      run-compose: ${{ github.event_name != 'pull_request' || needs.changes.outputs.compose == 'true' }}
      run-manifests: ${{ github.event_name != 'pull_request' || needs.changes.outputs.manifests == 'true' }}
      run-go: ${{ github.event_name != 'pull_request' || needs.changes.outputs.go == 'true' }}
      run-role-grants-live: ${{ github.event_name != 'pull_request' || needs.changes.outputs.charts == 'true' }}
      helm-version: v4.2.3
      schema-ref: 495ec0002259b803b345587b56195fd5782e33f3
```

## Documentation integrity check (`docs-check`)

`scripts/docs-check.sh` and the self-contained reusable workflow
`.github/workflows/docs-check.yml` verify repository documentation integrity
and execute on **docs-only PRs as well as code PRs**:

1. **Relative Markdown link integrity** — every local relative link
   (`[text](path)` or reference link definition, stripping `#anchor` and
   `?query`, ignoring URI schemes, `#fragment`, fenced code blocks, and inline
   code spans) resolves to an existing file or directory inside the repository.
2. **`doc.go` coverage** — every non-test Go package directory (excluding
   `.git/`, `vendor/`, `node_modules/`, `testdata/`, and configured skip paths)
   carries a non-empty `doc.go`.
3. **Required repository docs** — root `README.md`, `AGENTS.md`, and
   `docs/reference/telemetry.md` (each individually toggleable for pure forks,
   library-only repos, or phased rollout).
4. **`manifest.yaml` consistency** (when `manifest.yaml` exists) —
   `telemetry.metricsPrefix` is non-empty lowercase `snake_case` ending with
   `_`, and doc path + section heading pointers (such as
   `README section "Operator signals"` or `docs/reference/telemetry.md#metrics`)
   resolve to an existing file and heading.
5. **Opt-in shared-dependencies section** (`--require-shared-deps-section` /
   `require-shared-deps-section: false` by default) — verifies root `AGENTS.md`
   carries a `Shared Dependencies` or `Anti-Duplication` section whose
   non-commented body references `eshu-sdk` and/or `eshu-parser`.

```bash
bash scripts/docs-check.sh
bash scripts/docs-check.sh --no-telemetry-doc --skip-paths selftest
bash scripts/docs-check.sh --require-shared-deps-section
```

Standalone reusable workflow invocation:

```yaml
jobs:
  docs-check:
    uses: eshu-hq/.github/.github/workflows/docs-check.yml@<peeled-SHA>
    with:
      require-readme: true
      require-agents-md: true
      require-shared-deps-section: false
      require-telemetry-doc: true
      require-doc-go: true
      skip-paths: ''
```

`docs-check` is also wired default-on (`run-docs-check: true`) into
`go-collector-ci.yml`, `go-multi-module-ci.yml`, and `deploy-ci.yml` (gated
independently of Go/deploy path filters so docs-only PRs are never skipped),
with opt-out/opt-in inputs `run-docs-check`, `require-readme`,
`require-agents-md`, `require-shared-deps-section` (default `false`),
`require-telemetry-doc`, `require-doc-go`, and `docs-check-skip-paths`.

**Consumer migration note:** Because downstream callers pin reusable workflows
by immutable 40-hex commit SHA, existing callers are unaffected until they bump
their workflow pin. When bumping a repository that has not yet added root
`AGENTS.md`, `docs/reference/telemetry.md`, or full `doc.go` coverage (or a
pure fork/library-only repository), pass `require-agents-md: false`,
`require-telemetry-doc: false`, `require-doc-go: false`, or
`docs-check-skip-paths` until those files land; strict defaults (`all true`)
are verified end-to-end by `selftest/check-docs-check.sh` (wired as
`docs-check` in `selftest.yml`).

## Public-surface hygiene check (`public-hygiene`)

`scripts/public-hygiene.sh` and the self-contained reusable workflow
`.github/workflows/public-hygiene.yml` scan public-facing repository surfaces
and execute on **docs-only PRs as well as code PRs**.

- **Scanned paths:** `README.md` (and any nested `README.md`),
  `docs/public/**`, `docs/dashboards/**`, and `.github/workflows/**`.
- **Exempt paths:** `CHANGELOG*.md` (case-insensitive), `releases/**` and
  `**/releases/**`, `RELEASE_NOTES*.md` and `*release-notes*`
  (case-insensitive), `.git/**`, `vendor/**`, `node_modules/**`,
  `testdata/**`, binary files, and any comma- or newline-separated
  prefixes/globs passed in `PUBLIC_HYGIENE_SKIP_PATHS` (or `skip-paths` /
  `public-hygiene-skip-paths`).
- **What fails closed:** cryptic internal sprint/epic codes, internal phase
  or gate terminology, raw 3-to-5-digit issue or pull request numbers
  (while stripping CSS, SVG, and dashboard JSON hex colors in color/style
  contexts so styling tokens do not false-positive), and internal AI-session
  shorthand or review trailers.

```bash
bash scripts/public-hygiene.sh
bash scripts/public-hygiene.sh --skip-paths docs/public/archive
```

Standalone reusable workflow invocation:

```yaml
jobs:
  public-hygiene:
    uses: eshu-hq/.github/.github/workflows/public-hygiene.yml@<peeled-SHA>
    with:
      skip-paths: ''
```

`public-hygiene` is also wired default-on (`run-public-hygiene: true`) into
both `go-collector-ci.yml` and `go-multi-module-ci.yml` (gated independently
of Go path filters so docs-only PRs are never skipped), with opt-out inputs
`run-public-hygiene` and `public-hygiene-skip-paths`. In
`go-collector-ci.yml`, its outcome is exported as
`workflow_call.outputs.public-hygiene-result`. Proof:
`selftest/check-public-hygiene.sh` (wired as `public-hygiene` in
`selftest.yml`) and `selftest-public-hygiene-caller.yml`.

## Tracker-leak guard

`scripts/check-no-tracker-leaks.sh` (and the self-contained reusable workflow
`.github/workflows/check-no-tracker-leaks.yml`) fails on **newly added lines**
in Markdown files and Go doc comments that leak internal tracker references or
review-process shorthand (issue/PR numbers, org-repo `#` refs, GitHub
issue/pull URLs, wave/epic labels, internal review/verdict shorthand, and PR
evidence trailers). See `scripts/check-no-tracker-leaks.sh` for the exact rule
list.

History and test paths are allowed: `CHANGELOG*.md`, `releases/`, `decisions/`,
ADRs, bare `//nolint:...` directives with no tracker reference, `*_test.go`,
and `testdata/`. Telemetry coverage ledgers matching
`docs/internal/observability/telemetry-coverage*.md` are allowlisted
specifically for the `no-observability-change` rationale trailer (other tracker
and process leaks remain rejected in those files, and that trailer remains
rejected in all other Markdown files and Go doc comments).

```bash
bash scripts/check-no-tracker-leaks.sh --base origin/main --head HEAD
git diff --unified=0 | bash scripts/check-no-tracker-leaks.sh --stdin
```

Callers can run it from CI via:

```yaml
jobs:
  tracker-leaks:
    uses: eshu-hq/.github/.github/workflows/check-no-tracker-leaks.yml@<peeled-SHA>
```

Optional inputs: `base-ref`, `head-ref`, `fetch-depth` (default `0`), and
`allow-paths-regex`. Proof: `selftest/check-no-tracker-leaks.sh` (wired as
`tracker-leaks` in `selftest.yml`).

## Community-health defaults

GitHub serves the files below as organization-wide defaults for every
`eshu-hq` repository that does not carry its own copy:

- [`SECURITY.md`](SECURITY.md) — report vulnerabilities privately through
  GitHub Private Vulnerability Reporting; never open a public issue.
- [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) — Contributor Covenant v2.1.
- [`CONTRIBUTING.md`](CONTRIBUTING.md) — contribution guidelines, local
  verification expectations, and PR workflow.
- [`SUPPORT.md`](SUPPORT.md) — where to find docs, file issues, and report
  security problems.
- [`PULL_REQUEST_TEMPLATE.md`](PULL_REQUEST_TEMPLATE.md) — default pull
  request body shape.
- [`.github/ISSUE_TEMPLATE/bug_report.yml`](.github/ISSUE_TEMPLATE/bug_report.yml) and
  [`.github/ISSUE_TEMPLATE/feature_request.yml`](.github/ISSUE_TEMPLATE/feature_request.yml)
  — default issue forms.

A repository overrides any default by carrying its own file with the same
name. Note that a repository with any file under `.github/ISSUE_TEMPLATE/`
does not inherit these issue forms, so such repositories carry their own
standard forms alongside their specialized ones.
