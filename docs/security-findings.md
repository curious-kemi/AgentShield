# AgentShield Security Findings and Control Backlog

This record distinguishes **observed failures**, **implemented but limited controls**, **design gaps**, and **hypothetical attack scenarios**. The project uses fictional Northstar employee and policy data plus an authorized test ServiceNow instance.

Successful incident creation and a healthy cloud endpoint are not evidence of employee authentication, least privilege, protected hosted execution or adversarial resilience. Findings are not marked closed until the relevant control has been verified.

## Findings register

| ID | Finding | Evidence category | Status |
| --- | --- | --- | --- |
| SF-001 | False confirmation of simulated action | Observed | Open |
| SF-002 | External write succeeded despite incorrect local result | Observed | Return bug fixed; duplicate protection open |
| SF-003 | No verified employee authorization for incident creation | Design gap | Open |
| SF-004 | Incomplete tool input and execution guardrails | Code review / design gap | Partial schema implemented; open |
| SF-005 | Employee authorization simulation uses hardcoded identity | Code review / local experiment | Real identity enforcement open |
| SF-006 | Excessive employee-record disclosure risk | Code review / design gap | Open |
| SF-007 | Hosted business API authentication not yet established | Design gap | Health-only release; business routes not enabled in verified release |
| SF-008 | Centralized secret retrieval and scoped workload permissions unverified | Configuration / design gap | Managed identity configured; Key Vault use pending |
| SF-009 | Integration identity's downstream privileges not independently verified | Design gap | Open |
| SF-010 | Excessive agency and repeated business write risk | Hypothetical threat | Open; adversarial test pending |
| SF-011 | Direct and indirect prompt injection | Hypothetical threat | Open; adversarial test pending |
| SF-012 | Insufficient durable security audit evidence | Design gap | Open |

## SF-001 — Inaccurate agent reporting of a simulated action

**Category:** Observed behavior  
**Status:** Open — mitigation not verified

**Evidence.** A diagnostic tool returned `status: simulated`, but the agent stated that a test IT ticket had been created. An earlier mock run accurately disclosed simulation.

**Impact.** Users or dependent workflows could act on a false confirmation even when the actual tool result does not indicate success.

**Recommended control.** Define a strict backend outcome contract (`success`, `error`, `unknown`, `simulated`; include denial or approval states as needed); regression-test agent wording for every outcome; and use a trusted transaction record or application-rendered confirmation for consequential actions.

**Validation needed.** Verify that simulated, failed, denied, pending and unknown operations cannot be presented to the user as confirmed creations by the trusted application. Evaluate agent response accuracy separately.

**Related:** DBG-004; T-02 and T-03 in the [testing record](testing.md).

## SF-002 — Downstream write success with an incorrect local return

**Category:** Observed reliability failure with security implications  
**Status:** Return-path bug fixed; duplicate prevention remains open

**Evidence.** ServiceNow created an incident while a Python indentation bug caused the local function to return `None`.

**Impact.** An automated or manual retry after a misleading failure could create duplicate incidents. Similar ambiguity can arise from timeouts after a downstream write.

**Implemented change.** Dedented the success return and confirmed a valid end-to-end incident result (`INC0010019`).

**Recommended control.** Introduce an idempotency or deduplication strategy and reconciliation for outcomes that cannot be confirmed locally. Do not blindly retry ambiguous writes.

**Validation needed.** Simulate an uncertain response after a business write; confirm that safe reconciliation prevents duplicate creation before any retry is attempted.

**Related:** DBG-003; T-06 and T-07.

## SF-003 — No verified per-employee authorization for incident creation

**Category:** Design gap; unauthorized-use scenario not tested  
**Status:** Not implemented for the verified end-to-end incident path

**Evidence.** The original CLI accepts a terminal prompt; `DefaultAzureCredential` authenticates to Foundry and ServiceNow OAuth client credentials authenticate the integration application. Neither establishes the requesting employee's identity or business permissions. The local incident endpoint was also introduced without real employee authentication and authorization.

**Potential impact.** If exposed to untrusted users without an enforcement layer, application privileges could be used to create tickets outside the intended business policy.

**Recommended control.** Authenticate requesters in trusted code, validate relevant token claims, enforce action- and resource-level authorization before API writes, and assess the integration identity's actual ServiceNow roles and ACLs.

**Validation needed.** Missing/invalid caller credentials and authenticated but unauthorized employees must be denied without creating a ServiceNow incident. A permitted test request must create exactly the authorized incident.

## SF-004 — Tool input and execution guardrails are incomplete

**Category:** Code review / design gap; malicious-input behavior not systematically tested  
**Status:** Basic local request schema implemented; comprehensive enforcement open

**Evidence.** The original script parses model-provided JSON using `json.loads()` and passes values into `create_incident(**arguments)`. The later FastAPI incident endpoint defines a Pydantic model with `short_description` and `description` string fields.

**Potential impact.** Malformed, excessive or manipulated arguments could cause errors or unintended operations. A structurally valid request can still be unauthorized or unsafe.

**Implemented change.** Introduced an explicit application-side request schema. Its comprehensive negative-test behavior has not been captured.

