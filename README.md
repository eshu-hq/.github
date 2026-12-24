# eshu-hq/.github

Shared reusable Go CI for Eshu collectors and `eshu-sdk` (versioned, pinned).

- Reusable lanes: `.github/workflows/go-collector-ci.yml` (`workflow_call`).
- Org lint config: `.golangci.yml` (golangci-lint v2.12.2; govet,
  staticcheck — subsumes gosimple in v2 — ineffassign, unused, errcheck;
  formatter gofumpt).
- Stable job names (frozen): `lint`, `test`, `race`, `shell`, `image`,
  `boundary`, `govulncheck`, `gosec`, `actionlint`, `ci-complete`.
  Only `ci-complete` is required.
- Rules: whole-repo lint to zero, no baselines; one exclusion = one reason +
  one linked issue; `COVERAGE_FLOOR` only rises; 500-line cap via `wc -l`.

Caller (each collector `ci.yml`): paths-filter `changes` job, then

```yaml
jobs:
  go-ci:
    uses: eshu-hq/.github/.github/workflows/go-collector-ci.yml@<peeled-SHA> # v2
    with:
      coverage-floor: 90.5
      go-version-file: go.mod
      run-image: true
      image-tag: my-collector:ci
```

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
    uses: eshu-hq/.github/.github/workflows/go-multi-module-ci.yml@v2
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

- `go test -timeout` for `test` and `race` (single-module entrypoint). Go's
  own default is 10 minutes per test binary, and a race run on a slow runner
  can pass it. Inputs: `test-timeout` (default `9m`, under the 10-minute
  `test` job limit) and `race-test-timeout` (default `13m`). The `race` job
  limit is 25 minutes. Checkout, setup-go, the optional Postgres bootstrap,
  the race compile and the coverage upload run outside `-timeout`, so the
  race validate step rejects a `race-test-timeout` above `21m`, which keeps 4
  minutes of room under the job limit. `job_limit_min` in that step must
  equal the job's `timeout-minutes`; `selftest/check-timeouts.sh` fails when
  they differ. Format: a whole number plus `s`, `m` or `h`; the validate step
  (the second step of the lane, after checkout and before setup-go) fails on
  anything else. A hang usually ends in Go's goroutine dump instead of an
  opaque job cancel. Usually, not always: on a cold cache the setup and
  compile time can eat the room and the job cancel can fire first. Callers
  that set nothing get the defaults. Proof: `selftest/check-timeouts.sh`.
  `go-multi-module-ci.yml` is unchanged: its `go test` and `go test -race`
  still run with Go's default 10-minute limit (follow-up:
  eshu-hq/.github#16).

```yaml
    with:
      race-test-timeout: 20m
```

## Community-health defaults

GitHub serves the files below as organization-wide defaults for every
`eshu-hq` repository that does not carry its own copy:

- [`SECURITY.md`](SECURITY.md) — report vulnerabilities privately through
  GitHub Private Vulnerability Reporting; never open a public issue.
- [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) — Contributor Covenant v2.1.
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
