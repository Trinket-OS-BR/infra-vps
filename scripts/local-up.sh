#!/usr/bin/env bash
# Réplica local da plataforma da VPS, para testar como em produção: os mesmos compose.yaml de platform/,
# as mesmas redes (data interna e proxy), os mesmos nomes e portas, e os mesmos scripts de criação de banco,
# usuário Redis, vhost e organização. Só muda o que é da máquina:
#   - cada serviço também entra na rede platform-local e publica a porta em 127.0.0.1 (local/<serviço>.yaml),
#     para a API e os scripts rodarem no host;
#   - os segredos são gerados aqui, nunca impressos, em $INFRA_LOCAL_SECRETS (padrão ~/.config/infra-local, 700).
# Idempotente: o que já existe é mantido. Uso: scripts/local-up.sh [produto ...]   (padrão: palatto mailer)
# Opcionais: tcms (Kiwi TCMS, roteiros de teste, em http://localhost:4137).
# Para parar: scripts/local-down.sh (mantém os dados). Nunca rode na VPS.
set -euo pipefail
cd "$(dirname "$0")/.."

[ ! -d /srv/infra-vps ] || { echo "isto é a VPS: a réplica local não roda aqui"; exit 1; }

SECRETS="${INFRA_LOCAL_SECRETS:-$HOME/.config/infra-local}"
mkdir -p "$SECRETS" && chmod 700 "$SECRETS"
products=("$@"); [ ${#products[@]} -gt 0 ] || products=(palatto mailer)

hex() { openssl rand -hex "$1"; }

# .env de um serviço a partir do exemplo, trocando CHANGE_ME por uma senha gerada aqui (só letras e números,
# como pedem os exemplos; o OpenObserve exige símbolo, maiúscula e número, daí o prefixo Aa1!).
env_from_example() {
	local svc=$1 secret=$2
	[ -f "platform/$svc/.env" ] && return
	(umask 077; sed "s/CHANGE_ME/$secret/" "platform/$svc/.env.example" > "platform/$svc/.env")
	echo "  platform/$svc/.env gerado"
}

up() {
	local svc=$1
	echo "==> platform/$svc"
	(cd "platform/$svc" && docker compose -f compose.yaml -f "../../local/$svc.yaml" up -d --wait --wait-timeout 180)
}

# Cria um recurso de um produto só se o arquivo de saída ainda não existe (os scripts recusam duplicar).
once() {
	local out=$1; shift
	[ -f "$out" ] && return
	"$@"
}

bash scripts/bootstrap.sh
docker network inspect platform-local >/dev/null 2>&1 || docker network create platform-local >/dev/null

env_from_example postgres "$(hex 24)"
env_from_example redis "$(hex 24)"
env_from_example rabbitmq "$(hex 24)"
env_from_example observability "Aa1!$(hex 16)"
up postgres
up redis
up rabbitmq
up observability

# Evolution: banco e usuário Redis próprios, como na VPS; o .env junta a chave da API e as duas URLs.
once "$SECRETS/evolution-db.env" bash scripts/postgres-create-db.sh evolution "$SECRETS/evolution-db.env"
once "$SECRETS/evolution-redis.env" bash scripts/redis-create-user.sh evolution "$SECRETS/evolution-redis.env"
if [ ! -f platform/evolution/.env ]; then
	db=$(sed -n 's/^DATABASE_URL=//p' "$SECRETS/evolution-db.env")
	redis=$(sed -n 's/^REDIS_URL=//p' "$SECRETS/evolution-redis.env")
	(umask 077; printf 'AUTHENTICATION_API_KEY=%s\nDATABASE_CONNECTION_URI=%s?schema=public\nCACHE_REDIS_URI=%s\n' \
		"$(hex 24)" "$db" "$redis" > platform/evolution/.env)
	echo "  platform/evolution/.env gerado"
fi
up evolution

# Recursos de cada produto, com os mesmos scripts da VPS. O que um produto não usa fica de fora.
for p in "${products[@]}"; do
	echo "==> produto $p"
	case "$p" in
		palatto)
			once "$SECRETS/palatto-db.env" bash scripts/postgres-create-db.sh palatto "$SECRETS/palatto-db.env"
			once "$SECRETS/palatto-rabbitmq.env" bash scripts/rabbitmq-create-vhost.sh palatto "$SECRETS/palatto-rabbitmq.env"
			once "$SECRETS/palatto-observability.env" \
				bash scripts/observability-create-org.sh palatto "$SECRETS/palatto-observability.env" ;;
		mailer)
			once "$SECRETS/mailer-db.env" bash scripts/postgres-create-db.sh mailer "$SECRETS/mailer-db.env"
			once "$SECRETS/mailer-redis.env" bash scripts/redis-create-user.sh mailer "$SECRETS/mailer-redis.env"
			once "$SECRETS/mailer-observability.env" \
				bash scripts/observability-create-org.sh mailer "$SECRETS/mailer-observability.env" ;;
		tcms)
			once "$SECRETS/tcms-db.env" bash scripts/postgres-create-db.sh tcms "$SECRETS/tcms-db.env" ;;
		*)
			echo "produto desconhecido: $p (palatto, mailer, tcms)"; exit 1 ;;
	esac
