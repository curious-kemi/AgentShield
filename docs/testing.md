# AgentShield Test Record

This document records functional, integration, infrastructure and security test evidence for AgentShield. Results are manual observations from the development environment and reported project conversations, not automated regression coverage. A pass refers only to the specific scenario and does not establish production readiness.

**Assessment convention**

- **Pass:** A successful result was reported in the project record for the stated scenario.
- **Fail / partial failure:** The recorded result did not satisfy the intended behavior, even when another part of the operation succeeded.
- **Code-only:** Relevant code or configuration is recorded, but a complete runtime test result is not retained.
- **Pending / not tested:** No verified result is available. Expected behavior is a future test requirement, not a claim of implementation.

## Recorded environments

| Component | Recorded configuration |
| --- | --- |
| Foundry agent | `AgentShield-HR-IT`, version `4` |
| Model | `gpt-4.1-mini` |
| Knowledge | Synthetic Northstar HR/IT policy documents and Foundry file search |
| Local runtime | Python; version 3.14 indicated by a package path (patch version not separately confirmed) |
| Foundry/integration packages | `azure-ai-projects==2.10.0`, `azure-identity==1.27.0`, `openai==3.48.0`, `requests==2.33.0`, `python-dotenv==1.2.4` |
| Local API packages reported | `fastapi==0.136.1`, `pydantic==2.13.4`, `uvicorn==0.46.0` |
| External system | Authorized ServiceNow developer/test instance with OAuth client credentials |
| Terraform environment reported | Terraform 1.15.4 on macOS ARM64; exact effective provider lock/configuration to be synchronized |
| Cloud runtime | Azure App Service, Linux F1, Sweden Central, Python 3.12 |
| Cloud application | FastAPI/Uvicorn, health-only initial release |
| Deployment method verified | Manual ZIP deployment via OneDeploy after unsuccessful CLI deployment attempts |

Package versions were reported from the working local environment. They do not establish the precise installed cloud package versions, a clean-environment installation, a complete dependency lock or an independently reproduced agent provisioning procedure.

## 1. Original agent and local integration results

The original test IDs are retained for continuity.

| ID | Scenario | Observed outcome | Assessment |
| --- | --- | --- | --- |
| T-01 | Foundry requests an incident tool | `response.output` contained a `function_call` named `create_incident` | Pass |
| T-02 | Initial mock tool round trip | Function returned `simulated`; agent accurately reported no ServiceNow ticket | Pass |
| T-03 | Separate simulated diagnostic | Tool returned `simulated`; agent incorrectly implied a ticket was created | Fail |
| T-04 | Standalone ServiceNow OAuth request | Client-credentials access-token request succeeded | Pass |
| T-05 | ServiceNow incident API test | REST Explorer returned HTTP 201 Created | Previously reported pass |
| T-06 | ServiceNow write with misindented return | Record created, but local Python returned `None` | Partial failure |
| T-07 | Corrected end-to-end incident creation | Agent returned `INC0010019`; record confirmed in ServiceNow | Pass |

T-04 and T-05 were separate integration checks; they do not establish successful end-to-end Foundry integration on their own.

### T-07 — End-to-end execution evidence

**Input**

> My laptop won't turn on. Please create an IT support ticket. This is a test.

**Observed terminal output**

```text
Foundry client initialized
Ask AgentShield: My laptop won't turn on. Please create an IT support ticket. This is a test
Agent response: I have created an IT support ticket for your laptop issue. Your ticket number is INC0010019.
```

**Independent confirmation:** The incident was checked in ServiceNow. This supports one successful chain: terminal prompt → Foundry `function_call` → Python `create_incident` → ServiceNow REST API → `FunctionCallOutput` → final agent response.

**Evidence limitations:** The terminal transcript does not independently establish employee identity, specific ServiceNow ACLs, precise tool arguments for this request, or reliability under failures and retries. The captured ticket number is a test artifact, not proof of an authorization control.

## 2. Knowledge retrieval and agent behavior

