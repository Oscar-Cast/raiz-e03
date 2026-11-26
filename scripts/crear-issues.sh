#!/usr/bin/env bash
# (Orquestador) Crea las etiquetas y los issues iniciales en GitHub.
# Requiere: gh auth login. Uso:
#   ./scripts/crear-issues.sh <usuario-gh-fatima> <usuario-gh-abdel> <usuario-gh-orquestador>
set -euo pipefail
F="$1"; A="$2"; O="$3"

for l in "U1:monitoreo" "U2:carga" "U3:correo" "U4:almacenamiento" "U5:identidad" \
         "U6:virtualizacion" "U7:nube" "U8:iac" "arranque" "contrato"; do
  gh label create "$l" --force >/dev/null
done

issue() { gh issue create --title "$1" --assignee "$2" --label "$3" --body "$4"; }

issue "Arranque: VMs de Fátima listas (ben-cor-dc01, ben-cor-mail01)" "$F" arranque \
"Crear las VMs Windows Server 2025 y ejecutar scripts/preparar-vm-windows.ps1 en cada una. Criterio: \`make ping\` desde hq-xal-ctl01 responde en ambas."
issue "Arranque: VMs de Abdel listas (ben-coa-srv01, ben-coa-mail01, ben-coa-nas01)" "$A" arranque \
"Crear las VMs Debian 13 y ejecutar scripts/preparar-vm-debian.sh. ben-coa-nas01 con 4 discos virtuales extra de 2 GB para RAID. Criterio: \`make ping\` responde."
issue "Arranque: nodo de control y VMs HQ (ctl01, mon01, ldap01, idp01)" "$O" arranque \
"Crear las VMs, preparar hq-xal-ctl01 como nodo de control (ansible, gh, claude, terraform) y crear el vault."

issue "U5: rol LDAP con el árbol de la sección 6.5" "$F" U5:identidad \
"Rol \`ldap\` en configuracion/directorio/. Base dc=litoralcafe,dc=mx, OUs personas/{xalapa,coatepec,huatusco,cordoba,itinerantes,temporales}, grupos, servicios. Usuarios semilla: rsolis, imendoza, preyes, turibe. Temporales tmp-* con expiración fin de febrero. Idempotente."
issue "U5: Active Directory ad.litoralcafe.mx (NetBIOS LITORAL)" "$F" U5:identidad \
"Rol \`active_directory\` (colección microsoft.ad) en ben-cor-dc01. Contraseñas desde el vault."
issue "U5: IdP con realm litoralcafe, clientes OIDC y MFA admin" "$F" U5:identidad \
"Rol \`idp\` en hq-xal-idp01 (contenedor). Clientes: portal-trazabilidad, tienda, monitoreo, webmail. Publicar en docs/contratos/oidc.md los datos que necesitan los demás (sin secretos)."
issue "U3: correo Linux con SPF, DKIM raiz2026 y DMARC" "$F" U3:correo \
"Rol \`correo_linux\` en ben-coa-mail01. Documentar los registros DNS en docs/registro-ficha.md."
issue "U3: correo Windows en ben-cor-mail01" "$F" U3:correo "Rol \`correo_windows\`."

issue "U4: NAS con RAID en ben-coa-nas01 + prueba de restauración" "$A" U4:almacenamiento \
"Rol \`nas_raid\` en configuracion/almacenamiento/. RAID con mdadm, recursos compartidos, respaldo de Huatusco y una prueba de restauración automatizada."
issue "U1: monitoreo de todo el inventario en hq-xal-mon01" "$A" U1:monitoreo \
"Rol \`monitoreo\`. Debe leer el inventario de Ansible para registrar todos los hosts automáticamente. Login vía OIDC (cliente monitoreo)."
issue "U2: pruebas de carga reproducibles" "$A" U2:carga "Scripts en pruebas/ ejecutables desde hq-xal-ctl01 con \`make\`."
issue "U6: hipervisor hq-xal-hv01 y ADR del tipo 1 elegido" "$A" U6:virtualizacion "ADR en docs/adr/ y rol en configuracion/virtualizacion/."

issue "U7: ADR de proveedor de nube + Terraform con etiquetas obligatorias" "$O" U7:nube \
"aprovisionamiento/nube/. Nombres raiz-<equipo>-nube-<recurso> y etiquetas proyecto, equipo, sitio, responsable, expira."
issue "U7: portal de trazabilidad y tienda en nube-app01/nube-db01" "$O" U7:nube "Rol \`portal\` en configuracion/portal/. Login OIDC."
issue "U8: make aplicar reconstruye todo desde cero" "$O" U8:iac "Prueba completa en ENTORNO=final antes de la entrega."
echo "Issues creados."
