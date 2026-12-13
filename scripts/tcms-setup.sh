#!/usr/bin/env bash
# Prepara o Kiwi TCMS (platform/tcms): migrações e tarefas de atualização, domínio usado nos links e o administrador.
# Roda em contêiner avulso (docker compose run), então serve antes do primeiro up e depois de cada troca de imagem.
# A senha do administrador é gerada aqui, gravada no arquivo indicado (modo 600) e nunca impressa; se o arquivo já
# existe, o administrador é mantido. Uso: scripts/tcms-setup.sh <dominio> <arquivo-do-admin>
#   ex.: scripts/tcms-setup.sh tcms.exemplo.com.br /srv/secrets/tcms-admin.env
set -euo pipefail
cd "$(dirname "$0")/.."

domain=${1:?uso: tcms-setup.sh <dominio> <arquivo-do-admin>}
out=${2:?informe o arquivo do administrador}
[ -f platform/tcms/.env ] || { echo "falta platform/tcms/.env (modelo em platform/tcms/.env.example)"; exit 1; }

manage() { docker compose -f platform/tcms/compose.yaml --progress quiet run --rm --no-deps -T "$@"; }

echo "==> migrações"
manage tcms /Kiwi/manage.py upgrade --noinput >/dev/null
echo "==> domínio: $domain"
manage tcms /Kiwi/manage.py set_domain "$domain" >/dev/null

if [ -f "$out" ]; then
	echo "administrador mantido ($out já existe)"
	exit 0
fi
pass=$(openssl rand -hex 24)
manage -e DJANGO_SUPERUSER_USERNAME=admin -e DJANGO_SUPERUSER_EMAIL="admin@${domain%%:*}" -e DJANGO_SUPERUSER_PASSWORD="$pass" \
	tcms /Kiwi/manage.py createsuperuser --noinput >/dev/null
scheme=https; [[ "$domain" == localhost* || "$domain" == 127.0.0.1* ]] && scheme=http
umask 077
mkdir -p "$(dirname "$out")"
printf 'TCMS_URL=%s://%s\nTCMS_USERNAME=admin\nTCMS_PASSWORD=%s\n' "$scheme" "$domain" "$pass" > "$out"
echo "administrador 'admin' criado; credenciais em $out (600)"
