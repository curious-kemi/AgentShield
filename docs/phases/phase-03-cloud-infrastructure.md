# Phase 3 — Cloud Infrastructure and Hosting

**Status:** Cloud infrastructure provisioned and health-only FastAPI application verified on Azure App Service. Azure CLI deployment failure root cause remains unresolved. Authenticated Foundry tool execution and protected downstream operations are not yet validated.

**Engineering focus:** Terraform, Azure Linux App Service, Python dependencies, managed identity configuration, infrastructure security, application delivery, regional quota/policy troubleshooting, and runtime validation.

This phase documents the transition from [Phase 2](phase-02-enterprise-api.md)'s local API foundation to the cloud. It records the configuration and validation evidence from the deployment conversations, including failed approaches. The current local Terraform source and final effective cloud configuration have not yet been independently reconciled with the public repository.

## 1. What I wanted to achieve

In Phase 2, I had built the local FastAPI application and connected Foundry to ServiceNow using a local Python function-calling client.

My immediate objective was to deploy the FastAPI application to Azure and verify that it could run independently of my local computer. Cloud hosting was not simply an operational convenience. It was necessary to demonstrate the next security controls in a real cloud environment, including managed identity, Key Vault, Azure RBAC, authenticated API access, and cloud security monitoring.

I decided to validate the hosting foundation before enabling business endpoints. The initial deployment would expose only a non-sensitive health check while the incident and employee routes remained disabled.

## 2. Hosting architecture and technology decision

I selected Azure App Service for the existing FastAPI application because it offers managed Python web hosting and integrates with Azure identity and infrastructure management. This allowed me to keep Python/FastAPI without first adding a Docker or Kubernetes dependency.

I also considered Azure Container Apps and Azure Functions when App Service provisioning was blocked. Container Apps would have introduced container image build/registry and different network and runtime configuration work; Functions would have required adapting the API to its execution model. The successful App Service deployment meant that I did not need to redesign the hosting architecture at this stage.

```mermaid
flowchart TD
    H[HTTPS client] --> F[Azure App Service managed frontend]
    F --> W[Linux Web App]
    W --> U[Uvicorn]
    U --> A[FastAPI health-only application]
    A --> R["GET /health: verified"]
    T[Terraform] -.-> S[App Service Plan]
    T -.-> W
    S --> W
    W -.-> I[Configured system-assigned managed identity]
    I -.->|Planned scoped secret access| K[Azure Key Vault]
    A -.->|Planned authenticated integration| N[ServiceNow]
```

Solid lines represent the infrastructure and validated health-only runtime. Dashed lines indicate configuration relationships or future capabilities; Key Vault access and ServiceNow writes from the cloud are not yet verified.

### App Service Plan versus Linux Web App

| Resource | Responsibility |
|---|---|
| App Service Plan | Provides compute capacity, SKU, resource limits, and location |
| Linux Web App | Runs the application within the plan and owns application configuration |
| FastAPI | Implements the HTTP API and future security logic |
| Uvicorn | Application server that launches the FastAPI app and handles incoming requests |
| Terraform | Provisions and manages Azure infrastructure and configuration |
| Azure deployment process | Delivers Python application code into the Web App |

Multiple Web Apps can share an App Service Plan where the selected tier supports it. A provisioned plan does not mean that application code is already deployed or healthy.

## 3. Recorded environment

| Component | Recorded configuration |
|---|---|
| Local Terraform | `1.15.4`, `darwin_arm64` (reported in earlier project conversation) |
| Terraform AzureRM provider | Planned constraint `~> 4`; exact resolved provider version not captured |
| Resource group | Existing Azure resource group looked up through a Terraform data source |
| App Service Plan | Linux; actual validated hosting tier **F1** |
| Region | **Sweden Central** (`swedencentral`) |
| Python runtime | `3.12` on Linux |
| Application server | Uvicorn |
| Deployment method that ultimately succeeded | Manual ZIP upload via Azure OneDeploy |
| Initial application functionality | `GET /health` |

Earlier I attempted both F1 and Basic B1; those provisioning attempts should not be confused with the final running F1 gateway. The exact Terraform state, provider lockfile, Azure CLI version, and final deployed configuration need to be captured before claiming reproducible infrastructure.

F1 was used for the constrained prototype. It has resource quotas and limitations, including lack of Always On, and must not be treated as a production reliability or security baseline.

