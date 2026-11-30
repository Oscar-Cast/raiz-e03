# Pruebas de carga y verificaciones (U2) — dueño: Abdel

Agrega `-e entorno=dev --vault-password-file .vault_pass` cuando trabajes por Tailscale.

| Prueba | Qué demuestra | Cómo |
|---|---|---|
| `nas-restauracion.yml` | U4: un archivo respaldado se restaura idéntico (SHA-256) | `ansible-playbook pruebas/nas-restauracion.yml` |
| `nas-falla-disco.yml` | U4: con un disco fallido el arreglo sigue en línea, se reconstruye solo y el disco se reincorpora | `ansible-playbook pruebas/nas-falla-disco.yml` |
