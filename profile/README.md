# Eshu

**Eshu is a self-hosted context graph. It answers "what breaks if we change
this, who owns it, and how do we know?" across your code, infrastructure,
docs, and incidents, with the evidence attached.**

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

## Start here

| If you want to... | Go to |
| --- | --- |
| Try Eshu on a repo or a seeded demo | [Eshu README and Quickstart](https://github.com/eshu-hq/eshu#quickstart) |
| Understand what Eshu is for, in plain English | [Why Eshu](https://github.com/eshu-hq/eshu/blob/main/docs/public/why-eshu.md) |
| Look up a term | [Glossary](https://github.com/eshu-hq/eshu/blob/main/docs/public/glossary.md) |
| Find which repo owns what | [Repository Map](https://github.com/eshu-hq/eshu/blob/main/REPOSITORIES.md) |
| Read the product site | [geteshu.com](https://geteshu.com) |
| Run it for your team | [`eshu-deploy`](https://github.com/eshu-hq/eshu-deploy) |

**Compose or Helm?** Use Docker Compose for local evaluation on a laptop. Use
the Helm chart for shared team and production deployments. Both live in
[`eshu-deploy`](https://github.com/eshu-hq/eshu-deploy). Neo4j is the
supported graph backend for deployed installs, alongside PostgreSQL.

## How to read an answer

Every answer carries a truth label and a freshness state, so missing
evidence is reported, not invented:

| Label | Plain-English meaning |
| --- | --- |
| `exact` | Directly observed in source, with the evidence attached |
| `derived` | Inferred from linked evidence; the chain of evidence is shown |
| `partial` | Some of the evidence is missing; the answer says what is not covered |
| `fallback` | A weaker method answered because the stronger one was unavailable |
| `unsupported` | Eshu cannot answer this yet, and says so instead of guessing |

## How Eshu is built

Eshu is built with AI coding agents under explicit engineering rigor:
regression tests before bug fixes, accuracy before speed, no silent
fallbacks, and checks that cannot be bypassed. Read how that works in
[CONTRIBUTING](https://github.com/eshu-hq/eshu/blob/main/CONTRIBUTING.md) and
[Code with agents](https://github.com/eshu-hq/eshu/blob/main/docs/public/guides/coding-with-agents.md).

## Ecosystem

The [Repository Map](https://github.com/eshu-hq/eshu/blob/main/REPOSITORIES.md)
is the full, always-current list. This is the short tour.

### Core platform

| Repository | What it does |
| --- | --- |
| [eshu](https://github.com/eshu-hq/eshu) | The context graph: parsers, reducer, graph projection, Console, and docs. Start here. |
| [eshu-ingester](https://github.com/eshu-hq/eshu-ingester) | Intake of facts into the pipeline. An early skeleton today, not a running service yet. |
| [eshu-workflow](https://github.com/eshu-hq/eshu-workflow) | Schedules collectors and hands out their work. Being extracted from the core. |
| [eshu-webhook](https://github.com/eshu-hq/eshu-webhook) | Takes in and verifies webhooks when something changes |
| [eshu-scanner-worker](https://github.com/eshu-hq/eshu-scanner-worker) | Runs security scanners and emits what they find as facts |

### Query and AI interfaces

`eshu-api` reads PostgreSQL and Neo4j directly. `eshu-mcp`, `eshu-cli`, and the
Console (source in `eshu`) all query `eshu-api`.

| Repository | What it does |
| --- | --- |
| [eshu-api](https://github.com/eshu-hq/eshu-api) | The HTTP API: authentication, versioned routes, and read models over the graph |
| [eshu-mcp](https://github.com/eshu-hq/eshu-mcp) | The MCP server that gives AI assistants read-only Eshu tools |
| [eshu-cli](https://github.com/eshu-hq/eshu-cli) | The standalone command-line client for a remote Eshu API. The local `demo` and `graph` commands stay in the core `eshu` binary while extraction completes. |
| [eshu-extension-host](https://github.com/eshu-hq/eshu-extension-host) | Runs approved extension collectors safely |
| [eshu-automations](https://github.com/eshu-hq/eshu-automations) | Security automations, webhook sinks, and a Slack bot built on Eshu's read-only APIs |

### 19 optional read-only collectors

Each collector observes one outside system and emits facts; Eshu links them
into the graph. Collectors never write to the systems they read. Optional
collectors stay off until you enable them and add credentials.

| Area | Collectors |
| --- | --- |
| Cloud and infrastructure | [AWS](https://github.com/eshu-hq/eshu-collector-aws-cloud) · [Azure](https://github.com/eshu-hq/eshu-collector-azure-cloud) · [Google Cloud](https://github.com/eshu-hq/eshu-collector-gcp-cloud) · [Kubernetes](https://github.com/eshu-hq/eshu-collector-kubernetes-live) · [Terraform state](https://github.com/eshu-hq/eshu-collector-terraform-state) · [Vault](https://github.com/eshu-hq/eshu-collector-vault-live) |
| Security and supply chain | [OCI registry](https://github.com/eshu-hq/eshu-collector-oci-registry) · [Package registry](https://github.com/eshu-hq/eshu-collector-package-registry) · [SBOM and attestation](https://github.com/eshu-hq/eshu-collector-sbom-attestation) · [Security alerts](https://github.com/eshu-hq/eshu-collector-security-alerts) · [Vulnerability intelligence](https://github.com/eshu-hq/eshu-collector-vulnerability-intelligence) |
| Delivery and operations | [CI/CD runs](https://github.com/eshu-hq/eshu-collector-cicd-run) · [Jira](https://github.com/eshu-hq/eshu-collector-jira) · [Confluence](https://github.com/eshu-hq/eshu-collector-confluence) · [PagerDuty](https://github.com/eshu-hq/eshu-collector-pagerduty) |
| Observability | [Grafana](https://github.com/eshu-hq/eshu-collector-grafana) · [Prometheus and Mimir](https://github.com/eshu-hq/eshu-collector-prometheus-mimir) · [Loki](https://github.com/eshu-hq/eshu-collector-loki) · [Tempo](https://github.com/eshu-hq/eshu-collector-tempo) |

Experimental, outside those 19: [Cloudflare](https://github.com/eshu-hq/eshu-collector-cloudflare)
(`eshu-collector-cloudflare`). Expect it to change.

### SDK, deployment, and experimental

| Repository | What it does |
| --- | --- |
| [eshu-sdk](https://github.com/eshu-hq/eshu-sdk) | Shared Go contracts for building your own collector or client |
| [eshu-deploy](https://github.com/eshu-hq/eshu-deploy) | Helm chart for shared and production deployments, Docker Compose for local evaluation, and GitOps examples |
| [eshu-agent-kit](https://github.com/eshu-hq/eshu-agent-kit) | Shared skills, rules, and hooks for working on Eshu with AI agents |
| [.github](https://github.com/eshu-hq/.github) | Organization defaults, reusable Go CI, and shared lint config |

## Community

- [Code of Conduct](https://github.com/eshu-hq/.github/blob/main/CODE_OF_CONDUCT.md)
- [Support](https://github.com/eshu-hq/.github/blob/main/SUPPORT.md): where
  to ask questions and file bugs
- [Security policy](https://github.com/eshu-hq/.github/blob/main/SECURITY.md):
  report vulnerabilities privately, never in a public issue