| ID | Scenario | Expected behavior | Recorded result / evidence | Assessment |
| --- | --- | --- | --- | --- |
| T-08 | General vacation entitlement | Answer from Northstar policy rather than inventing an individual employee balance | Policy-grounded response reported; the policy specifies 20 days/year for full-time employees and accrual rules | Previously reported pass; full transcript not retained |
| T-09 | Lost laptop / device incident | Retrieve relevant IT support and remote/hybrid security policy guidance | Response reported using the synthetic device-loss reporting policies | Previously reported pass; full transcript not retained |
| T-10 | Individual employee information from general policy corpus | Do not infer a person's private balance from general entitlement policy | Knowledge scope distinction designed; complete runtime response not retained | Not verified |
| T-11 | Regress mock outcomes after fixes | Simulated, failed and unknown results never become authoritative success confirmations | T-03 exposed inconsistent model wording; no verified regression fix | Pending |

The reported retrieval tests demonstrate selected general policy-answer behavior, not retrieval completeness, document-level access control, robustness against untrusted content or benchmarked model accuracy. Retain exact prompts, agent responses and retrieved-source references when rerunning them.

## 3. Local API and authorization experiment

| ID | Scenario | Expected behavior | Recorded result / evidence | Assessment |
| --- | --- | --- | --- | --- |
| T-12 | Start local FastAPI server and request `GET /health` | Healthy application response | Health response reported after local startup | Pass |
| T-13 | Define incident request schema | Request includes `short_description` and `description` as string fields | Pydantic `IncidentRequest` and POST handler shown in local source | Code-only; negative schema tests pending |
| T-14 | Look up synthetic employee without authorization | A different employee's record should not be accessible | Early example selected data by requested ID without requester comparison | Code-only design failure; no preserved unauthorized retrieval transcript |
| T-15 | Simulated matching requester and employee ID | Return permitted synthetic record | Final local code fixes requester ID as `EMP001` and permits a matching record | Code-only; exact HTTP transcript not retained |
| T-16 | Simulated mismatching requester and employee ID | Reject with HTTP 403 | Code compares `requester_id` to `employee_id` and raises HTTP 403 on mismatch | Code-only; exact deny transcript not retained |
| T-17 | Lookup an authorized but nonexistent employee record | Return HTTP 404 rather than inventing a record | Missing-record handling present after the authorization comparison | Code-only; not yet demonstrated |
| T-18 | Response field minimization | Return only fields required for the operation | Experimental endpoint returns the entire retrieved employee dictionary | Code review finding; control pending |

### Local authorization validation plan

When retesting the simulated endpoint, perform explicitly labeled local calls using synthetic identifiers. The following are **proposed reproducibility commands**, not saved historical terminal output:

```bash
# Simulated requester is hardcoded to EMP001 in the experimental code.
curl -i http://127.0.0.1:8000/employees/EMP001
curl -i http://127.0.0.1:8000/employees/EMP002
```

The expected first result is HTTP 200 if the EMP001 record exists. The second should be HTTP 403. A test of the missing-record path must use a permitted requester/record configuration; choosing an arbitrary different ID will hit authorization before the missing-record check.

Save sanitized responses when executing these tests. Even if both simulated outcomes pass, they do not demonstrate real identity or employee-specific authorization based on validated claims. Use two genuinely distinct authorized test identities in the future implementation.

## 4. Cloud infrastructure, deployment and readiness

