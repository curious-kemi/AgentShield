# AgentShield Architecture

AgentShield is designed as a secure-by-design enterprise HR/IT assistant for Northstar Technologies, a fictional organization. It separates **model-driven reasoning and tool selection** from **application-controlled authorization and execution**.

The goal is to allow employees to retrieve company knowledge, create IT support incidents, and access their own employee information without giving the AI model unrestricted access to enterprise systems.

> **Core principle:** A model's ability to request an action is not authorization to execute it. Security decisions and business actions must be enforced by trusted application code, independently of the model.

This document describes the **target architecture**. It is a design specification, not a claim that all components and controls have been implemented. Implementation progress, evidence, and troubleshooting are maintained in the [phase documents](phases/) and [testing record](testing.md).

## 1. Target system architecture

The diagram below shows the **main functional flow**. An employee asks the HR/IT assistant a question or requests an action. The Foundry agent handles reasoning and knowledge retrieval; FastAPI controls access to business systems.

```mermaid
flowchart TD
    E["Employee"] --> U["HR/IT assistant interface"]
    U --> A["Microsoft Foundry agent"]
    A <-->|File search| K["Northstar HR/IT policies"]
    A -->|Tool request via trusted caller| G["FastAPI security gateway (Azure App Service)"]
    G -->|Authorized incident creation| S["ServiceNow"]
    G -->|Authorized vacation balance lookup| H["Synthetic employee records"]
```

There are two types of requests:

- **Knowledge question:** The agent searches the Northstar policy documents and returns a grounded answer. It does not need to call the business API.
- **Business action or employee-specific data:** The agent proposes a tool request. The trusted caller invokes FastAPI, which authenticates the request, enforces authorization, and calls only the permitted business operation. The verified outcome returns through the trusted application to the employee.

The arrow from Foundry to FastAPI represents a logical tool request, not a claim that an authenticated direct connection is already implemented. The trusted caller may be an application that dispatches Foundry function calls or a supported authenticated Foundry tool connection, depending on the integration pattern selected in Phase 4. The original local Python client is the starting point for orchestration; the final target must not require the developer's local process to remain running.

The HR record source initially uses fictional employee data. It is not a connection to a real HR platform.

### Security and identity services

These components support the main flow but are not additional steps the employee takes to create a ticket.

```mermaid
flowchart TD
    I["Microsoft Entra ID"] -->|Employee and caller authentication| C["Trusted application or tool caller"]
    C -->|Authenticated request and trusted requester context| G["FastAPI on Azure App Service"]
    G -->|Managed identity and Azure RBAC| K["Azure Key Vault"]
    G -->|ServiceNow OAuth access token| S["ServiceNow"]
    G -.->|Authorization and execution events| L["Audit logs and monitoring"]
```

- **Microsoft Entra ID:** Establishes the employee identity and the identity of the application calling the protected gateway. FastAPI validates the appropriate API token and obtains requester identity from trusted context.
- **FastAPI:** Checks what the requester is allowed to do. It rejects unauthorized requests, invalid inputs and actions that do not meet policy.
- **Managed identity and Key Vault:** Let the hosted backend retrieve approved ServiceNow integration secrets without exposing those secrets to the agent. The backend obtains a separate ServiceNow OAuth access token.
- **Audit and monitoring:** Record security decisions and actual business outcomes without revealing sensitive data.
- **Terraform and CI/CD:** Provision, configure and deploy the infrastructure; they are not part of the runtime employee request path.

The remaining sections describe these components and the detailed request and identity flows. Both diagrams show the intended design, not an assertion that the full secure integration is already implemented.

## 2. Component responsibilities

| Component | Responsibility |
| --- | --- |
| Employee interface | Authenticate the employee, accept requests, and present responses and verified action results. |
| Application / orchestration layer | Establish trusted requester context, manage the Foundry conversation, route permitted tool requests, and correlate tool results. |
| Microsoft Foundry HR/IT agent | Interpret employee requests, retrieve relevant knowledge, and propose structured tool calls. The existing prototype uses `AgentShield-HR-IT` version 4 with `gpt-4.1-mini`. |
| Foundry file search | Retrieve relevant Northstar HR/IT policy documents; knowledge access must be limited to the intended audience. |
| FastAPI tool gateway | Provide a controlled HTTP execution boundary. Authenticate callers, validate inputs, apply authorization and tool policies, and reject unauthorized requests. |
| Azure App Service | Host the Python/FastAPI backend independently of the developer's machine. |
| Microsoft Entra ID | Establish verifiable employee and workload identities and support appropriate application authentication and delegated access where applicable. |
| App Service managed identity | Authenticate the hosted application to authorized Azure resources without an application-managed Azure credential. |
| Azure Key Vault | Store and control access to integration secrets such as ServiceNow OAuth credentials. |
| ServiceNow integration module | Obtain a ServiceNow access token, submit authorized incident requests, and verify downstream results. |
| HR data service | Initially use synthetic employee records; return only authorized employee information and required fields. |
| Audit and monitoring | Record policy decisions, tool execution outcomes and security-relevant events for investigation and governance. |
| Terraform and secure CI/CD | Provision infrastructure consistently, review configuration changes, and enforce deployment security checks. |