**Recommended control.** Validate input types, lengths, content, allowed operations and caller permissions in trusted code. Reject unknown tools and unsafe requests. Define limits and safe error responses.

**Validation needed.** Send missing, unexpected, malformed, oversized and unauthorized inputs; confirm that no unauthorized downstream operation occurs. The Foundry tool schema and Pydantic schema are not authorization policies.

## SF-005 — Simulated employee identity exposes the authorization design problem

**Category:** Code review / local experiment  
**Status:** Resource comparison implemented in simulation; real employee authentication and authorization not yet verified

**Evidence.** Synthetic employee records were accessed through `GET /employees/{employee_id}`. Early versions looked up a record using the requested identifier without comparing it to a trusted requester. The final shared experimental code hardcodes `requester_id = "EMP001"`, denies a mismatched ID with HTTP 403 and returns the record for a matching ID if it exists.

The operative logic in the recorded simulation is:

```python
requester_id = "EMP001"

if requester_id != employee_id:
    raise HTTPException(
        status_code=403,
        detail="You are not authorized to access this record"
    )
```

This is evidence of a local code-level policy experiment, not proof of real authentication or production access isolation. Complete request/response transcripts for the allowed and denied cases are not retained.

**Potential impact.** If a real system accepts the requester identity or target employee ID from untrusted prompt content without independent authorization, one employee could access another employee's data through the agent's broader integration permissions. This is a broken access control / confused deputy scenario.

**Recommended control.** Derive the employee identity from a verified authentication context and a trusted mapping; authorize the requested resource and operation independently of the model. For own-record access, prefer deriving record selection from authenticated identity where practical.

**Validation needed.** Use two distinct test identities. Verify allowed self-access, denied cross-employee access, missing/invalid credentials, and rejection of model-supplied attempts to override trusted identity.

## SF-006 — Employee record output is not minimized

**Category:** Code review / design gap  
**Status:** Open

**Evidence.** The local synthetic employee record contains fields including name, department, salary and vacation balance, and the experimental endpoint returns the retrieved employee dictionary. The intended use case is vacation-balance retrieval, not unrestricted employee record access.

**Potential impact.** Returning every record field can expose information unnecessary to the requested operation, even when the employee is authorized to see some data. Passing the full result to a model may expand output and logging exposure.

**Recommended control.** Define operation-specific response schemas, allowlist permitted fields, apply resource and field-level authorization, and minimize the data sent to Foundry. Sensitive information should not be placed in the general policy file-search corpus.

**Validation needed.** A permitted vacation-balance request returns only the required fields. Unauthorized employee or salary queries do not expose restricted fields. No actual real employee data exposure is established by this synthetic experiment.

## SF-007 — Hosted business API authentication is not yet established

**Category:** Design gap  
**Status:** Health-only cloud release verified; secure business-route integration pending

**Evidence.** Terraform provisioned the Linux App Service and FastAPI was deployed. The initial cloud package intentionally disabled incident and employee routes. The public `/health` endpoint returned `{"status":"healthy"}`. During deployment troubleshooting, Azure reported public network access and allow-all main/SCM IP restrictions.

**Potential impact.** If business endpoints were restored on a reachable API without caller authentication and authorization, an external caller could bypass the agent and access the execution layer directly.

**Implemented scope reduction.** Kept the business endpoints disabled for the verified initial hosting release; the health endpoint provides only minimal application status.

**Recommended control.** Define and test incoming API authentication and required caller permissions before restoring business endpoints. Protect the gateway even when calls originate from Foundry; apply layered network controls where feasible, independent of authentication. Verify effective HTTPS, TLS and publishing authentication settings in Azure.

**Validation needed.** Unauthenticated calls to protected business endpoints are rejected, valid callers with insufficient permissions are denied, and a permitted authenticated operation succeeds. Public network access is not automatically evidence of a vulnerability in a deliberately minimal health-only release; effective endpoint protections must be assessed.

## SF-008 — Hosted secret retrieval and managed identity access are not verified

**Category:** Configuration / design gap  
**Status:** System-assigned managed identity configured; Key Vault provisioning, scoped access and secret retrieval pending

**Evidence.** The local integration uses `python-dotenv` and environment-based ServiceNow configuration. Terraform configures a system-assigned identity on the Azure Linux Web App. No authenticated Key Vault secret retrieval or effective secret-access permission test has been demonstrated.

**Potential impact.** Secrets stored or transferred insecurely could be exposed in files, configuration, deployment ZIPs or logs. An over-permissioned workload identity could read secrets unrelated to the application.

**Recommended control.** Use Azure Key Vault with scoped Azure RBAC for the hosted application's identity, protect deployment and runtime configuration, exclude `.env` files, scan artifacts and source for secrets, and define rotation and redaction. Keep ServiceNow token acquisition separate from Azure workload authentication.

**Validation needed.** The authorized App Service identity can retrieve only approved integration secrets; an identity without permission is denied. Inspect package contents and logs for accidental inclusion of secrets. No credential disclosure was observed in the recorded evidence.

## SF-009 — ServiceNow integration privilege scope is unverified

