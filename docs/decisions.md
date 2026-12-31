# AgentShield Architecture Decision Records

This document records the rationale, alternatives and tradeoffs behind engineering decisions. It complements the [target architecture](architecture.md) and the [phase implementation guides](phases/). It is not a chronological build log.

**Status convention:** Implemented means the approach is present in a recorded working prototype. Verified means a stated test succeeded. Selected or planned means the approach is intended but not yet demonstrated. None of these designations establish production readiness.

## ADR-001 — Extend the existing Microsoft Foundry agent

**Status:** Implemented; agent provisioning is not fully reproducible from the repository.

**Context.** `AgentShield-HR-IT` already provided answers from synthetic Northstar HR/IT knowledge. The next requirement was to let users request business actions without discarding that knowledge configuration.

**Decision.** Continue using the existing agent and its configured `create_incident` function tool in **version 4**, with `gpt-4.1-mini`, rather than implementing a separate direct model application.

**Rationale.** Reuses the existing knowledge, instructions and agent tooling while focusing engineering effort on the action boundary.

**Alternative considered.** Build an independent Responses API orchestration application without the existing agent.

**Tradeoff.** Runtime code depends on a preconfigured Foundry agent. Declaring a `FunctionTool` in the Python script does not provision version 4. A clean setup must document agent configuration and tool registration separately. Model selection is not evidence of a comparative model benchmark.

## ADR-002 — Execute function calls in the local Python client for the initial prototype

**Status:** Implemented and tested; intended to evolve toward independently hosted execution.

**Context.** An agent's function-call response describes an intended action but does not execute a Python function on the developer's machine.

**Decision.** Use `src/foundry_client.py` to inspect returned `function_call` items, recognize `create_incident`, invoke the local implementation, and submit `FunctionCallOutput`.

**Rationale.** Makes the separation between model proposal and application execution observable and easy to debug.

**Alternative considered.** A hosted FastAPI endpoint exposed through an appropriately supported Foundry tool integration from the beginning.

**Tradeoff.** The local process must be running to execute actions. It provides no hosted employee interface or independent employee authorization. This was a deliberate initial integration milestone, not the final execution architecture.

## ADR-003 — Validate the tool round trip with a mock before writing to ServiceNow

**Status:** Mock and live integration both tested; mock response wording showed inconsistent behavior.

**Context.** The Foundry function-call lifecycle needed validation separately from ServiceNow connectivity.

**Decision.** Return a `simulated` status in the initial test, then replace the mock execution with a real ServiceNow function after verifying the round trip.

**Rationale.** Isolates orchestration errors without generating real incidents during early tests.

**Tradeoff.** A successful mock test demonstrates control flow, not downstream integration. A later diagnostic showed that the agent could still claim creation after receiving a simulated result. Natural-language confirmation is not authoritative.

## ADR-004 — Separate Foundry orchestration from ServiceNow API access

**Status:** Implemented and tested locally.

**Context.** The application must handle model-generated tool requests as well as downstream HTTP authentication and incident creation.

**Decision.** Keep Foundry communication and tool dispatch in `src/foundry_client.py`; keep token acquisition and incident POST logic in `src/servicenow.py`.

**Rationale.** Isolates responsibilities and supports troubleshooting of tool-call, Python, OAuth and ServiceNow failures independently.

**Tradeoff.** Both modules depend on a consistent tool argument and result contract, which requires explicit validation as the project grows. Introducing a hosted API does not require rewriting the downstream integration from scratch; it does require validating its hosted configuration and authorization.

## ADR-005 — Use OAuth client credentials for the ServiceNow integration

**Status:** Token acquisition and incident creation verified; permission scope not independently audited.

**Context.** The integration needs to authenticate to ServiceNow. An initial Basic authentication request returned HTTP 401.

**Decision.** Request an OAuth token using `client_credentials` from `/oauth_token.do`, then call `/api/now/table/incident` with the Bearer token.

**Rationale.** Matches the OAuth configuration exercised successfully in the local ServiceNow test environment and separates integration authentication from API invocation.

