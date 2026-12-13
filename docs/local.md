# Réplica local da plataforma

Para testar uma app como ela roda na VPS: os mesmos `compose.yaml` de `platform/`, as mesmas redes (`data` interna e `proxy`), os mesmos nomes de contêiner, as mesmas portas e os mesmos scripts de criação de banco, usuário Redis, vhost e organização.

```bash
scripts/local-up.sh            # sobe PostgreSQL, Redis, RabbitMQ, OpenObserve, Evolution e Mailer; cria palatto e mailer
scripts/local-up.sh palatto    # só os recursos de um produto
scripts/local-up.sh palatto mailer tcms  # inclui o Kiwi TCMS (opcional)
scripts/local-down.sh          # para tudo e mantém os dados
scripts/local-down.sh --purge  # apaga volumes, .env, segredos e redes
```

## O que muda em relação à VPS

| Item | VPS | Réplica local |
|---|---|---|
| Acesso do host | nenhum (só `docker exec` ou túnel) | cada serviço entra também na rede `platform-local` e publica a sua porta em `127.0.0.1` (`local/<serviço>.yaml`) |
| Segredos | `/srv/secrets`, gerados na VPS | `~/.config/infra-local` (700), gerados por `local-up.sh`, nunca impressos |
| `.env` dos serviços | preenchidos na VPS | gerados a partir do `.env.example`, com senha aleatória |
| Proxy (Caddy) e backups | ativos | fora da réplica |

## Endereços

| Serviço | Dentro do Docker (redes `data`/`proxy`) | Do host |
|---|---|---|
| PostgreSQL | `platform-postgres:4130` | `127.0.0.1:4130` |
| Redis | `platform-redis:4131` | `127.0.0.1:4131` |
| RabbitMQ (AMQP / gestão) | `platform-rabbitmq:4132` / `4134` | `127.0.0.1:4132` / `4134` |
| OpenObserve | `platform-openobserve:4140` | `http://127.0.0.1:4140` |
| Evolution | `platform-evolution:4135` | `http://127.0.0.1:4135` |
| Mailer | `platform-mailer:4136` | `http://127.0.0.1:4136` |
| Kiwi TCMS (opcional) | `platform-tcms:4137` | `http://localhost:4137` |

Os arquivos de credenciais de cada produto (`<produto>-db.env`, `-redis.env`, `-rabbitmq.env`, `-observability.env`) usam o nome do contêiner, como na VPS. Uma app que roda no host troca `platform-<serviço>` por `127.0.0.1`; uma app em contêiner entra na rede `data` e usa os arquivos como estão.

O mailer roda em modo `simulation` (nada é enviado), com a imagem construída do checkout em `$MAILER_SRC` (padrão `../mailer`) e a tag do commit, como na VPS. A chave do Palatto e o endereço ficam em `~/.config/infra-local/mailer-palatto.env`.

Os testes de isolamento (`scripts/redis-selftest.sh`, `rabbitmq-selftest.sh`, `observability-selftest.sh`) rodam na réplica do mesmo jeito que na VPS.

O Kiwi TCMS (roteiros e execuções de teste) só sobe quando `tcms` está na lista. Abra `http://localhost:4137` (não `127.0.0.1`: os cookies de sessão exigem um endereço que o navegador trate como seguro). O login do administrador fica em `~/.config/infra-local/tcms-admin.env`. Sem o Caddy na frente, a réplica desliga o redirecionamento para HTTPS (`local/tcms.yaml`).

Nunca rode estes scripts na VPS: eles recusam quando encontram `/srv/infra-vps`.