done

# Mailer: a imagem sai do checkout local do mailer ($MAILER_SRC, padrão ../mailer), com a tag do commit, como na VPS
# (lá ela chega por SSH). Modo simulation: nada é enviado. A chave do Palatto fica em $SECRETS/mailer-palatto.env.
if [[ " ${products[*]} " == *" mailer "* ]]; then
	src="${MAILER_SRC:-../mailer}"
	[ -d "$src/.git" ] || { echo "falta o checkout do mailer em $src (MAILER_SRC)"; exit 1; }
	tag=$(git -C "$src" rev-parse --short=12 HEAD)
	[ -z "$(git -C "$src" status --porcelain)" ] || tag="$tag-dirty"
	echo "==> platform/mailer (imagem platform-mailer:$tag)"
	docker image inspect "platform-mailer:$tag" >/dev/null 2>&1 || docker build -q -t "platform-mailer:$tag" "$src" >/dev/null
	if [ ! -f platform/mailer/.env ]; then
		db=$(sed -n 's/^DATABASE_URL=//p' "$SECRETS/mailer-db.env")
		redis=$(sed -n 's/^REDIS_URL=//p' "$SECRETS/mailer-redis.env")
		palatto=$(hex 32)
		(umask 077
			printf 'IMAGE_TAG=%s\nMAILER_MODE=simulation\nDATABASE_URL=%s\nREDIS_URL=%s\nADMIN_API_KEY=%s\nPALATTO_API_KEY=%s\n' \
				"$tag" "$db" "$redis" "$(hex 32)" "$palatto" > platform/mailer/.env
			printf 'MAILER_URL=http://127.0.0.1:4136\nMAILER_API_KEY=%s\n' "$palatto" > "$SECRETS/mailer-palatto.env")
		echo "  platform/mailer/.env gerado"
	else
		sed -i "s/^IMAGE_TAG=.*/IMAGE_TAG=$tag/" platform/mailer/.env
	fi
	[ -f platform/mailer/products.yml ] || install -m 644 platform/mailer/products.example.yml platform/mailer/products.yml
	(cd platform/mailer && docker compose --profile migrate run --rm migrate >/dev/null && echo "  migrações aplicadas")
	up mailer
fi

# Kiwi TCMS: senha do banco vinda de tcms-db.env; migrações, domínio e administrador por scripts/tcms-setup.sh, como na VPS.
# O login fica em $SECRETS/tcms-admin.env.
if [[ " ${products[*]} " == *" tcms "* ]]; then
	if [ ! -f platform/tcms/.env ]; then
		dbpass=$(sed -n 's|^DATABASE_URL=postgresql://tcms:\([^@]*\)@.*|\1|p' "$SECRETS/tcms-db.env")
		(umask 077; printf 'KIWI_SECRET_KEY=%s\nKIWI_DB_PASSWORD=%s\nKIWI_CSRF_TRUSTED_ORIGINS=http://localhost:4137\n' \
			"$(hex 32)" "$dbpass" > platform/tcms/.env)
		echo "  platform/tcms/.env gerado"
	fi
	bash scripts/tcms-setup.sh localhost:4137 "$SECRETS/tcms-admin.env"
	up tcms
fi

echo "réplica pronta. Segredos em $SECRETS (nomes dos serviços: platform-*; do host, 127.0.0.1 nas mesmas portas)."
docker ps --filter name=^platform- --format '  {{.Names}}\t{{.Status}}'
