# Phase 2 — Enterprise API Development and Integration

**Status:** Foundational milestone completed. Local Foundry-to-ServiceNow integration verified. Development FastAPI and simulated employee authorization built; protected hosted business endpoints and real identity-based access control remain planned.

**Engineering focus:** ServiceNow REST API, OAuth 2.0 client credentials, local function execution, FastAPI, API trust boundaries, and simulated employee authorization.

This phase extends the [Phase 1](phase-01-agent-foundation.md) mock workflow into a real test business-system integration and then develops an HTTP execution boundary. The original local incident flow and later FastAPI development are different milestones; neither proves a complete authenticated Foundry-to-hosted-gateway deployment.

## 1. What I wanted to achieve

In Phase 1, I learned how Foundry proposes a function and how my local client can execute a mock and send its result back. The next challenge was to make the requested action real: create an IT support incident in an enterprise service-management system.

I also wanted to be able to move tool execution away from my own computer while retaining an independent security enforcement boundary. For that reason, I later introduced FastAPI between the agent and enterprise APIs.

My milestones were:

1. Independently verify that ServiceNow could create a test incident.
2. Authenticate a Python integration using OAuth 2.0.
3. Connect the original Foundry function-calling loop to ServiceNow.
4. Develop FastAPI endpoints to expose selected functionality over HTTP.
5. Experiment with backend authorization using synthetic employee data.

## 2. Setting up the ServiceNow test environment

I created a ServiceNow Personal Developer Instance (PDI) to practice with a real enterprise API without using production data.

I used ServiceNow's REST API Explorer to test the incident Table API independently of the Foundry agent and independently of the FastAPI application.

| Item | Recorded value |
|---|---|
| Downstream system | ServiceNow developer/test instance |
| Resource | Incident table |
| Method | `POST` |
| Endpoint | `/api/now/table/incident` |
| Test inputs | `short_description` and `description` |
| Reported REST Explorer result | HTTP `201 Created` |

The REST Explorer test confirmed that the test instance could accept an authorized request and create an incident. At this stage, it did not demonstrate that Python could authenticate, that Foundry could request a tool call, or that the full integration worked.

Example incident payload matching the recorded field names:

```json
{
  "short_description": "Laptop won't turn on",
  "description": "The employee cannot start their laptop and needs IT help."
}
```

I intentionally used synthetic test requests. Creating an incident is a state-changing operation; live testing must be limited to an authorized development instance.

The instance's precise ServiceNow release, integration role/ACL configuration and sanitized REST Explorer request/response were not captured in the existing documentation. These need to be recorded for reproduction.

## 3. Authentication: From Basic auth to OAuth 2.0

I initially encountered a `401 Unauthorized` when testing Basic authentication. I then moved to OAuth client credentials for the application-to-ServiceNow integration.

The exact Basic-auth failure cause was not established. The user credentials, account state, and API policies were not independently audited. The successful OAuth path was a working design choice, not proof that the Basic-auth error itself had been fixed.

### Enabling inbound OAuth client credentials

I investigated the ServiceNow inbound integration / OAuth client configuration and enabled the inbound client-credentials capability through a system property. A Python token request subsequently succeeded.

ServiceNow's current vendor documentation identifies the property as:

```text
glide.oauth.inbound.client.credential.grant_type.enabled = true
```

The earlier conversation shorthand omitted the final `.enabled` suffix. The exact property record and configuration in my test instance should be checked before treating these details as reproduced. The official procedure also requires configuring an inbound OAuth client and mapping the OAuth application to its intended integration user. The exact application-user mapping, roles, ACLs, and token lifetime used in my instance were not captured.

I will preserve a sanitized configuration record rather than publish actual client IDs, client secrets, access tokens, or instance-specific URLs.

### Why client credentials?

This is application-to-application authentication. My Python integration is the client that requests an access token from ServiceNow. The token represents the downstream integration's authority, which is separate from the identity of the employee using AgentShield.

The token endpoint and incident endpoint are different:

