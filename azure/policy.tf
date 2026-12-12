data "azurerm_policy_definition" "allowed_locations" {
  display_name = "Allowed locations"
}

resource "azurerm_resource_group_policy_assignment" "network_locations" {
  name                 = "allowed-locations-network"
  description          = "Resources in the network resource group may only be created in UK South."
  resource_group_id    = azurerm_resource_group.network.id
  policy_definition_id = data.azurerm_policy_definition.allowed_locations.id

  parameters = jsonencode({
    listOfAllowedLocations = {
      value = [local.location]
    }
  })
}

data "azurerm_policy_definition" "require_rg_tag" {
  display_name = "Require a tag on resource groups"
}

resource "azurerm_subscription_policy_assignment" "require_project_tag" {
  name                 = "require-project-tag-rg"
  description          = "Every new resource group must have a project tag, for cost reporting and ownership."
  subscription_id      = "/subscriptions/${var.subscription_id}"
  policy_definition_id = data.azurerm_policy_definition.require_rg_tag.id

  parameters = jsonencode({
    tagName = {
      value = "project"
    }
  })
}

data "azurerm_policy_definition" "storage_public_access" {
  display_name = "Storage accounts should disable public network access"
}

resource "azurerm_resource_group_policy_assignment" "audit_storage_public_access" {
  name                 = "audit-storage-public-access"
  description          = "Flag storage accounts in the network resource group that accept traffic from public networks."
  resource_group_id    = azurerm_resource_group.network.id
  policy_definition_id = data.azurerm_policy_definition.storage_public_access.id

  parameters = jsonencode({
    effect = {
      value = "Audit"
    }
  })
}