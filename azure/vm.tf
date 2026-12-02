resource "azurerm_user_assigned_identity" "vm_app" {
  name                = "id-vm-app-tf"
  location            = local.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = local.tags
}

resource "azurerm_network_interface" "vm_app" {
  name                = "nic-vm-app-tf"
  location            = local.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = local.tags

  # No public_ip_address_id: access is through Bastion only
  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.app_workload.id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_linux_virtual_machine" "app" {
  name                  = "vm-app-tf"
  location              = local.location
  resource_group_name   = azurerm_resource_group.network.name
  size                  = "Standard_B2ats_v2"
  zone                  = "1"
  admin_username        = "azureuser"
  network_interface_ids = [azurerm_network_interface.vm_app.id]

  disable_password_authentication = true

  admin_ssh_key {
    username   = "azureuser"
    public_key = file(pathexpand("~/.ssh/vm-app-tf.pub"))
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.vm_app.id]
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  tags = local.tags
}