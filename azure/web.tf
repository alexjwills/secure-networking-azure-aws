locals {
  # Each VM serves a page naming itself, so the load balancer's choice is visible.
  # %H is systemd's placeholder for the host name.
  web_cloud_init = <<-EOT
    #cloud-config
    write_files:
      - path: /etc/systemd/system/web.service
        content: |
          [Unit]
          Description=Test page for the load balancer
          After=network-online.target

          [Service]
          ExecStartPre=/bin/sh -c 'mkdir -p /var/www && echo "hello from %H" > /var/www/index.html'
          ExecStart=/usr/bin/python3 -m http.server 80 --directory /var/www
          Restart=always

          [Install]
          WantedBy=multi-user.target
    runcmd:
      - systemctl daemon-reload
      - systemctl enable --now web.service
  EOT
}

resource "azurerm_network_interface" "web" {
  count = var.web_enabled ? 2 : 0

  name                = "nic-vm-web-${count.index}-tf"
  location            = local.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = local.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.app_web.id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_linux_virtual_machine" "web" {
  count = var.web_enabled ? 2 : 0

  name                  = "vm-web-${count.index}-tf"
  location              = local.location
  resource_group_name   = azurerm_resource_group.network.name
  size                  = "Standard_B2ats_v2"
  zone                  = tostring(count.index + 1)
  admin_username        = "azureuser"
  network_interface_ids = [azurerm_network_interface.web[count.index].id]
  custom_data           = base64encode(local.web_cloud_init)

  disable_password_authentication = true

  admin_ssh_key {
    username   = "azureuser"
    public_key = file(pathexpand("~/.ssh/vm-app-tf.pub"))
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

resource "azurerm_public_ip" "web_lb" {
  count = var.web_enabled ? 1 : 0

  name                = "pip-lbe-web-tf"
  location            = local.location
  resource_group_name = azurerm_resource_group.network.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
  tags                = local.tags
}

resource "azurerm_lb" "web" {
  count = var.web_enabled ? 1 : 0

  name                = "lbe-web-tf"
  location            = local.location
  resource_group_name = azurerm_resource_group.network.name
  sku                 = "Standard"
  tags                = local.tags

  frontend_ip_configuration {
    name                 = "frontend"
    public_ip_address_id = azurerm_public_ip.web_lb[0].id
  }
}

resource "azurerm_lb_backend_address_pool" "web" {
  count = var.web_enabled ? 1 : 0

  name            = "pool-web"
  loadbalancer_id = azurerm_lb.web[0].id
}

resource "azurerm_lb_probe" "http" {
  count = var.web_enabled ? 1 : 0

  name            = "probe-http"
  loadbalancer_id = azurerm_lb.web[0].id
  protocol        = "Http"
  port            = 80
  request_path    = "/"
}

resource "azurerm_lb_rule" "http" {
  count = var.web_enabled ? 1 : 0

  name                           = "rule-http"
  loadbalancer_id                = azurerm_lb.web[0].id
  protocol                       = "Tcp"
  frontend_port                  = 80
  backend_port                   = 80
  frontend_ip_configuration_name = "frontend"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.web[0].id]
  probe_id                       = azurerm_lb_probe.http[0].id
}

resource "azurerm_network_interface_backend_address_pool_association" "web" {
  count = var.web_enabled ? 2 : 0

  network_interface_id    = azurerm_network_interface.web[count.index].id
  ip_configuration_name   = "internal"
  backend_address_pool_id = azurerm_lb_backend_address_pool.web[0].id
}