**Alternatives considered.** Continue troubleshooting Basic authentication or evaluate other authentication patterns for delegated employee access. Neither was validated as the chosen execution mechanism.

**Tradeoff.** Client credentials identify the integration application, **not the requesting employee**. The backend still needs independent requester identity and action-level authorization. ServiceNow roles and ACLs require least-privilege review; a successfully issued token is not a permission audit.

## ADR-006 — Preserve function-call and agent context across the round trip

**Status:** Implemented and tested.

**Context.** The application must associate an executed tool result with the correct Foundry function call. A follow-up request initially failed when it omitted the agent reference.

**Decision.** Return `FunctionCallOutput` with the originating `call_id`, reuse `conversation.id`, and include the same `AgentReference(name="AgentShield-HR-IT", version="4")` in both `responses.create()` calls.

**Rationale.** Preserves the tested request/response association and avoids the observed missing-model error.

**Tradeoff.** Request correlation is not a substitute for user identity, authorization or an audit trail.

## ADR-007 — Introduce FastAPI as an independent execution boundary

**Status:** API developed locally; health-only cloud deployment verified. Secure hosted business-action integration is planned.

**Context.** Local function execution required the developer's Python process to be running. As the agent gains business capabilities, application-controlled security enforcement must not depend on the model's own instructions.

**Decision.** Expose trusted execution through a Python/FastAPI HTTP API hosted separately from the local Foundry client. The local prototype defines `/health`, `POST /incidents` and an employee-record endpoint.

**Rationale.** There are two architectural reasons:

1. **Operational independence:** The execution layer can become an independently reachable application rather than requiring a developer's local function-dispatch process.
2. **Independent security enforcement:** The backend can authenticate callers, establish requester context, validate inputs, enforce authorization, govern actions and verify outcomes outside the model.

**Alternatives considered.** Continue with local execution; connect the agent to downstream systems without a dedicated gateway.

**Tradeoff.** A gateway adds hosting, authentication, token management, network protection, error handling and monitoring responsibilities. FastAPI does not automatically provide these controls. The exact supported Foundry-to-gateway tool pattern remains to be evaluated.

## ADR-008 — Use explicit request schemas and deterministic backend validation

**Status:** Basic Pydantic schema implemented locally; comprehensive validation and action policy planned.

**Context.** Model-produced arguments and HTTP bodies are untrusted input.

**Decision.** Define the incident request using a Pydantic model with string fields `short_description` and `description`, and pass accepted values to the ServiceNow integration from the FastAPI endpoint.

**Rationale.** Establishes a structured application-side contract independent of the agent's function schema. It provides a foundation for stronger validation.

**Alternative considered.** Accept arbitrary dictionaries or rely exclusively on the model's function-tool schema and instructions.

**Tradeoff.** The initial schema checks a limited input shape; it does not determine employee permission, valid business intent, acceptable content or appropriate field lengths by itself. Negative tests and policy checks remain necessary.

## ADR-009 — Use synthetic employee data and a local authorization experiment

**Status:** Local simulation implemented; real identity and full test evidence pending.

**Context.** An enterprise agent may need to retrieve sensitive employee-specific records. An integration's broad access could turn the agent into a confused deputy if the requester can specify someone else's employee ID.

**Decision.** Maintain fictional Northstar employee records separately from the general policy corpus and use an employee lookup endpoint to explore resource-level access control. Begin with a hardcoded simulated requester (`EMP001`) and reject a different requested employee ID.

**Rationale.** Allows the project to isolate the authorization problem without needing a real HR system, real employee records or production credentials.

**Alternatives considered.** Use real employee data or rely on the agent to identify and enforce the permitted record. Neither is appropriate for this experiment.

**Tradeoff.** A hardcoded requester is not authentication. Returning a whole record may expose unnecessary synthetic fields, including salary, when the user only needs a vacation balance. Final design must derive identity from trusted claims, apply resource and field-level authorization, and test both permitted and denied requests.

## ADR-010 — Host the Python backend on Azure App Service and provision with Terraform

