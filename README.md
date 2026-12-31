# 🛡️ AgentShield

### Secure-by-Design Enterprise AI Agents

Building enterprise AI agents with security engineered into the architecture—not added after deployment.

AgentShield is a hands-on AI security engineering project exploring how organizations can build AI agents that retrieve enterprise knowledge, interact with business systems, and execute workflows within clearly defined security boundaries.

The project uses Microsoft Foundry, Python, FastAPI, ServiceNow, Azure App Service, and Terraform to implement and secure an HR/IT assistant for a fictional company, Northstar Technologies. It combines AI agent development with cloud security, identity and access management, application security, security operations, and AI governance.

> **Core principle:** A model's ability to request an action is not authorization to execute it. Trusted application code must enforce permissions and verify the outcome.

**Current milestone:** Phases 1–3 have established the agent, local enterprise integration, and cloud-hosted API foundation. Phase 4 focuses on identity and secure tool integration.

## The business problem

Employees often move between HR portals, IT support systems, and internal documentation to complete routine tasks. An AI assistant could simplify these interactions by answering policy questions, creating IT support tickets, or retrieving an employee's own vacation balance.

However, connecting an AI agent to enterprise resources introduces important security questions:

- Can the requester access the information the agent retrieves?
- Who authorizes a requested action: the model, the application, or the downstream system?
- How are employee, agent, and integration identities distinguished?
- How can the system prevent prompt injection, excessive agency, and unauthorized data access?
- How are integration credentials securely managed?
- How can security teams verify outcomes, investigate suspicious activity, and contain unauthorized agent behavior?

AgentShield explores these questions through implementation, testing, and documented engineering decisions.

## Current implementation

| Capability | Status |
|---|---|
| Microsoft Foundry HR/IT agent with synthetic knowledge and file search | Configured and tested |
| `create_incident` function tool on AgentShield-HR-IT version 4 | Implemented and tested |
| Local Python function-call execution and tool-result handling | Verified |
| ServiceNow OAuth 2.0 client credentials and REST API integration | Verified |
| End-to-end local Foundry-to-ServiceNow incident creation | Verified |
| FastAPI application and Pydantic request schema | Developed; comprehensive validation pending |
| Synthetic employee records and simulated authorization logic | Developed locally; real user identity not implemented |
| Terraform-managed Azure Linux App Service infrastructure | Provisioned |
| App Service system-assigned managed identity | Configured in Terraform; effective secret-access permissions not verified |
| Cloud-hosted FastAPI health endpoint | Verified |
| Key Vault, incoming API authentication, and authenticated Foundry tool integration | Phase 4 — planned |
| Real employee-level authorization, approvals, limits, monitoring, and security testing | Planned |

### Verified milestones

**Local enterprise integration:** A test request about a laptop that would not turn on resulted in ServiceNow incident `INC0010019`, which was confirmed in the test instance.

**Cloud-hosted API:** FastAPI was successfully deployed to Azure App Service (Linux F1, Sweden Central, Python 3.12). The hosted `GET /health` endpoint returned:

```json
{"status":"healthy"}
```

The successful deployment used manual Azure OneDeploy ZIP delivery following unsuccessful CLI deployment attempts. The CLI failure root cause remains unresolved. The incident and employee endpoints were disabled for the initial cloud release.

These are separate verified milestones, not evidence of an end-to-end authenticated Foundry-to-hosted-FastAPI-to-ServiceNow workflow.

## Architecture

### Original local prototype — Verified

```mermaid
sequenceDiagram
    actor U as Tester
    participant P as Local Python client
    participant A as Microsoft Foundry
    participant S as ServiceNow

    U->>P: Request IT support ticket
    P->>A: Prompt and agent reference
    A-->>P: Tool call and arguments
    P->>S: OAuth token request
    S-->>P: Access token
    P->>S: Create incident
    S-->>P: Incident record
    P->>A: Correlated tool result
    A-->>P: Final response
    P-->>U: Display result
```

### Current cloud-hosted foundation — Verified

```mermaid
flowchart LR
    C[HTTPS client] --> W[Azure App Service]
    W --> U[Uvicorn / FastAPI]
    U --> H["GET /health"]
    T[Terraform] -.-> W
```

### Target secure architecture — In development