## 4. Provisioning the infrastructure with Terraform

I selected Terraform rather than manually building the Web App because I wanted repeatable infrastructure, explicit security settings, and an infrastructure change history.

The original code had four important resource/data blocks:

| Terraform address | Function |
|---|---|
| `random_integer.ri` | Random suffix for a globally unique Web App name |
| `data.azurerm_resource_group.rg` | Looks up an existing resource group; does not create it |
| `azurerm_service_plan.appserviceplan` | Defines the Linux App Service Plan |
| `azurerm_linux_web_app.webapp` | Creates the application host and attaches it to its plan |

The Web App refers to the plan's ID and location, creating the necessary Terraform dependency. The resource group and resources may have different locations. Although the original group name referred to a US region, the app itself ultimately deployed in Sweden Central.

### Recorded Terraform configuration pattern

The following is an adapted reference excerpt, based on the configuration supplied in the project and the final reported F1 region/SKU. It is **not** the exact final Terraform module or a freshly tested deployment. Review against the current AzureRM provider version and existing state before applying.

```hcl
resource "random_integer" "ri" {
  min = 10000
  max = 99999
}

data "azurerm_resource_group" "rg" {
  name = var.resource_group_name
}

resource "azurerm_service_plan" "appserviceplan" {
  name                = "asp-agentshield"
  location            = "swedencentral"
  resource_group_name = data.azurerm_resource_group.rg.name
  os_type             = "Linux"
  sku_name            = "F1"
}

resource "azurerm_linux_web_app" "webapp" {
  name                = "app-agentshield-${random_integer.ri.result}"
  location            = azurerm_service_plan.appserviceplan.location
  resource_group_name = data.azurerm_resource_group.rg.name
  service_plan_id     = azurerm_service_plan.appserviceplan.id

  https_only = true

  identity {
    type = "SystemAssigned"
  }

  site_config {
    always_on           = false
    minimum_tls_version = "1.2"
    ftps_state          = "Disabled"

    application_stack {
      python_version = "3.12"
    }

    app_command_line = "python -m uvicorn main:app --host 0.0.0.0 --port 8000"
  }

  app_settings = {
    SCM_DO_BUILD_DURING_DEPLOYMENT = "true"
  }

  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false
}
```

The original B1 Terraform excerpt contained `always_on = true`. Because F1 requires Always On to be disabled, the reference excerpt explicitly uses `false`. This is a compatibility correction based on documented provider behavior, not an independently verified reading of the final applied setting.

Basic Terraform workflow discussed and used:

```bash
terraform fmt
terraform validate
terraform plan
terraform apply
```

Use the correct subscription and authorized resource group. Review a plan before applying it. When changing regions or SKUs, Terraform may propose replacing resources; do not assume that every change is in place. Capture the final resource state securely and never commit the raw state file.

### Infrastructure security configuration

| Setting | Security/operational purpose | Evidence status |
|---|---|---|
| `https_only = true` | Require public HTTPS access | Included in Terraform; effective setting to verify |
| `minimum_tls_version = "1.2"` | Require at least TLS 1.2 | Included in Terraform; effective setting to verify |
| `ftps_state = "Disabled"` | Reduce unnecessary publishing exposure | Included in Terraform; effective setting to verify |
| FTP basic publishing auth disabled | Restrict credential-based publishing | Included in Terraform; effective setting to verify |
| WebDeploy basic publishing auth disabled | Restrict credential-based publishing | Included in Terraform; effective setting to verify |
| System-assigned managed identity | Give the App Service resource an Azure identity | Configured in Terraform; actual principal and privileges not yet verified |
| Public network access | Initial test reachability | Observed enabled during CLI diagnostics |
| Main/SCM access restrictions | Network filtering for app and deployment endpoint | Observed allow-all during diagnostics |
| Build automation | Install dependencies when deploying source ZIP | Applied and verified true after initial failure |

HTTPS and TLS settings protect a communication channel; they do not authenticate a caller or authorize enterprise operations. The public health endpoint is intentionally non-sensitive. Public access to the business routes is not acceptable until the appropriate controls are in place.

The system-assigned identity is also not an incoming user authentication mechanism. It is intended to authenticate the Web App to Azure services such as Key Vault. Granting the identity scoped permissions, proving secret retrieval, and verifying denial of unauthorized secret access are Phase 4 work.

