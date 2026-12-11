# Rol `active_directory` (U5 · ben-cor-dc01)

Convierte `ben-cor-dc01` en el primer controlador del dominio **`ad.litoralcafe.mx`**
(NetBIOS **`LITORAL`**) con DNS integrado y crea la estructura de la ficha (sección 6.5).

## Qué hace
1. Instala AD DS y DNS.
2. Antes de promover, pone al Administrador local la contraseña `vault_ad_admin_password`
   (al crear el bosque se convierte en el Administrador del dominio).
3. Crea el bosque con `microsoft.ad.domain` (reinicia la VM).
4. DNS: escucha solo en la IP de la ficha y reenvía a `ad_dns_reenviadores`. En modo `dev`
   (Tailscale) el DNS del dominio no responde por la IP de Tailscale: los clientes del dominio
   deben estar en la misma red que el DC. Tailscale no toma el DNS del servidor (`--accept-dns=false`).
   Tailscale arranca con retraso y los servicios tienen 3 min para arrancar (`ad_servicios_espera_ms`):
   con poca RAM quedaba detenido al encender la VM. Ese tiempo vale para todos los servicios y se fija
   en todos los entornos, aunque no haya Tailscale.
5. OUs `personas/{xalapa,coatepec,huatusco,cordoba,itinerantes,temporales}`, `grupos`, `servicios`.
6. Grupos `ti`, `calidad-exportacion`, `planta-{coatepec,huatusco,cordoba}`.
7. Usuarios de `ad_usuarios` (inicial: `turibe`). Contraseña inicial `vault_ad_password_inicial`,
   cambio obligatorio en el primer inicio. Los `tmp-*` expiran el 1 de marzo (fin de cosecha);
   la fecha se escribe solo al crear la cuenta, así que volver a aplicar el rol nunca la reactiva.
8. Bajas: cada uid en `ad_usuarios_baja` queda deshabilitado de inmediato.

## Variables principales
| Variable | Por omisión |
|---|---|
| `ad_dominio` / `ad_netbios` | `dominio_ad` / `netbios_ad` del inventario |
| `ad_dns_reenviadores` | `[10.0.2.3]` (DNS de la NAT de VirtualBox) |
| `ad_usuarios` | `turibe` en `cordoba` |
| `ad_usuarios_baja` | `[]` |

## Secretos (vault)
`vault_ad_admin_password`, `vault_ad_safemode_password`, `vault_ad_password_inicial`.

## Dar de baja a alguien
Agregar su uid a `ad_usuarios_baja` y ejecutar `make probar LIMITE=ben-cor-dc01`.

## Probar
```
make lint
make probar LIMITE=ben-cor-dc01   # dos veces; la segunda con changed=0
```
