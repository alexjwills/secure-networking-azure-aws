resource "azurerm_firewall_policy" "hub" {
  count = var.firewall_enabled ? 1 : 0

  name                = "afwp-hub-tf"
  resource_group_name = azurerm_resource_group.network.name
  location            = local.location
  sku                 = "Basic"
  tags                = local.tags
}

resource "azurerm_firewall_policy_rule_collection_group" "spokes" {
  count = var.firewall_enabled ? 1 : 0

  name               = "rcg-spoke-to-spoke"
  firewall_policy_id = azurerm_firewall_policy.hub[0].id
  priority           = 200

  network_rule_collection {
    name     = "allow-app-to-data"
    priority = 100
    action   = "Allow"

    rule {
      name                  = "ssh-app-to-data"
      protocols             = ["TCP"]
      source_addresses      = azurerm_subnet.app_workload.address_prefixes
      destination_addresses = azurerm_subnet.data_workload.address_prefixes
      destination_ports     = ["22"]
    }
  }
}

resource "azurerm_public_ip" "firewall" {
  count = var.firewall_enabled ? 1 : 0

  name                = "pip-afw-hub-tf"
  location            = local.location
  resource_group_name = azurerm_resource_group.network.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_public_ip" "firewall_mgmt" {
  count = var.firewall_enabled ? 1 : 0

  name                = "pip-afw-hub-mgmt-tf"
  location            = local.location
  resource_group_name = azurerm_resource_group.network.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_firewall" "hub" {
  count = var.firewall_enabled ? 1 : 0

  name                = "afw-hub-tf"
  location            = local.location
  resource_group_name = azurerm_resource_group.network.name
  sku_name            = "AZFW_VNet"
  sku_tier            = "Basic"
  firewall_policy_id  = azurerm_firewall_policy.hub[0].id
  tags                = local.tags

  ip_configuration {
    name                 = "configuration"
    subnet_id            = azurerm_subnet.hub_firewall.id
    public_ip_address_id = azurerm_public_ip.firewall[0].id
  }

  management_ip_configuration {
    name                 = "management"
    subnet_id            = azurerm_subnet.hub_firewall_mgmt.id
    public_ip_address_id = azurerm_public_ip.firewall_mgmt[0].id
  }
}

# Routes in both directions, so the stateful firewall sees each request and its reply
resource "azurerm_route_table" "spoke_app" {
  count = var.firewall_enabled ? 1 : 0

  name                = "rt-spoke-app-tf"
  location            = local.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = local.tags

  route {
    name                   = "data-workload-via-firewall"
    address_prefix         = azurerm_subnet.data_workload.address_prefixes[0]
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = azurerm_firewall.hub[0].ip_configuration[0].private_ip_address
  }
}

resource "azurerm_subnet_route_table_association" "app_workload" {
  count = var.firewall_enabled ? 1 : 0

  subnet_id      = azurerm_subnet.app_workload.id
  route_table_id = azurerm_route_table.spoke_app[0].id
}

resource "azurerm_route_table" "spoke_data" {
  count = var.firewall_enabled ? 1 : 0

  name                = "rt-spoke-data-tf"
  location            = local.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = local.tags

  route {
    name                   = "app-workload-via-firewall"
    address_prefix         = azurerm_subnet.app_workload.address_prefixes[0]
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = azurerm_firewall.hub[0].ip_configuration[0].private_ip_address
  }
}

resource "azurerm_subnet_route_table_association" "data_workload" {
  count = var.firewall_enabled ? 1 : 0

  subnet_id      = azurerm_subnet.data_workload.id
  route_table_id = azurerm_route_table.spoke_data[0].id
}