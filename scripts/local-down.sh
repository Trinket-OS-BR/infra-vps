#!/usr/bin/env bash
# Para a réplica local (scripts/local-up.sh). Mantém volumes e segredos; para apagar tudo: --purge.
set -euo pipefail
cd "$(dirname "$0")/.."

[ ! -d /srv/infra-vps ] || { echo "isto é a VPS: a réplica local não roda aqui"; exit 1; }

purge=false; [ "${1:-}" != "--purge" ] || purge=true
for svc in tcms mailer evolution observability rabbitmq redis postgres; do
	[ -f "platform/$svc/.env" ] || continue
	echo "==> platform/$svc"
	if $purge; then
		(cd "platform/$svc" && docker compose -f compose.yaml -f "../../local/$svc.yaml" down -v)
	else
		(cd "platform/$svc" && docker compose -f compose.yaml -f "../../local/$svc.yaml" down)
	fi
done
if $purge; then
	rm -f platform/{postgres,redis,rabbitmq,observability,evolution,mailer,tcms}/.env platform/mailer/products.yml
	rm -rf "${INFRA_LOCAL_SECRETS:-$HOME/.config/infra-local}"
	docker network rm platform-local data proxy 2>/dev/null || true
	echo "réplica apagada: volumes, .env, segredos e redes."
fi
