# Punto de entrada único del Proyecto RAÍZ
EQUIPO   ?= e03
ENTORNO  ?= lan
LIMITE   ?=
PLAYBOOK := configuracion/site.yml
VAULT    := $(if $(wildcard .vault_pass),--vault-password-file .vault_pass,--ask-vault-pass)
ANSIBLE  := ansible-playbook -i inventario/hosts.yml -e entorno=$(ENTORNO) $(VAULT)

.PHONY: ayuda deps ping lint probar aplicar crear destruir vault-crear vault-editar nube-plan nube-aplicar nube-tailscale nube-destruir verificar carga verificar-servicios respaldo-ahora respaldo-probar secretos

ayuda: ## Muestra esta ayuda
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  %-20s %s\n",$$1,$$2}'

deps: ## Instala colecciones de Ansible
	ansible-galaxy collection install -r requirements.yml

verificar: ## Revisa que el nodo de control tenga las herramientas
	./scripts/verificar-entorno.sh

ping: ## Verifica conectividad con todas las VMs (Linux y Windows)
	ansible -i inventario/hosts.yml -e entorno=$(ENTORNO) $(VAULT) linux -m ansible.builtin.ping
	ansible -i inventario/hosts.yml -e entorno=$(ENTORNO) $(VAULT) windows -m ansible.windows.win_ping

lint: ## Revisa sintaxis y buenas prácticas
	ansible-playbook -i inventario/hosts.yml --syntax-check $(PLAYBOOK)
	-ansible-lint configuracion/

probar: ## Aplica solo a un host: make probar LIMITE=ben-coa-nas01
	@test -n "$(LIMITE)" || (echo "Indica LIMITE=<host>"; exit 1)
	$(ANSIBLE) $(PLAYBOOK) --limit $(LIMITE)

aplicar: ## (Orquestador) Aplica toda la configuración
	$(ANSIBLE) $(PLAYBOOK)

crear: ## (Orquestador) Nube + tailnet + esperar VMs + aplicar ×2 + verificar: make crear ENTORNO=dev [LIMITE=...] (authkey del vault)
	ENTORNO=$(ENTORNO) EQUIPO=$(EQUIPO) CREADOS="$(CREADOS)" DESDE="$(DESDE)" LIMITE="$(LIMITE)" ./scripts/crear.sh

destruir: ## (Orquestador) Destruye la nube y quita sus nodos de Tailscale (TS_API_KEY opcional)
	EQUIPO=$(EQUIPO) CONFIRMAR="$(CONFIRMAR)" ./scripts/destruir.sh

carga: ## (U2) Pruebas de carga: make carga SERVICIO=portal|nas|ad
	@test -n "$(SERVICIO)" || (echo "Indica SERVICIO=portal|nas|ad"; exit 1)
	@test -f pruebas/carga-$(SERVICIO).yml || (echo "No existe pruebas/carga-$(SERVICIO).yml"; exit 1)
	$(ANSIBLE) pruebas/carga-$(SERVICIO).yml

respaldo-ahora: ## (U4/U7) Respaldo inmediato de la base de trazabilidad (local, Blob y NAS)
	ansible -i inventario/hosts.yml -e entorno=$(ENTORNO) $(VAULT) db -b -m ansible.builtin.command -a /usr/local/sbin/raiz-respaldo

respaldo-probar: ## (U4/U7) Restaura el último respaldo de Blob en una base temporal y compara los lotes
	ansible -i inventario/hosts.yml -e entorno=$(ENTORNO) $(VAULT) db -b -m ansible.builtin.command -a /usr/local/sbin/raiz-respaldo-probar

verificar-servicios: ## (U8) Verificación funcional de todos los servicios
	$(ANSIBLE) pruebas/verificar.yml

secretos: ## (U8) Busca secretos en todo el historial con gitleaks; evidencia en ~/raiz-crear/
	./scripts/secretos.sh

vault-crear: ## Crea el archivo cifrado de secretos
	ansible-vault create inventario/group_vars/all/vault.yml $(VAULT)

vault-editar: ## Edita los secretos
	ansible-vault edit inventario/group_vars/all/vault.yml $(VAULT)

# La suscripción sale de la sesión de `az login`; no se guarda en el repo.
NUBE := cd aprovisionamiento/nube && export ARM_SUBSCRIPTION_ID="$$(az account show --query id -o tsv)"

nube-plan: ## Terraform plan de la nube
	$(NUBE) && terraform init && terraform plan -var equipo=$(EQUIPO)

nube-aplicar: ## Terraform apply de la nube
	$(NUBE) && terraform apply -var equipo=$(EQUIPO)

nube-tailscale: ## Une la nube a la tailnet (con TS_AUTHKEY sin enlaces; si no, login en el navegador)
	$(NUBE) && ./unir-tailscale.sh

nube-destruir: ## Destruye los recursos de nube
	$(NUBE) && terraform destroy -var equipo=$(EQUIPO)

.PHONY: nube-encender nube-apagar nube-estado
nube-encender: ## Enciende la nube (db01 y luego app01) y espera a que responda
	EQUIPO=$(EQUIPO) ./scripts/nube-energia.sh encender

nube-apagar: ## Apaga la nube con deallocate (deja de cobrar cómputo)
	EQUIPO=$(EQUIPO) ./scripts/nube-energia.sh apagar

nube-estado: ## Estado de energía de las VMs de nube
	EQUIPO=$(EQUIPO) ./scripts/nube-energia.sh estado