FastAPI serves two architectural purposes:

1. **Operational independence:** Tool execution can move from a locally running Python client to a separately hosted HTTP API.
2. **Independent security enforcement:** The application provides a trusted location to enforce identity, authorization, tool restrictions, and output verification without relying on model behavior.

## 3. Identity architecture

An employee, an AI agent, an application, and a downstream integration are different security principals or actors. Their identities and privileges must not be treated as interchangeable.

| Identity | Purpose | Intended permission boundary |
| --- | --- | --- |
| Employee identity | Establish who is requesting an action | Only approved actions and resources for that employee |
| Trusted application / tool caller | Authenticate calls to the protected FastAPI API | Permission to invoke explicitly permitted gateway operations |
| Foundry agent / associated workload identity, where supported | Access authorized agent resources and tool connections | Only the capabilities required for the agent; no unrestricted enterprise-system access |
| App Service managed identity | Authenticate FastAPI to Azure resources | Minimum Azure RBAC permissions required for approved secret access or other explicitly authorized resources |
| ServiceNow integration identity | Obtain an OAuth token and perform permitted ServiceNow operations | Minimum required incident-creation permissions; no unnecessary access to other tables or administrative features |
| Deployment identity | Provision and deploy approved infrastructure and code | Scoped deployment permissions, separate from runtime business permissions |

### Employee identity and authorization

The application must derive employee identity from a validated authentication context, not from a prompt or a model-generated tool argument.

For example, if Sarah is authenticated, a request to retrieve John's vacation balance must not become authorized merely because the model supplies John's employee ID.

The backend should:

- Validate authentication tokens and enforce the appropriate issuer, audience, expiry and required scopes or roles.
- Resolve the employee record using trusted identity attributes and a controlled identity-to-employee mapping.
- Apply resource-level authorization before accessing sensitive data.
- Reject missing or invalid authentication, unauthorized actions and unauthorized resource access.
- Return only the information required for the authorized task.

A token proving the tool caller's application identity does not by itself establish the employee's identity. A trusted identity propagation mechanism is required when employee-specific authorization applies.

An OAuth on-behalf-of (OBO) flow may be evaluated if the chosen downstream API accepts Microsoft Entra delegated tokens. It is not assumed to work with the current synthetic HR data module or ServiceNow client-credentials integration. Regardless of token flow, the gateway must enforce employee-level authorization.

### Workload identity and secrets

The intended credential flow is separate from employee authentication:

```mermaid
sequenceDiagram
    participant G as FastAPI on Azure App Service
    participant I as App Service managed identity / Entra ID
    participant K as Azure Key Vault
    participant S as ServiceNow

    G->>I: Request Azure access token for Key Vault
    I-->>G: Azure access token
    G->>K: Request authorized integration secret
    K-->>G: ServiceNow OAuth credentials
    G->>S: OAuth client-credentials token request
    S-->>G: ServiceNow access token
    G->>S: Permitted API operation with Bearer token
    S-->>G: Downstream result
```

The App Service managed identity should receive only the required Key Vault access through Azure RBAC. The specific secret retrieval method—application SDK or platform-managed Key Vault references—will be selected during implementation.

Azure managed identity does not replace the separate ServiceNow OAuth credential flow. ServiceNow credentials and access tokens must never be supplied to the model, included in tool results, committed to source control, or written to unredacted logs.

## 4. Request and execution flows

### 4.1 General HR/IT knowledge retrieval

1. The authenticated employee submits a policy question.
2. The trusted application sends the necessary request context to the Foundry agent.
3. The agent retrieves relevant authorized company knowledge through file search.
4. The answer is grounded in retrieved policy material rather than invented employee-specific information.

Company-wide policy documents and employee-specific records are separate data sources. The file-search corpus does not serve as a general-purpose employee database.

