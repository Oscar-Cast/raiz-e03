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

provider "azurerm" {
  features {}
  subscription_id = var.suscripcion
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

# Sin reglas de entrada propias: las reglas por omisión de Azure niegan todo lo que venga de
# internet y permiten el tráfico dentro de la VNet. La administración entra por Tailscale.
resource "azurerm_network_security_group" "nube" {
  name                = "${local.prefijo}-nsg"
  location            = azurerm_resource_group.nube.location
  resource_group_name = azurerm_resource_group.nube.name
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

output "prefijo" { value = local.prefijo }

output "vms" {
  description = "VMs de nube: nombre en Azure e IP privada de la ficha"
  value       = { for k, v in azurerm_linux_virtual_machine.vm : k => { recurso = v.name, ip = v.private_ip_address } }
}

output "grupo_recursos" { value = azurerm_resource_group.nube.name }
