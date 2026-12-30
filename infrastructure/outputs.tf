# to confirm that our configuration is valid, secure, and aligned with our $5 monthly budget
output "webapp_url" {
  description = "AgentShield Tool Gateway URL"
  value       = "https://${azurerm_linux_web_app.webapp.default_hostname}"
}