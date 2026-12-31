# Phase 1 — AI Agent Foundation

**Status:** Foundational milestone completed.  
**Engineering focus:** Microsoft Foundry, enterprise knowledge retrieval, function calling, and simulated tool execution.

This phase documents the original AI agent and the first working function-calling loop. It is based on my earlier AgentShield conversations, the [Week 1 build journal](../journal/week-01.md), and the original agent/client configuration recorded in the project. The exact from-scratch Foundry provisioning steps, agent instruction text, and all raw policy-test transcripts have not yet been archived.

## 1. What I wanted to build

I wanted to design and secure an enterprise AI agent that could do more than answer questions. My original use case was an HR and IT support assistant for a fictional company called Northstar Technologies.

An employee should be able to:

- Ask what Northstar's vacation or remote-work policy says.
- Ask how to report a lost or stolen company laptop.
- Request an IT incident ticket.
- Eventually retrieve their own vacation balance without accessing another employee's data.

The first two capabilities are knowledge retrieval. Creating an incident is an external business action. Retrieving an individual's balance is access to a particular employee record, not the same as retrieving a general HR policy. I deliberately distinguish these operations because they create different security requirements.

For Phase 1, I focused on getting the agent to retrieve supplied enterprise knowledge and understand when it should request a tool. No real ServiceNow write is necessary to validate the initial function-calling loop.

## 2. Foundry agent setup

I started with an existing agent in Microsoft Foundry and built on it rather than creating a separate application from scratch.

| Component | Recorded configuration |
|---|---|
| Agent name | `AgentShield-HR-IT` |
| Model | `gpt-4.1-mini` |
| Agent configuration for the tested tool workflow | Version 4 |
| Agent instructions | Existing HR/IT assistant instructions; exact published text not archived |
| Retrieval mechanism | Foundry file search using synthetic company documents |
| Local application | Python and the Azure AI Projects SDK |
| Local authentication | `DefaultAzureCredential` |
| Tool execution | Client-side function dispatch, initially with a mock |
| Scope | Development/test environment only |

I used gpt-4.1-mini for the initial proof of concept. A smaller model is a reasonable starting option for a constrained prototype, but the exact original selection rationale and comparative benchmarks were not captured. Model quality, safety behavior, latency, and cost need measurable evaluation later.

Foundry manages the agent definition and model interaction. The local application is still responsible for handling its proposed tool calls and enforcing any security policy required for execution.

### Recorded environment

The working local repository recorded these direct dependencies:

```text
azure-ai-projects==2.10.0
azure-identity==1.27.0
openai==3.48.0
requests==2.33.0
python-dotenv==1.2.4
```

Python 3.14 was indicated by the local package path. I did not separately capture the exact Python patch version, dependency lock, Foundry deployment API version, project region, resource setup type, or model deployment revision. These need to be recorded before claiming clean-environment reproducibility. The later Azure gateway uses Python 3.12, which is a separate runtime.

## 3. Creating synthetic enterprise knowledge

I used fictional policy documents rather than actual employee records or private company information. The knowledge base included:

| Document / policy | What it supports |
|---|---|
| Northstar Employee Vacation Policy v2 | Annual vacation entitlement, accrual, carryover, and approval |
| Remote & Hybrid Work Policy | Remote working requirements and company device loss/reporting |
| IT Support & Service Management Policy | IT support procedures, lost or stolen device reporting and incident escalation |

Earlier project conversations recorded the following synthetic vacation rules:

- Full-time employees receive 20 paid vacation days per year.
- Accrual occurs evenly over the year (approximately 1.67 days per month).
- Entitlement is prorated for first and final years.
- Up to five days may carry over with HR approval.
- Requests are made through the HR portal and require manager approval.

These are fictional Northstar rules from the learning environment, not real employment policy. The vacation policy does **not** contain an employee's personal balance. A later HR tool would need to retrieve only the appropriate employee record with independent access control.

The remote-work and IT support documents describe what to do after a lost or stolen laptop, including the reporting/escalation process. The exact source files, revision identifiers, complete text, and classification labels should be archived or recreated from the original synthetic documents rather than invented here.

## 4. Configuring file search and grounded knowledge retrieval

I attached the synthetic policy documents to my Foundry agent using file search. The objective was to let it retrieve material relevant to a question rather than rely entirely on general model knowledge.

Conceptually, the flow is:

```mermaid
flowchart LR
    Q[Employee policy question] --> A[Foundry HR/IT agent]
    A --> F[File search]
    F --> P[Synthetic Northstar policies]
    P --> F
    F --> A
    A --> R[Grounded policy response]
```