## 5. Regional provisioning and subscription-governance troubleshooting

### Problem 1 — App Service Plan quota failure

I started with constrained Azure hosting to limit cost. F1 provisioning failed in the tested US regions. I attempted the paid Basic B1 tier to determine whether switching SKU would solve the issue.

The B1 attempt in East US 2 returned HTTP 401 with a quota-related message:

```text
Operation cannot be completed without additional quota.
Current Limit (B1 App Service instances): 0
Current Usage: 0
Amount required for this deployment: 1
Minimum New Limit: 1
ExtendedCode: 70007
```

The important detail was not merely the HTTP 401 status; the response described the effective capacity limit as zero. It did not indicate that my Terraform syntax or credentials were the root cause.

The Azure Quotas page (App Service Public Preview) displayed B1 usage of **0 of 30** for the tested subscription and East US 2. The portal's displayed limit conflicted with the provisioning response. Azure support also referred me back to community support rather than resolving the discrepancy.

I reviewed the Terraform dependency chain, SKU compatibility, region, and resource-group configuration. Because the App Service Plan was being rejected before the Web App was created, the Web App's security parameters were not the immediate cause of that particular rejection.

The precise explanation for the reported quota discrepancy was not established.

### Problem 2 — Separate Azure Student subscription policy denial

I tested an entirely different Azure Student subscription. That subscription returned a different error:

```text
Resource was disallowed by Azure:
This policy maintains a set of best available regions where
your subscription can deploy resources.
```

Rather than only focusing on the quota page, I checked the subscription's Azure Policy assignments to see whether it limited permitted deployment locations. Sweden Central was an allowed location.

I changed the region to Sweden Central and successfully provisioned the resource in the student account.

This confirmed a location-governance issue for that separate subscription. It did **not** establish that Azure Policy caused the quota response on the original subscription.

### The successful workaround

I then tested Sweden Central on the original subscription. Provisioning succeeded.

The last deployment diagnostics and user confirmation identified the actual running gateway as F1 in Sweden Central. I did not need to switch to a new hosting architecture.

| Attempt | Outcome |
|---|---|
| F1 in tested US regions | Quota-related creation failures |
| B1 in East US 2 | Effective limit zero, despite quota portal displaying 0 of 30 |
| Azure Student subscription, initial region | Location policy denial |
| Azure Student subscription, Sweden Central | Successful provisioning reported |
| Original subscription, Sweden Central | Successful provisioning reported |
| Actual later hosted Web App | Linux F1, Sweden Central |

**Engineering lesson:** Azure resource provisioning can depend on subscription, SKU, Azure Policy, regional entitlement, and capacity. Different errors should not be collapsed into the same root cause. Changing the region was a successful workaround for the original subscription; the precise effective-quota discrepancy remains unresolved.

See [Debugging Log](../debugging-log.md) for the detailed chronology and update the troubleshooting record with this evidence.

## 6. Preparing the health-only application

The development `main.py` already included a health route, an incident POST endpoint, and experimental employee-data authorization logic described in Phase 2.

However, the incident route was not protected by incoming authentication and the employee route used a simulated requester identity. I deliberately commented these routes and their associated imports out before deploying publicly.

The health-only validation version was:

```python
from fastapi import FastAPI

app = FastAPI()

@app.get("/health")
def health_check():
    return {"status": "healthy"}
```

Local test from the application directory:

```bash
python -m uvicorn main:app --host 127.0.0.1 --port 8000
```

In a second terminal:

```bash
curl http://127.0.0.1:8000/health
```

The user reported that this worked. The expected response was `{"status":"healthy"}`.

I preserved the original integration code for later development. Publishing auxiliary modules does not necessarily expose a route, but I should still include only the files the application actually needs and ensure any synthetic data and integration code contain no embedded secrets.

## 7. Dependency minimization and version pinning

My existing development Python environment included packages unrelated to the gateway, such as Ansible, Boto3, and Azure SDKs. I did not want every installed package included in the gateway deployment.

I inspected application imports using:

```bash
python -m pip list
grep -E '^(import|from) ' main.py servicenow.py employee_data.py
```

I identified that the gateway uses FastAPI and Pydantic for request handling and schema validation, Uvicorn for serving the application, requests for the downstream HTTP calls, and python-dotenv for local configuration.

