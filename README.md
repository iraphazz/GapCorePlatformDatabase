# GapCore Platform — Database

Estrutura do banco PostgreSQL do GapCore: **migrations** versionadas e a documentação de cada
tabela. Este repositório não guarda dados — só o schema.

Quem usa: **GapCorePlatformBackend**, que importa uma versão fixa deste módulo e aplica as
migrations automaticamente ao iniciar.

- 🏢 **Empresas, usuários e papéis** — admin, gestor e vendedor
- 🔑 **Sessões guardadas por hash** — um vazamento do banco não expõe tokens ativos
- ✉️ **Convites por e-mail**, com expiração e revogação
- 🧩 **Módulos por empresa** — CRM, Prospecção, Social e World, liberados por papel
- 📇 **Schema completo do CRM** — funis, negociações, contatos, integrações e conversas de WhatsApp
- 📜 **Migrations numeradas**, só para frente, validadas por CI

```
migrations/      0001_auth.sql, 0002_…sql   (aplicadas em ordem, cada uma numa transação)
database.go      expõe as migrations para o backend (embed)
database_test.go valida nomes e numeração
```

## Diagrama atual

```mermaid
erDiagram
    companies ||--o{ users : "tem"
    companies ||--o{ company_modules : "contrata"
    companies ||--o{ invitations : "convida"
    users ||--o{ sessions : "tem"
    users |o--o{ invitations : "enviou"
    companies {
        uuid id PK
        text name
        text slug UK "handle do CLI, ex.: gapcore"
        text status "active | disabled"
        timestamptz created_at
        timestamptz updated_at
    }
    company_modules {
        uuid company_id PK,FK
        text module PK "crm | prospect | social | world"
        text_array roles "papéis que veem o módulo; sempre inclui admin"
        timestamptz enabled_at
    }
    users {
        uuid id PK
        uuid company_id FK
        text role "admin | manager | seller"
        citext email UK
        text name
        text password_hash "Argon2id; nulo se só usa Google"
        text google_sub UK
        text picture_url
        text status "active | disabled"
        timestamptz created_at
        timestamptz updated_at
        timestamptz last_login_at
    }
    sessions {
        uuid id PK
        bytea token_hash UK "SHA-256 do cookie"
        uuid user_id FK
        text method "password | google"
        boolean persistent
        timestamptz created_at
        timestamptz last_seen_at
        timestamptz expires_at
        inet ip
        text user_agent
    }
    invitations {
        uuid id PK
        uuid company_id FK
        citext email "um convite aberto por e-mail e empresa"
        text role "admin | manager | seller"
        bytea token_hash UK "SHA-256 do link"
        uuid invited_by FK
        timestamptz created_at
        timestamptz expires_at
        timestamptz accepted_at
    }
```

| Tabela | Para quê |
|---|---|
| `companies` | Empresas (clientes). **Todo dado de negócio** (CRM, Prospecção, Social) terá `company_id` apontando para cá. Desativar a empresa bloqueia todos os usuários dela. |
| `company_modules` | Módulos que a empresa tem e quais **papéis** veem cada um (`roles`). Administradores sempre veem. |
| `users` | Contas. Cada uma pertence a **uma** empresa com **um** papel. E-mail único sem diferenciar maiúsculas (`citext`). Senha só como hash Argon2id. |
| `sessions` | Sessões de login. Guarda apenas o **hash** do token do cookie: um vazamento do banco não dá acesso a sessões ativas. Apagadas em cascata com o usuário. |
| `invitations` | Convites por e-mail. Guarda só o **hash** do token do link; vale 7 dias; `accepted_at` preenchido ao criar a conta. Reconvidar o mesmo e-mail substitui o convite aberto. |
| `schema_migrations` | Criada pelo backend; registra quais migrations já foram aplicadas. |

### CRM (0003)

Modelo inspirado no RD Station CRM. Toda tabela tem `company_id`; exclusões são lógicas
(`deleted_at`, a "lixeira" que permite **Desfazer**).

```mermaid
erDiagram
    crm_pipelines ||--o{ crm_stages : "etapas"
    crm_stages ||--o{ crm_deals : "está em"
    crm_organizations ||--o{ crm_contacts : "trabalha em"
    crm_contacts |o--o{ crm_deals : "cliente"
    crm_organizations |o--o{ crm_deals : "empresa"
    crm_sources |o--o{ crm_deals : "fonte"
    crm_loss_reasons |o--o{ crm_deals : "motivo de perda"
    crm_deals ||--o{ crm_deal_products : "itens"
    crm_products |o--o{ crm_deal_products : ""
    crm_deals |o--o{ crm_tasks : ""
    crm_deals |o--o{ crm_notes : ""
    users |o--o{ crm_deals : "responsável"
```