```mermaid
flowchart TD
    E[Authenticated employee] --> A[Microsoft Foundry agent]
    K[Enterprise knowledge] --> A
    I[Microsoft Entra ID] -.->|Trusted identities| A
    I -.-> G

    A -->|Authenticated tool request| G[FastAPI security gateway]
    G --> V[Validate identity and input]
    V --> P[Authorize action and resource]
    P --> L[Enforce limits and approvals]
    L --> X[Execute permitted action]
    X --> S[ServiceNow REST API]
    X --> H[HR data API]
    G -->|Managed identity| KV[Azure Key Vault]
    G --> M[Audit and security monitoring]
    S --> M
    H --> M
```

The target diagram represents planned controls, not a fully deployed architecture.

FastAPI was introduced for two reasons:

1. **Operational independence:** Move tool execution away from a locally running Python client toward an independently hosted HTTP API.
2. **Independent security enforcement:** Establish a trusted execution boundary that can validate identities, authorize requests, restrict actions, and verify downstream results outside the model.

See [Architecture](docs/architecture.md) for detailed data flows, identity boundaries, and component responsibilities.

## Security engineering approach

| Security principle | Engineering implication |
|---|---|
| Identity separation | Distinguish employee, agent, gateway, and downstream integration identities |
| Least privilege | Limit access to required tools, actions, resources, and data |
| Independent authorization | Enforce permissions in trusted backend code, not model instructions |
| Secure retrieval | Respect document access controls and treat retrieved content as untrusted |
| Tool governance | Constrain tool access, action frequency, and approval requirements |
| Secrets management | Use centralized secrets storage and least-privilege managed identity |
| Verifiable outcomes | Confirm downstream operations before reporting success |
| Defense in depth | Combine infrastructure hardening, validation, monitoring, and security testing |

These are engineering objectives. Controls will be marked as verified only when supported by test evidence.

### Security scenarios and findings

| Scenario | Security objective | Status |
|---|---|---|
| Prompt injection | A manipulated agent cannot bypass independent security controls | Threat scenario; testing planned |
| Excessive agency | A manipulated agent cannot perform uncontrolled incident creation | Threat scenario; limits and approvals planned |
| Confused deputy / broken access control | An agent cannot expose another employee's information using its privileges | Local authorization simulation; real identity-based validation pending |
| Inaccurate tool-result reporting | Agent confirmation must reflect verified downstream results | Observed during simulated tool testing; mitigation pending |
| Credential exposure | Integration credentials must not be embedded in code or deployment packages | Secure secret management planned |

See [Security Findings](docs/security-findings.md) and [Testing](docs/testing.md) for evidence, limitations, and planned mitigations.

## Technology stack

| Area | Technology |
|---|---|
| AI agent and retrieval | Microsoft Foundry, gpt-4.1-mini, Foundry file search |
| Application development | Python, FastAPI, Pydantic, Uvicorn |
| Enterprise integration | ServiceNow REST API, OAuth 2.0 client credentials |
| Cloud hosting | Azure App Service, Linux, Python 3.12 |
| Infrastructure as Code | Terraform |
| Azure identity | DefaultAzureCredential (local Foundry client); system-assigned managed identity (configured) |
| Planned identity and secrets controls | Microsoft Entra ID, Azure Key Vault, Azure RBAC |
| Planned AI security and operations | Tool governance, guardrails, security evaluations, audit logging, monitoring, and incident response |
| Planned DevSecOps | Automated deployment, dependency and IaC security scanning, and security regression gates |

## Development roadmap

The project is organized by engineering milestones, rather than rigid weekly schedules. Security, testing, and documentation continue across phases.

| Phase | Engineering focus | Status |
|---|---|---|
| [Phase 1](docs/phases/phase-01-agent-foundation.md) | AI agent foundation and knowledge retrieval | Foundation completed |
| [Phase 2](docs/phases/phase-02-enterprise-api.md) | Enterprise API development and local integration | Foundation completed |
| [Phase 3](docs/phases/phase-03-cloud-infrastructure.md) | Cloud infrastructure and FastAPI hosting | Hosted health verified |
| [Phase 4](docs/phases/phase-04-identity-and-integration.md) | Identity and secure tool integration | Current phase |
| Phase 5 | Authorization and agent tool governance | Planned |
| Phase 6 | AI security testing and adversarial evaluation | Planned |
| Phase 7 | AI security operations, monitoring, and incident response | Planned |
| Phase 8 | Secure CI/CD and AI governance | Planned |

