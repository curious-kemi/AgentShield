
# Generate a random integer to create a globally unique name
resource "random_integer" "ri" {
  min = 10000
  max = 99999
}

# Create the resource group
data "azurerm_resource_group" "rg" {
  name = var.resource_group_name
}

# Create the Linux App Service Plan
resource "azurerm_service_plan" "appserviceplan" {
  name                = "asp-agentshield"
  location            = "swedencentral"
  resource_group_name = data.azurerm_resource_group.rg.name
  os_type             = "Linux"
  sku_name            = "F1"
}

# Create the web app, pass in the App Service Plan ID

resource "azurerm_linux_web_app" "webapp" {
  name                = "app-agentshield-${random_integer.ri.result}"
  location            = azurerm_service_plan.appserviceplan.location
  resource_group_name = data.azurerm_resource_group.rg.name
  service_plan_id     = azurerm_service_plan.appserviceplan.id

  https_only = true

  identity {
    type = "SystemAssigned"
  }

  app_settings = {
  SCM_DO_BUILD_DURING_DEPLOYMENT = "true"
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

  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false

}