| Tabela | Para quê |
|---|---|
| `crm_pipelines`, `crm_stages` | Funis e suas etapas (ordem em `position`). O primeiro funil é criado pelo backend no primeiro acesso. |
| `crm_organizations` | Empresas. CNPJ só com dígitos e único por empresa. `filled_by` diz qual integração preencheu cada campo sozinha (ex.: `{"phone": "receita"}`); `enriched_at` é o último auto-preenchimento. |
| `crm_contacts` | Pessoas, com ou sem empresa. Telefone só com dígitos (serve para o WhatsApp). Também têm `filled_by`. |
| `crm_deals` | Negociações: valor em centavos, etapa, status `open/won/lost`, qualificação (0–5 estrelas), motivo de perda, previsão de fechamento e `position` (ordem no quadro). |
| `crm_products`, `crm_deal_products` | Produtos e os itens de cada negociação (o item guarda nome e preço do momento). |
| `crm_sources`, `crm_loss_reasons` | Listas configuráveis: de onde veio o cliente e por que a venda não saiu. |
| `crm_tasks`, `crm_notes` | Tarefas (agenda) e anotações. `crm_notes.source` é `manual` ou a integração que trouxe a anotação. |
| `crm_events` | Tudo o que acontece, em ordem: histórico de cada registro, auditoria e o feed que as integrações leem (webhooks, sincronização). `actor_kind` = `user`, `integration` ou `system`. |
| `crm_external_refs` | Vínculo de um registro com o id dele em outro sistema (WhatsApp, planilha, outro CRM), para importações e sincronizações atualizarem em vez de duplicar. |

### Integrações do CRM (0004)

| Tabela | Para quê |
|---|---|
| `crm_integrations` | Cada conexão de uma empresa: `webhook_in` (receber dados por link — guarda só o **hash** do token do link), `webhook_out` (avisar outro sistema — URL, eventos, chave de assinatura e `cursor` = último `crm_events.id` entregue, com `failures`/`next_attempt_at` para novas tentativas), `import` (planilhas) e `receita` (liga/desliga o preenchimento por CNPJ; sem linha = ligado). `last_sample` guarda o último envio recebido para a tela de mapeamento de campos. |
| `crm_integration_logs` | "Últimos recebimentos / envios" de cada conexão (mantém as 200 linhas mais recentes). |

### Conversas (0005)

| Tabela | Para quê |
|---|---|
| `crm_messages` | Mensagens de WhatsApp recebidas e enviadas, ligadas ao contato e à conexão (`crm_integrations` kind `whatsapp`). `external_id` (id no provedor) é único por conexão, então uma mensagem entregue duas vezes é guardada uma vez. `status` acompanha o envio: `sending → sent → delivered → read`, ou `failed` com o motivo em `error`. |

Busca: `search_text` (coluna gerada) usa `crm_norm()` — minúsculas e sem acento, então “jose”
encontra “José” — com índice trigram (`pg_trgm`). Requer as extensões `unaccent` e `pg_trgm`.

A `0002` move as contas que já existiam para a empresa **GapCore** (`slug` `gapcore`) como
administradores, com todos os módulos.

## Regras

1. **Uma mudança por arquivo**, com o próximo número: `0002_crm_contacts.sql`.
2. **Só para frente.** Nunca edite nem apague uma migration já publicada (com tag) — corrija com
   um arquivo novo. A CI bloqueia isso.
3. Cada arquivo roda numa transação: se uma linha falhar, nada dele é aplicado.
4. Convenções: chaves `uuid` com `gen_random_uuid()`, datas `timestamptz`, nomes em `snake_case`,
   índice em toda chave estrangeira, `CHECK` para valores fixos.
5. Atualize o diagrama acima na mesma alteração.

## Publicando uma mudança

```bash
# 1. aqui: crie migrations/000N_….sql, atualize o README, abra PR (a CI aplica tudo num Postgres real)
git tag v0.3.0 && git push --tags

# 2. no backend: aponte para a nova versão e ajuste o código que usa as tabelas novas
go get github.com/Gapcore/GapCorePlatformDatabase@v0.3.0
```

O backend só aplica as migrations da versão que ele fixou no `go.mod`, então os dois nunca ficam
fora de sincronia.

## Testando localmente

```bash
go test ./...   # nomes e numeração
```

Para aplicar num Postgres de verdade, rode o backend (ele aplica ao iniciar) ou use `psql -f` em
cada arquivo, em ordem.