The gateway `requirements.txt` I created from the recorded package versions contained:

```text
fastapi==0.136.1
pydantic==2.13.4
uvicorn==0.46.0
requests==2.33.0
python-dotenv==1.2.4
```

The original local Foundry orchestration script also needs its Foundry SDK and authentication packages. Its requirements should remain available separately or be deliberately merged into a coherent repository dependency strategy.

These are pinned direct dependencies from the recorded environment, not a complete lockfile or proof that no vulnerability exists. For repeatable and secure builds, I still need clean-environment validation, transitive dependency locking where appropriate, vulnerability scanning, and a controlled update process.

**Engineering lesson:** Dependency minimization reduces unnecessary software supply-chain exposure. Version pinning improves repeatability but does not remove the need for security maintenance.

## 8. Application startup and Azure build automation

App Service provides the Python hosting environment, but it needs to know how to start the application.

I configured the startup command inside the Terraform Web App's `site_config`:

```hcl
app_command_line = "python -m uvicorn main:app --host 0.0.0.0 --port 8000"
```

- `main` refers to the Python module `main.py`.
- `app` refers to the FastAPI application object.
- `0.0.0.0` lets Uvicorn listen on interfaces in the hosting environment.
- Port 8000 is the configured application listener in this deployment.

Azure's managed frontend receives incoming HTTPS traffic and forwards requests to the application. The Uvicorn binding is not itself a direct internet-facing port rule or an authorization control.

The startup command does not upload code or install dependencies. For a source ZIP deployment, I needed Azure build automation to install the required Python packages:

```hcl
app_settings = {
  SCM_DO_BUILD_DURING_DEPLOYMENT = "true"
}
```

This application setting belongs outside the `site_config` block. I chose to manage it through Terraform rather than creating undocumented portal-only changes.

The initial deployment had been attempted before the setting was present. I later verified that the setting was absent, added it through Terraform, applied the change and verified that its value was true.

Kudu provides application deployment and management functionality, while Oryx is Azure's build system for language detection and dependency installation. The application's runtime is Uvicorn/FastAPI. The build and runtime steps are distinct.

## 9. Packaging and deploying the application

I used a source ZIP package. The health-only application only directly requires `main.py` and its runtime dependencies. The following explicit package-selection command was discussed and used for the expanded development bundle:

```bash
zip agentshield-deploy.zip main.py servicenow.py employee_data.py requirements.txt
unzip -l agentshield-deploy.zip
```

The exact final archive list was not saved. Because the business routes were disabled, the additional modules were not needed for serving the health endpoint. A future fresh deployment package should explicitly select necessary files, verify its inventory against the application requirements and exclude secrets, state, virtual environments, generated archives, Git history and real employee data.

I confirmed the target subscription because I had tested different accounts. The following commands represent the recorded investigation/deployment pattern with account-specific resource identifiers replaced by placeholders:

```bash
az account show --query "{Name:name, ID:id}" -o table

az webapp list \
  --resource-group "<resource-group>" \
  --query "[].{Name:name,Location:location,State:state}" \
  -o table

az webapp deploy \
  --resource-group "<resource-group>" \
  --name "<web-app-name>" \
  --src-path agentshield-deploy.zip \
  --type zip
```

The CLI approach was attempted but not the method that ultimately produced the working deployment.

## 10. Deployment troubleshooting — two separate failures

### First CLI deployment: Worker startup timeout

I submitted the ZIP archive using Azure CLI. It warmed up Kudu successfully and began polling deployment status, but eventually reported that the site failed to start within 10 minutes.

The first deployment failure occurred at the worker-startup stage, so the runtime or application build needed investigation. The error did not establish the exact cause.

I identified that `SCM_DO_BUILD_DURING_DEPLOYMENT` was missing from the target application settings.

```bash
az webapp config appsettings list \
  --name "<web-app-name>" \
  --resource-group "<resource-group>" \
  --query "[?name=='SCM_DO_BUILD_DURING_DEPLOYMENT']" \
  -o table
```

The first query returned no matching setting. After applying Terraform, I confirmed that the value was true and the slot setting was false. The latter is unrelated to whether build automation is enabled.

Missing build automation could have caused dependency installation to be skipped, leading to startup errors. However, no log conclusively established a missing module or that this was the sole cause of the initial failure.

### Second CLI deployment: Kudu HTTP 403

