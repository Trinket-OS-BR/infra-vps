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

## Access log dos hosts da Palatto (detecção de robôs e extração)

Só os 9 hosts da Palatto gravam access log; os demais sites seguem como estavam. O bloco `palatto_access_log` do
`palatto.caddy` (fonte: `deploy/palatto.caddy` no repositório do Palatto) grava JSON em
`/data/logs/palatto-access.log`, no volume do proxy. O `platform/otel-collector` lê o arquivo e envia ao OpenObserve,
organização palatto (`3MNCLyQrQXsjKkOWtk37YUPzWcR`), stream `caddy_access`.

| Campo | Origem |
|---|---|
| `client_ip` | `CF-Connecting-IP` (IPv4 ou IPv6) só quando a conexão vem de uma faixa da Cloudflare e o valor é um IP válido; senão o IP da conexão (`peer_ip`) |
| `ip_source` | `cloudflare` (header válido), `cloudflare_invalid` (veio da Cloudflare com header ausente, vazio ou inválido: `client_ip` é o IP da borda) ou `direct` (fora da Cloudflare: header ignorado) |
| `via_cloudflare`, `peer_ip` | se a conexão veio da Cloudflare e o endereço dela |
| `host`, `method`, `path`, `proto`, `status`, `size`, `duration` (segundos) | requisição e resposta; `path` sem query string, até 512 caracteres |
| `user_agent`, `sec_purpose` | headers `User-Agent` e `Sec-Purpose` (ou `Purpose`) |
| `city_slug`, `merchant_slug` | `/delivery/{cidade}/{lojista}` (fora `/delivery/descobrir` e `/delivery/discover`) |
| `merchant_slug` (loja em subdomínio), `merchant_source` | `{lojista}.palatto.com.br`, fora os subdomínios da plataforma (`TenantSlug.RESERVED` da API mais `factor`); `merchant_source` diz `path` ou `subdomain` |
| `item_id`, `tab` | parâmetros `item` (só UUID) e `tab` (só slug curto), em qualquer ordem |
| `traffic_class` | `page`, `api` (`/api/…` e `/_serverFn/…`, as chamadas de dados do TanStack Start), `crawl_meta` (robots, sitemap, llms.txt), `static`, `honeytoken`, `prefetch`, `health`, `integration` (webhooks), `internal` (rede privada, sem Cloudflare) |
| `alert_exclude` | `true` para `static`, `prefetch`, `health`, `integration` e `internal` |
| `honeytoken_id`, `honeytoken_type` | isca pedida (snippet `palatto_honeytokens` do `palatto.caddy`): `robots`, `hidden-link`, `source` ou `scanner`. Também em `traffic_class` como `honeytoken` |
| `honeytoken_hit` | `true` só quando a isca não foi pedida por prefetch, monitor (`health`) ou rede interna. Detalhes no Palatto, `docs/ops/honeytokens.md` |

Nunca são gravados: headers da requisição e da resposta (cookies, `Authorization`), query string, corpo.
É só observação: nada bloqueia visitantes automaticamente.

- **Acesso do coletor:** monta só o subdiretório `logs` do volume do proxy (`volume.subpath`), só para leitura; os
  certificados e chaves do Caddy (`/data/caddy`) não ficam visíveis. O Caddy cria o diretório com `dir_mode 0750` e o
  arquivo com `0640`; o coletor lê pelo grupo 0, sem rodar como root.
- **Queda do OpenObserve:** a fila persistente (64 MiB, cerca de 150 mil registros) guarda o que já foi lido; cheia, ela
  bloqueia e a leitura pausa, e o restante espera nos arquivos do Caddy. Os arquivos rotacionados ficam sem gzip de
  propósito: o coletor também os lê (`palatto-access*.log`) e, pela impressão digital, continua de onde parou. Testado
  com 10 rotações e restart do coletor durante a queda: nada perdido, nada repetido. Único caso com perda: reiniciar o
  coletor enquanto a fila está cheia descarta o lote que estava sendo lido (até ~100 linhas).

- **Rotação:** pelo próprio Caddy, a cada 100 MiB, sem gzip; guarda 30 dias, no máximo 40 arquivos (teto de 4 GB).
- **Retenção no OpenObserve:** 30 dias no stream `caddy_access` (a retenção global é 14).
- **Faixas da Cloudflare:** fixas no `palatto.caddy` (conferidas em 13/12/2026 em cloudflare.com/ips). Rever a cada 6 meses.
- **Limite:** o *preload* por intenção do roteador (`defaultPreload: "intent"`) não manda header próprio e aparece como `api`/`page`; só o prefetch do navegador (`Sec-Purpose`) é marcado.
