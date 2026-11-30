# Pruebas de carga y verificaciones (U2) — dueño: Abdel

Agrega `-e entorno=dev --vault-password-file .vault_pass` cuando trabajes por Tailscale.

| Prueba | Qué demuestra | Cómo |
|---|---|---|
| `hv-contenedor.yml` | U6: el contenedor de prueba que crea el rol `proxmox` corre Debian 13, arrancó sin fallas y tiene red | `ansible-playbook pruebas/hv-contenedor.yml` |
