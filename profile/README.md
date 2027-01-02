# Eshu

**Eshu is a self-hosted context graph. It answers "what breaks if we change
this, who owns it, and how do we know?" across your code, infrastructure,
docs, and incidents, with the evidence attached.**

> **Status:** Eshu is early 0.x software (pre-1.0). Pin release and chart versions and
> check [Maturity at a glance](https://github.com/eshu-hq/eshu#maturity-at-a-glance)
> before deploying.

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
| Read the full documentation | [docs.geteshu.com](https://docs.geteshu.com/) |
| Try Eshu on a repo or a seeded demo | [Eshu README and Quickstart](https://github.com/eshu-hq/eshu#quickstart) |
| Understand the architecture (no install) | [Architecture overview](https://github.com/eshu-hq/eshu/blob/main/docs/public/architecture.md) |
| Understand what Eshu is for, in plain English | [Why Eshu](https://github.com/eshu-hq/eshu/blob/main/docs/public/why-eshu.md) |
| Look up a term | [Glossary](https://github.com/eshu-hq/eshu/blob/main/docs/public/glossary.md) |
| Find which repo owns what | [Repository Map](https://github.com/eshu-hq/eshu/blob/main/REPOSITORIES.md) |
| Read the product site | [geteshu.com](https://geteshu.com) |
| Run it for your team | [`eshu-deploy`](https://github.com/eshu-hq/eshu-deploy) |

**Compose or Helm?** Use Docker Compose for local evaluation on a laptop. Use
the Helm chart for shared team and pilot cluster deployments. Both live in
[`eshu-deploy`](https://github.com/eshu-hq/eshu-deploy). Neo4j is the
supported graph backend for deployed installs, alongside PostgreSQL.

## System context

```mermaid
flowchart LR
  Dev["Developers and Operators"] -->|"Query via CLI, HTTP API, Console"| Eshu["Eshu Context Graph\n(Sync, parse, reduce, project, query)"]
  AI["AI Assistants\n(Claude, Cursor, VS Code, Codex)"] -->|"Query via MCP"| Eshu
  Eshu -->|"Read via git and read-only collectors"| Ext["External Systems\n(Repos, cloud, Kubernetes, CI/CD, security, observability)"]
  Eshu -->|"Store facts, queues, read models"| PG[("PostgreSQL")]
  Eshu -->|"Project and query graph truth"| Neo4j[("Neo4j")]
```

## How to read an answer

Every answer carries a truth label and a freshness state, so missing
evidence is reported, not invented:

| Label | Plain-English meaning |
| --- | --- |
| `exact` | Read straight from authoritative graph truth, such as a parsed call or a declared deployment. |
| `derived` | Computed deterministically by linking indexed evidence. |
| `partial` | Eshu hit its work budget before proving the answer complete. You get the first rows plus a cursor to continue. |
| `fallback` | A useful lead from exploratory evidence, not authoritative for the question. |

Missing data is reported as `missing_evidence` rather than invented, and
disabled or unavailable capabilities refuse with error code
`unsupported_capability` instead of guessing.

See [Truth labels](https://github.com/eshu-hq/eshu/blob/main/docs/public/reference/truth-label-protocol.md)
for the exact contract.

## How Eshu is built

Built 100% with AI, directed by a human maintainer who owns the architecture,
the data model, and every release decision. Quality is enforced by CI checks
and review gates: golden corpora, independent cross-provider review,
regression tests before bug fixes, accuracy before speed, no silent fallbacks,
and checks that cannot be bypassed. Read how that works in
[IFA Conformance Platform](https://github.com/eshu-hq/eshu/blob/main/docs/public/concepts/ifa-conformance-platform.md),
[CONTRIBUTING](https://github.com/eshu-hq/eshu/blob/main/CONTRIBUTING.md), and
[eshu-agent-kit](https://github.com/eshu-hq/eshu-agent-kit).

## Ecosystem

The [Repository Map](https://github.com/eshu-hq/eshu/blob/main/REPOSITORIES.md)
is the full, always-current list. This is the short tour.

### Core platform

| Repository | What it does |
| --- | --- |
| [eshu](https://github.com/eshu-hq/eshu) | The context graph: fact storage, reducer, graph projection, and docs. Start here. |
| [eshu-parser](https://github.com/eshu-hq/eshu-parser) | Standalone CGO tree-sitter and structured-file multi-language parser library |
| [eshu-collector-git](https://github.com/eshu-hq/eshu-collector-git) | Standalone Git repository collector that parses files and streams fact frames |
| [eshu-workflow](https://github.com/eshu-hq/eshu-workflow) | Standalone workflow planning and scheduling service |
| [eshu-webhook](https://github.com/eshu-hq/eshu-webhook) | Takes in and verifies webhooks when something changes |
| [eshu-scanner-worker](https://github.com/eshu-hq/eshu-scanner-worker) | Runs security scanners and emits what they find as facts |

### Local, CLI, query, and AI interfaces

`eshu-api` reads PostgreSQL and Neo4j directly. `eshu-mcp`, `eshu-cli`, and
[`eshu-console`](https://github.com/eshu-hq/eshu-console) all query `eshu-api`.

Three boundaries are worth stating plainly, because the names sound similar:

- **`eshu-cli`** is the standalone command-line client for hosted and local
  workflows: `query`, `demo`, `first-run`, `mcp`, `eshu local mcp`,
  `docs verify`, and `vuln-scan`.
- **`eshu-admin`**, built from core `eshu` at `go/cmd/eshu-admin`, handles
  operator, cluster, graph, and storage administration. It ships alongside
  the core `eshu` service binaries (`bootstrap-index`,
  `bootstrap-data-plane`, `ingester`, `reducer`, `derived-planner`, and
  `collector-component-extension`). Core `eshu` does not ship a `./cmd/eshu`
  or `./cmd/core-api` binary.
- **`eshu-local`** is the standalone zero-Docker local indexer: it builds a
  SQLite code graph on one machine and serves it over stdio MCP for
  single-machine and coding-agent workflows. `eshu-cli` exposes the same
  engine through `eshu local mcp`.

| Repository | What it does |
| --- | --- |
| [eshu-api](https://github.com/eshu-hq/eshu-api) | The HTTP API: authentication, versioned routes, and read models over the graph |
| [eshu-console](https://github.com/eshu-hq/eshu-console) | The Eshu Console web app for exploring the graph, findings, and capability matrix over `eshu-api` |
| [eshu-mcp](https://github.com/eshu-hq/eshu-mcp) | The MCP server that gives AI assistants read-only Eshu tools |
| [eshu-cli](https://github.com/eshu-hq/eshu-cli) | Standalone command-line client for hosted and local workflows: `query`, `demo`, `first-run`, `mcp`, `eshu local mcp`, `docs verify`, and `vuln-scan` |
| [eshu-local](https://github.com/eshu-hq/eshu-local) | Standalone zero-Docker local SQLite code-graph indexer and stdio MCP engine for single-machine and coding-agent workflows |
| [eshu-extension-host](https://github.com/eshu-hq/eshu-extension-host) | Runs approved extension collectors safely |
| [eshu-automations](https://github.com/eshu-hq/eshu-automations) | Security automations, webhook sinks, and a Slack bot built on Eshu's read-only APIs |

### Collectors: 23 in total

Each collector observes one outside system and emits facts; Eshu links them
into the graph. Collectors never write to the systems they read. The count
breaks down three ways: 1 core Git collector (`eshu-collector-git`, listed
under Core platform above), 21 optional read-only collectors below, and 1
experimental collector after the table. That makes 23 collectors in total.
Optional collectors stay off until you enable them and add credentials.

| Area | Collectors |
| --- | --- |
| Cloud and infrastructure (6) | [AWS](https://github.com/eshu-hq/eshu-collector-aws-cloud) · [Azure](https://github.com/eshu-hq/eshu-collector-azure-cloud) · [Google Cloud](https://github.com/eshu-hq/eshu-collector-gcp-cloud) · [Kubernetes](https://github.com/eshu-hq/eshu-collector-kubernetes-live) · [Terraform state](https://github.com/eshu-hq/eshu-collector-terraform-state) · [Vault](https://github.com/eshu-hq/eshu-collector-vault-live) |
| Security and supply chain (5) | [OCI registry](https://github.com/eshu-hq/eshu-collector-oci-registry) · [Package registry](https://github.com/eshu-hq/eshu-collector-package-registry) · [SBOM and attestation](https://github.com/eshu-hq/eshu-collector-sbom-attestation) · [Security alerts](https://github.com/eshu-hq/eshu-collector-security-alerts) · [Vulnerability intelligence](https://github.com/eshu-hq/eshu-collector-vulnerability-intelligence) |
| Delivery, knowledge, and operations (6) | [CI/CD runs](https://github.com/eshu-hq/eshu-collector-cicd-run) · [Jira](https://github.com/eshu-hq/eshu-collector-jira) · [Confluence](https://github.com/eshu-hq/eshu-collector-confluence) · [PagerDuty](https://github.com/eshu-hq/eshu-collector-pagerduty) · [Document import](https://github.com/eshu-hq/eshu-collector-document-import) · [Media import](https://github.com/eshu-hq/eshu-collector-media-import) |
| Observability (4) | [Grafana](https://github.com/eshu-hq/eshu-collector-grafana) · [Prometheus and Mimir](https://github.com/eshu-hq/eshu-collector-prometheus-mimir) · [Loki](https://github.com/eshu-hq/eshu-collector-loki) · [Tempo](https://github.com/eshu-hq/eshu-collector-tempo) |

Experimental, outside those 21 optional collectors:
[Cloudflare](https://github.com/eshu-hq/eshu-collector-cloudflare)
(`eshu-collector-cloudflare`). Expect it to change.

### SDK, deployment, site, testing, and org tooling

| Repository | What it does |
| --- | --- |
| [eshu-sdk](https://github.com/eshu-hq/eshu-sdk) | Shared Go contracts for building your own collector or client |
| [eshu-registry](https://github.com/eshu-hq/eshu-registry) | Community extension registry that compiles reviewed records into a signed index (discovery-only; never grants runtime trust) |
| [eshu-deploy](https://github.com/eshu-hq/eshu-deploy) | Helm chart for shared team and pilot cluster deployments, Docker Compose for local evaluation, and GitOps examples |
| [eshu-e2e](https://github.com/eshu-hq/eshu-e2e) | End-to-end tests that exercise the whole platform together |
| [eshu-website](https://github.com/eshu-hq/eshu-website) | The public marketing website (`geteshu.com`) |
| [eshu-agent-kit](https://github.com/eshu-hq/eshu-agent-kit) | Shared skills, rules, and hooks for working on Eshu with AI agents |
| [.github](https://github.com/eshu-hq/.github) | Organization defaults, reusable Go CI, and shared lint config |

## Community

- [Code of Conduct](https://github.com/eshu-hq/.github/blob/main/CODE_OF_CONDUCT.md)
- [Support](https://github.com/eshu-hq/.github/blob/main/SUPPORT.md): where
  to ask questions and file bugs
- [Security policy](https://github.com/eshu-hq/.github/blob/main/SECURITY.md):
  report vulnerabilities privately, never in a public issue
