# DINONAKTIFKAN: gitlab-edu memutus PUT/DELETE dari luar jaringan ITB (diuji dari Azure Cloud Shell),
# jadi runner di Azure tidak bisa mengirim status job. Aktifkan lagi (hapus /* */ di sini, di
# variables.tf, dan di outputs.tf) kalau IP Azure sudah di-whitelist admin gitlab-edu.
/*
# VM runner GitLab di luar cluster yang dikelolanya. Token runner tidak lewat OpenTofu:
# disimpan manual di Key Vault ops, lalu diambil cloud-init lewat managed identity VM.
# Perubahan cloud-init membuat VM dibuat ulang (immutable), bukan diubah lewat SSH.

resource "azurerm_user_assigned_identity" "runner" {
  name                = "id-bnpb-runner"
  resource_group_name = local.rg
  location            = local.location
}

resource "azurerm_role_assignment" "runner_ops_secrets" {
  scope                            = azurerm_key_vault.ops.id
  role_definition_name             = "Key Vault Secrets User"
  principal_id                     = azurerm_user_assigned_identity.runner.principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_virtual_network" "runner" {
  name                = "vnet-bnpb-runner"
  resource_group_name = local.rg
  location            = local.location
  address_space       = ["10.50.0.0/24"]
}

resource "azurerm_subnet" "runner" {
  name                 = "snet-runner"
  resource_group_name  = local.rg
  virtual_network_name = azurerm_virtual_network.runner.name
  address_prefixes     = ["10.50.0.0/26"]
}

# Runner hanya butuh koneksi keluar. IP publik dipakai untuk outbound (VNet baru tidak lagi
# mendapat default outbound access), semua koneksi masuk dari internet ditolak NSG bawaan.
resource "azurerm_public_ip" "runner" {
  name                = "pip-bnpb-runner"
  resource_group_name = local.rg
  location            = local.location
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_security_group" "runner" {
  name                = "nsg-bnpb-runner"
  resource_group_name = local.rg
  location            = local.location

  dynamic "security_rule" {
    for_each = length(var.runner_ssh_allowed_cidrs) > 0 ? [1] : []
    content {
      name                       = "allow-ssh-members"
      priority                   = 100
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "22"
      source_address_prefixes    = var.runner_ssh_allowed_cidrs
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_network_interface" "runner" {
  name                = "nic-bnpb-runner"
  resource_group_name = local.rg
  location            = local.location

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.runner.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.runner.id
  }
}

resource "azurerm_network_interface_security_group_association" "runner" {
  network_interface_id      = azurerm_network_interface.runner.id
  network_security_group_id = azurerm_network_security_group.runner.id
}

resource "azurerm_linux_virtual_machine" "runner" {
  name                  = "vm-bnpb-runner"
  resource_group_name   = local.rg
  location              = local.location
  size                  = var.runner_vm_size
  admin_username        = "bnpb"
  network_interface_ids = [azurerm_network_interface.runner.id]

  disable_password_authentication = true
  admin_ssh_key {
    username   = "bnpb"
    public_key = var.runner_admin_ssh_public_key
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.runner.id]
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = 64
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  custom_data = base64encode(templatefile("${path.module}/templates/runner-cloud-init.yaml.tftpl", {
    gitlab_url             = var.gitlab_url
    runner_version         = var.runner_gitlab_version
    identity_client_id     = azurerm_user_assigned_identity.runner.client_id
    key_vault_name         = azurerm_key_vault.ops.name
    token_secret_protected = "runner-token-protected"
    token_secret_mr        = "runner-token-mr"
  }))

  # Identity harus sudah bisa membaca Key Vault saat cloud-init berjalan
  depends_on = [azurerm_role_assignment.runner_ops_secrets]
}
*/