After enabling build automation, I retried deployment. It returned:

```text
Error Code: HTTP_403
Stage: Unknown
Runtime: PYTHON|3.12
Deploy Type: ZipDeploy
Region: Sweden Central
Plan SKU: F1
Last Step: HTTP request sent to deployment API
Kudu Status: 403
```

The deployment API was unavailable. I did not establish that Oryx had started or that the application dependencies were at fault for this second failure.

Startup-log retrieval also returned HTTP 403 with a Site Disabled reason.

Diagnostics used or discussed included:

```bash
az webapp log deployment show -n "<web-app-name>" -g "<resource-group>"
az webapp log startup show -n "<web-app-name>" -g "<resource-group>"
az webapp log tail -n "<web-app-name>" -g "<resource-group>"

az webapp show -n "<web-app-name>" -g "<resource-group>" \
  --query "{State:state,Enabled:enabled,Availability:availabilityState,PublicNetworkAccess:publicNetworkAccess}" \
  -o json

az webapp config access-restriction show \
  -n "<web-app-name>" -g "<resource-group>" -o json
```

The management-plane diagnostics reported `QuotaExceeded`, Enabled true, normal availability, and PublicNetworkAccess Enabled. Both the main and SCM access restrictions allowed all.

I had also manually created another F1 Web App in the same resource group and region, on a different App Service Plan. It reported QuotaExceeded but its default application URL responded. The second app had no custom application code or equivalent build workload.

This comparison showed that the QuotaExceeded status alone was insufficient to prove why the AgentShield deployment failed. F1 quota exhaustion remained a plausible explanation, but the effective quota usage and the cause of the SCM error were not independently established. The manually created app's SCM endpoint was also inaccessible in a browser, but its precise error was not captured.

I did not establish that the least-privilege publishing authentication settings caused the 403. I should not weaken them without evidence.

| Investigation | Evidence |
|---|---|
| Initial worker-startup timeout | Confirmed |
| Missing build automation in Azure | Confirmed and corrected |
| Kudu HTTP 403 after correction | Confirmed |
| Public network access and access rules blocking SCM | Not supported by the recorded allow-all settings |
| Specific F1 quota exhausted | Unconfirmed |
| Publishing auth caused failure | Unconfirmed |
| Uvicorn or another package missing on Azure | Suspected, not established |
| Exact CLI deployment root cause | Unresolved |

**Engineering lesson:** Infrastructure status, deployment-service availability, dependency installation, and application startup are distinct conditions. When a new error appears after a configuration change, record it separately instead of applying the initial explanation to every failure.

## 11. Successful deployment through manual OneDeploy

I changed the application delivery method and uploaded the ZIP package manually through the Azure portal's deployment workflow.

The deployment result reported:

```text
Deployment successful.
deployer = OneDeploy
deploymentPath = OneDeploy
```

This confirmed package delivery through the working alternative. It was not enough on its own to establish application readiness, so I tested the application itself.

When I opened the default HTTPS domain without a path, the response was:

```json
{"detail":"Not Found"}
```

This was expected because my health-only application did not define a root `/` route. It was not evidence that the app had failed to start.

I then added `/health` to the actual Azure app URL and received:

```json
{"status":"healthy"}
```

This manually verified that the application was running in Azure. The observed result demonstrated a working independently hosted HTTP API and request routing, without a requirement for my local Uvicorn process to be running.

It does **not** show that the original CLI failure was resolved. Manual OneDeploy is the documented workaround for this milestone. Automated deployment and reproducibility remain open technical debt.

## 12. Validation record

| Experiment or test | Observed outcome | Assessment |
|---|---|---|
| Local health endpoint | Healthy response | Passed |
| F1/B1 provisioning in tested US regions | Quota-related failures | Failed; precise quota discrepancy unresolved |
| Separate student subscription | Azure Policy location denial; Sweden Central worked | Reported permitted-region workaround |
| Original subscription in Sweden Central | Provisioning succeeded | Passed |
| CLI ZIP deployment, first attempt | Site worker failed to start within allotted time | Failed |
| App build-automation setting | Initially absent; subsequently value true verified | Corrected configuration gap |
| CLI ZIP deployment, second attempt | Kudu HTTP 403 | Failed |
| Management-plane diagnostics | Public network enabled, main/SCM allow-all, QuotaExceeded state | Observed, not proof of a single failure cause |
| Manual OneDeploy ZIP upload | Successful | Passed package deployment |
| Default app root | Not Found response | Expected undefined route |
| Cloud-hosted `GET /health` | Healthy response | Passed runtime validation |
| Disabled sensitive routes | Owner disabled them before deployment | Explicit denial/not-found testing still pending |
| Effective managed identity permissions and Key Vault access | Not yet tested | Planned, Phase 4 |
| Hosted authenticated incident creation and Foundry integration | Not yet tested | Planned, Phase 4 |