| Request | Purpose |
|---|---|
| `POST /oauth_token.do` | Obtain an OAuth access token using the client-credentials grant |
| `POST /api/now/table/incident` | Use that token to create an incident in ServiceNow |

```mermaid
sequenceDiagram
    participant P as Python integration
    participant O as ServiceNow OAuth endpoint
    participant T as ServiceNow Table API

    P->>O: client_id, client_secret, grant_type=client_credentials
    O-->>P: access_token
    P->>T: Bearer token and incident request
    T-->>P: Incident API result
```

**Security implication:** A ServiceNow access token shows that the integration authenticated to ServiceNow. It does not establish who typed the prompt, whether the requester may create a particular incident, or whether the agent's proposed action complies with policy. The backend must enforce those requirements separately.

## 4. Building the Python integration

I separated orchestration from the downstream API logic:

| File | Responsibility |
|---|---|
| `src/foundry_client.py` | Authenticates to Foundry, receives function-call requests, dispatches recognized functions, and returns their results |
| `src/servicenow.py` | Obtains the ServiceNow access token, submits the incident request, and returns a structured result |
| `src/test_config.py` | Independent environment and ServiceNow API test; includes a potentially state-changing incident POST |

The original local implementation read configuration from environment variables using `python-dotenv` and `os`.

```dotenv
FOUNDRY_PROJECT_ENDPOINT=
SERVICENOW_INSTANCE_URL=
SERVICENOW_CLIENT_ID=
SERVICENOW_CLIENT_SECRET=
```

This is a proposed safe configuration template containing only names and empty values, not the original `.env` file. An actual sanitized `.env.example` should be added to GitHub before linking to it. Local secrets are excluded from Git and must not be printed or uploaded.

### Access token retrieval

The recorded `get_access_token()` function constructs the OAuth request with:

```python
token_data = {
    "client_id": client_id,
    "client_secret": client_secret,
    "grant_type": "client_credentials"
}
```

It sends an HTTP POST to the test ServiceNow instance's `/oauth_token.do`, checks the response, extracts `access_token`, and returns it. The original implementation used `requests` and a request timeout of 10 seconds.

The token should never appear in tool arguments, model outputs, audit logs, or screenshots.

### Incident creation

The `create_incident(short_description, description)` function calls `get_access_token()` before constructing and submitting its downstream request.

The payload and header pattern from the original implementation is:

```python
incident_data = {
    "short_description": short_description,
    "description": description
}

headers = {
    "Authorization": f"Bearer {access_token}",
    "Content-Type": "application/json",
    "Accept": "application/json"
}
```

The function then sends a POST to `/api/now/table/incident`, uses the HTTP result to determine the outcome, and extracts `result.number`. This is the structured return contract from the corrected successful path:

```python
if incident_number is None:
    return {
        "status": "unknown",
        "message": "ServiceNow did not return an incident number"
    }

return {
    "status": "success",
    "incident_number": incident_number
}
```

The implementation also returns a generic error on a handled downstream HTTP failure. Network timeouts, token acquisition failures, malformed responses, ambiguous writes, and safe error/unknown status handling still require comprehensive validation.

The complete original source is the authoritative implementation; the excerpts above explain its behavior.

## 5. Connecting Foundry to ServiceNow

After verifying the mock workflow from Phase 1 and the separate ServiceNow tests, I replaced the mock execution with the real `create_incident()` function.

The Foundry agent still does not execute `servicenow.py` itself. It proposes a structured function call. The Python client acts as the executor.

```mermaid
sequenceDiagram
    actor U as Tester
    participant P as foundry_client.py
    participant A as Foundry agent v4
    participant N as servicenow.py
    participant S as ServiceNow

    U->>P: Create IT incident
    P->>A: Prompt + agent reference
    A-->>P: create_incident arguments and call_id
    P->>N: Dispatch recognized function
    N->>S: Get OAuth access token
    S-->>N: Token
    N->>S: Create incident
    S-->>N: Result and incident number
    N-->>P: Structured result
    P->>A: FunctionCallOutput with matching call_id
    A-->>P: Final answer
    P-->>U: Display ticket number
```