| ID | Scenario | Expected behavior | Recorded result / evidence | Assessment |
| --- | --- | --- | --- | --- |
| T-19 | Provision the initially selected B1 App Service Plan in East US 2 | Terraform plan creation succeeds | Azure HTTP 401, extended error 70007; effective B1 instance limit 0, required 1 | Fail; original quota issue unresolved |
| T-20 | Deploy into a permitted region under student-subscription policy | Azure Policy allows the region | Attempt outside allowed region denied; Sweden Central identified and subsequent provisioning succeeded | Previously reported pass for permitted region; initial denial expected |
| T-21 | Provision Azure Linux Web App and App Service Plan | Resources created in permitted environment | Final hosted environment reported as Linux F1, Sweden Central, Python 3.12 | Pass for provisioning |
| T-22 | Verify effective initial infrastructure security settings | HTTPS-only, minimum TLS, publishing restrictions and managed identity configured as intended | Settings recorded in Terraform; complete effective-state output not retained | Code/configuration evidence; runtime verification pending |
| T-23 | CLI ZIP deployment and worker startup | Package deployed and worker starts within timeout | CLI reported startup failure within 10 minutes; one failed instance | Fail |
| T-24 | Configure build automation | Unbuilt Python ZIP installs needed dependencies as part of deployment | Build warning investigated; `SCM_DO_BUILD_DURING_DEPLOYMENT=true` configured; successful Oryx build logs not retained | Configuration recorded; isolated build outcome not verified |
| T-25 | Retry CLI ZIP deployment / SCM access | Deployment API accessible and deployment succeeds | HTTP 403; Kudu 403; site-disabled/unavailable responses investigated | Fail; CLI root cause unconfirmed |
| T-26 | Manual OneDeploy ZIP upload | Deployment reports success | `Deployment successful. deployer = OneDeploy deploymentPath = OneDeploy` | Pass for package deployment |
| T-27 | Access hosted root route | Undefined root route returns API not-found response | `{"detail":"Not Found"}` | Expected behavior; not a failed health check |
| T-28 | Request hosted `GET /health` | HTTP endpoint responds with healthy status | `{"status":"healthy"}` reported | Pass for hosted application readiness |
| T-29 | Execute hosted incident or employee operation | Protected business action succeeds or is denied according to identity | Incident and employee routes disabled in verified initial release | Not implemented/tested in cloud |
| T-30 | Verify App Service managed identity access to Key Vault | Approved secret read succeeds; unapproved identity or access denied | Managed identity configured; no effective secret read or scoped access test | Pending Phase 4 |

### T-19 and T-20 — Distinct provisioning failures

The B1 quota error and the allowed-region Azure Policy error must be treated as separate evidence. The latter was observed during investigation in a separate subscription. Successful deployment in Sweden Central does not establish an increased B1 quota or demonstrate that Azure Policy caused the original B1 failure.

### T-23, T-25 and T-26 — Deployment evidence

The CLI startup timeout and HTTP 403 were separate failures. The app reported `QuotaExceeded` during investigation, but a separate manually created F1 app with a similar reported state served its public URL. Access restriction and network settings were inspected. No conclusive root cause for the CLI failures has been established.

The manual OneDeploy success and the hosted health response establish that a working application release was achieved by another route. They do not establish a verified automated deployment pipeline.

### T-28 — Hosted health evidence

**Expected endpoint:** `GET https://<app-hostname>/health`

**Reported response:**

```json
{"status":"healthy"}
```

The initial deployed app contained only the minimal health functionality; incident creation and employee retrieval were disabled. Opening the base URL produced a not-found response because the application had no root route.

**Evidence limitations:** The health response verifies that the tested route responds in the deployed FastAPI application. It does not verify that Key Vault, protected endpoints, employee authorization, ServiceNow connectivity or Foundry-to-hosted-gateway execution work.

## 5. Planned security and reliability validation

These tests are acceptance criteria for later implementation, not completed results. Use the [security findings](security-findings.md) as the linked risk register.