**Status:** Infrastructure provisioned; FastAPI health endpoint verified in Azure.

**Context.** The execution layer needed a cloud runtime to support independently hosted API calls and future identity, secrets and operational controls.

**Decision.** Use Azure App Service with a Linux App Service Plan and Linux Web App, Python 3.12 and Terraform-managed infrastructure. Reuse the existing resource group via a data source, while the service plan and web app are provisioned resources.

**Rationale.** A managed application platform avoids maintaining a dedicated virtual machine and fits the Microsoft Foundry/Azure identity environment. Terraform records configuration as code and supports consistent, reviewable changes.

**Alternatives evaluated in design terms.** Continue local hosting; use self-managed compute or a different managed application platform. No formal performance or cost benchmark between platforms was recorded.

**Tradeoff.** Supported features, quotas, scaling and networking depend on the selected App Service tier and region. Successful provisioning does not prove application readiness. Final Terraform source and provider lock file need synchronization with the repository.

## ADR-011 — Select a permitted region and affordable development tier

**Status:** Hosted environment verified on Linux F1 in Sweden Central; original B1 quota problem unresolved.

**Context.** An attempted B1 deployment in East US 2 returned an App Service quota error with an effective limit of zero. Separately, a student subscription denied a deployment outside its permitted Azure Policy regions.

**Decision.** Use a region allowed by the relevant subscription policy; continue the development exercise with the successfully provisioned F1 plan in Sweden Central.

**Rationale.** Preserves the project objective—hosting the FastAPI foundation—while avoiding an unresolved B1 quota block and limiting development cost.

**Alternatives considered.** Request a B1 quota increase, use another permitted region or choose a different supported SKU.

**Tradeoff.** F1 has service-tier limitations and is not the final production design. Availability, private connectivity, scaling and related controls must be reevaluated before requiring them. The original quota error and the separate Azure Policy denial must not be conflated.

## ADR-012 — Establish initial App Service hardening and workload identity in code

**Status:** Settings recorded in Terraform; effective values and secret-access permissions still require verification.

**Context.** The hosted application will eventually access external enterprise APIs using sensitive credentials.

**Decision.** Configure HTTPS-only access, a minimum TLS version of 1.2, disabled FTPS and FTP/SCM basic publishing authentication, and a system-assigned managed identity in the Linux web app configuration. Adjust settings to the actual hosting tier when required.

**Rationale.** Establishes secure deployment defaults and prepares a workload identity for Azure resource access without embedding an Azure credential in application code.

**Alternatives considered in design terms.** Leave runtime and publishing security at platform defaults or use application-managed Azure credentials.

**Tradeoff.** These infrastructure settings do not authenticate the business API or prove Key Vault access. A managed identity must receive specifically scoped RBAC permissions, and effective configuration must be verified. The original B1 Terraform snippet used Always On; the final F1-compatible configuration and effective values should be recorded rather than assuming the original snippet was deployed unchanged.

## ADR-013 — Use minimal application dependencies and explicit startup/build configuration

**Status:** Dependency and startup configuration prepared; hosted health endpoint verified. Clean-environment reproducibility not yet validated.

**Context.** The developer environment contained many unrelated packages. The hosted web app needed only the packages required by FastAPI and the application modules active in the deployed release.

**Decision.** Maintain a small application-specific `requirements.txt`, record relevant package versions, run the Python application through Uvicorn, and enable Azure build automation when deploying an unbuilt Python package.

The configured startup command was:

```text
python -m uvicorn main:app --host 0.0.0.0 --port 8000
```

**Rationale.** Reduces unnecessary dependencies, supports more reproducible installation, and makes the application entry point explicit.

**Alternatives considered.** Freeze the entire local environment or ship a pre-built deployment artifact.

**Tradeoff.** Version pinning alone is not a complete dependency lock or vulnerability review. Binding Uvicorn to the platform listener is not an authentication control. Build logs and the exact deployed manifest should be retained; manual deployment success does not prove the initial CLI startup cause.

## ADR-014 — Validate hosting with a minimal health-only release first

