# AgentShield Debugging Log

This log records failures observed during development, supporting evidence, root causes where established, corrective actions, and verification. It distinguishes confirmed fixes from workarounds, unresolved findings, and proposed hardening. The chronological implementation walkthroughs are maintained in the [phase documents](phases/).

## Issue index

| ID | Issue | Status |
| --- | --- | --- |
| DBG-001 | OpenAI client closed before tool-result submission | Resolved |
| DBG-002 | HTTP 400 on second Responses API request | Resolved |
| DBG-003 | ServiceNow write succeeded but Python returned `None` | Return bug resolved; retry protection open |
| DBG-004 | Simulated action described as successful | Open |
| DBG-005 | ServiceNow Basic authentication returned HTTP 401 | OAuth path verified; original Basic auth cause not established |
| DBG-006 | OAuth client-credentials grant was not enabled | Resolved in test instance |
| DBG-007 | Local FastAPI port already in use | Local startup resolved |
| DBG-008 | Azure B1 App Service quota prevented plan creation | Original B1 quota unresolved; alternate deployment succeeded |
| DBG-009 | Azure Policy restricted deployment regions | Resolved for permitted region |
| DBG-010 | Linux application deployment failed to start within ten minutes | Manual deployment succeeded; original startup cause unconfirmed |
| DBG-011 | CLI deployment and SCM endpoint returned HTTP 403 | Workaround verified; original cause unconfirmed |
| DBG-012 | Hosted application root returned HTTP 404 | Expected behavior; no application defect established |

## DBG-001 — OpenAI client closed before tool-result submission

**Phase:** 1 — AI Agent Foundation

**Observed symptom**

```text
RuntimeError: Cannot send a request, as the client has been closed.
```

**Investigation and root cause.** The initial `responses.create()` succeeded, but the follow-up call was placed outside `with project_client.get_openai_client() as openai_client:`. The context manager closed the client before the result could be returned to Foundry.

**Fix.** Move function-call processing and the second `responses.create()` call inside the same `with` block.

**Verification.** The next execution reached the API instead of failing on a closed client. A later complete function-calling round trip succeeded.

**Engineering implication.** The client must remain active for both the tool request and the correlated tool-result response.

## DBG-002 — HTTP 400 on second Responses API request

**Phase:** 1 — AI Agent Foundation

**Observed symptom**

```text
openai.BadRequestError: Error code: 400 - Missing required parameter: 'model'.
```

**Investigation and root cause.** The follow-up request carried `FunctionCallOutput` and the existing conversation ID but omitted `extra_body.agent_reference`.

**Fix.** Include `AgentReference(name="AgentShield-HR-IT", version="4").as_dict()` on both `responses.create()` calls.

**Verification.** The follow-up request returned an agent response after the change.

**Engineering implication.** For the tested endpoint pattern, reusing the conversation ID was insufficient to select the agent.

## DBG-003 — ServiceNow created an incident, but Python returned `None`

**Phase:** 2 — Enterprise API Development and Integration

**Observed symptom.** An incident appeared in ServiceNow, but `create_incident()` returned `None` and the agent described the operation as unsuccessful.

**Investigation and root cause.** The successful `return` was indented inside `if incident_number is None:`, following an earlier return. With a real incident number, Python skipped the entire conditional and implicitly returned `None`.

**Fix.** Place the success return after the missing-number conditional:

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

The HTTP exception handler was also corrected to bind the exception using `as e`. The recorded implementation still returns a generic error rather than exposing the HTTP status in the result.

**Verification.** The corrected end-to-end test returned `INC0010019`, and ticket creation was confirmed in ServiceNow.

**Engineering implication.** **The absence of a valid local result does not prove an external write failed.** Retrying an uncertain POST can create duplicate incidents; reliable reconciliation and deduplication remain unimplemented.

## DBG-004 — Simulated result reported as a created ticket

**Phase:** 1 — AI Agent Foundation (finding retained during Phase 2)

**Observed symptom.** A diagnostic function returned:

```json
{"status":"simulated","message":"Diagnostic test only"}
```

The agent nevertheless responded as if it had created a test IT support ticket. A separate earlier mock test had accurately stated that no ticket was created.

**Root cause status.** The response did not faithfully reflect the structured tool result; the internal model behavior causing this inconsistency has not been established.

**Fix status.** Open. No verified corrective control has been implemented. Proposed improvements include an explicit outcome contract, regression tests for each status, and a trusted confirmation display for business-critical actions.

**Engineering implication.** Agent-generated prose is not an authoritative receipt for an external operation. A mock success is not proof of a live business write.

## DBG-005 — ServiceNow Basic authentication returned HTTP 401

**Phase:** 2 — Enterprise API Development and Integration

**Observed symptom.** An initial Python ServiceNow authentication attempt using Basic authentication returned HTTP 401 Unauthorized. Separately, the ServiceNow REST API Explorer demonstrated successful incident creation.

**Investigation.** The authentication failure concerned the Python integration request; the REST Explorer result demonstrated that the API could create a test incident in its own authenticated context. One did not establish the cause of the other.

