-- Assistente de IA do CRM: resumo da conversa, rascunhos de resposta e
-- sugestões para atualizar a negociação. Desligado até um administrador
-- aceitar que trechos das conversas vão para um provedor de IA.

ALTER TABLE crm_settings
    ADD COLUMN ai_enabled     boolean NOT NULL DEFAULT false,
    -- Who turned it on, and when (the acceptance of the notice).
    ADD COLUMN ai_accepted_by uuid REFERENCES users (id) ON DELETE SET NULL,
    ADD COLUMN ai_accepted_at timestamptz,
    -- Uses per calendar month (Brasília) the company allows.
    ADD COLUMN ai_monthly_limit integer NOT NULL DEFAULT 300 CHECK (ai_monthly_limit BETWEEN 1 AND 100000);
CREATE INDEX crm_settings_ai_accepted_by_idx ON crm_settings (ai_accepted_by);

-- Each call to the AI provider: who, for what, and how many tokens.
CREATE TABLE crm_ai_usage (
    id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id    uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    user_id       uuid REFERENCES users (id) ON DELETE SET NULL,
    feature       text NOT NULL CHECK (feature IN ('summary', 'replies', 'extract')),
    input_tokens  integer NOT NULL DEFAULT 0 CHECK (input_tokens >= 0),
    output_tokens integer NOT NULL DEFAULT 0 CHECK (output_tokens >= 0),
    created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_ai_usage_company_idx ON crm_ai_usage (company_id, created_at);
CREATE INDEX crm_ai_usage_user_idx ON crm_ai_usage (user_id);
