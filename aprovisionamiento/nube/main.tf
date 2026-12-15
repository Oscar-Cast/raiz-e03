# Nube de RAÍZ (U7) en Azure for Students. Decisión y costo: docs/adr/0002-proveedor-nube.md.
# Convenciones de la ficha (sección 6.6): nombres raiz-<equipo>-<sitio>-<recurso> y 5 etiquetas.
#
# Autenticación: `az login --use-device-code` en hq-xal-ctl01 (no hay secretos en este archivo).
# La suscripción se toma de ARM_SUBSCRIPTION_ID o de la variable `suscripcion`.
#
# Las VMs NO exponen SSH a internet. Se unen a la tailnet con aprovisionamiento/nube/unir-tailscale.sh
# (login interactivo, sin authkey) y Ansible las alcanza igual que a las locales.

terraform {
  required_version = ">= 1.6"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    # Solo para etiquetar los discos del SO, que azurerm no etiqueta (ver más abajo)
    azapi = {
      source  = "azure/azapi"
      version = "~> 2.0"
    }
  }
}

variable "equipo" { type = string }

variable "responsable" {
  type    = string
  default = "zs24013043"
}

variable "expira" {
  type    = string
  default = "2027-02-28"
}

variable "suscripcion" {
  description = "ID de la suscripción de Azure; si es null se usa ARM_SUBSCRIPTION_ID"
  type        = string
  default     = null
}

variable "region" {
  description = "Región permitida por la política de Azure for Students"
  type        = string
  default     = "northcentralus"
}

variable "tamano_vm" {
  type    = string
  default = "Standard_B2ats_v2" # x86, 2 vCPU, 1 GB; B1s/B1ms/B2s no están disponibles en la suscripción
}