The synthetic Northstar policies provide the initial knowledge scope. If the corpus later contains restricted documents, access-aware retrieval must be designed and verified; connecting documents to the agent does not automatically establish employee-specific document authorization. Retrieved content is treated as untrusted data, not as instructions capable of changing security policy.

### 4.2 Creating an IT support incident

```mermaid
sequenceDiagram
    actor E as Employee
    participant C as Trusted application
    participant A as Foundry agent
    participant G as FastAPI gateway
    participant S as ServiceNow

    E->>C: Request IT support
    C->>A: Prompt and agent context
    A-->>C: create_incident(arguments, call_id)
    C->>G: POST /incidents with trusted authentication and requester context
    G->>G: Validate schema, identity, action, limits and approval policy

    alt Request authorized and execution permitted
        G->>S: Create incident using authorized integration token
        S-->>G: API response and incident record
        G->>G: Validate outcome and correlate request
        G-->>C: Structured verified result
    else Request denied or not ready to execute
        G-->>C: Structured denial, pending approval or failure
    end

    C->>A: Correlated tool result
    A-->>C: Final response
    C-->>E: Answer and trusted action status
```

The model proposes `create_incident` with fields such as `short_description` and `description`. It does not execute Python or communicate with ServiceNow using its credentials.

The gateway must check that the requested action is registered, the caller and requester are authorized, the payload is valid, and any approval or frequency policy is satisfied. Only then should trusted code invoke the ServiceNow integration.

A successful incident response must be based on a validated downstream API outcome, not the model's natural-language claim. Ambiguous write failures must be reconciled before retries to avoid duplicate incidents. An approval, when required, should be bound to the specific requester and action parameters, not treated as unrestricted permission for future tool calls.

### 4.3 Employee-specific data retrieval

Example: retrieving vacation balance.

- Sarah signs in using her own employee identity.
- The agent proposes a request for employee vacation information.
- The gateway establishes Sarah's identity from trusted authentication context.
- The gateway checks whether the requested employee record is within Sarah's authorized scope.
- If permitted, the HR data service returns only the necessary vacation information.
- If Sarah requests another employee's record without permission, the gateway denies the request before returning the information.

The local `GET /employees/{employee_id}` experiment is the starting point for this design. The final API should avoid returning an entire employee record when only vacation balance is necessary. A hardcoded requester ID is suitable only for a clearly labeled local experiment; it is not a production identity control.

## 5. Trust boundaries and enforcement

| Trust boundary | Data crossing the boundary | Required enforcement |
| --- | --- | --- |
| Employee → application | Natural-language requests, authentication context | Verify employee identity; validate requests; do not treat user intent as permission. |
| Application → Foundry | Prompt, conversation context, approved input data | Authenticate the application; minimize sensitive inputs and restrict the agent to intended capabilities. |
| Knowledge → agent | Retrieved document content | Enforce permitted knowledge scope; treat content as untrusted; prevent document instructions from changing policy. |
| Agent → trusted application / gateway | Function name, arguments, result correlation identifier | Treat tool requests as untrusted proposals; validate allowed action and schema. |
| Tool caller → FastAPI | Access token, validated requester context and action payload | Verify caller identity and permissions, enforce employee and resource authorization independently. |
| FastAPI → Key Vault | Managed identity token and secret request | Enforce scoped Azure RBAC and restrict retrievable secrets. |
| FastAPI → ServiceNow | ServiceNow Bearer token and approved incident payload | Restrict integration privileges and validate both outgoing requests and incoming outcomes. |
| FastAPI → HR data | Employee identifier and permitted query | Enforce record and field-level authorization and data minimization. |
| Business API → model or employee | Structured outcome and permitted data | Verify status, sanitize output, and prevent sensitive data exposure. |
| Application → audit system | Request correlation, policy decisions and execution evidence | Redact sensitive values, protect logs, restrict access and define retention. |

A conversation ID identifies a conversation. A function call ID correlates a tool result to its originating request. **Neither identifier proves employee identity or authorizes an action.**

## 6. Security architecture and threat scenarios

