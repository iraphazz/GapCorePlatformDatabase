-- CRM completo: campos personalizados, e-mail nas conversas, métricas do site
-- e ajustes para tarefas e produtos (as tabelas vieram na 0003).

/* ── Campos personalizados ─────────────────────────────────────────────── */

-- Definitions of the custom fields of each record type; values live in the
-- record's `custom` jsonb, keyed by `key`.
CREATE TABLE crm_custom_fields (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id  uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    entity      text NOT NULL CHECK (entity IN ('deal', 'contact', 'organization')),
    key         text NOT NULL CHECK (key ~ '^[a-z][a-z0-9_]{0,39}$'),
    label       text NOT NULL CHECK (length(label) BETWEEN 1 AND 60),
    type        text NOT NULL DEFAULT 'text'
                CHECK (type IN ('text', 'long_text', 'number', 'money', 'date', 'select', 'boolean')),
    options     text[] NOT NULL DEFAULT '{}',
    position    integer NOT NULL DEFAULT 0,
    archived_at timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now(),
    UNIQUE (company_id, entity, key)
);
CREATE INDEX crm_custom_fields_company_idx ON crm_custom_fields (company_id, entity, position);

/* ── Tarefas ───────────────────────────────────────────────────────────── */

-- Listing a person's tasks (open first, by due date) and the "atrasadas" count.
CREATE INDEX crm_tasks_list_idx ON crm_tasks (company_id, done_at, due_at) WHERE deleted_at IS NULL;

/* ── Produtos ──────────────────────────────────────────────────────────── */

ALTER TABLE crm_products ADD COLUMN code text CHECK (length(code) <= 60);
ALTER TABLE crm_products ADD COLUMN deleted_at timestamptz;

/* ── E-mail nas conversas ──────────────────────────────────────────────── */

ALTER TABLE crm_messages ALTER COLUMN phone DROP NOT NULL;
ALTER TABLE crm_messages ADD COLUMN email citext;
ALTER TABLE crm_messages ADD COLUMN subject text CHECK (length(subject) <= 300);
ALTER TABLE crm_messages DROP CONSTRAINT crm_messages_channel_check;
ALTER TABLE crm_messages ADD CONSTRAINT crm_messages_channel_check CHECK (channel IN ('whatsapp', 'email'));
ALTER TABLE crm_messages ADD CONSTRAINT crm_messages_address_check CHECK (phone IS NOT NULL OR email IS NOT NULL);

/* ── Métricas do site ──────────────────────────────────────────────────── */

-- Page views sent by the tracking snippet of a 'site' integration.
CREATE TABLE crm_site_visits (
    id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id     uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    integration_id uuid NOT NULL REFERENCES crm_integrations (id) ON DELETE CASCADE,
    visitor_id     text NOT NULL CHECK (length(visitor_id) BETWEEN 1 AND 64),
    path           text NOT NULL CHECK (length(path) <= 500),
    referrer       text CHECK (length(referrer) <= 500),
    utm_source     text CHECK (length(utm_source) <= 120),
    utm_medium     text CHECK (length(utm_medium) <= 120),
    utm_campaign   text CHECK (length(utm_campaign) <= 120),
    contact_id     uuid REFERENCES crm_contacts (id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_site_visits_company_idx ON crm_site_visits (company_id, created_at);
CREATE INDEX crm_site_visits_integration_idx ON crm_site_visits (integration_id, created_at);
CREATE INDEX crm_site_visits_visitor_idx ON crm_site_visits (company_id, visitor_id);
CREATE INDEX crm_site_visits_contact_idx ON crm_site_visits (contact_id);
