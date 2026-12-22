-- CRM: funis e etapas, empresas, contatos, negociações, produtos, tarefas,
-- anotações, fontes, motivos de perda — modelo inspirado no RD Station CRM.
-- Também a base para integrações: histórico de eventos (crm_events) e
-- vínculos com sistemas externos (crm_external_refs).
-- Toda tabela tem company_id; toda consulta do backend filtra por ele.

CREATE EXTENSION IF NOT EXISTS unaccent;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Lowercase without accents, for search ("jose" finds "José"). IMMUTABLE so it
-- can feed generated columns and indexes; the dictionary is schema-qualified.
CREATE FUNCTION crm_norm(text) RETURNS text
    LANGUAGE sql IMMUTABLE PARALLEL SAFE STRICT
    AS $$ SELECT lower(public.unaccent('public.unaccent'::regdictionary, $1)) $$;

/* ── Funis e etapas ─────────────────────────────────────────────────────── */

CREATE TABLE crm_pipelines (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    name       text NOT NULL CHECK (length(name) BETWEEN 1 AND 80),
    position   integer NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_pipelines_company_idx ON crm_pipelines (company_id, position);

CREATE TABLE crm_stages (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id  uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    pipeline_id uuid NOT NULL REFERENCES crm_pipelines (id) ON DELETE CASCADE,
    name        text NOT NULL CHECK (length(name) BETWEEN 1 AND 60),
    position    integer NOT NULL DEFAULT 0,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_stages_pipeline_idx ON crm_stages (pipeline_id, position);
CREATE INDEX crm_stages_company_idx ON crm_stages (company_id);

/* ── Listas configuráveis ───────────────────────────────────────────────── */

-- Where a deal came from (Indicação, Site, Instagram…).
CREATE TABLE crm_sources (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id  uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    name        text NOT NULL CHECK (length(name) BETWEEN 1 AND 60),
    position    integer NOT NULL DEFAULT 0,
    archived_at timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_sources_company_idx ON crm_sources (company_id, position);

CREATE TABLE crm_loss_reasons (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id  uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    name        text NOT NULL CHECK (length(name) BETWEEN 1 AND 80),
    position    integer NOT NULL DEFAULT 0,
    archived_at timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_loss_reasons_company_idx ON crm_loss_reasons (company_id, position);

/* ── Empresas e contatos ────────────────────────────────────────────────── */

CREATE TABLE crm_organizations (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id  uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    name        text NOT NULL CHECK (length(name) BETWEEN 1 AND 160),
    legal_name  text,
    cnpj        text CHECK (cnpj ~ '^[0-9]{14}$'),          -- digits only
    email       citext,
    phone       text CHECK (phone ~ '^[0-9]{8,15}$'),       -- digits only
    website     text,
    segment     text,
    address     text,
    city        text,
    state       text CHECK (state ~ '^[A-Z]{2}$'),
    owner_id    uuid REFERENCES users (id) ON DELETE SET NULL,
    -- Custom fields: {"<field key>": value}. Definitions come in a later migration.
    custom      jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(custom) = 'object'),
    -- Which integration filled each field automatically: {"phone": "brasilapi", …}.
    -- Auto-fill only writes empty fields; a field a person edits leaves this map.
    filled_by   jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(filled_by) = 'object'),
    enriched_at timestamptz,                               -- last automatic fill
    created_by  uuid REFERENCES users (id) ON DELETE SET NULL,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    deleted_at  timestamptz,                               -- lixeira (desfazer)
    search_text text GENERATED ALWAYS AS (
        crm_norm(name || ' ' || coalesce(legal_name, '') || ' ' || coalesce(cnpj, '') || ' ' ||
                 coalesce(email::text, '') || ' ' || coalesce(phone, ''))
    ) STORED
);
CREATE INDEX crm_organizations_company_idx ON crm_organizations (company_id, name) WHERE deleted_at IS NULL;
CREATE INDEX crm_organizations_search_idx ON crm_organizations USING gin (search_text gin_trgm_ops);
CREATE INDEX crm_organizations_owner_idx ON crm_organizations (owner_id);
CREATE INDEX crm_organizations_created_by_idx ON crm_organizations (created_by);
CREATE UNIQUE INDEX crm_organizations_cnpj_uidx ON crm_organizations (company_id, cnpj)
    WHERE cnpj IS NOT NULL AND deleted_at IS NULL;

CREATE TABLE crm_contacts (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id      uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    organization_id uuid REFERENCES crm_organizations (id) ON DELETE SET NULL,
    name            text NOT NULL CHECK (length(name) BETWEEN 1 AND 160),
    email           citext,
    phone           text CHECK (phone ~ '^[0-9]{8,15}$'),   -- digits only; also WhatsApp
    job_title       text,
    owner_id        uuid REFERENCES users (id) ON DELETE SET NULL,
    custom          jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(custom) = 'object'),
    filled_by       jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(filled_by) = 'object'),
    enriched_at     timestamptz,
    created_by      uuid REFERENCES users (id) ON DELETE SET NULL,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),
    deleted_at      timestamptz,
    search_text     text GENERATED ALWAYS AS (
        crm_norm(name || ' ' || coalesce(email::text, '') || ' ' || coalesce(phone, ''))
    ) STORED
);
CREATE INDEX crm_contacts_company_idx ON crm_contacts (company_id, name) WHERE deleted_at IS NULL;
CREATE INDEX crm_contacts_search_idx ON crm_contacts USING gin (search_text gin_trgm_ops);
CREATE INDEX crm_contacts_organization_idx ON crm_contacts (organization_id);
CREATE INDEX crm_contacts_owner_idx ON crm_contacts (owner_id);
CREATE INDEX crm_contacts_created_by_idx ON crm_contacts (created_by);
CREATE INDEX crm_contacts_phone_idx ON crm_contacts (company_id, phone) WHERE phone IS NOT NULL;
CREATE INDEX crm_contacts_email_idx ON crm_contacts (company_id, email) WHERE email IS NOT NULL;

