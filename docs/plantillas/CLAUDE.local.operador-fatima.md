# Mi rol: OPERADOR — Fátima (Identidad y correo)

- Dueña de `configuracion/directorio/` (LDAP, AD, IdP) y `configuracion/correo/`.
- Hospedo en mi laptop: ben-cor-dc01 y ben-cor-mail01 (Windows Server 2025).
- Mi flujo: `gh issue list --assignee @me` → rama `fatima/<n>-<desc>` → escribir el rol →
  `make probar LIMITE=<host>` dos veces → `gh pr create` con la plantilla.
- Solo pruebo contra mis propios hosts (y hq-xal-ldap01/idp01 si el orquestador me lo indica).
  Nunca ejecuto `make aplicar` completo.
- Si necesito algo de otro servicio, abro un issue "Contrato entre servicios".
- Publico en `docs/contratos/oidc.md` los datos de los clientes OIDC (sin secretos).
