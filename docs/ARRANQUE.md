# Arranque del equipo — paso a paso

Arquitectura: **un orquestador** (Claude Code en `hq-xal-ctl01`) aplica la configuración a
todas las VMs; **dos operadores** (Claude Code de Fátima y de Abdel) construyen sus roles y
hospedan sus VMs. Se coordinan por **GitHub** (issues → ramas → PRs) y las VMs se ven entre sí
por **Tailscale**.

```
 Laptop Fátima                 Laptop Abdel                  Tu laptop
 ┌──────────────────┐          ┌──────────────────┐          ┌──────────────────────┐
 │ ben-cor-dc01     │          │ ben-coa-srv01    │          │ hq-xal-ctl01 ◄─ Claude│
 │ ben-cor-mail01   │          │ ben-coa-mail01   │          │   Code orquestador   │
 │ Claude Code (op) │          │ ben-coa-nas01    │          │ hq-xal-mon01         │
 └────────┬─────────┘          │ hq-xal-hv01      │          │ hq-xal-ldap01/idp01  │
          │                    │ Claude Code (op) │          └──────────┬───────────┘
          │                    └────────┬─────────┘                     │
          └──────────── Tailscale (tag:raiz) ── SSH/Ansible ────────────┘
                              GitHub: issues · PRs · main
```

## ¿Misma red o cada quien en su casa?

| | **Modo LAN** (por omisión) | **Modo Tailscale** (`ENTORNO=dev`) |
|---|---|---|
| Cuándo | Los tres en el mismo lugar y red | Trabajando a distancia |
| IPs | Las de la ficha (10.10.x.x), reales | Nombres de Tailscale |
| VM | Adaptador 1 **NAT** (internet) + adaptador 2 **Puente/Bridged** | Solo NAT + Tailscale dentro de la VM |
| Script | `MODO=lan IP_FICHA=<ip> bash preparar-vm-debian.sh ...` · Windows: `-IpFicha <ip>` | `TS_AUTHKEY=... bash preparar-vm-debian.sh ...` |

**Prueba de red antes de empezar (2 minutos):** desde tu laptop haz `ping` a la IP de la
laptop de un compañero (`ipconfig` / `ip a`). Si no responde, la red tiene **aislamiento de
clientes** (típico del Wi-Fi de la universidad) y el modo LAN no funcionará ahí. Soluciones,
de mejor a peor:
1. **Switch o router propio** con cables Ethernet (o adaptadores USB-Ethernet): red privada
   del equipo, sin aislamiento y sin chocar con nadie. Es lo más estable para la demo.
2. Un **hotspot del celular** de uno de ustedes (suele permitir tráfico entre clientes).
3. Modo Tailscale aunque estén juntos.

En modo LAN, en VirtualBox: *Configuración de la VM → Red → Adaptador 2 → Conectado a:
Adaptador puente* y elige la tarjeta de tu laptop que está en la red común (Wi-Fi o Ethernet).
Con Wi-Fi, si las VMs no se ven entre laptops, usa Ethernet: algunos puntos de acceso no
aceptan varias MAC por cliente. Las Fases 0–3 siguen igual: solo omite lo de Tailscale.

> Lo que corre en cada laptop se decide por RAM. Las dos VMs Windows Server 2025 piden
> ~4 GB cada una: que las hospede quien tenga 16 GB o más. Si cambian el reparto, editen
> `anfitrion:` en `inventario/hosts.yml` y las plantillas de `docs/plantillas/`.

---

## Fase 0 — Los tres (≈ 45 min cada quien)