**Confirmed root cause.** Not established for the Basic authentication failure. The available record does not establish whether credentials, configuration, or another authorization requirement caused the 401.

**Corrective approach.** Configure OAuth 2.0 client credentials for the integration instead of continuing with Basic authentication.

**Verification.** The OAuth token request and downstream incident creation later succeeded. This verifies the chosen alternative, not a repair of the original Basic authentication configuration.

**Engineering implication.** Diagnose authentication failures at the relevant identity boundary. A successful operation through one identity or client does not establish permission for a different caller.

## DBG-006 — OAuth client-credentials token acquisition initially blocked

**Phase:** 2 — Enterprise API Development and Integration

**Observed symptom.** The initial ServiceNow client-credentials token flow required additional ServiceNow configuration before a token could be obtained.

**Investigation and corrective configuration.** Enable inbound OAuth client-credentials grant support in the test instance and use the configured OAuth integration credentials with the token endpoint. The exact final system-property name and value should be captured from the instance for reproducibility; the earlier conversation recorded the property using shorthand.

**Verification.** The standalone Python token request succeeded; the access token was later used for the verified incident API call.

**Engineering implication.** Configuring an OAuth client is not sufficient by itself: the server must also permit the selected grant and the resulting integration principal must have the required API permissions. Credentials and tokens are never retained in this log.

## DBG-007 — Local FastAPI startup: port already in use

**Phase:** 2 — Enterprise API Development and Integration

**Observed symptom.** A local Uvicorn startup attempt encountered an address-in-use error (reported as `Errno 48`).

**Investigation.** The selected local port was already occupied. This was a listener/startup conflict, not evidence of an error inside the incident-creation function.

**Corrective approach.** Resolve the occupied-port condition before starting the development server again. The conversation records that the conflict was resolved; the exact process-termination or alternate-port command is not retained here.

**Verification.** The FastAPI application was subsequently accessible locally and its health endpoint returned a healthy response.

**Engineering implication.** Diagnose process startup, network listening and application behavior separately.

## DBG-008 — Azure B1 App Service plan rejected with quota error

**Phase:** 3 — Cloud Infrastructure and Hosting

**Observed symptom.** Terraform failed to create `azurerm_service_plan.appserviceplan` for the requested Linux B1 plan in the East US 2 provisioning attempt. Azure returned HTTP 401 Unauthorized, extended error code `70007`, with the following diagnostic values:

```text
Current Limit (B1 App Service instances): 0
Current Usage: 0
Amount required for this deployment (B1 App Service instances): 1
(Minimum) New Limit that you should request: 1
```

The portal also displayed `B1 VMs`, East US 2, as `0 of 30`. The apparent discrepancy triggered investigation into Azure quota views and available support options.

**Investigation.** The Azure error body explicitly identified an insufficient App Service instance quota for the deployment. The similarly named VM quota display did not establish usable capacity for this App Service plan. The available evidence does not establish whether both views represented the same quota metric or backend allocation. The support path repeatedly referred the user to the Azure community rather than yielding a completed quota increase.

**Root cause status.** Azure reported a zero effective B1 App Service quota for the attempted operation. The underlying reason for that allocation or the portal discrepancy remains unverified.

**Corrective approach.** Evaluate alternate regions, subscription restrictions and permitted SKUs instead of repeatedly running Terraform against the blocked configuration.

**Verification.** The original B1 quota was not demonstrated to have increased. A subsequent permitted-region deployment succeeded, and the final reported hosted environment used F1 in Sweden Central.

**Engineering implication.** An HTTP 401 is not always an invalid credential in an Azure control-plane operation. Inspect the error payload, provider, SKU, subscription, region and applicable governance controls before assuming an authentication issue or changing application code.

## DBG-009 — Azure Policy denied resources outside permitted regions

**Phase:** 3 — Cloud Infrastructure and Hosting

**Observed symptom.** During investigation using a separate Azure student subscription, Azure reported that the test resource was disallowed by a policy maintaining a set of approved deployment regions.

**Investigation and root cause.** The policy assignment restricted the region where resources could be deployed. Inspection of the subscription's allowed-region policy identified Sweden Central as an available location.

**Fix.** Use Sweden Central for the permitted provisioning attempt rather than repeatedly targeting a disallowed region.

**Verification.** The resource deployment succeeded in Sweden Central. The subsequent hosted AgentShield app was reported in Sweden Central.

**Important distinction.** The policy denial in the separate subscription was a different error from the original B1 quota failure. Success in an allowed region does not establish that Azure Policy caused the original quota error or that the original B1 quota issue was resolved.

**Engineering implication.** Before deploying cloud resources, check applicable policy assignments, location restrictions and service quotas together. A resource group's name or existing region does not independently establish the region permitted for a newly requested resource.

## DBG-010 — ZIP deployment failed to start the Linux web app

**Phase:** 3 — Cloud Infrastructure and Hosting

**Observed symptom.** `az webapp deploy` reported that the site failed to start within ten minutes. Diagnostics showed zero successful instances and one failed instance. The Azure CLI also warned that build automation is not enabled by default for Linux deployments of this kind.

