# Evidencia: sin secretos en el repositorio ni en su historial (condición de aprobación 2)

`make secretos` (`scripts/secretos.sh`, #78) corre **gitleaks** sobre **todo** el historial:
todas las ramas locales y remotas, incluidos los merges (`git log --all -m`). Así también se revisan
las resoluciones de conflictos. El reporte va con `--redact`: nunca contiene el valor de un
secreto, solo el commit, el archivo, la línea y la regla. Queda en `~/raiz-crear/<fecha>-secretos.{json,log}`
de hq-xal-ctl01.

| Fecha | Cabeza de `main` | Commits | Ramas | Hallazgos | Herramienta |
|---|---|---|---|---|---|
| 2026-12-11 | `48b8197` | 156 (120 + 36 merges) | 35 | **0** | gitleaks 8.16.0 (Debian) |
| 2026-12-11 | `57e7765` | 168 | 36 | **0** | gitleaks 8.16.0 + `.gitleaks.toml` (regla `tailscale-authkey`) |

**Control positivo.** En un repositorio desechable, fuera del proyecto, gitleaks detectó un token
falso con formato de GitHub (`leaks found: 1`). El 0 de arriba no se debe a que la herramienta no
detecte nada.

**Llaves de Tailscale.** Las reglas de omisión de gitleaks 8.16 no las reconocen (lo encontró la
revisión del #99), así que `.gitleaks.toml` agrega la regla `tailscale-authkey` (`tskey-auth|api|client-…`).
Con ella, el control positivo detecta también una authkey falsa, y en el historial hay 0. Esas llaves viven solo en el vault
cifrado (`vault_tailscale_authkey`) o se escriben con `read -rs` en ctl01.

**Cómo se mantiene.**
- Los secretos van en `inventario/group_vars/all/vault.yml`, cifrado con Ansible Vault. La
  contraseña (`.vault_pass`) está en `.gitignore`.
- En la documentación se escribe `<SECRETO>`.
- Antes de la entrega se vuelve a correr `make secretos` y se agrega una fila a esta tabla.
- Si un secreto se expone, se **rota** y se quita del historial.
