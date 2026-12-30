# km1 — DevOps Learning Project

[![CI](https://github.com/ryslaw/km1/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ryslaw/km1/actions/workflows/ci.yml)

A small e-commerce-style microservices system used as a hands-on playground for building DevOps skills: containerization, CI/CD, configuration management, infrastructure as code, Kubernetes, and observability — layered incrementally on top of an existing application.

**Status:** actively developed since September 2026 — currently in
[Phase 9: Ansible on real Linux hosts](https://github.com/ryslaw/km1/milestone/10).
Every change is tracked as an [issue](https://github.com/ryslaw/km1/issues?q=is%3Aissue) and delivered through a
[pull request](https://github.com/ryslaw/km1/pulls?q=is%3Apr+is%3Amerged).

## What this project demonstrates

- **Continuous Integration** — every pull request runs ruff, pytest across a four-service matrix, ansible-lint,
  Molecule role tests, ShellCheck and the container image builds; images are pushed to GHCR from `main` only, tagged
  with the commit SHA.
- **GitOps** — Argo CD syncs `k8s/` from `main`; deploying a new version means changing an image tag in a pull
  request, with no `kubectl` command.
- **Kubernetes** — the stack on a local k3d cluster with Traefik Ingress, liveness and readiness probes, and chaos
  endpoints for drilling database outages; next, a multi-node k3s cluster on the lab VMs.
- **Observability** — Prometheus metrics in every service, ServiceMonitors, and a Grafana dashboard kept as code.
- **Infrastructure as Code & configuration management** — the stack on local Docker with Terraform; Ansible run from
  pinned versions against physical Ubuntu hosts, with user accounts and sudo rules managed as code.
- **Least privilege** — no account holds standing super-admin rights: separate operator, auditor and automation
  accounts with a documented [access model](docs/access-model.md), and job-level token permissions in CI.

## Architecture

Four Python services, each independently containerized:

```mermaid
flowchart LR
  client((Client)) --> order[order-service]
  order --> usersvc[user-service]
  order --> product[product-service]
  status[status-page] -. "/health" .-> usersvc & product & order
  usersvc --> udb[(PostgreSQL)]
  product --> pdb[(PostgreSQL)]
  order --> odb[(PostgreSQL)]
```

| Service | Description | Depends on |
|---|---|---|
| `user-service` | User registration and lookup (Postgres-backed) | — |
| `product-service` | Product catalog with stock and reservation | — |
| `order-service` | Places orders: validates the user, reserves stock, computes total | `user-service`, `product-service` |
| `status-page` | Dashboard polling `/health` on the three services above | all of the above |

The endpoints of each service (`/health`, `/livez`, `/metrics`, `/chaos/*`) are described in
[services/README.md](services/README.md#endpoints).

## Delivery pipeline

```mermaid
flowchart LR
  pr["Issue → branch → pull request"] --> ci["GitHub Actions<br/>ruff · pytest · ansible-lint · Molecule · ShellCheck · image build"]
  ci -->|squash merge| main[main]
  main -->|"images tagged with the commit SHA"| ghcr[(GHCR)]
  main -->|"Argo CD watches k8s/"| argo[Argo CD]
  argo --> k8s["Kubernetes cluster<br/>(k3d locally; k3s on the lab VMs next)"]
  ghcr -->|pull| k8s
  k8s --> prom["Prometheus + Grafana"]
```

## Tech stack

- **Language/framework:** Python 3.12, FastAPI, SQLAlchemy
- **Database:** PostgreSQL
- **Containerization:** Docker, Docker Compose
- **CI:** GitHub Actions
- **Configuration management / IaC:** Ansible, Terraform
- **Orchestration:** Kubernetes (k3d locally, k3s on the lab VMs next; Traefik Ingress)
- **Monitoring:** Prometheus, Grafana (kube-prometheus-stack, Helm)
- **GitOps:** Argo CD (Helm)

## Quick start

Requires Docker with the Compose plugin (`docker compose version`).

```
cp .env.example .env    # then fill in your own values
docker compose up --build
```

Open the status dashboard at http://localhost:8000 once all containers report healthy. Debug ports, stopping the
stack and the other ways to run it are described in [Running locally](services/README.md#running-locally) and the
documents below.

## Documentation

Each area is documented next to its code. Run all commands from the repo root unless a document says otherwise.

| Area | Document | What it covers |
|---|---|---|
| Services | [services/README.md](services/README.md) | Endpoints, running the stack with Docker Compose |
| Development | [docs/development.md](docs/development.md) | Linting, testing, CI, container images in GHCR |
| Terraform: local Docker | [terraform/local-docker/README.md](terraform/local-docker/README.md) | The same stack on local Docker, managed with Terraform |
| Terraform: lab hypervisors | [terraform/lab/README.md](terraform/lab/README.md) | The verified Ubuntu cloud image on both KVM hosts, the lab VMs with their sizes and addresses, rebuilding a VM, changing the image release |
| Kubernetes | [k8s/README.md](k8s/README.md) | A local k3d cluster, deploying a new version, pulling from GHCR, probes and chaos drills |
| Monitoring | [monitoring/README.md](monitoring/README.md) | Prometheus and Grafana (kube-prometheus-stack, `helm/kube-prometheus-stack/`), the km1 dashboard |
| GitOps | [argocd/README.md](argocd/README.md) | Argo CD (`helm/argo-cd/`) and the km1 Application |
| Ansible | [ansible/README.md](ansible/README.md) | Setup, inventory, the physical hosts, the lab VMs, the SSH policy, the network bridge, the Compose playbook, linting, testing the roles |
| Ansible role `users` | [ansible/roles/users/README.md](ansible/roles/users/README.md) | Role variables, removing accounts and sudo rules, check mode, testing |
| Ansible role `ssh_hardening` | [ansible/roles/ssh_hardening/README.md](ansible/roles/ssh_hardening/README.md) | What the role enforces, `AllowGroups`, how a change is applied safely |
| Ansible role `hypervisor` | [ansible/roles/hypervisor/README.md](ansible/roles/hypervisor/README.md) | What the role does, storage layout, default network, `libvirt` group check, verification |
| Ansible role `host_bridge` | [ansible/roles/host_bridge/README.md](ansible/roles/host_bridge/README.md) | Network layout with `br0`, how a change is applied behind the rollback timer, recovery from the console, rollback tests |
| Access model | [docs/access-model.md](docs/access-model.md) | Who has which rights on the physical hosts, and why |

## Roadmap

This project is developed phase by phase, each tracked as a
[GitHub Milestone](https://github.com/ryslaw/km1/milestones?state=all) with issues (✅ = done, 🚧 = in progress):

0. ✅ Git/GitHub project foundation
1. ✅ Docker Compose (all services running together locally)
2. ✅ Code quality & automated testing baseline
3. ✅ Continuous Integration (GitHub Actions)
4. ✅ Configuration management with Ansible
5. ✅ Infrastructure as Code with Terraform (local)
6. ✅ Kubernetes deployment
7. ✅ Observability (metrics & dashboards)
8. ✅ GitOps & continuous delivery (Argo CD, container images in GHCR)
9. 🚧 Configuration management II: Ansible on real Linux hosts (KVM hypervisors, VMs with Terraform, a multi-node
   k3s cluster)
10. Cloud foundation: Google Cloud with Terraform (remote state, IAM, networking, keyless CI)
11. Kubernetes in the cloud: km1 on GKE (managed secrets, network policies)
12. Automation platform: AWX
13. Packaging & workload security (a Helm chart for km1, image scanning, pod hardening, per-service database roles)
14. CI/CD across platforms (GitLab CI, Cloud Build and Cloud Deploy, Jenkins)
15. Operations & SRE on GKE (SLOs, alerting, logging)

Ideas that are not planned for now stay in a permanent backlog: open issues with the
[`on-hold`](https://github.com/ryslaw/km1/issues?q=is%3Aissue%20label%3Aon-hold) label and no milestone. An issue leaves
the backlog only when it is moved into a phase milestone.

Throughout all phases: least privilege for every account, as in production teams. Nobody holds standing
super-admin rights: each team owns its area and only that team has the rights for it, applications, pipelines and
tools use their own technical accounts, privileged changes run through automation, and full admin access is a
break-glass exception. Plus troubleshooting drills on deliberately broken scenarios.

## How I work

- Work is planned on GitHub in three levels: a phase is a milestone, a milestone holds features, and each feature is
  split into small tasks added as its sub-issues. A task fits in one or two evenings; the issue templates in
  `.github/ISSUE_TEMPLATE/` cover features, tasks and bugs.
- Issue types (Feature, Task, Bug), sub-issues and "blocked by" dependencies are native GitHub features, not labels,
  so the order of work is visible on the issues themselves.
- One task = one branch from `main` = one pull request (see `.github/PULL_REQUEST_TEMPLATE.md`). A feature gets no
  pull request of its own: it is closed when its last task is merged and its "done when" criteria hold.
- `main` accepts changes only through pull requests that pass CI, merged with squash, and it stays working after
  every task.
- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/).
- A change that touches an area also updates that area's document from the [documentation map](#documentation).

## About AI assistance

This project is built with an AI assistant (Claude) as a mentor. The application in `services/` is only the workload
the infrastructure runs, and its code is AI-generated. The infrastructure, automation and CI/CD code (Docker,
GitHub Actions, Ansible, Terraform, Kubernetes, Helm, Argo CD) is written by me, with the assistant reviewing it,
giving hints and pointing to documentation. The documentation is drafted with AI assistance.

## License

[MIT](LICENSE)