1. **Cuenta de GitHub** y [GitHub CLI](https://cli.github.com/) instalado: `gh auth login`.
2. **Llave SSH** en tu máquina y súbela a GitHub (el script de las VMs la descarga de
   `https://github.com/<usuario>.keys`):
   ```bash
   ssh-keygen -t ed25519 -C "<tu-correo>"
   gh ssh-key add ~/.ssh/id_ed25519.pub --title "raiz"
   ```
3. **Hipervisor**: VirtualBox (Windows, Linux, Mac Intel) o KVM/virt-manager (Linux).
   ⚠️ Una Mac con Apple Silicon no corre Windows Server x86: quien tenga una, no hospeda Windows.
4. **Tailscale** en tu laptop (https://tailscale.com/download) y acepta la invitación del
   orquestador a la tailnet del equipo.
5. **Claude Code** con tu cuenta Pro (instrucciones: https://code.claude.com/docs/en/setup).
   Al abrirlo por primera vez inicia sesión con tu cuenta de claude.ai.
6. **Ansible** para poder probar tus roles:
   - Linux/Mac: `pipx install --include-deps ansible ansible-lint`
   - Windows: Ansible no corre nativo como nodo de control → instala **WSL2 con Debian** y
     trabaja el repo desde ahí (Claude Code también dentro de WSL).
7. Descarga Debian 13 netinst y, quien hospede Windows, la ISO de evaluación de
   Windows Server 2025.

---

## Fase 1 — Orquestador (≈ 1.5 h)

1. **Repositorio**
   ```bash
   cd raiz-eNN                     # la carpeta del kit
   sed -i 's/eNN/e03/g' README.md Makefile inventario/group_vars/all/main.yml   # su número
   git init -b main && git add . && git commit -m "Kit de arranque RAÍZ"
   gh repo create raiz-e03 --private --source . --push
   gh repo edit --enable-issues
   ```
   Invita a Fátima y Abdel: *Settings → Collaborators*. Protege `main`: *Settings → Branches →
   Require a pull request before merging*.

2. **Tailscale**
   - En la consola de administración → *Access controls*: pega `docs/tailscale-acl.hujson`
     con los correos reales.
   - *Users → Invite* a Fátima y Abdel.
   - *Settings → Keys → Generate auth key*: **reusable**, **pre-approved**, etiqueta
     `tag:raiz`, caducidad corta. Mándala a tus compañeros por un canal privado (no por el
     repo ni por issues).

3. **Nodo de control `hq-xal-ctl01`**: crea una VM Debian 13 (2 vCPU, 2 GB RAM, 20 GB) y
   dentro, como root:
   ```bash
   apt install -y git
   git clone https://github.com/<tu-usuario>/raiz-e03.git /root/raiz && cd /root/raiz
   export TS_AUTHKEY='tskey-auth-...'
   bash scripts/preparar-vm-debian.sh hq-xal-ctl01 <tu-usuario-gh>
   ```
   Luego, como tu usuario normal dentro de la VM:
   ```bash
   sudo apt install -y make pipx gh && pipx ensurepath
   pipx install --include-deps ansible ansible-lint
   # Terraform: https://developer.hashicorp.com/terraform/install
   sudo apt install gitleaks    # make secretos (#78): busca secretos en el historial
   # Claude Code: https://code.claude.com/docs/en/setup
   ssh-keygen -t ed25519 && gh auth login && gh ssh-key add ~/.ssh/id_ed25519.pub --title ctl01
   git clone git@github.com:<tu-usuario>/raiz-e03.git && cd raiz-e03
   cp docs/plantillas/CLAUDE.local.orquestador.md CLAUDE.local.md
   make deps && make verificar
   ```

4. **Vault de secretos**
   ```bash
   openssl rand -base64 24 > .vault_pass && chmod 600 .vault_pass
   make vault-crear        # copia las claves de vault.yml.example y pon valores reales
   git add inventario/group_vars/all/vault.yml && git commit -m "Vault cifrado" && git push
   ```
   Comparte el contenido de `.vault_pass` con Fátima y Abdel por canal privado.

5. **VMs HQ** que hospedas (hq-xal-mon01, hq-xal-ldap01, hq-xal-idp01): Debian 13, 1–2 GB
   RAM cada una; en cada una `bash scripts/preparar-vm-debian.sh <nombre> <tu-usuario-gh> <usuario-gh-fatima> <usuario-gh-abdel>`
   (incluye a Fátima porque LDAP/IdP son roles suyos y Abdel por el monitoreo).

6. **Issues iniciales**
   ```bash
   ./scripts/crear-issues.sh <gh-fatima> <gh-abdel> <gh-tuyo>
   ```

---

## Fase 2 — Operadores (≈ 1–2 h cada quien)

1. Clona el repo (en WSL si usas Windows) y define tu rol:
   ```bash
   git clone git@github.com:<orquestador>/raiz-e03.git && cd raiz-e03
   cp docs/plantillas/CLAUDE.local.operador-fatima.md CLAUDE.local.md   # o operador-abdel
   echo '<contenido de .vault_pass>' > .vault_pass && chmod 600 .vault_pass
   make deps
   ```
2. Crea las VMs que hospedas (ver tu plantilla) con el **nombre exacto** de la ficha.
   - **Debian** (Abdel): dentro de cada VM, como root:
     ```bash
     export TS_AUTHKEY='tskey-auth-...'
     bash preparar-vm-debian.sh ben-coa-nas01 <gh-orquestador> <gh-tuyo>
     ```
     (Copia el script a la VM con `scp` o `curl` desde el repo. Para `ben-coa-mail01` agrega
     también `<gh-fatima>`, porque el rol de correo es suyo). `ben-coa-nas01` lleva 4 discos
     virtuales extra de 2 GB para el RAID.
   - **Windows Server 2025** (Fátima): en PowerShell como Administrador:
     ```powershell
     Set-ExecutionPolicy -Scope Process Bypass
     .\preparar-vm-windows.ps1 -Nombre ben-cor-dc01 -UsuariosGitHub <gh-orquestador>,<gh-fatima>
     ```
     Reinicia, instala Tailscale para Windows y ejecuta
     `tailscale up --authkey=<llave> --hostname=ben-cor-dc01 --advertise-tags=tag:raiz`.
     Guarda la contraseña del usuario `ansible` con `make vault-editar` como
     `vault_win_ansible_password`.
3. Comenta en tu issue de arranque: "VMs listas".

---

## Fase 3 — Verificación (orquestador)

```bash
tailscale status            # deben aparecer todas las VMs
make ping                   # todas en verde (Linux: pong, Windows: pong)
make aplicar                # aplica la base común a todo
```
Si un host falla: revisa que esté encendido, en la tailnet y con la llave correcta en
`authorized_keys`. Si MagicDNS no resuelve los nombres cortos, define `tailnet_sufijo` en
`inventario/group_vars/all/main.yml`.

---

## Fase 4 — Ciclo de trabajo diario

### Operador (Fátima / Abdel) — pídeselo a tu Claude Code así:

> Lee CLAUDE.md y CLAUDE.local.md. Toma el issue #N asignado a mí, crea la rama, escribe el
> rol en mi carpeta siguiendo la ficha, pruébalo con `make probar LIMITE=<host>` dos veces
> (la segunda debe dar changed=0), activa el rol en configuracion/site.yml y abre el PR con
> la plantilla. No toques carpetas de otros.

### Orquestador — pídeselo a tu Claude Code así:

> Revisa los PRs abiertos con el subagente revisor-ficha. Para cada uno dime si es
> BLOQUEANTE o se puede integrar. Para los aprobados, haz merge (pídeme confirmación),
> actualiza main y ejecuta `make aplicar`. Reporta el resultado en el issue y crea issues de
> seguimiento si algo falló.

> Lee el estado de los issues y el mapa de dependencias de site.yml. ¿Quién está bloqueado
> por quién? Crea los issues de "Contrato entre servicios" que falten.

### Reglas que mantienen al equipo sano
- Un PR pequeño por issue; nada directo a `main`.
- Cada PR lo revisa una persona distinta del autor (Fátima→Abdel, Abdel→orquestador,
  orquestador→Fátima) además del `revisor-ficha`.
- El orquestador aplica al menos una vez al día y avisa si `main` se rompió.
- Antes de la entrega: `make aplicar ENTORNO=final` en un entorno limpio, documentado en
  `docs/runbook.md`.

---

## Problemas comunes

| Síntoma | Causa probable | Solución |
|---|---|---|
| `UNREACHABLE` en `make ping` | VM apagada o fuera de la tailnet | Enciéndela, `tailscale status` dentro de la VM |
| `Permission denied (publickey)` | Falta tu llave en la VM | Repite el script con tu usuario de GitHub |
| Windows: `ansible.windows.win_ping` falla | sshd sin shell PowerShell | Repite `preparar-vm-windows.ps1` |
| `tag:raiz` rechazado al hacer `tailscale up` | ACL sin `tagOwners` o llave sin etiqueta | Revisa `docs/tailscale-acl.hujson` y regenera la llave |
| Claude Code quiere editar carpeta ajena | Falta `CLAUDE.local.md` | Copia tu plantilla de `docs/plantillas/` |
