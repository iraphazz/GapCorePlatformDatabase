-- Central de integrações do CRM: cada conexão de uma empresa com outro
-- sistema (receber dados por link, importar planilha, avisar outro sistema,
-- preenchimento automático) e o registro do que entrou e saiu.

CREATE TABLE crm_integrations (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id    uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    -- Catalog id: 'webhook_in' (receber por link), 'webhook_out' (avisar outro
    -- sistema), 'import' (planilha / outro CRM), 'receita' (auto-fill by CNPJ)…
    kind          text NOT NULL CHECK (kind ~ '^[a-z][a-z0-9_]{1,40}$'),
    name          text NOT NULL CHECK (length(name) BETWEEN 1 AND 80),
    status        text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused')),
    -- Per-kind settings: field mapping, events to send, target URL, stage, source…
    config        jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(config) = 'object'),
    -- webhook_in: SHA-256 of the link token (the link is shown once).
    token_hash    bytea UNIQUE,
    token_hint    text,                                   -- last characters, to recognize it
    -- webhook_out: key used to sign what we send (HMAC-SHA256).
    signing_secret text,
    -- webhook_out: last crm_events.id delivered.
    cursor        bigint NOT NULL DEFAULT 0,
    next_attempt_at timestamptz,
    failures      integer NOT NULL DEFAULT 0,
    received      bigint NOT NULL DEFAULT 0,
    sent          bigint NOT NULL DEFAULT 0,
    last_event_at timestamptz,
    last_error    text,
    -- The last payload received, to show the field mapping on screen.
    last_sample   jsonb,
    created_by    uuid REFERENCES users (id) ON DELETE SET NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_integrations_company_idx ON crm_integrations (company_id, kind);
CREATE INDEX crm_integrations_created_by_idx ON crm_integrations (created_by);
CREATE INDEX crm_integrations_dispatch_idx ON crm_integrations (kind, status) WHERE kind = 'webhook_out';
-- One row per company for built-in sources such as 'receita' (on/off switch).
CREATE UNIQUE INDEX crm_integrations_builtin_uidx ON crm_integrations (company_id, kind) WHERE kind IN ('receita', 'import');

-- What came in and went out, for the "Últimos recebimentos / envios" list.
CREATE TABLE crm_integration_logs (
    id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id     uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    integration_id uuid NOT NULL REFERENCES crm_integrations (id) ON DELETE CASCADE,
    direction      text NOT NULL CHECK (direction IN ('in', 'out')),
    ok             boolean NOT NULL,
    summary        text NOT NULL,
    detail         jsonb,
    created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_integration_logs_integration_idx ON crm_integration_logs (integration_id, id DESC);
CREATE INDEX crm_integration_logs_company_idx ON crm_integration_logs (company_id);