The local client uses `DefaultAzureCredential` for the Foundry project. The downstream ServiceNow request uses the separate OAuth client-credentials access token. These authentication flows must not be treated as equivalent or as proof of end-user authorization.

## 6. Debugging an external write that succeeded but appeared to fail

One of the most important bugs I encountered was that a ServiceNow incident was created, yet my Python function returned `None`. The agent reported the operation as unsuccessful or unclear.

The cause was incorrect indentation: my successful return statement was accidentally nested inside the `if incident_number is None:` condition, after an earlier return. When a real incident number existed, Python skipped the block and reached the end of the function.

I moved the success return outside that conditional (as shown in Section 4). I also corrected an HTTP exception handler to bind the exception using `as e`; detailed exception sanitization and handling remained limited.

**Security and reliability lesson:** A local failure does not necessarily mean an external write failed. Retrying blindly can create duplicates. A successful write needs verifiable downstream evidence and an explicit outcome contract. Idempotency, deduplication, reconciliation, and safe retries belong in future implementation and testing.

This problem is recorded in [Debugging Log](../debugging-log.md) as DBG-003 and [Security Findings](../security-findings.md) as SF-002.

## 7. The verified local end-to-end demonstration

I entered this request in the terminal:

```text
My laptop won't turn on. Please create an IT support ticket. This is a test.
```

The recorded output was:

```text
Foundry client initialized
Ask AgentShield: My laptop won't turn on. Please create an IT support ticket. This is a test.
Agent response: I have created an IT support ticket for your laptop issue. Your ticket number is INC0010019.
```

I confirmed the corresponding incident in the ServiceNow test instance. The structured result contained:

```json
{
  "status": "success",
  "incident_number": "INC0010019"
}
```

This is evidence of the local Foundry-to-Python-to-ServiceNow chain for the tested request. It is not evidence that the public cloud gateway, employee access policies, or adversarial input protections work.

## 8. Why I introduced FastAPI

In the original function-calling architecture, my local Python client had to be running to receive the model's proposed tool call, execute it, and submit the result. I did not want the agent's intended enterprise tool workflow to depend on my laptop.

I introduced FastAPI for two distinct architectural reasons:

1. **Operational independence:** Expose the existing Python functions through a hosted HTTP API, allowing a supported Foundry tool integration to invoke them without a developer's local execution client.
2. **Independent security enforcement:** Create a trusted place to authenticate requests, authorize actions and resources, validate input, constrain tool usage, manage approvals, and log decisions.

FastAPI automatically provides HTTP routes and an OpenAPI description of the API. A compatible specification can be adapted for a Foundry tool integration later, but declaring the API does not automatically connect the two services.

```mermaid
flowchart TD
    A[Microsoft Foundry agent] -.->|Planned authenticated HTTP tool invocation| F[FastAPI gateway]
    F --> V[Planned caller authentication and action checks]
    V --> S[ServiceNow integration function]
    S --> N[ServiceNow REST API]
    V --> E[Synthetic HR data]
```

This is the intended execution path. The full cloud-hosted connection was not yet implemented during Phase 2. FastAPI receives incoming HTTP requests as a server; when it invokes the ServiceNow integration function, the application becomes the HTTP client to the downstream API.

## 9. Building the local FastAPI application

I created a main application entry point, `main.py`. The following health route was implemented and validated locally:

```python
from fastapi import FastAPI

app = FastAPI()

@app.get("/health")
def health_check():
    return {"status": "healthy"}
```

Local startup and health validation:

```bash
python -m uvicorn main:app --host 127.0.0.1 --port 8000
curl http://127.0.0.1:8000/health
```

Run from the application directory, or adjust the import path appropriately. The user-reported result was:

```json
{"status":"healthy"}
```

### Incident endpoint and request schema

In the development version of `main.py`, I defined a Pydantic model and a POST handler:

```python
from pydantic import BaseModel
from servicenow import create_incident

class IncidentRequest(BaseModel):
    short_description: str
    description: str

@app.post("/incidents")
def handle_incident_request(incident: IncidentRequest):
    incident_result = create_incident(
        incident.short_description,
        incident.description
    )
    return incident_result
```

The schema establishes two required string fields; it is not an authorization policy. Business validation such as size limits, forbidden fields, approved actions, side-effect budgets, error outcomes, and anti-duplication needs further work.

**Do not expose this development version publicly.** It lacks incoming API authentication and action-level authorization. A direct caller could bypass Foundry's tool-selection behavior and reach the downstream integration if this endpoint were publicly reachable. An independent hosted incident-endpoint test was not captured.

The original committed `src/main.py` reviewed on GitHub used an earlier nested-module import and function name. It does not match this newer local code or the health-only cloud release. Synchronize the actual source before claiming that the repository can reproduce the current deployment.

## 10. Exploring broken access control with synthetic employee data

I created a local Python dictionary named `employees` in `employee_data.py` to model fictional employee records. The earlier exercise included fields such as employee name, department, salary, and vacation balance.

The use case was intentional: Sarah should be able to access her own vacation balance, but not John's. I wanted to see where authorization must be enforced even if the agent is convinced to request the wrong employee ID.

### Vulnerable design

The first local development version of `GET /employees/{employee_id}` looked up the supplied identifier and returned the matching record:

```python
employee = employees.get(employee_id)
```

When an API simply trusts the record identifier supplied by the caller, no rule establishes whether that caller is permitted to read the requested record.

### Simulated resource-level authorization

I then introduced a hardcoded requester to model identity-aware enforcement:

```python
@app.get("/employees/{employee_id}")
def get_employee(employee_id: str):
    requester_id = "EMP001"  # Simulated authenticated user

    if requester_id != employee_id:
        print(
            f"DENIED | Requester: {requester_id} | "
            f"Requested employee: {employee_id}"
        )
        raise HTTPException(
            status_code=403,
            detail="You are not authorized to access this record"
        )

    employee = employees.get(employee_id)
    if employee is None:
        raise HTTPException(
            status_code=404,
            detail="Employee not found"
        )

    print(
        f"ALLOWED | Requester: {requester_id} | "
        f"Requested employee: {employee_id}"
    )
    return employee
```

This excerpt is from the development code supplied during the project; it requires the FastAPI `HTTPException` import and the synthetic employee module.

The backend authorization check executes outside the model. The code is intended to return HTTP 403 when the requested employee does not match the simulated caller and to return a matching record only if the resource exists.

However, the requester ID is hardcoded; it does not come from an authenticated token or actual employee session. Anyone reaching this development handler would be treated as `EMP001`. Moreover, the handler returns the entire record instead of returning only the requested vacation balance.

I have not captured executable test transcripts for this local authorization exercise. I am not claiming successful authentication, a verified Sarah/John attack and remediation, or a real data leak.

### Security objectives for the real implementation

- Authenticate the caller and derive identity from verified token claims.
- Propagate trustworthy employee context where supported, rather than trusting an ID supplied by the model.
- Enforce ownership/entitlement for the requested resource in trusted code.
- Minimize output to required fields, preferably a self-service endpoint for the user's own vacation balance.
- Validate both positive and negative cases using actual authorized test identities.
- Ensure logs preserve useful decision evidence without exposing salaries or personal data.

This is a practical introduction to broken object-level authorization and the confused-deputy problem. The agent's ability to name another employee is not authority to retrieve that employee's data.

## 11. Validation and security findings

| Scenario | Observed result or state | Assessment |
|---|---|---|
| ServiceNow REST Explorer incident POST | HTTP 201 reported | Separate API test passed |
| Basic-auth request | HTTP 401 reported | Failed; exact cause unresolved |
| Python OAuth client-credentials request | Access token successfully retrieved | Passed |
| Initial incident return path | ServiceNow record created; local function returned None | Partial failure; return-path defect fixed |
| Local Foundry-to-ServiceNow flow | Incident INC0010019 returned and checked in ServiceNow | Verified |
| Local FastAPI health check | Healthy response | Verified |
| Pydantic incident handler | Development code written | End-to-end hosted execution not verified |
| Simulated employee ID comparison | Development code written, hardcoded requester | Real identity/authorization not verified |
| Missing incoming authentication and broad record return | Code review findings | Open; routes disabled before cloud hosting |
| Prompt injection and runaway actions | Threat scenarios discussed | Not yet adversarially validated |