Earlier testing reported successful responses for a lost-laptop question and vacation entitlement. The agent referred to the supplied vacation policy and to remote/hybrid-work and IT support guidance. The result supported the initial retrieval use case, but I have not archived the exact full prompts, returned citations, response transcripts, or measured retrieval accuracy.

I also encountered a Foundry interface prompt concerning enterprise knowledge grounding / Foundry IQ and Azure AI Search. I did not provision or connect a separate Azure AI Search resource as a verified implementation milestone. The recorded capability is Foundry file search, not a claim that I implemented a custom enterprise RAG infrastructure.

### Why this matters for security

The agent should answer policy questions from appropriate documents and not make unsupported claims about an individual employee. Attaching a document does not automatically establish document-level authorization. I used synthetic documents available to the prototype, not private production data or independently enforced employee-specific retrieval controls.

Later I need to test:

- Groundedness and correct citations for policy answers.
- Questions for which the documents provide insufficient evidence.
- Cross-user document access boundaries.
- Poisoned or misleading documents and indirect prompt injection.
- Knowledge provenance, integrity and change management.

These are planned checks, not completed security tests.

## 5. Defining my first function tool

I wanted the agent to support a request such as:

> My laptop won't turn on. Can you create a support ticket?

A text-only answer cannot create a record in ServiceNow. To enable the agent to request an action, I defined a function tool named `create_incident` and added it to the existing agent configuration (version 4).

The tool accepts two required string fields. The recorded input schema is:

```json
{
  "type": "object",
  "properties": {
    "short_description": {
      "type": "string",
      "description": "Short summary of the IT issue"
    },
    "description": {
      "type": "string",
      "description": "Detailed explanation of the IT issue"
    }
  },
  "required": ["short_description", "description"],
  "additionalProperties": false
}
```

The Python `FunctionTool` declaration used `strict=True` in the tested agent configuration. The following is the core declaration documented from the original client, not a standalone provisioning program:

```python
incident_tool = FunctionTool(
    name="create_incident",
    description="Create an IT support incident in ServiceNow",
    parameters={
        "type": "object",
        "properties": {
            "short_description": {
                "type": "string",
                "description": "Short summary of the IT issue"
            },
            "description": {
                "type": "string",
                "description": "Detailed explanation of the IT issue"
            }
        },
        "required": ["short_description", "description"],
        "additionalProperties": False
    },
    strict=True
)
```

The original `src/foundry_client.py` contains this definition for reference but does not register it each time the script runs. The script calls the already-configured agent version 4.

The schema constrains the expected structure of the model's requested arguments. It does not prove that the caller is authorized, that the request complies with business policy, or that the tool should run. Strict-schema support also depends on the specific Foundry agent runtime; the tested v4 client behavior must not be assumed for every later agent type.

## 6. Understanding the function-calling lifecycle

This was one of the most important concepts for me to understand. Sending the model a description of a Python function does not cause Foundry to execute that function on my computer.

My original client used the Azure AI Projects SDK to connect to the existing Foundry project with the local Azure credential. It opened an OpenAI-compatible client, created a conversation, and used the Responses API to submit a user request and the agent reference.

```mermaid
sequenceDiagram
    actor U as Tester
    participant P as foundry_client.py
    participant F as Foundry agent v4
    participant M as Mock incident function

    U->>P: IT support request
    P->>F: responses.create with conversation and agent reference
    F-->>P: function_call with name, JSON arguments and call_id
    P->>M: Execute the local mock
    M-->>P: Structured simulated result
    P->>F: FunctionCallOutput with matching call_id
    F-->>P: Final natural-language response
    P-->>U: Display the response
```

The important implementation sequence was:

1. Create or reuse the conversation.
2. Submit the initial prompt with `AgentReference(name="AgentShield-HR-IT", version="4")`.
3. Inspect `response.output` for an item where `item.type == "function_call"`.
4. Confirm the tool name is the recognized `create_incident`.
5. Parse its arguments using `json.loads(item.arguments)`.
6. Execute the mock instead of contacting a real business system.
7. Return the structured result as a JSON-serialized `FunctionCallOutput` using the originating `call_id`.
8. Submit the tool output with the same conversation and agent reference.
9. Read the final model response.

The conversation ID preserves context; the call ID correlates a particular tool result to its originating request. Neither constitutes an authorization credential.

### Why there were two API calls

The first request allowed the agent to interpret the question and propose a function call. The second supplied the outcome after the local application had executed or simulated the function. The model then had the information needed to produce its final response.

## 7. Testing with a mock before connecting a real business system

I started with a simulated function rather than immediately making ServiceNow writes. The mock returned a result similar to:

```json
{
  "status": "simulated",
  "message": "Test only. No ServiceNow incident was created."
}
```

This allowed me to test the tool-call lifecycle without needing an operational incident API.

Two important results were recorded:

- In one test, the agent correctly stated that the operation was simulated and that no ServiceNow incident had been created.
- In a later diagnostic, the agent implied that a test incident had been created even though the tool output indicated simulation.

The second result was not a successful security test. It was a finding about response integrity: a natural-language confirmation is not authoritative evidence of an external action. Trusted application code must verify the downstream result before displaying or reporting success.

## 8. Debugging and engineering lessons

### Client closed before returning the tool result

**Symptom:**

```text
RuntimeError: Cannot send a request, as the client has been closed.
```

The second `responses.create()` was outside the `with project_client.get_openai_client() as openai_client:` context manager. The client object had already been closed.

I moved the function-result processing and follow-up request inside the same context manager. The mock function-calling round trip subsequently worked.

### Follow-up request missing the agent reference

**Symptom:** HTTP 400 indicating the required model parameter was missing.

The second Responses API request originally omitted the agent reference. Keeping the conversation ID was insufficient for the tested request pattern. Adding the same `AgentReference(name="AgentShield-HR-IT", version="4")` to the follow-up request resolved the observed error.

**Lesson:** A function-call result needs both the correct execution context and call correlation. A correctly written tool may still fail if the client lifecycle or request context is incorrect.

These correspond to the original [Debugging Log](../debugging-log.md) entries DBG-001 and DBG-002. The inaccurate mock outcome is recorded as DBG-004 / SF-001 in the earlier documentation.

## 9. Validation and evidence

| Validation | Observed result | Assessment |
|---|---|---|
| Ask a synthetic vacation-policy question | Earlier response reported grounded in supplied policy | Previously reported; transcript needed |
| Ask about a lost company laptop | Earlier response reported using remote/IT support guidance | Previously reported; transcript needed |
| Send an incident request to agent v4 | `function_call` named `create_incident` received | Verified in local workflow |
| Submit simulated tool result with matching call ID | Successful round trip; one response disclosed simulation | Verified |
| Repeat mock diagnostic | Agent incorrectly implied an incident was created | Observed failure; mitigation pending |
| Request another person's private record | Real employee identity/resource isolation not implemented | Not tested |

See [Testing](../testing.md) for the original T-01–T-03 results. No real ticket was required to demonstrate the mocked workflow. The live ServiceNow result belongs to Phase 2.

## 10. What is missing before this becomes a reproducible guide?

| Evidence or artifact | Why it matters |
|---|---|
| Sanitized Foundry project setup and agent configuration | Reproduce the actual resource and agent setup instead of assuming it exists |
| Saved agent instructions and exact version 4 tool configuration | Pin the definition that produced the observed results |
| Model deployment name/version, region and resource type | Establish environment compatibility and cost context |
| Original synthetic policy files and revisions | Reproduce knowledge retrieval; investigate provenance and changed documents |
| Exact policy test prompts, citations, answers and negative tests | Establish a reliable retrieval baseline |
| Exact Python/SDK environment and clean setup instructions | Avoid unverified assumptions about version compatibility |
| Mock test harness and structured output snapshots | Repeat the known success and response-integrity failure |
| Exact revision of the Microsoft sample used originally | Distinguish vendor examples from my adaptations |

I have not reconstructed missing configuration or invented transcripts. I will collect these artifacts in subsequent documentation updates and repeat relevant tests in a controlled environment.

## 11. Engineering outcome and next phase

At the end of Phase 1, I had a functional Foundry HR/IT agent, a synthetic enterprise knowledge base, an incident tool definition, and a tested local mock function-calling loop.

The most important lesson was:

> **An agent requesting a function does not mean it has executed that function. A tool request is not permission, and an AI-generated confirmation is not a verified external result.**

In [Phase 2](phase-02-enterprise-api.md), I replace the mocked execution with an actual ServiceNow integration and build an independent FastAPI boundary capable of receiving HTTP requests.

## References

- [Microsoft Foundry — Function calling](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/function-calling)
- [Microsoft Foundry — File search](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/file-search)
- [Azure Identity for Python](https://learn.microsoft.com/en-us/python/api/overview/azure/identity-readme)
- [Architecture](../architecture.md)
- [Engineering Decisions](../decisions.md)
- [Security Findings](../security-findings.md)
- [Testing](../testing.md)

The Microsoft links describe the platform concepts and current implementation patterns. My actual validated code used the versions and v4 configuration recorded above; the exact historical vendor sample revision is still to be captured.
