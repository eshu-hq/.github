# Security Policy

This policy is the organization-wide default for `eshu-hq` repositories.
A repository with its own `SECURITY.md` follows that file instead.

## Supported Versions

Security fixes target the latest release only.

| Version | Supported |
| ------- | --------- |
| Latest  | Yes       |
| Older   | No        |

## Reporting a Vulnerability

Do not open a public GitHub issue for security problems.

Report privately through GitHub Private Vulnerability Reporting:

- For `eshu-hq/eshu`, use
  [Private Vulnerability Reporting for `eshu-hq/eshu`](https://github.com/eshu-hq/eshu/security/advisories/new).
- For any other `eshu-hq` repository, use that repository's Security tab
  when private reporting is enabled there. If it is not enabled, use the
  `eshu-hq/eshu` channel above and name the affected repository.

Include the impact, reproduction steps, affected components, and any
suggested mitigation.

## Response SLAs

We track every private vulnerability report against the following target
response times:

| Milestone | Target SLA |
| --- | --- |
| Initial acknowledgement | Within 2 business days |
| Triage and initial severity assessment | Within 5 business days |
| Status updates while remediation is active | At least every 7 business days |

Remediation and coordinated disclosure timelines depend on severity and
complexity:

- **Critical and High severity:** Prioritized for an expedited patch release
  (target within 14-30 days of triage confirmation).
- **Moderate and Low severity:** Scheduled for the next regular release cycle
  (target within 60-90 days of triage confirmation).
- **Coordinated disclosure:** Public advisories are published after a fix is
  released, or after a mutually agreed 90-day disclosure window from triage
  confirmation if remediation takes longer.

## Disclosure Guidelines

- Do not publicly disclose an issue before a fix is released or the agreed
  disclosure window expires.
- Avoid testing in ways that could harm users, systems, or data.
- Report in good faith with enough detail to reproduce the issue.
