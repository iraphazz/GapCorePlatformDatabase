-- Recuperação de senha e notificações (sino, lembretes de tarefa por e-mail).

-- "Esqueci minha senha": one-time links sent by e-mail. Only the SHA-256 of
-- the token is stored, like sessions and invitations.
CREATE TABLE password_resets (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id    uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    token_hash bytea NOT NULL UNIQUE,
    expires_at timestamptz NOT NULL,
    used_at    timestamptz,
    ip         inet,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX password_resets_user_idx ON password_resets (user_id);
CREATE INDEX password_resets_expires_idx ON password_resets (expires_at);

-- What each person sees under the bell: new leads, tasks given to them,
-- reminders, WhatsApp messages, sales closed by the team.
CREATE TABLE notifications (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id  uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    user_id     uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    kind        text NOT NULL CHECK (kind IN ('lead', 'assigned', 'task', 'reminder', 'message', 'won')),
    title       text NOT NULL CHECK (length(title) BETWEEN 1 AND 200),
    body        text,
    -- The record it opens: deal, contact, organization or task.
    entity_type text CHECK (entity_type IN ('deal', 'contact', 'organization', 'task')),
    entity_id   uuid,
    read_at     timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notifications_user_idx ON notifications (user_id, created_at DESC);
CREATE INDEX notifications_unread_idx ON notifications (user_id) WHERE read_at IS NULL;
CREATE INDEX notifications_company_idx ON notifications (company_id);

-- Each person chooses whether reminders and new leads also go by e-mail.
ALTER TABLE users ADD COLUMN notify_email boolean NOT NULL DEFAULT true;

-- A task is reminded once, shortly before it is due; rescheduling clears it.
ALTER TABLE crm_tasks ADD COLUMN reminded_at timestamptz;
UPDATE crm_tasks SET reminded_at = now() WHERE due_at <= now();
CREATE INDEX crm_tasks_remind_idx ON crm_tasks (due_at)
    WHERE reminded_at IS NULL AND done_at IS NULL AND deleted_at IS NULL AND owner_id IS NOT NULL;

-- How far the notifier has read crm_events. Starts at the present, so the
-- history that already exists does not turn into a flood of notifications.
CREATE TABLE notifier_state (
    id            boolean PRIMARY KEY DEFAULT true CHECK (id),
    last_event_id bigint NOT NULL
);
INSERT INTO notifier_state (last_event_id) SELECT coalesce(max(id), 0) FROM crm_events;