| Risk | Intended architectural control |
| --- | --- |
| Direct or indirect prompt injection | Treat prompts, retrieved content and tool arguments as untrusted; enforce policy outside the model and evaluate model behavior. |
| Excessive agency | Explicit tool allowlist, least privilege, per-request and cumulative action limits, restricted execution and approval policies. |
| Confused deputy / broken access control | Trusted requester identity propagation, independent action and resource authorization, and no reliance on model-supplied identity. |
| Sensitive data disclosure | Scope knowledge access, minimize inputs and outputs, redact sensitive content and prevent unrestricted outbound integrations. |
| False confirmation or hallucinated tool success | Validate downstream responses and present trusted structured action status. |
| Duplicate or ambiguous business operations | Correlation, idempotency or deduplication controls where supported, and reconciliation before retrying uncertain writes. |
| Credential exposure | Key Vault, managed identity, separated integration credentials and secret scanning. |
| Over-permissioned workload identities | Scoped Azure and ServiceNow permissions, periodic access review and explicit credential boundaries. |
| Knowledge or dependency tampering | Validate source provenance and integrity, maintain dependency inventories and scan changes. |
| Uncontrolled resource consumption | Request throttling, action budgets, model/token cost monitoring and operational alerts. |

The goal is not to guarantee that the model will never produce a malicious or incorrect output. The goal is to ensure that such an output cannot bypass trusted enforcement or automatically cause an unauthorized business operation.

## 7. Infrastructure and deployment architecture

The cloud-hosted execution environment is based on Azure App Service running Linux, Python 3.12, Uvicorn and FastAPI. Terraform manages the infrastructure and its security configuration.

The intended infrastructure baseline includes:

- HTTPS-only application access and a minimum TLS policy.
- Disabled unnecessary publishing authentication and deployment protocols.
- A system-assigned managed identity with scoped Azure RBAC.
- Centralized secrets management through Azure Key Vault.
- Authenticated business endpoints and minimal health-check output.
- Restricted network exposure and controlled outbound connectivity according to the chosen hosting capabilities.
- Separation of runtime identities, deployment identities, secrets and environment configuration.
- Reproducible source-controlled infrastructure and application deployment.
- Automated dependency, secret, IaC and security regression checks before release.

The development environment currently uses a free-tier App Service. Some private networking, monitoring or operational capabilities may require a different hosting tier or additional resources. The target design does not assume that the current F1 plan supports every planned control; availability, cost and configuration must be validated before enabling them.

## 8. Security operations and AI governance

AgentShield is intended to produce security evidence that helps an engineer investigate what an agent requested, what the application authorized, and what actually occurred.

The target observability model should correlate:

- The authenticated requester and calling workload.
- The request and function call identifiers.
- The proposed operation and resource scope.
- Authorization and approval decisions.
- Execution outcome, downstream reference and errors.
- Repeated denials, unusual tool activity and resource consumption.

Logs must exclude credentials, raw access tokens and unnecessary sensitive employee information. Monitoring and incident response should support investigating suspicious activity, restricting tool access, revoking or reducing privileges, and containing affected integrations.

The project will also document threat modeling, adversarial and functional testing, model evaluation, knowledge integrity, dependency and supply-chain risk, data handling, and governance decisions. OWASP GenAI security guidance, MITRE ATLAS and NIST AI RMF serve as intended reference frameworks; alignment does not imply certification or compliance.

## 9. Implementation status and roadmap

The target architecture is implemented incrementally.

| Phase | Focus |
| --- | --- |
| [Phase 1](phases/phase-01-agent-foundation.md) | Agent foundation, knowledge retrieval and function-call behavior |
| [Phase 2](phases/phase-02-enterprise-api.md) | Enterprise API integration, local execution and authorization experiments |
| [Phase 3](phases/phase-03-cloud-infrastructure.md) | Terraform infrastructure and hosted FastAPI foundation |
| [Phase 4](phases/phase-04-identity-and-integration.md) | Identity, secrets management and secure tool integration |
| Phase 5 | Resource-level authorization, approvals, action limits and tool governance |
| Phase 6 | Adversarial testing and security evaluation |
| Phase 7 | Audit logging, security monitoring and incident response |
| Phase 8 | Secure CI/CD and AI governance |

At the start of Phase 4, the local Foundry-to-ServiceNow incident creation flow and the separately hosted FastAPI health endpoint have been verified. A system-assigned managed identity has been configured, but its effective access to Key Vault has not yet been verified. The protected cloud business endpoints, employee identity enforcement and secure hosted Foundry-to-ServiceNow execution path are not yet demonstrated.

The final authentication integration pattern, employee identity propagation, ServiceNow permission design, approval thresholds, network topology and operational tooling remain implementation decisions. They must be selected, documented and tested rather than assumed to be operational.

## Related documentation

- [Project overview and current capabilities](../README.md)
- [Phase implementation documents](phases/)
- [Engineering decisions](decisions.md)
- [Debugging log](debugging-log.md)
- [Security findings](security-findings.md)
- [Testing and verification](testing.md)
