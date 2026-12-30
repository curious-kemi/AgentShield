from fastapi import FastAPI
from pydantic import BaseModel
from servicenow import create_incident
from fastapi import HTTPException
from employee_data import employees


app = FastAPI()


@app.get("/health")
def health_check():
    return {"status": "healthy"}

# FastAPI need to receive ticket information through an HTTP request

# Tells Pydantic to validate incoming data against that structure.
class IncidentRequest(BaseModel):
    short_description: str
    description: str

# Create a POST endpoint that receives IT incident requests
@app.post("/incidents")
def handle_incident_request(incident: IncidentRequest):

    # Get the short description and description from the incoming
    # HTTP request, then pass them to our ServiceNow integration function.
    # The function creates the ticket in ServiceNow and returns its number.
    incident_result = create_incident(
        incident.short_description,
        incident.description
     )

#     # Send the incident number back to whoever called this API.
#     # FastAPI automatically converts this dictionary into a JSON response.
#     return incident_result


@app.get("/employees/{employee_id}")
def get_employee(employee_id: str):

#     # Simulated authenticated user
     requester_id = "EMP001"

#     # Authorization enforcement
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