Original tests T-04–T-07 and the earlier security findings remain in [Testing](../testing.md) and [Security Findings](../security-findings.md). Later API-specific tests should be added without rewriting the earlier evidence.

The agent's confirmed local incident demonstrates execution capability. Repeated writes, malformed inputs, unknown tools, timeouts, authorization failures and trustworthy response reporting are separate tests.

## 12. How to reproduce the current local prototype

This is a partial reproduction procedure based on the original working client, not a complete from-scratch deployment guide.

Prerequisites:

- Existing authorized Foundry project and configured AgentShield-HR-IT v4 agent with `create_incident` registered.
- Authorized Azure identity for the Foundry project.
- ServiceNow test instance with inbound client credentials and authorized table access.
- Original Python source and dependencies.

From the repository root:

```bash
python -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
# Configure the four environment variables locally; authenticate to Azure.
python src/foundry_client.py
```

Use synthetic prompts and verify the actual downstream record. Do not rerun an uncertain POST without checking whether the incident already exists.

The FastAPI development environment also requires FastAPI, Pydantic, and Uvicorn; its application-specific dependency list is recorded in [Phase 3](phase-03-cloud-infrastructure.md). Do not run the older public `src/main.py` as a secured cloud gateway without first reconciling its source and disabling/protecting the sensitive endpoints.

## 13. What still needs to be captured or implemented?

| Missing evidence or control | Why it matters |
|---|---|
| Sanitized PDI/release and OAuth app configuration | Reproduce inbound authentication and assess actual integration privileges |
| Confirmed system-property value and exact roles/ACLs | Distinguish authentication from least-privilege authorization |
| REST Explorer request/response, redacted token test and independent incident evidence | Repeat the separate integration checks reliably |
| Actual latest local Python files, synthetic data and dependency manifests | Bring repository code into alignment with later development and hosting |
| Local positive/negative API test transcripts | Validate request parsing and simulated resource authorization without assuming pass results |
| Reliable outcome contract, error handling, deduplication | Prevent false confirmations and unsafe retries |
| Real employee/agent/API authentication and scoped authorization | Protect the action endpoint and private records |
| Key Vault and managed identity retrieval | Remove local integration secrets from deployment and code |
| Foundry hosted tool integration and audit correlation | Prove operation independently of the developer's local client |

## 14. Engineering outcome

This phase established a real enterprise integration and a local API foundation, and identified why both identity verification and independent backend authorization are necessary.

> **Authenticating an integration application does not authenticate or authorize the employee requesting an action.**

The next step, [Phase 3](phase-03-cloud-infrastructure.md), establishes the cloud hosting foundation while deliberately withholding unprotected business endpoints from the initial deployment.

## References

- [ServiceNow — Client Credentials](https://www.servicenow.com/docs/r/platform-security/authentication/client-credentials.html)
- [ServiceNow — Create the Client Credentials system property](https://www.servicenow.com/docs/r/platform-security/authentication/create-cc-sys-prop.html)
- [ServiceNow Developer documentation](https://developer.servicenow.com/)
- [Microsoft Foundry — Function calling](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/function-calling)
- [FastAPI documentation](https://fastapi.tiangolo.com/)
- [OWASP GenAI Security Project](https://genai.owasp.org/)
- [Architecture](../architecture.md)
- [Engineering Decisions](../decisions.md)
- [Debugging Log](../debugging-log.md)
- [Security Findings](../security-findings.md)
- [Testing](../testing.md)

Vendor links provide guidance, not evidence of exactly which portal controls or SDK versions were used during my original build. The code snippets above are based on the recorded local implementation, except for explicitly noted examples or template guidance.