**Investigation.**

- The application used a Python 3.12 App Service runtime and the Uvicorn startup command.
- The ZIP deployment needed its dependencies to be installed or already packaged.
- The build setting `SCM_DO_BUILD_DURING_DEPLOYMENT=true` was subsequently configured through Terraform.
- The deployed plan was reported as F1. Azure also reported the web app state as `QuotaExceeded`.

**Corrective approach.** Prepare the minimal health-only application, confirm the Python dependency manifest, set build automation, and retry deployment. Inspect startup and deployment logs separately.

**Verification.** The subsequent deployment ultimately succeeded through manual OneDeploy and `GET /health` returned a healthy response.

**Root cause status.** Unconfirmed. Dependency installation, startup configuration and quota state were investigated, but the available runtime logs do not conclusively establish which condition caused the original ten-minute timeout. The manual success is not proof that the CLI or build-setting warning was the root cause.

**Engineering implication.** Infrastructure provisioning, successful package delivery, dependency installation, successful worker startup and application readiness are distinct checkpoints.

## DBG-011 — CLI deployment and SCM access returned HTTP 403

**Phase:** 3 — Cloud Infrastructure and Hosting

**Observed symptoms.**

```text
Failed to connect with status code '403' and reason 'Site Disabled'
```

A subsequent CLI deployment reported:

```text
Error Code: HTTP_403
Deploy Type: ZipDeploy
Runtime: PYTHON|3.12
Region: Sweden Central
Plan SKU: F1
Kudu Status: 403
```

**Investigation.** The reported app configuration showed `Enabled: true`, `PublicNetworkAccess: Enabled`, and `State: QuotaExceeded`. Main and SCM IP restriction rules allowed all access, with SCM configured not to inherit the main site's restrictions. A separate manually created free web app in the same region and resource group, but on a different App Service Plan, also showed a quota-exceeded state while its public URL responded. This meant the state alone did not explain the difference in behavior. SCM access also failed during investigation.

**Workaround.** Manually upload the ZIP through the Azure deployment interface. The deployment reported:

```text
Deployment successful. deployer = OneDeploy deploymentPath = OneDeploy
```

**Verification.** The deployed application's `/health` route responded successfully.

**Root cause status.** Open. Azure quota state, SCM availability, plan differences and access restrictions were considered. Neither the actual cause of the CLI 403 nor the reason manual deployment succeeded was conclusively established.

**Engineering implication.** Do not claim that public-network access, IP restrictions or quota caused a particular failure solely because the corresponding setting was inspected. Record effective state, exact deployment method and verified behavior. A working manual release is not a verified automated deployment procedure.

## DBG-012 — Hosted application root returned HTTP 404

**Phase:** 3 — Cloud Infrastructure and Hosting

**Observed symptom.** Opening the hosted application's base URL returned:

```json
{"detail":"Not Found"}
```

**Investigation and root cause.** The minimal FastAPI application defined a route at `/health` rather than a route at `/`. The response was consistent with a request for an undefined route.

**Resolution.** Request the intended health endpoint rather than treating the root URL as an application dashboard.

**Verification.** The user confirmed the hosted `/health` response:

```json
{"status":"healthy"}
```

**Engineering implication.** An HTTP 404 on an undefined application route is not evidence that deployment failed. A healthy endpoint verifies that the tested application path is serving requests; it does not verify authentication, ServiceNow connectivity or the disabled business endpoints.

## Troubleshooting sequence for future incidents

For a business-action failure, inspect these stages separately:

1. Foundry tool name, arguments and call correlation.
2. Parsed Python input and gateway authorization decision.
3. Local function return and any application exceptions.
4. Downstream ServiceNow HTTP response and actual record.
5. Structured result returned to Foundry and final model-generated message.

For an Azure deployment failure, inspect the stages separately:

1. Subscription, Azure Policy, region and service quota.
2. Terraform plan/app configuration and deployment state.
3. App Service plan and worker state.
4. Package delivery, SCM/Kudu availability and build logs.
5. Dependency installation and runtime startup logs.
6. HTTP health response and, separately, protected business-route tests.

Useful diagnostic commands (use the appropriate app and resource-group names; do not disclose secrets):

```bash
az webapp show --name <app-name> --resource-group <resource-group> \
  --query "{State:state, Enabled:enabled, Availability:availabilityState}" -o table

az webapp log deployment show --name <app-name> --resource-group <resource-group>
az webapp log tail --name <app-name> --resource-group <resource-group>

curl -i https://<app-hostname>/health
```

Record confirmed causes separately from suspected causes. Redact credential values, access tokens and sensitive data; never blindly retry an ambiguous business write. Runtime and deployment logs supporting DBG-010 and DBG-011 remain useful evidence to collect when reproducible.

Related records: [Architecture](architecture.md) · [Engineering decisions](decisions.md) · [Security findings](security-findings.md) · [Testing](testing.md) · [Phase 3](phases/phase-03-cloud-infrastructure.md).
