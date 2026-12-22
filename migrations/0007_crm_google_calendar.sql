-- Google Agenda de cada pessoa: tarefas do CRM viram eventos na agenda dela,
-- com link do Meet e convite para o cliente quando ela escolher.

-- One Google account per user. The refresh token lets the API create and
-- update events while the person is away; it never goes to the browser.
CREATE TABLE crm_google_accounts (
    user_id           uuid PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
    company_id        uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    email             citext NOT NULL,
    refresh_token     text NOT NULL,
    access_token      text,
    access_expires_at timestamptz,
    calendar_id       text NOT NULL DEFAULT 'primary',
    created_at        timestamptz NOT NULL DEFAULT now(),
    updated_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_google_accounts_company_idx ON crm_google_accounts (company_id);

-- The event a task created in someone's Google Agenda.
ALTER TABLE crm_tasks
    ADD COLUMN google_user_id  uuid REFERENCES users (id) ON DELETE SET NULL,
    ADD COLUMN google_event_id text,
    ADD COLUMN google_event_url text,
    ADD COLUMN meet_url        text,
    ADD COLUMN attendees       text[] NOT NULL DEFAULT '{}';
CREATE INDEX crm_tasks_google_user_idx ON crm_tasks (google_user_id);