/* ── Produtos ───────────────────────────────────────────────────────────── */

CREATE TABLE crm_products (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id  uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    name        text NOT NULL CHECK (length(name) BETWEEN 1 AND 160),
    description text,
    price_cents bigint NOT NULL DEFAULT 0 CHECK (price_cents >= 0),
    active      boolean NOT NULL DEFAULT true,
    custom      jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(custom) = 'object'),
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_products_company_idx ON crm_products (company_id, name);

/* ── Negociações ────────────────────────────────────────────────────────── */

CREATE TABLE crm_deals (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id       uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    pipeline_id      uuid NOT NULL REFERENCES crm_pipelines (id) ON DELETE RESTRICT,
    stage_id         uuid NOT NULL REFERENCES crm_stages (id) ON DELETE RESTRICT,
    title            text NOT NULL CHECK (length(title) BETWEEN 1 AND 160),
    value_cents      bigint NOT NULL DEFAULT 0 CHECK (value_cents >= 0),
    contact_id       uuid REFERENCES crm_contacts (id) ON DELETE SET NULL,
    organization_id  uuid REFERENCES crm_organizations (id) ON DELETE SET NULL,
    owner_id         uuid REFERENCES users (id) ON DELETE SET NULL,
    source_id        uuid REFERENCES crm_sources (id) ON DELETE SET NULL,
    rating           smallint NOT NULL DEFAULT 0 CHECK (rating BETWEEN 0 AND 5),  -- qualificação (estrelas)
    status           text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'won', 'lost')),
    loss_reason_id   uuid REFERENCES crm_loss_reasons (id) ON DELETE SET NULL,
    lost_note        text,
    expected_close_on date,
    -- Order inside the board column (smaller = higher).
    position         double precision NOT NULL DEFAULT 0,
    stage_changed_at timestamptz NOT NULL DEFAULT now(),
    closed_at        timestamptz,
    custom           jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(custom) = 'object'),
    created_by       uuid REFERENCES users (id) ON DELETE SET NULL,
    created_at       timestamptz NOT NULL DEFAULT now(),
    updated_at       timestamptz NOT NULL DEFAULT now(),
    deleted_at       timestamptz,
    CHECK ((status = 'open') = (closed_at IS NULL))
);
CREATE INDEX crm_deals_board_idx ON crm_deals (company_id, pipeline_id, status, stage_id, position) WHERE deleted_at IS NULL;
CREATE INDEX crm_deals_pipeline_idx ON crm_deals (pipeline_id);
CREATE INDEX crm_deals_stage_idx ON crm_deals (stage_id);
CREATE INDEX crm_deals_contact_idx ON crm_deals (contact_id);
CREATE INDEX crm_deals_organization_idx ON crm_deals (organization_id);
CREATE INDEX crm_deals_owner_idx ON crm_deals (owner_id);
CREATE INDEX crm_deals_source_idx ON crm_deals (source_id);
CREATE INDEX crm_deals_loss_reason_idx ON crm_deals (loss_reason_id);
CREATE INDEX crm_deals_created_by_idx ON crm_deals (created_by);
CREATE INDEX crm_deals_created_idx ON crm_deals (company_id, created_at);
CREATE INDEX crm_deals_closed_idx ON crm_deals (company_id, closed_at) WHERE closed_at IS NOT NULL;

