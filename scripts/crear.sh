#!/usr/bin/env bash
# make crear (#72): construye desde hq-xal-ctl01 todo lo que se hace desde el nodo de control,
# sin pasos intermedios, y mide cada fase (RTO del runbook):
#   1. nube        terraform apply sin preguntas (VNet, nube-app01, nube-db01 con etiquetas)
#   2. tailnet     unir-tailscale.sh con TS_AUTHKEY (sin enlaces) + llaves SSH de la nube por la API de Azure
#   3. esperar     a que respondan todas las VMs del inventario (configuracion/esperar.yml)
#   4. aplicar     configuracion/site.yml
#   5. aplicar ×2  segunda corrida: debe dar changed=0 en todos (idempotencia)
#   6. verificar   pruebas/verificar.yml (make verificar-servicios)
# Las VMs locales las crean antes los crear-vm.ps1 de cada laptop (#69, #70, #71); este script
# solo las espera.
#
# Uso (en ctl01, en la raíz del repo):
#   make crear ENTORNO=dev [CREADOS="hq-xal-mon01 ben-coa-srv01"] [DESDE=esperar] [LIMITE=...]
#
#   CREADOS: VMs locales recién creadas: se borra su huella vieja de known_hosts y la nueva se
#            acepta la primera vez (StrictHostKeyChecking=accept-new: nunca acepta una huella
#            DISTINTA de la guardada). Las de la nube se leen por la API de Azure (fase 2).
#   La authkey de Tailscale (reutilizable, tag:raiz) sale del vault, vault_tailscale_authkey, que
#   se abre con .vault_pass: la corrida no pregunta nada. TS_AUTHKEY en el entorno tiene prioridad.
#   DESDE:   retoma desde una fase (nube|tailnet|esperar|aplicar|idempotencia|verificar).
#   LIMITE:  solo esas VMs (patrón de Ansible), p. ej. LIMITE='hq_xal:ben_coa:nube' para levantar
#            dos sedes y la nube (H2) o reconstruir un componente (#87). La nube se crea igual; las
#            verificaciones corren con el mismo límite (las de hosts fuera de él se saltan).
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"

ENTORNO="${ENTORNO:-lan}"
EQUIPO="${EQUIPO:-e03}"
DESDE="${DESDE:-nube}"
FASES=(nube tailnet esperar aplicar idempotencia verificar)
[[ " ${FASES[*]} " == *" $DESDE "* ]] || { echo "DESDE debe ser una de: ${FASES[*]}"; exit 1; }
VAULT=(--ask-vault-pass); [[ -f .vault_pass ]] && VAULT=(--vault-password-file .vault_pass)
ANSIBLE=(ansible-playbook -i inventario/hosts.yml -e "entorno=$ENTORNO" "${VAULT[@]}")
LIM=(); VLIM=()
if [[ -n "${LIMITE:-}" ]]; then LIM=(--limit "$LIMITE"); VLIM=(--limit "$LIMITE:localhost"); fi
REGISTROS="$HOME/raiz-crear"; mkdir -p "$REGISTROS"
SELLO="$(date +%Y%m%d-%H%M%S)"
TIEMPOS="$REGISTROS/tiempos.csv"
[[ -f "$TIEMPOS" ]] || echo "fecha,entorno,fase,segundos,resultado" >"$TIEMPOS"

# Fallar pronto: lo que hace falta antes de empezar
command -v ansible-playbook >/dev/null || { echo "Falta ansible-playbook (make verificar)"; exit 1; }
if [[ "$DESDE" == nube || "$DESDE" == tailnet ]]; then
  az account show >/dev/null 2>&1 || { echo "Falta az login"; exit 1; }
  if [[ -z "${TS_AUTHKEY:-}" ]]; then  # del vault, sin imprimirla ni dejarla en disco
    TS_AUTHKEY="$(ansible-vault view "${VAULT[@]}" inventario/group_vars/all/vault.yml |
      sed -nE "s/^vault_tailscale_authkey:[[:space:]]*['\"]?([^'\" ]+).*/\1/p")" || TS_AUTHKEY=""
  fi
  [[ "${TS_AUTHKEY:-}" == tskey-* ]] ||
    { echo "Falta vault_tailscale_authkey en el vault (make vault-editar) o TS_AUTHKEY en el entorno"; exit 1; }
  export TS_AUTHKEY
fi