**Status:** Implemented and verified in the hosted app.

**Context.** The complete local backend included ServiceNow and an employee-data experiment. Cloud runtime and business integration failures would be harder to distinguish if every endpoint were deployed at once.

**Decision.** Temporarily disable incident and employee routes for the initial cloud release. Deploy and verify `GET /health` before restoring protected business functions.

**Rationale.** Isolates package deployment, runtime startup and HTTP readiness from downstream credentials, third-party API calls and authorization concerns. It avoids intentionally exposing an unprotected incident-creation or employee-data endpoint during the initial hosting test.

**Alternatives considered.** Deploy the full local API immediately or defer all hosting until every security control is complete.

**Tradeoff.** A healthy response proves only the deployed health endpoint, not end-to-end authenticated tool execution. The next release must restore business functionality behind tested security boundaries.

## ADR-015 — Use manual OneDeploy as a diagnostic deployment workaround

**Status:** Manual ZIP deployment verified; CLI deployment cause and automated pipeline remain open.

**Context.** CLI deployment encountered a worker startup timeout followed by Kudu HTTP 403. APP state, quota and access restrictions were investigated without establishing a final root cause.

**Decision.** Use manual ZIP upload via the Azure deployment interface to test whether the application can deploy and serve requests.

**Rationale.** Provides another deployment path and an independent application-readiness test instead of blocking the entire project on the initial CLI failure.

**Alternative considered.** Continue investigating the failing CLI deployment before attempting any release.

**Tradeoff.** Manual deployment is a reproducible milestone only to the extent that the artifact and procedure are captured. It is not the final CI/CD approach, and the workaround does not establish why the CLI failed.

## ADR-016 — Separate employee identity, workload identity and integration secrets

**Status:** Target design selected; Phase 4 implementation and verification pending.

**Context.** Local Foundry authentication, ServiceNow OAuth client credentials and Azure App Service identity each establish different permissions. None automatically identifies the employee who requested a business action.

**Decision.** Use Microsoft Entra ID for appropriate user and workload authentication, the App Service managed identity with scoped Key Vault access for integration secret retrieval, and deterministic backend authorization for employee-specific actions. Keep ServiceNow authentication separate.

**Rationale.** Reduces credential exposure, prevents privileges from being treated as interchangeable, and establishes an independently enforceable authorization boundary.

**Alternatives to evaluate.** Direct authenticated Foundry tool connectivity versus a trusted orchestration layer; Key Vault SDK retrieval versus Key Vault references; delegated access/OBO where a downstream API actually supports it.

**Tradeoff.** Token audience, caller identity, requester propagation, Azure RBAC, ServiceNow roles and resource policy must all be configured and tested. A system-assigned identity or successful secret retrieval alone is not employee authorization.

## Open decisions

| Question | Decision evidence still required |
| --- | --- |
| Foundry hosted tool integration | Supported authenticated connection pattern, token audience, caller permissions and trusted employee context |
| Employee authorization | Stable identity-to-employee mapping, permitted operations, field-level filtering and delegated-token requirements |
| Key Vault implementation | Actual RBAC assignments, secret handling method and successful authorized/denied tests |
| ServiceNow privilege scope | Integration roles/ACLs and validation that unrelated operations are denied |
| Tool/approval governance | Explicit tool allowlist, action limits, approval requirements and binding to exact requests |
| Duplicate protection | Reconciliation and idempotency strategy for uncertain POST outcomes |
| Networking and hosting tier | Determine which controls fit the F1 development tier and what requires a new tier or environment |
| Deployment automation | Diagnose CLI failure, record artifact and startup evidence, and validate a repeatable secure pipeline |
| Audit and governance | Retention, redaction, event correlation, investigation workflow and evaluation criteria |

Add or supersede ADRs when a choice is implemented, tested or changed. Retain decision history rather than silently rewriting earlier tradeoffs.

Related records: [Architecture](architecture.md) · [Debugging log](debugging-log.md) · [Security findings](security-findings.md) · [Testing](testing.md).
