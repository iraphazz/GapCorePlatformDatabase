-- Caixa de entrada única do WhatsApp: uma conversa por contato, com
-- responsável, situação (aberta ou resolvida), quando o cliente e a empresa
-- escreveram por último e quantas mensagens ainda não foram lidas.
--
-- "Lida" vale por conversa, não por pessoa: cada conversa tem um responsável
-- e é ele quem a lê. Quem só espia a conversa de outra pessoa (um gestor) não
-- zera o contador dela; isso fica a cargo do serviço.

-- Settings of the CRM that belong to the company as a whole.
CREATE TABLE crm_settings (
    company_id          uuid PRIMARY KEY REFERENCES companies (id) ON DELETE CASCADE,
    -- An open conversation whose client waits longer than this (minutes)
    -- turns into a notification. 0 turns the alert off.
    reply_alert_minutes integer NOT NULL DEFAULT 30 CHECK (reply_alert_minutes = 0 OR reply_alert_minutes BETWEEN 5 AND 1440),
    updated_at          timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE crm_conversations (
    id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id         uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    contact_id         uuid NOT NULL UNIQUE REFERENCES crm_contacts (id) ON DELETE CASCADE,
    assigned_to        uuid REFERENCES users (id) ON DELETE SET NULL,
    status             text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'resolved')),
    last_message_at    timestamptz NOT NULL,
    last_in_at         timestamptz,
    last_out_at        timestamptz,
    last_direction     text NOT NULL CHECK (last_direction IN ('in', 'out')),
    last_preview       text NOT NULL DEFAULT '' CHECK (length(last_preview) <= 200),
    -- The client's first message still unanswered (NULL = nobody is waiting).
    waiting_since      timestamptz,
    -- The slow-reply alert of the current wait was sent (cleared by each new wait).
    waiting_alerted_at timestamptz,
    unread_count       integer NOT NULL DEFAULT 0 CHECK (unread_count >= 0),
    created_at         timestamptz NOT NULL DEFAULT now(),
    updated_at         timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_conversations_company_idx ON crm_conversations (company_id, status, last_message_at DESC);
CREATE INDEX crm_conversations_assigned_idx ON crm_conversations (assigned_to);
CREATE INDEX crm_conversations_waiting_idx ON crm_conversations (waiting_since)
    WHERE waiting_since IS NOT NULL AND waiting_alerted_at IS NULL AND status = 'open';

-- The conversations that already exist, from the WhatsApp messages stored so
-- far. Their waits are old news: no alert for them.
INSERT INTO crm_conversations (company_id, contact_id, assigned_to, status, last_message_at, last_in_at, last_out_at,
                               last_direction, last_preview, waiting_since, waiting_alerted_at, unread_count)
SELECT c.company_id, c.id,
       coalesce((SELECT d.owner_id FROM crm_deals d WHERE d.contact_id = c.id AND d.status = 'open' AND d.deleted_at IS NULL
                 ORDER BY d.updated_at DESC LIMIT 1), c.owner_id),
       'open', s.last_at, s.last_in, s.last_out, l.direction, left(l.body, 200), w.since,
       CASE WHEN w.since IS NOT NULL THEN now() END,
       (SELECT count(*) FROM crm_messages m WHERE m.contact_id = c.id AND m.channel = 'whatsapp' AND m.direction = 'in'
          AND m.sent_at > coalesce(s.last_out, '-infinity'))
FROM crm_contacts c
JOIN LATERAL (
    SELECT max(sent_at) AS last_at,
           max(sent_at) FILTER (WHERE direction = 'in') AS last_in,
           max(sent_at) FILTER (WHERE direction = 'out' AND status <> 'failed') AS last_out
    FROM crm_messages WHERE contact_id = c.id AND channel = 'whatsapp'
) s ON s.last_at IS NOT NULL
JOIN LATERAL (
    SELECT direction, body FROM crm_messages WHERE contact_id = c.id AND channel = 'whatsapp'
    ORDER BY sent_at DESC, created_at DESC LIMIT 1
) l ON true
JOIN LATERAL (
    SELECT min(sent_at) AS since FROM crm_messages
    WHERE contact_id = c.id AND channel = 'whatsapp' AND direction = 'in' AND sent_at > coalesce(s.last_out, '-infinity')
) w ON true;

-- The bell: a client waiting too long, and a conversation handed to someone.
-- 'conversation' notifications open the inbox (entity_id is the contact).
ALTER TABLE notifications DROP CONSTRAINT notifications_kind_check;
ALTER TABLE notifications ADD CONSTRAINT notifications_kind_check
    CHECK (kind IN ('lead', 'assigned', 'task', 'reminder', 'message', 'won', 'waiting'));
ALTER TABLE notifications DROP CONSTRAINT notifications_entity_type_check;
ALTER TABLE notifications ADD CONSTRAINT notifications_entity_type_check
    CHECK (entity_type IN ('deal', 'contact', 'organization', 'task', 'conversation'));