# Huellas de las VMs locales recreadas (ver CREADOS arriba)
for h in ${CREADOS:-}; do
  ip="$(grep -oP "^\s*$h:\s*\{\s*ip_ficha:\s*\K[0-9.]+" inventario/hosts.yml || true)"
  ssh-keygen -R "$h" >/dev/null 2>&1 || true
  [[ -n "$ip" ]] && { ssh-keygen -R "$ip" >/dev/null 2>&1 || true; }
done
export ANSIBLE_SSH_ARGS="-C -o ControlMaster=auto -o ControlPersist=60s -o StrictHostKeyChecking=accept-new"

declare -A RESUMEN
fase() {  # fase <nombre> <comando...>: corre, mide y registra; se detiene en la primera falla
  local nombre="$1"; shift
  local inicio=$SECONDS resultado=ok log="$REGISTROS/$SELLO-$nombre.log"
  echo; echo "=== $(date +%T) fase $nombre (registro: $log)"
  if ! "$@" 2>&1 | tee "$log"; then resultado=error; fi
  local dur=$((SECONDS - inicio))
  RESUMEN[$nombre]="$dur s $resultado"
  echo "$(date -Iseconds),$ENTORNO,$nombre,$dur,$resultado" >>"$TIEMPOS"
  if [[ $resultado != ok ]]; then
    resumen; echo "Falló la fase '$nombre'. Corrige y retoma con: make crear ENTORNO=$ENTORNO DESDE=$nombre"; exit 1
  fi
}
resumen() {
  echo; echo "=== Resumen (tiempos en $TIEMPOS)"
  for f in "${FASES[@]}"; do [[ -n "${RESUMEN[$f]:-}" ]] && printf '  %-13s %s\n' "$f" "${RESUMEN[$f]}"; done
  return 0
}
idempotencia() {  # segunda corrida: sin fallas y ningún host con changed>0
  # Dentro de fase() bash ignora set -e: el código de salida de la corrida se revisa a mano.
  local recap="$REGISTROS/$SELLO-idempotencia.recap" rc
  "${ANSIBLE[@]}" "${LIM[@]}" configuracion/site.yml | tee "$recap"; rc=${PIPESTATUS[0]}
  if grep -E '^\S+\s+:\s+ok=' "$recap" | grep -vE 'changed=0 '; then
    echo "No es idempotente: los hosts de arriba cambiaron en la segunda corrida"; return 1
  fi
  (( rc == 0 )) || { echo "La segunda corrida falló (rc=$rc): revisa $recap"; return 1; }
}
esperar() {  # reintenta en tandas de 60 s (hasta ~30 min), pero una huella cambiada detiene en el acto
  local tmp; tmp="$(mktemp)"
  for intento in $(seq 1 30); do
    if "${ANSIBLE[@]}" "${LIM[@]}" -e espera_segundos=60 configuracion/esperar.yml >"$tmp" 2>&1; then
      cat "$tmp"; rm -f "$tmp"; return 0
    fi
    if grep -qE 'Host key verification failed|HOST IDENTIFICATION HAS CHANGED' "$tmp"; then
      grep -aoE 'Host key for [^ ]+ has changed' "$tmp" | sort -u
      echo "Huella SSH cambiada: compárala con el dueño de la VM (desde dentro, no por la red) y, si"
      echo "coincide, retoma con DESDE=esperar CREADOS='<esas VMs>'."
      rm -f "$tmp"; return 1
    fi
    echo "intento $intento/30: aún no responden todas ($(grep -aoE '^[a-z0-9-]+ +: ok=0' "$tmp" | cut -d' ' -f1 | tr '\n' ' '))"
  done
  cat "$tmp"; rm -f "$tmp"; return 1
}
nube() {
  (cd aprovisionamiento/nube && export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)" &&
    terraform init -input=false >/dev/null && terraform apply -input=false -auto-approve -var "equipo=$EQUIPO")
}

activa=0
for f in "${FASES[@]}"; do
  [[ $f == "$DESDE" ]] && activa=1
  [[ $activa == 1 ]] || continue
  case $f in
    nube)         fase nube nube ;;
    tailnet)      fase tailnet aprovisionamiento/nube/unir-tailscale.sh; unset TS_AUTHKEY ;;  # solo la usa esta fase
    esperar)      fase esperar esperar ;;
    aplicar)      fase aplicar "${ANSIBLE[@]}" "${LIM[@]}" configuracion/site.yml ;;
    idempotencia) fase idempotencia idempotencia ;;
    verificar)    fase verificar "${ANSIBLE[@]}" "${VLIM[@]}" pruebas/verificar.yml ;;
  esac
done
unset TS_AUTHKEY
resumen
echo "Listo: infraestructura construida y verificada (entorno $ENTORNO${LIMITE:+, límite $LIMITE})."