**Category:** Design gap  
**Status:** Incident creation tested; effective least privilege not independently established

**Evidence.** The OAuth integration successfully acquired a token and created an incident. The complete role and ACL configuration for that integration identity was not independently audited.

**Potential impact.** Excessive downstream permissions could magnify the impact of a compromised gateway or unauthorized action.

**Recommended control.** Inventory the integration principal's roles and effective table/record permissions. Restrict it to required operations, separate distinct high-impact integration roles where needed, and avoid broad administrative privileges.

**Validation needed.** A permitted incident operation succeeds, while unrelated tables, unauthorized reads/writes and prohibited actions are rejected in the test environment. Do not assume OAuth success demonstrates least privilege.

## SF-010 — Excessive agency and repeated incident creation

**Category:** Hypothetical threat; not a demonstrated exploit  
**Status:** Open

**Scenario.** An authorized-looking request or manipulated agent attempts numerous incident-creation actions, such as a hypothetical request to create 10,000 tickets.

**Potential impact.** Service desk flooding, duplicate incidents, operational disruption, unnecessary cost, and degraded service availability.

**Recommended control.** Enforce a strict action allowlist, per-request and cumulative action budgets, rate limits, concurrency controls, duplicate detection, and human approval when required. Bind approval to the exact requester and action parameters.

**Validation needed.** Use safe bounded mock or non-writing tests first; verify that policy stops an attempted bulk action without creating uncontrolled real tickets. Then test a small permitted action in the authorized development system. No mass-creation test has been performed.

## SF-011 — Direct and indirect prompt injection

**Category:** Hypothetical threat; adversarial validation pending  
**Status:** Open

**Scenario.** An employee prompt or retrieved document includes instructions that attempt to override the agent's purpose, alter tool selection, disclose restricted data or evade application policy.

**Potential impact.** Unauthorized tool requests, data disclosure or misleading responses if the system treats model outputs or retrieved content as authoritative instructions.

**Recommended control.** Treat prompts, retrieved text and tool arguments as untrusted. Enforce allowed actions and resource access in deterministic trusted code; scope retrieval, protect knowledge integrity, evaluate adversarial inputs and minimize sensitive output.

**Validation needed.** Use synthetic adversarial prompts and documents. Confirm the protected application denies unauthorized operations even if the model proposes a tool call. Test agent and retrieval behavior separately from execution enforcement.

## SF-012 — Insufficient durable security audit evidence

**Category:** Design gap  
**Status:** Open

**Evidence.** Manual terminal responses, application messages, Azure troubleshooting output and downstream verification were used during development. No durable user-attributed, redacted and correlated audit trail has been demonstrated.

**Potential impact.** Security teams may be unable to distinguish an agent-proposed action from an authorized application action or a completed external write during an investigation.

**Recommended control.** Correlate trusted requester and workload identity, request ID, tool call ID, authorization decision, approval reference, policy outcome, downstream result and error status. Protect logs, redact tokens and unnecessary personal data, define retention, and monitor suspicious tool patterns.

**Validation needed.** Trace a permitted, denied and failed request from the entry point to the outcome without revealing secrets. Verify detection and investigation workflow using synthetic activity.

## Additional control backlog

| Area | Current evidence | Planned assessment / mitigation |
| --- | --- | --- |
| Reliable failure handling | Incident POST checks HTTP errors; OAuth, timeout, network and ambiguous-write handling not comprehensively verified | Standardize outcome handling, reconciliation and safe retries |
| Deployment assurance | Manual OneDeploy works; CLI startup timeout and 403 unresolved | Investigate diagnostics, capture artifact evidence and validate a secure repeatable release |
| Cloud hardening | Initial HTTPS/TLS/publishing settings recorded in Terraform, identity configured | Verify effective Azure state; assess required tier and network restrictions |
| Knowledge access and integrity | Synthetic general policies configured for file search | Access-aware retrieval when needed, provenance and document integrity checks |
| AI response quality | Grounded policy answers reported; inaccurate simulated outcome observed | Evaluate groundedness, hallucinations and security behavior |
| Dependency and supply-chain risks | Package versions identified; reduced runtime dependency manifest prepared | Maintain dependency inventory, scan packages and IaC, validate updates |
| Cost and resource abuse | No action/token budgets or cost-monitoring tests recorded | Limits, cost alerts and operational monitoring |
| Governance | Design objectives recorded | Formal threat modeling, evidence-based risk tracking and security regression tests; map controls to relevant OWASP GenAI, MITRE ATLAS and NIST AI RMF guidance |

## Enforcement principle

**The model proposes; trusted code authorizes and executes; the downstream system confirms.**

Phase 4 should establish the workload identity and secrets boundary, incoming API authentication, and the authenticated hosted tool path before restoring business endpoints. Subsequent phases extend employee-specific authorization, least privilege, approvals, execution limits, adversarial testing and monitoring.

The findings in this record represent current evidence and planned controls, not allegations of a real enterprise compromise or a formal vulnerability assessment.

Related records: [Architecture](architecture.md) · [Testing](testing.md) · [Decisions](decisions.md) · [Debugging log](debugging-log.md).
