# Palatto

Seis serviços, uma pasta cada em `apps/palatto/production/`, publicados pelo workflow manual `Production` do repositório Palatto (GitHub Actions, `workflow_dispatch`): imagens no GHCR (`ghcr.io/antonio-b-silva/palatto-<serviço>`, tag = sha do commit) e `scripts/deploy-service.sh` em uma única sessão SSH, na ordem:

| Ordem | Serviço | Porta | Redes | Segredos |
|---|---|---|---|---|
| 1 | api | 4150 | proxy, data | `/srv/secrets/palatto.env` |
| 2 | factor | 4153 | proxy, data | `/srv/secrets/palatto.env` |
| 3 | web | 4151 | proxy | nenhum |
| 4 | console | 4152 | proxy | nenhum |
| 5 | insights | 4154 | proxy | nenhum |
| 6 | frame | 4155 | proxy | nenhum |

Se um serviço não fica healthy, o `deploy-service.sh` volta só aquele serviço para a tag anterior e o workflow para ali: os seguintes não são trocados. Rollback de tudo: rode o workflow com `image_tag` = sha anterior. Rollback de imagem não desfaz migrações nem dados (Flyway roda na inicialização da API).

Os nomes dos contêineres (`palatto-<serviço>-production`) não mudaram: o Caddy continua apontando para os mesmos destinos.

## Segredos

`/srv/secrets/palatto.env` (600) é o antigo `.env.production` do compose único: banco, RabbitMQ, Evolution, mailer, R2, Turnstile, OTEL, bootstrap do console etc. Nunca vai para o CI. O `.env.production` de cada pasta é gravado pelo deploy e fica vazio.

## Migração do compose único (uma vez, com janela curta)

Antes: backup verificado (`deploy/backup.sh` no repositório Palatto) e anote a tag em uso (`cat /srv/infra-vps/apps/palatto/production/.last-good`).

1. Publique as imagens sem tocar a VPS: workflow `Production` com `publish_only` marcado.
2. Na VPS, prepare segredos e pastas (não derruba nada):

   ```bash
   cd /srv/infra-vps && git pull
   install -m 600 apps/palatto/production/.env.production /srv/secrets/palatto.env
   for s in api factor web console insights frame; do
     d=apps/palatto/production/$s
     [ -f $d/.env ] || install -m 600 $d/.env.example $d/.env
     [ -f $d/.env.production ] || install -m 600 /dev/null $d/.env.production
   done
   docker volume inspect palatto-production_palatto-uploads >/dev/null   # precisa existir
   ```

3. Janela: derrube o compose único (sem `-v`: o volume de uploads fica) e rode o workflow `Production` normal na `main`.

   ```bash
   cd /srv/infra-vps/apps/palatto/production && docker compose -p palatto-production down
   ```

4. Confira loja, console, insights, frame e factor pelo domínio. Se algo falhar, volte ao compose único: `docker compose -p palatto-production up -d` na mesma pasta (o `compose.yaml` e o `.env` antigos continuam lá).
5. Depois de alguns dias estável, apague `compose.yaml`, `.env`, `.last-good`, `.ship.lock` e `releases/` da raiz de `apps/palatto/production/` e as imagens locais `palatto-*-production`.
