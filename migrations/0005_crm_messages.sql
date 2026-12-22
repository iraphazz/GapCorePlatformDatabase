-- Conversas do CRM (WhatsApp hoje; outros canais depois): cada mensagem
-- recebida ou enviada, ligada ao contato, vinda de uma conexão
-- (crm_integrations kind 'whatsapp': QR code, API oficial da Meta ou a API
-- que a empresa quiser).

CREATE TABLE crm_messages (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id     uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    integration_id uuid REFERENCES crm_integrations (id) ON DELETE SET NULL,
    contact_id     uuid NOT NULL REFERENCES crm_contacts (id) ON DELETE CASCADE,
    channel        text NOT NULL DEFAULT 'whatsapp' CHECK (channel IN ('whatsapp')),
    direction      text NOT NULL CHECK (direction IN ('in', 'out')),
    -- The provider's message id, so a message delivered twice is stored once.
    external_id    text,
    phone          text NOT NULL CHECK (phone ~ '^[0-9]{8,15}$'),
    body           text NOT NULL CHECK (length(body) <= 20000),
    -- in: received · out: sending → sent → delivered → read, or failed
    status         text NOT NULL DEFAULT 'received'
                   CHECK (status IN ('received', 'sending', 'sent', 'delivered', 'read', 'failed')),
    error          text,
    author_id      uuid REFERENCES users (id) ON DELETE SET NULL,   -- who sent it from the CRM
    sent_at        timestamptz NOT NULL DEFAULT now(),
    created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_messages_contact_idx ON crm_messages (contact_id, sent_at);
CREATE INDEX crm_messages_company_idx ON crm_messages (company_id, sent_at DESC);
CREATE INDEX crm_messages_integration_idx ON crm_messages (integration_id);
CREATE INDEX crm_messages_author_idx ON crm_messages (author_id);
CREATE UNIQUE INDEX crm_messages_external_uidx ON crm_messages (integration_id, external_id) WHERE external_id IS NOT NULL;

-- Events about messages live on the contact: allow the new types' entity.
ALTER TABLE crm_events DROP CONSTRAINT crm_events_entity_type_check;
ALTER TABLE crm_events ADD CONSTRAINT crm_events_entity_type_check
    CHECK (entity_type IN ('deal', 'contact', 'organization', 'task', 'note', 'product', 'message'));
