# Contributing to eshu-hq

This file is the organization-wide default for `eshu-hq` repositories.
A repository with its own `CONTRIBUTING.md` follows that file instead.

Contributions are welcome. Small, well-scoped pull requests are preferred over
broad refactors.

## Guidelines

- Keep each pull request focused on a single problem or feature.
- Call out follow-up work separately instead of bundling unrelated cleanup.
- Start bug fixes with a regression test that fails before the fix and passes
  after it.
- Add or update tests whenever behavior changes.
- Match the repository's existing layout, conventions, and file-size limits.

## Before Opening a Pull Request

Run the repository's local verification checks before opening a pull request
against `main`. Check the repository's `README.md` or `.github/workflows/`
directory for its exact test and lint commands, and verify there are no
whitespace or conflict-marker issues:

```bash
git diff --check
```

Do not bypass CI checks or git hooks.

## Submitting Changes

1. Fork the repository and create a branch from `main`.
2. Make the smallest change that solves the problem.
3. Run the repository's tests, linters, and `git diff --check`.
4. Commit with a clear message and reference the relevant issue.
5. Open a pull request against `main` describing what changed and how you
   verified it.

## Security

Do not report security vulnerabilities in public issues or pull requests.
Follow [SECURITY.md](https://github.com/eshu-hq/.github/blob/main/SECURITY.md)
and report privately through GitHub Private Vulnerability Reporting.

## Code of Conduct

Participation in `eshu-hq` repositories is governed by the
[Code of Conduct](https://github.com/eshu-hq/.github/blob/main/CODE_OF_CONDUCT.md).

## Maintainer

`eshu-hq` is maintained by Allen Sanabria. GitHub:
[@linuxdynasty](https://github.com/linuxdynasty).