CREATE TABLE crm_deal_products (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id       uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    deal_id          uuid NOT NULL REFERENCES crm_deals (id) ON DELETE CASCADE,
    product_id       uuid REFERENCES crm_products (id) ON DELETE SET NULL,
    name             text NOT NULL,                          -- kept if the product is removed
    quantity         numeric(12, 3) NOT NULL DEFAULT 1 CHECK (quantity > 0),
    unit_price_cents bigint NOT NULL DEFAULT 0 CHECK (unit_price_cents >= 0),
    discount_cents   bigint NOT NULL DEFAULT 0 CHECK (discount_cents >= 0),
    created_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_deal_products_deal_idx ON crm_deal_products (deal_id);
CREATE INDEX crm_deal_products_product_idx ON crm_deal_products (product_id);
CREATE INDEX crm_deal_products_company_idx ON crm_deal_products (company_id);

/* ── Tarefas e anotações ────────────────────────────────────────────────── */

CREATE TABLE crm_tasks (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id      uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    deal_id         uuid REFERENCES crm_deals (id) ON DELETE CASCADE,
    contact_id      uuid REFERENCES crm_contacts (id) ON DELETE CASCADE,
    organization_id uuid REFERENCES crm_organizations (id) ON DELETE CASCADE,
    owner_id        uuid REFERENCES users (id) ON DELETE SET NULL,
    kind            text NOT NULL DEFAULT 'task'
                    CHECK (kind IN ('task', 'call', 'whatsapp', 'email', 'meeting', 'visit')),
    title           text NOT NULL CHECK (length(title) BETWEEN 1 AND 200),
    notes           text,
    due_at          timestamptz NOT NULL,
    duration_min    integer CHECK (duration_min > 0),
    done_at         timestamptz,
    created_by      uuid REFERENCES users (id) ON DELETE SET NULL,
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),
    deleted_at      timestamptz
);
CREATE INDEX crm_tasks_due_idx ON crm_tasks (company_id, owner_id, due_at) WHERE done_at IS NULL AND deleted_at IS NULL;
CREATE INDEX crm_tasks_deal_idx ON crm_tasks (deal_id);
CREATE INDEX crm_tasks_contact_idx ON crm_tasks (contact_id);
CREATE INDEX crm_tasks_organization_idx ON crm_tasks (organization_id);
CREATE INDEX crm_tasks_owner_idx ON crm_tasks (owner_id);
CREATE INDEX crm_tasks_created_by_idx ON crm_tasks (created_by);

CREATE TABLE crm_notes (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id      uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    deal_id         uuid REFERENCES crm_deals (id) ON DELETE CASCADE,
    contact_id      uuid REFERENCES crm_contacts (id) ON DELETE CASCADE,
    organization_id uuid REFERENCES crm_organizations (id) ON DELETE CASCADE,
    body            text NOT NULL CHECK (length(body) BETWEEN 1 AND 20000),
    author_id       uuid REFERENCES users (id) ON DELETE SET NULL,
    -- 'manual' or the integration that brought it (e.g. 'whatsapp', 'notion').
    source          text NOT NULL DEFAULT 'manual',
    created_at      timestamptz NOT NULL DEFAULT now(),
    updated_at      timestamptz NOT NULL DEFAULT now(),
    deleted_at      timestamptz,
    CHECK (num_nonnulls(deal_id, contact_id, organization_id) >= 1)
);
CREATE INDEX crm_notes_deal_idx ON crm_notes (deal_id, created_at);
CREATE INDEX crm_notes_contact_idx ON crm_notes (contact_id, created_at);
CREATE INDEX crm_notes_organization_idx ON crm_notes (organization_id, created_at);
CREATE INDEX crm_notes_author_idx ON crm_notes (author_id);
CREATE INDEX crm_notes_company_idx ON crm_notes (company_id);

/* ── Base para integrações ──────────────────────────────────────────────── */

-- Everything that happens in the CRM, in order: the timeline of each record,
-- the audit trail and the feed integrations read from (webhooks, sync).
CREATE TABLE crm_events (
    id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id  uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    entity_type text NOT NULL CHECK (entity_type IN ('deal', 'contact', 'organization', 'task', 'note', 'product')),
    entity_id   uuid NOT NULL,
    -- e.g. deal.created, deal.stage_changed, deal.won, contact.updated
    type        text NOT NULL CHECK (type ~ '^[a-z_]+\.[a-z_]+$'),
    actor_id    uuid REFERENCES users (id) ON DELETE SET NULL,
    -- 'user', 'integration' or 'system'; actor_name keeps the label (integration name…)
    actor_kind  text NOT NULL DEFAULT 'user' CHECK (actor_kind IN ('user', 'integration', 'system')),
    actor_name  text,
    data        jsonb NOT NULL DEFAULT '{}',
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_events_entity_idx ON crm_events (company_id, entity_type, entity_id, id);
CREATE INDEX crm_events_feed_idx ON crm_events (company_id, id);
CREATE INDEX crm_events_actor_idx ON crm_events (actor_id);

-- Links a CRM record to its id in another system (WhatsApp, a spreadsheet row,
-- another CRM…), so imports and syncs update instead of duplicating.
CREATE TABLE crm_external_refs (
    company_id  uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    provider    text NOT NULL CHECK (length(provider) BETWEEN 1 AND 60),
    entity_type text NOT NULL CHECK (entity_type IN ('deal', 'contact', 'organization', 'task', 'note', 'product')),
    external_id text NOT NULL CHECK (length(external_id) BETWEEN 1 AND 200),
    entity_id   uuid NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (company_id, provider, entity_type, external_id)
);
CREATE INDEX crm_external_refs_entity_idx ON crm_external_refs (company_id, entity_type, entity_id);
