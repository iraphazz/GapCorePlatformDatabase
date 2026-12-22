-- Propostas e orçamentos: a negociação vira um documento que o cliente abre
-- sem login, aceita ou recusa. E a identidade da empresa (logo, razão social,
-- CNPJ…) que vai no topo da proposta e, na Onda 3, em cobranças e notas.

-- Identidade da empresa. A table of its own, not columns in companies: it is
-- business data the company edits (companies belongs to accounts and access),
-- and it will grow with billing and invoicing.
CREATE TABLE company_profiles (
    company_id uuid PRIMARY KEY REFERENCES companies (id) ON DELETE CASCADE,
    trade_name text CHECK (length(trade_name) <= 120),          -- nome fantasia, the name on documents
    legal_name text CHECK (length(legal_name) <= 160),          -- razão social
    cnpj       text CHECK (cnpj ~ '^[0-9]{14}$'),
    address    text CHECK (length(address) <= 300),
    phone      text CHECK (phone ~ '^[0-9]{8,15}$'),
    email      citext CHECK (length(email) <= 254),
    website    text CHECK (length(website) <= 200),
    -- The logo as a data URL (PNG, JPEG or WebP), small enough to embed.
    logo       text CHECK (length(logo) <= 400000),
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Proposal numbers run per company: 1, 2, 3…
ALTER TABLE crm_settings ADD COLUMN proposal_seq integer NOT NULL DEFAULT 0;

CREATE TABLE crm_proposals (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id     uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    -- The proposal survives the negotiation being deleted.
    deal_id        uuid REFERENCES crm_deals (id) ON DELETE SET NULL,
    number         integer NOT NULL CHECK (number > 0),
    title          text NOT NULL CHECK (length(title) BETWEEN 1 AND 160),
    -- Who it is for, copied when created (the document doesn't change later).
    client_name    text NOT NULL CHECK (length(client_name) BETWEEN 1 AND 160),
    client_email   citext,
    client_phone   text,
    -- draft · sent · viewed · accepted · declined ("vencida" is derived from valid_until)
    status         text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'sent', 'viewed', 'accepted', 'declined')),
    valid_until    date NOT NULL,
    payment_terms  text CHECK (length(payment_terms) <= 1000),
    notes          text CHECK (length(notes) <= 4000),
    total_cents    bigint NOT NULL DEFAULT 0 CHECK (total_cents >= 0),
    -- The public link: only the SHA-256 of its token, like invitations.
    token_hash     bytea UNIQUE,
    sent_at        timestamptz,
    viewed_at      timestamptz,
    accepted_at    timestamptz,
    accepted_name  text CHECK (length(accepted_name) <= 160),
    -- E-mail or CPF the client typed when accepting.
    accepted_doc   text CHECK (length(accepted_doc) <= 254),
    accepted_ip    inet,
    accepted_agent text CHECK (length(accepted_agent) <= 500),
    declined_at    timestamptz,
    decline_reason text CHECK (length(decline_reason) <= 1000),
    created_by     uuid REFERENCES users (id) ON DELETE SET NULL,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE (company_id, number),
    CHECK ((status = 'accepted') = (accepted_at IS NOT NULL))
);
CREATE INDEX crm_proposals_deal_idx ON crm_proposals (deal_id);
CREATE INDEX crm_proposals_created_by_idx ON crm_proposals (created_by);

-- The items, copied from the negotiation (a copy, not a reference).
CREATE TABLE crm_proposal_items (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    proposal_id      uuid NOT NULL REFERENCES crm_proposals (id) ON DELETE CASCADE,
    position         integer NOT NULL,
    name             text NOT NULL CHECK (length(name) BETWEEN 1 AND 200),
    description      text CHECK (length(description) <= 1000),
    quantity         numeric(12, 3) NOT NULL CHECK (quantity > 0),
    unit_price_cents bigint NOT NULL CHECK (unit_price_cents >= 0),
    discount_cents   bigint NOT NULL DEFAULT 0 CHECK (discount_cents >= 0),
    total_cents      bigint NOT NULL CHECK (total_cents >= 0)
);
CREATE INDEX crm_proposal_items_proposal_idx ON crm_proposal_items (proposal_id, position);

-- The bell: a proposal was opened or accepted by the client.
ALTER TABLE notifications DROP CONSTRAINT notifications_kind_check;
ALTER TABLE notifications ADD CONSTRAINT notifications_kind_check
    CHECK (kind IN ('lead', 'assigned', 'task', 'reminder', 'message', 'won', 'waiting', 'automation', 'proposal'));