The test record must distinguish existing manually observed outcomes from proposed future automated security tests. No credentials, subscription identifiers, live app names, or deployment IDs are required in the public record.

## 13. What is still missing?

These evidence gaps must be captured or addressed before describing the cloud configuration as reproducible and secure.

| Missing evidence or artifact | Next evidence to collect |
|---|---|
| Actual final Terraform files and provider lock | Sanitized configuration and `.terraform.lock.hcl`; do not publish raw state |
| Effective runtime/security configuration | Verify F1, region, runtime, HTTPS-only, minimum TLS, publishing auth, identity and network access |
| Environment versions | Confirm `terraform version`, resolved providers, `az version`, local Python version and hosted Python patch version |
| Deployment package | Exact clean archive manifest and reproducible dependency resolution |
| Build/runtime logs | Sanitized logs where available; capture Oryx success and Uvicorn startup evidence |
| Successful deployment identity and delivery method | Document authorized manual deployment steps; investigate CLI 403 later |
| Sensitive endpoint exposure | Verify `/incidents` and employee paths cannot perform actions or return data while disabled; review public `/docs` and OpenAPI exposure |
| Deployment/repository synchronization | Commit the actual health-only app source, synthetic test code, sanitized IaC and correct manifests; no secrets |
| Cloud runtime monitoring and cost controls | Validate F1 resource limits, resource cleanup and monitoring appropriate for the project budget |
| Repeatable deployment and recovery | CI/CD using authorized non-static credentials, vulnerability/IaC checks and deployment verification |

No production-ready capability is inferred from the health test. I have not tested resource-level access restrictions, managed identity secret retrieval, user authentication, protected tools, or agent authorization in the cloud yet.

## 14. Phase 3 outcome and transition to Phase 4

The project now has a running FastAPI application hosted independently in Azure. I preserved the original local Foundry-to-ServiceNow verification and established the platform where the security gateway can be implemented and tested.

> **Successful infrastructure provisioning, application deployment, and application readiness are three distinct milestones.**

Phase 4 will begin with Key Vault, the configured system-assigned managed identity, and least-privilege Azure RBAC. It will then address incoming API identity and action authorization before restoring incident creation and connecting supported Foundry tooling. The health-only route remains the current deployment milestone.

See [Phase 4](phase-04-identity-and-integration.md) as the next implementation record once created.

## References

- [Terraform AzureRM provider — Linux Web App](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/linux_web_app)
- [Terraform AzureRM provider — Service Plan](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/service_plan)
- [Microsoft — Deploy a Python (Django, Flask or FastAPI) web app to Azure](https://learn.microsoft.com/en-us/azure/app-service/quickstart-python)
- [Microsoft — Configure Linux Python apps](https://learn.microsoft.com/en-us/azure/app-service/configure-language-python)
- [Microsoft — ZIP deployment](https://learn.microsoft.com/en-us/azure/app-service/deploy-zip)
- [Microsoft — App Service quotas and metrics](https://learn.microsoft.com/en-us/azure/app-service/web-sites-monitor)
- [Microsoft — Azure subscription and service limits](https://learn.microsoft.com/en-us/azure/azure-resource-manager/management/azure-subscription-service-limits#app-service-limits)
- [Microsoft — Managed identities for App Service](https://learn.microsoft.com/en-us/azure/app-service/app-service-managed-service-identity)
- [Microsoft — Use Key Vault references in App Service](https://learn.microsoft.com/en-us/azure/app-service/app-service-key-vault-references)
- [Architecture](../architecture.md)
- [Engineering Decisions](../decisions.md)
- [Debugging Log](../debugging-log.md)
- [Security Findings](../security-findings.md)
- [Testing](../testing.md)

Official documentation supports the implementation approach; final effective settings and exact historical provider/sample revisions still need to be captured from the working environment.
