# Piloto Igris

Os manifests preparam a API e o Gateway sem publicar portas ou alterar o Caddy.
A ativação é separada. Não há inclusão automática em services.list.

- A API escuta em 4161 e usa o PostgreSQL compartilhado. O Gateway escuta em 4160 e usa Redis e OpenObserve. Ambos dependem das redes externas data e proxy.
- Informe IMAGE_OWNER e IMAGE_TAG para cada serviço. Use as imagens igris-api e igris-gateway com a revisão testada. Não use a mesma tag por conveniência em repositórios distintos.
- Mantenha os arquivos .env.production fora do Git com permissão 600. O segredo comercial é exclusivo da API e não concede acesso à área operacional.
- Provisione o banco igris com scripts/postgres-create-db.sh. Aplique as migrations da imagem da API com ./node_modules/.bin/prisma migrate deploy antes de ativar consumidores.
- Para OpenObserve, use scripts/observability-create-org.sh. Copie OBSERVABILITY_USER e OBSERVABILITY_PASSWORD para AUDIT_USER e AUDIT_PASSWORD. Configure AUDIT_ENDPOINT com o valor de OTEL_EXPORTER_OTLP_ENDPOINT seguido de /igris_gateway/_json. Use o identificador retornado pelo serviço.
- Para Redis 7, crie identidades dedicadas e persista as ACLs. A política genérica por produto concede comandos demais para o Gateway. As regras abaixo são modelos com senhas omitidas. Atribua segredos distintos por um canal administrativo seguro antes da ativação.

```text
user igris_gateway on ~igris:gateway:block:* +get +ping +multi +exec ( ~igris:gateway:rate:* +incr +expire )
user igris_writer on ~igris:gateway:block:* +set +del +get +ttl +ping
```

O Gateway recebe somente a senha de igris_gateway. A identidade de escrita fica reservada ao reconciliador. O Gateway não recebe credenciais do PostgreSQL nem a chave de MFA.

A política de produção replica pilot.yaml do Gateway, em observe e limitada a GET /health.
Antes de alterar o Caddy, confirme que palatto-api-production:4150 está disponível na
mesma rede, compare a política com a revisão do Gateway e teste a rota direta. O retorno
ao caminho direto deve preservar o upstream original. A configuração de Caddy permanece
fora desta entrega.

## Reconciliação de bloqueios

Configure IGRIS_BLOCK_ENVIRONMENT=production e IGRIS_WRITER_PASSWORD na API
apenas após validar as migrations e a ACL igris_writer. O valor da senha pertence
somente ao usuário de escrita. A API sincroniza o estado persistido a cada dois
segundos e usa a validade absoluta do PostgreSQL. O Gateway permanece em observe.
O serviço de escrita usa o endereço interno platform-redis:4131.
