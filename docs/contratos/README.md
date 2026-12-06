# Contratos entre servicios

Lo que un servicio expone para que otros lo usen (sin secretos):

- `oidc.md` — clientes OIDC del IdP: issuer, client_id, redirect URIs (Fátima)
- `ldap.md` — base DN, DN de bind por aplicación en `ou=servicios`, puertos (Fátima)
- [`correo.md`](correo.md) — envío SMTP, puertos, listas (`ti@`), registros DNS (Fátima)
- `nas.md` — recursos compartidos y rutas de respaldo (Abdel)
- [`monitoreo.md`](monitoreo.md) — cómo registra un servicio sus checks (Abdel)
