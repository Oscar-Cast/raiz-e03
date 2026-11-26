# Esqueleto de la nube (U7). El proveedor se elige y justifica en docs/adr/0002-proveedor-nube.md.
# Aquí ya quedan fijas las convenciones de la ficha (sección 6.6) para cualquier proveedor.

variable "equipo"      { type = string }
variable "responsable" {
  type    = string
  default = "<matricula>"
}
variable "expira" {
  type    = string
  default = "2027-02-28"
}

locals {
  sitio    = "nube"
  prefijo  = "raiz-${var.equipo}-${local.sitio}"
  etiquetas = {
    proyecto    = "raiz"
    equipo      = var.equipo
    sitio       = "NUBE"
    responsable = var.responsable
    expira      = var.expira
  }
  red_nube     = "10.20.0.0/16"
  subred_app   = "10.20.1.0/24"
  subred_datos = "10.20.2.0/24"
  subred_gest  = "10.20.15.0/24"
}

# Ejemplo de nombre: "${local.prefijo}-app01" => raiz-e03-nube-app01
# Agregar aquí el provider y los recursos (red, nube-app01, nube-db01) con tags = local.etiquetas.
# Las VMs de nube se unen a la tailnet con cloud-init para que Ansible las alcance igual que a las locales.

output "prefijo" { value = local.prefijo }
