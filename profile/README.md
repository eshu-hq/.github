# Eshu

**A self-hosted context graph that maps your code, infrastructure, and
ownership, with the evidence behind every link, so engineers and AI agents
can answer questions instead of guessing.**

Eshu reads your repositories, docs, deployment config, cloud inventory,
packages, incidents, and runtime signals. It links what it finds into one
graph: a function links to its callers, a service links to what deploys it
and who owns it, and every link keeps the evidence that supports it. You
query that graph from the CLI, the HTTP API, the Console, or any MCP client
such as Claude, Cursor, VS Code, or Codex.

Ask things like:

- "Who calls this function across every repo?"
- "Which deployed images contain this vulnerable package, and what owns them?"
- "What breaks if I change this Terraform module?"

Every answer carries a truth label (`exact`, `derived`, `partial`,
`fallback`, or `unsupported`) and a freshness state, so missing evidence is
reported, not invented.

[Website](https://geteshu.com) ·
[Main repository](https://github.com/eshu-hq/eshu) ·
[Deploy](https://github.com/eshu-hq/eshu-deploy)

## Quickstart

Start in [`eshu-hq/eshu`](https://github.com/eshu-hq/eshu#quickstart). It
covers connecting an AI assistant to a local repo and booting a seeded demo
organization with zero credentials.

To run Eshu as a shared service with Docker Compose or Helm, use
[`eshu-hq/eshu-deploy`](https://github.com/eshu-hq/eshu-deploy).

## Ecosystem

### Core

| Repository | What it does |
| --- | --- |
| [eshu](https://github.com/eshu-hq/eshu) | The context graph: parsers, reducer, Console, and docs |
| [eshu-ingester](https://github.com/eshu-hq/eshu-ingester) | Intake orchestration for facts entering the pipeline |
| [eshu-scanner-worker](https://github.com/eshu-hq/eshu-scanner-worker) | Scanner execution and worker lifecycle |
| [eshu-workflow](https://github.com/eshu-hq/eshu-workflow) | Workflow planning and scheduling |
| [eshu-webhook](https://github.com/eshu-hq/eshu-webhook) | Webhook admission and normalization |

### Query and interfaces

| Repository | What it does |
| --- | --- |
| [eshu-api](https://github.com/eshu-hq/eshu-api) | HTTP API and read models over the graph |
| [eshu-mcp](https://github.com/eshu-hq/eshu-mcp) | MCP server for AI assistants |
| [eshu-cli](https://github.com/eshu-hq/eshu-cli) | Command-line client |
| [eshu-extension-host](https://github.com/eshu-hq/eshu-extension-host) | Trusted, bounded execution host for extensions |
| [eshu-automations](https://github.com/eshu-hq/eshu-automations) | Security automations, webhook sinks, and a Slack bot |

### SDK

| Repository | What it does |
| --- | --- |
| [eshu-sdk](https://github.com/eshu-hq/eshu-sdk) | Public collector protocol and fact-schema contracts for building your own collector |

### Collectors

Collectors are read-only. Each one observes an outside system and emits
facts; Eshu links them into the graph. Optional collectors stay off until
you enable them and add credentials.

| Area | Collectors |
| --- | --- |
| Cloud and infrastructure | [AWS](https://github.com/eshu-hq/eshu-collector-aws-cloud) · [Azure](https://github.com/eshu-hq/eshu-collector-azure-cloud) · [Google Cloud](https://github.com/eshu-hq/eshu-collector-gcp-cloud) · [Cloudflare](https://github.com/eshu-hq/eshu-collector-cloudflare) · [Kubernetes](https://github.com/eshu-hq/eshu-collector-kubernetes-live) · [Terraform state](https://github.com/eshu-hq/eshu-collector-terraform-state) · [Vault](https://github.com/eshu-hq/eshu-collector-vault-live) |
| Security and supply chain | [OCI registry](https://github.com/eshu-hq/eshu-collector-oci-registry) · [Package registry](https://github.com/eshu-hq/eshu-collector-package-registry) · [SBOM and attestation](https://github.com/eshu-hq/eshu-collector-sbom-attestation) · [Security alerts](https://github.com/eshu-hq/eshu-collector-security-alerts) · [Vulnerability intelligence](https://github.com/eshu-hq/eshu-collector-vulnerability-intelligence) |
| Delivery and operations | [CI/CD runs](https://github.com/eshu-hq/eshu-collector-cicd-run) · [Jira](https://github.com/eshu-hq/eshu-collector-jira) · [Confluence](https://github.com/eshu-hq/eshu-collector-confluence) · [PagerDuty](https://github.com/eshu-hq/eshu-collector-pagerduty) |
| Observability | [Grafana](https://github.com/eshu-hq/eshu-collector-grafana) · [Prometheus and Mimir](https://github.com/eshu-hq/eshu-collector-prometheus-mimir) · [Loki](https://github.com/eshu-hq/eshu-collector-loki) · [Tempo](https://github.com/eshu-hq/eshu-collector-tempo) |

### Deploy and tooling

| Repository | What it does |
| --- | --- |
| [eshu-deploy](https://github.com/eshu-hq/eshu-deploy) | Helm chart, Docker Compose, and GitOps examples |
| [eshu-agent-kit](https://github.com/eshu-hq/eshu-agent-kit) | Shared skills, rules, and hooks for working on Eshu with AI agents |
| [.github](https://github.com/eshu-hq/.github) | Organization defaults, reusable Go CI, and shared lint config |

## Community

- [Code of Conduct](https://github.com/eshu-hq/.github/blob/main/CODE_OF_CONDUCT.md)
- [Support](https://github.com/eshu-hq/.github/blob/main/SUPPORT.md): where
  to ask questions and file bugs
- [Security policy](https://github.com/eshu-hq/.github/blob/main/SECURITY.md):
  report vulnerabilities privately, never in a public issue