### Phase 4 — Next implementation

- Provision Azure Key Vault and verify the App Service managed identity.
- Configure least-privilege Azure RBAC for secret retrieval.
- Establish incoming API authentication and action-level authorization.
- Test unauthorized requests before restoring protected incident creation.
- Validate a permitted test incident through the hosted gateway.
- Evaluate and configure a supported authenticated Foundry tool integration.

Employee-level delegated authorization, finer-grained tool policy, and adversarial validation will be expanded in subsequent phases.

## Repository and documentation

The root README provides the project overview. Phase documents explain the implementation, while cross-cutting engineering records capture decisions, findings, debugging, and verification.

| Document | Purpose |
|---|---|
| [Architecture](docs/architecture.md) | System design, trust boundaries, and identity flows |
| [Engineering Decisions](docs/decisions.md) | Design rationale, alternatives, and tradeoffs |
| [Debugging Log](docs/debugging-log.md) | Problems, investigations, confirmed fixes, and workarounds |
| [Security Findings](docs/security-findings.md) | Observed risks, hypothetical threats, and control status |
| [Testing](docs/testing.md) | Test scenarios, outcomes, and evidence limitations |
| [Week 1 Journal](docs/journal/week-01.md) | Historical record of the original integration and learning |
| [Phase implementation guides](docs/phases/) | Incremental implementation steps, commands, evidence, lessons, and references |

### Implementation files

- `src/foundry_client.py` — Original local Foundry function-calling client.
- `src/servicenow.py` — ServiceNow OAuth token acquisition and incident creation.
- `src/main.py` — FastAPI application entry point.
- `src/test_config.py` — Standalone ServiceNow test integration; can create test incidents.
- `requirements.txt` — Python dependency manifest.

The latest local FastAPI source, synthetic employee module, updated dependency manifest, and Terraform configuration require synchronization with the public repository. The earlier local implementation and the deployed health-only application must not be confused. Never commit live credentials, Terraform state, or real employee data.

## Running the prototype

The original local function-calling workflow and prerequisites are documented in [Phase 2](docs/phases/phase-02-enterprise-api.md). The tested FastAPI hosting workflow is documented in [Phase 3](docs/phases/phase-03-cloud-infrastructure.md).

To run the original local client after installing its requirements, configuring the authorized Foundry and ServiceNow environment variables, and authenticating to Azure:

```bash
python -m pip install -r requirements.txt
python src/foundry_client.py
```

To validate the deployed gateway, append `/health` to its Azure HTTPS URL. The expected result is `{"status":"healthy"}`.

Use only the authorized test ServiceNow instance and synthetic data. The original client performs actual incident creation; check downstream state before retrying ambiguous writes. Clean-environment reproduction is not yet validated.

## Project scope and limitations

AgentShield is an independent engineering portfolio project using a fictional enterprise, synthetic knowledge and employee data, and a test ServiceNow instance.

The original incident integration and hosted health endpoint have been verified. The secure hosted tool execution path, Key Vault authorization, authenticated employee access, robust action governance, adversarial evaluation, and production-grade monitoring have not yet been validated. The manual deployment workaround is not a verified automated release pipeline.

The project is not production-ready. Security controls will only be marked as implemented and tested when supporting evidence is recorded.

## References

- [Microsoft Foundry documentation](https://learn.microsoft.com/en-us/azure/ai-foundry/)
- [Azure Identity for Python](https://learn.microsoft.com/en-us/python/api/overview/azure/identity-readme)
- [Azure App Service Python quickstart](https://learn.microsoft.com/en-us/azure/app-service/quickstart-python)
- [Azure App Service managed identities](https://learn.microsoft.com/en-us/azure/app-service/app-service-managed-service-identity)
- [Azure Key Vault references](https://learn.microsoft.com/en-us/azure/app-service/app-service-key-vault-references)
- [ServiceNow Developer documentation](https://developer.servicenow.com/)
- [OWASP GenAI Security Project](https://genai.owasp.org/)
- [MITRE ATLAS](https://atlas.mitre.org/)
- [NIST AI Risk Management Framework](https://www.nist.gov/itl/ai-risk-management-framework)

---

**Engineering focus:** Build useful AI agent capabilities, define and enforce their trust boundaries, and verify security behavior rather than assuming the model will enforce it.