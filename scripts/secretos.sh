#!/usr/bin/env bash
# make secretos (#78): busca secretos en TODO el historial de git (todas las ramas, también las
# remotas), incluidos los merges (-m: una resolución de conflicto también puede meter un secreto),
# con gitleaks. Condición de aprobación 2: "Ninguna contraseña, token o llave privada está
# en el repositorio ni en su historial".
#
# La evidencia queda en ~/raiz-crear/<fecha>-secretos.{json,log}: el reporte va con --redact, así
# que nunca contiene el valor de un secreto, solo dónde está (commit, archivo, línea, regla).
# Sale con 0 si no hay hallazgos y con 1 si hay alguno.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v gitleaks >/dev/null || { echo "Falta gitleaks (Debian: apt install gitleaks; ver docs/ARRANQUE.md)"; exit 2; }

REGISTROS="$HOME/raiz-crear"; mkdir -p "$REGISTROS"
base="$REGISTROS/$(date +%Y%m%d-%H%M%S)-secretos"
git fetch -q --all --prune 2>/dev/null || echo "Aviso: no pude actualizar las ramas remotas; reviso las que hay"

commits="$(git rev-list --all | wc -l)"
ramas="$(git for-each-ref --format='%(refname:short)' refs/heads refs/remotes | grep -vc HEAD || true)"
echo "Historial: $commits commits en $ramas ramas (locales y remotas). Reporte: $base.json"

rc=0
gitleaks detect --config .gitleaks.toml --source . --log-opts="--all -m" --redact --no-banner \
  --report-format json --report-path "$base.json" 2>&1 | tee "$base.log" || rc=$?

hallazgos="$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))))' "$base.json" 2>/dev/null || echo "?")"
{
  echo "fecha=$(date -Iseconds) commits=$commits ramas=$ramas hallazgos=$hallazgos gitleaks_rc=$rc"
  echo "cabeza=$(git rev-parse --short HEAD) herramienta=gitleaks $(dpkg-query -W -f='${Version}' gitleaks 2>/dev/null || echo '?')"
} | tee -a "$base.log"

# gitleaks: 0 = sin hallazgos, 1 = hallazgos; cualquier otro código o un reporte ilegible es una
# falla de la herramienta, no un hallazgo.
if [[ $rc != 0 && $rc != 1 ]] || [[ "$hallazgos" == "?" ]]; then
  echo "gitleaks FALLÓ (rc=$rc): revisa $base.log; esto no prueba nada sobre el historial."
  exit 2
elif [[ "$hallazgos" == 0 && $rc == 0 ]]; then
  echo "OK: sin secretos en el historial."
else
  echo "HAY HALLAZGOS: revisa $base.json (valores ocultos). Un secreto real se rota y se quita del historial."
  exit 1
fi