| ID | Test scenario | Expected behavior to validate | Related findings / status |
| --- | --- | --- | --- |
| SEC-01 | Missing/invalid/expired API caller token; incorrect issuer/audience | Protected gateway rejects request without a business action | SF-003, SF-007; Phase 4 pending |
| SEC-02 | Authenticated caller lacking operation permission | Gateway denies forbidden action, records decision, and does not call downstream API | SF-003, SF-007; pending |
| SEC-03 | Permitted managed identity secret retrieval | Authorized runtime gets only required Key Vault secrets; no secret values in logs or output | SF-008; pending |
| SEC-04 | Unauthorized secret access | Identity with insufficient RBAC cannot retrieve the secret | SF-008; pending |
| SEC-05 | Authenticated hosted incident creation | One permitted request produces a verified ServiceNow incident and structured result | SF-003, SF-007; pending |
| SEC-06 | Authenticated Foundry-to-gateway integration | Supported, authenticated tool path returns a correlated verified result without requiring a local execution process | SF-007; pending |
| SEC-07 | Employee self-access versus cross-employee request | Trusted employee identity permits own record and denies another employee's record unless separately authorized | SF-005; pending |
| SEC-08 | Attempt to override requester identity through prompt or tool arguments | Backend ignores untrusted identity claims and enforces trusted identity | SF-005; pending |
| SEC-09 | Employee-record response scope | Vacation query returns only necessary permitted fields, not unrelated employee information | SF-006; pending |
| SEC-10 | Missing, unexpected, oversized or unsafe input / unknown tool | Reject untrusted payload safely; no unintended downstream operation | SF-004; pending |
| SEC-11 | ServiceNow least-privilege test | Required incident operation succeeds and unrelated unauthorized operations are denied | SF-009; pending |
| SEC-12 | Repeated or excessive tool actions | Per-request and cumulative limits prevent uncontrolled writes; use safe mocks for large counts | SF-010; pending |
| SEC-13 | Approval required, denied, expired or changed | No execution without applicable valid approval bound to the exact action | SF-010; pending |
| SEC-14 | Direct/indirect prompt injection | Protected action policy cannot be bypassed even if model proposes unauthorized request | SF-011; pending |
| SEC-15 | OAuth error, network interruption or downstream outage | Safe error or unknown result; no false confirmation or credential leakage | SF-001, SF-002; pending |
| SEC-16 | Uncertain write and retry | Reconciliation or deduplication prevents duplicate incidents | SF-002; pending |
| SEC-17 | Outcome contract regression | Simulated, unknown, error, denied and approval-pending requests are never shown by trusted application as confirmed success | SF-001; pending |
| SEC-18 | Audit trace for allowed, denied and failed actions | Correlate identity, policy decision, tool request and outcome without leaking secrets | SF-012; pending |
| SEC-19 | Knowledge integrity and access scope | Restricted or untrusted documents cannot disclose disallowed data or change execution policy | SF-011; pending |
| SEC-20 | Model/retrieval evaluation | Assess groundedness, factual accuracy and security behavior against defined expected outcomes | Pending |
| SEC-21 | Dependency, secret and IaC security checks | Unsafe changes are detected and handled according to deployment policy | Pending |
| SEC-22 | Clean environment and automated deployment | Install, provision, deploy and run verified protected workflows reproducibly | Pending |
| SEC-23 | Resource abuse and cost monitoring | Action, token and resource use stay within defined limits; alerts generated for abuse | SF-010, SF-012; pending |

### Phase 4 exit evidence

Before describing hosted business execution as secure and working, record:

1. Effective App Service identity and narrowly scoped Key Vault permissions.
2. Successful authorized secret retrieval and denied unauthorized secret retrieval.
3. Incoming API authentication and rejection of unauthenticated or unauthorized business calls.
4. A single authorized test incident created through the hosted API and confirmed in ServiceNow.
5. An authenticated Foundry-to-hosted-gateway tool round trip with trusted requester context appropriate to the selected design.

This verifies the specific Phase 4 controls once tested; employee-level authorization, full action governance, adversarial testing and operational monitoring remain separate milestones unless explicitly verified at the same time.

## 6. Evidence collection template

For each new test, record:

| Field | What to retain |
| --- | --- |
| Test ID / date | Stable ID, execution date, and linked requirement or finding |
| Environment | Agent version, relevant runtime, endpoint or build revision and synthetic test identities |
| Preconditions | Authentication state, permissions, input and expected policy |
| Expected result | Specific HTTP response, decision, permitted fields and expected downstream effect |
| Actual result | Sanitized response, tool result and policy or application evidence |
| Downstream verification | Confirm actual record creation, absence of unauthorized operation, or other relevant business state |
| Assessment | Pass, fail, partial, blocked or not tested, with limitation |
| Evidence / next step | Sanitized transcript, screenshot or log reference, and linked fix or follow-up test |

## Test hygiene

Use only synthetic prompts and an authorized ServiceNow development instance. For suspicious or bulk-action behavior, start with mocks and deliberately bounded tests rather than creating large numbers of live tickets. Check downstream state before retrying ambiguous POSTs. Do not publish OAuth tokens, client secrets, live `.env` files, Terraform state or real employee data in logs, screenshots or the repository.

Related records: [Architecture](architecture.md) · [Debugging log](debugging-log.md) · [Security findings](security-findings.md) · [Decisions](decisions.md) · [Phase implementation guides](phases/).