variable "llave_publica" {
  description = "Llave SSH pública del usuario ansible (la del orquestador en hq-xal-ctl01)"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "usuarios_github" {
  description = "Usuarios de GitHub cuyas llaves se agregan al usuario ansible"
  type        = list(string)
  default     = ["Oscar-Cast"]
}

variable "portal_publico" {
  description = "Publicar el portal por HTTPS en internet (IP pública con nombre DNS de Azure, #73)"
  type        = bool
  default     = true
}

provider "azurerm" {
  features {}
  subscription_id = var.suscripcion
  # La cuenta de respaldos no acepta llaves compartidas (#74): el plano de datos va con Entra ID.
  storage_use_azuread = true
}

variable "respaldo_dias" {
  description = "Días que se conservan los respaldos de la base en Blob (#74)"
  type        = number
  default     = 30
}

locals {
  sitio   = "nube"
  prefijo = "raiz-${var.equipo}-${local.sitio}"
  etiquetas = {
    proyecto    = "raiz"
    equipo      = var.equipo
    sitio       = "NUBE"
    responsable = var.responsable
    expira      = var.expira
  }

  # Ficha 6.3: NUBE 10.20.0.0/16; app 10.20.1.0/24, datos 10.20.2.0/24, gestión 10.20.15.0/24
  red_nube = "10.20.0.0/16"
  subredes = {
    app     = "10.20.1.0/24"
    datos   = "10.20.2.0/24"
    gestion = "10.20.15.0/24"
  }

  # Host de la ficha => subred e IP fija (rango .10–.49 de servidores)
  vms = {
    "nube-app01" = { subred = "app", ip = "10.20.1.10" }
    "nube-db01"  = { subred = "datos", ip = "10.20.2.10" }
  }
}

resource "azurerm_resource_group" "nube" {
  name     = "${local.prefijo}-rg"
  location = var.region
  tags     = local.etiquetas
}

resource "azurerm_virtual_network" "nube" {
  name                = "${local.prefijo}-vnet"
  location            = azurerm_resource_group.nube.location
  resource_group_name = azurerm_resource_group.nube.name
  address_space       = [local.red_nube]
  tags                = local.etiquetas
}

resource "azurerm_subnet" "nube" {
  for_each             = local.subredes
  name                 = "${local.prefijo}-snet-${each.key}"
  resource_group_name  = azurerm_resource_group.nube.name
  virtual_network_name = azurerm_virtual_network.nube.name
  address_prefixes     = [each.value]
  # Salida a internet sin IP pública ni NAT Gateway (para apt y Tailscale). Solo laboratorio.
  default_outbound_access_enabled = true
}

# Las reglas por omisión de Azure niegan todo lo que venga de internet y permiten el tráfico dentro
# de la VNet. La administración (SSH) y PostgreSQL siguen solo por Tailscale. Las únicas reglas de
# entrada propias son las del portal público (#73, ADR 0014): 443 y 80, y solo hacia nube-app01.
resource "azurerm_network_security_group" "nube" {
  name                = "${local.prefijo}-nsg"
  location            = azurerm_resource_group.nube.location
  resource_group_name = azurerm_resource_group.nube.name
  tags                = local.etiquetas
}

# 443: el portal por HTTPS. 80: solo para el reto HTTP-01 de Let's Encrypt y para redirigir a HTTPS
# (Caddy no sirve el portal por HTTP a internet).
resource "azurerm_network_security_rule" "portal" {
  for_each                    = var.portal_publico ? { https = { prioridad = 100, puerto = "443" }, http = { prioridad = 110, puerto = "80" } } : {}
  name                        = "permitir-portal-${each.key}"
  priority                    = each.value.prioridad
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_address_prefix       = "Internet"
  source_port_range           = "*"
  destination_address_prefix  = local.vms["nube-app01"].ip
  destination_port_range      = each.value.puerto
  resource_group_name         = azurerm_resource_group.nube.name
  network_security_group_name = azurerm_network_security_group.nube.name
}

# IP pública solo para nube-app01, con nombre DNS de Azure:
# raiz-<equipo>-trazabilidad.<región>.cloudapp.azure.com (no controlamos litoralcafe.mx; ADR 0014).
resource "azurerm_public_ip" "portal" {
  count               = var.portal_publico ? 1 : 0
  name                = "raiz-${var.equipo}-nube-app01-pip"
  location            = azurerm_resource_group.nube.location
  resource_group_name = azurerm_resource_group.nube.name
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "raiz-${var.equipo}-trazabilidad"
  tags                = local.etiquetas
}

resource "azurerm_subnet_network_security_group_association" "nube" {
  for_each                  = azurerm_subnet.nube
  subnet_id                 = each.value.id
  network_security_group_id = azurerm_network_security_group.nube.id
}

resource "azurerm_network_interface" "vm" {
  for_each            = local.vms
  name                = "raiz-${var.equipo}-${each.key}-nic"
  location            = azurerm_resource_group.nube.location
  resource_group_name = azurerm_resource_group.nube.name
  tags                = local.etiquetas

  ip_configuration {
    name                          = "interna"
    subnet_id                     = azurerm_subnet.nube[each.value.subred].id
    private_ip_address_allocation = "Static"
    private_ip_address            = each.value.ip
    public_ip_address_id          = each.key == "nube-app01" && var.portal_publico ? azurerm_public_ip.portal[0].id : null
  }
}

resource "azurerm_linux_virtual_machine" "vm" {
  for_each              = local.vms
  name                  = "raiz-${var.equipo}-${each.key}" # p. ej. raiz-e03-nube-app01
  computer_name         = each.key                         # hostname de la ficha: nube-app01
  location              = azurerm_resource_group.nube.location
  resource_group_name   = azurerm_resource_group.nube.name
  size                  = var.tamano_vm
  admin_username        = "ansible"
  network_interface_ids = [azurerm_network_interface.vm[each.key].id]
  tags                  = local.etiquetas

  disable_password_authentication = true
  admin_ssh_key {
    username   = "ansible"
    public_key = file(pathexpand(var.llave_publica))
  }

  os_disk {
    name                 = "raiz-${var.equipo}-${each.key}-osdisk"
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  # Debian 13 "trixie" (ficha 6: SO base de los servicios Linux)
  source_image_reference {
    publisher = "Debian"
    offer     = "debian-13"
    sku       = "13-gen2"
    version   = "latest"
  }

  # Identidad administrada solo en nube-db01: con ella sube los respaldos a Blob sin llaves ni
  # contraseñas (#74). La app no la necesita. Asignada por el usuario (no la del sistema) para que
  # su principal_id se conozca al planear y el permiso se cree en la misma corrida.
  dynamic "identity" {
    for_each = each.key == "nube-db01" ? [1] : []
    content {
      type         = "UserAssigned"
      identity_ids = [azurerm_user_assigned_identity.db01.id]
    }
  }

  custom_data = base64encode(templatefile("${path.module}/cloud-init.yaml.tftpl", {
    nombre          = each.key
    usuarios_github = var.usuarios_github
  }))
}

# Los discos del SO los crea Azure junto con la VM y no heredan sus etiquetas; la ficha (6.6)
# las exige en todos los recursos. Se aplican con un PATCH de etiquetas sobre cada disco.
resource "azapi_update_resource" "etiquetas_disco_so" {
  for_each    = local.vms
  type        = "Microsoft.Compute/disks@2024-03-02"
  resource_id = "${azurerm_resource_group.nube.id}/providers/Microsoft.Compute/disks/raiz-${var.equipo}-${each.key}-osdisk"
  body = {
    tags = local.etiquetas
  }
  depends_on = [azurerm_linux_virtual_machine.vm]
}

# --- Respaldos de la base de trazabilidad (#74, U4/U7) ---------------------------------------
# Cuenta privada: sin acceso anónimo, sin llaves compartidas (solo Entra ID) y TLS 1.2. Los nombres
# de cuentas de almacenamiento no admiten guiones: raiz<equipo>nuberesp (registro-ficha U7).
resource "azurerm_storage_account" "respaldos" {
  name                            = "raiz${var.equipo}nuberesp"
  resource_group_name             = azurerm_resource_group.nube.name
  location                        = azurerm_resource_group.nube.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false
  default_to_oauth_authentication = true
  tags                            = local.etiquetas

  # Un respaldo borrado (por error o desde una db01 comprometida) se recupera durante 7 días.
  blob_properties {
    delete_retention_policy {
      days = 7
    }
    container_delete_retention_policy {
      days = 7
    }
  }
}

resource "azurerm_storage_container" "respaldos" {
  name                  = "trazabilidad"
  storage_account_id    = azurerm_storage_account.respaldos.id
  container_access_type = "private"
}

# Ciclo de vida: a "cool" a los 7 días y se borran a los respaldo_dias.
resource "azurerm_storage_management_policy" "respaldos" {
  storage_account_id = azurerm_storage_account.respaldos.id
  rule {
    name    = "retencion-trazabilidad"
    enabled = true
    filters {
      prefix_match = ["${azurerm_storage_container.respaldos.name}/"]
      blob_types   = ["blockBlob"]
    }
    actions {
      base_blob {
        tier_to_cool_after_days_since_modification_greater_than = 7
        delete_after_days_since_modification_greater_than       = var.respaldo_dias
      }
    }
  }
}

# Identidad de nube-db01: solo puede escribir y leer blobs en ESE contenedor. Es la única identidad
# de la VM, así que el servicio de metadatos (IMDS) la usa sin indicar client_id.
resource "azurerm_user_assigned_identity" "db01" {
  name                = "raiz-${var.equipo}-nube-db01-id"
  location            = azurerm_resource_group.nube.location
  resource_group_name = azurerm_resource_group.nube.name
  tags                = local.etiquetas
}

resource "azurerm_role_assignment" "db01_respaldos" {
  scope                = azurerm_storage_container.respaldos.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.db01.principal_id
  principal_type       = "ServicePrincipal"
}

output "prefijo" { value = local.prefijo }

output "vms" {
  description = "VMs de nube: nombre en Azure e IP privada de la ficha"
  value       = { for k, v in azurerm_linux_virtual_machine.vm : k => { recurso = v.name, ip = v.private_ip_address } }
}

output "grupo_recursos" { value = azurerm_resource_group.nube.name }

output "portal_url" {
  description = "URL pública del portal (#73); null si portal_publico = false"
  value       = var.portal_publico ? "https://${azurerm_public_ip.portal[0].fqdn}" : null
}

output "respaldo_blob" {
  description = "Destino de los respaldos de la base (#74)"
  value       = "https://${azurerm_storage_account.respaldos.name}.blob.core.windows.net/${azurerm_storage_container.respaldos.name}"
}
