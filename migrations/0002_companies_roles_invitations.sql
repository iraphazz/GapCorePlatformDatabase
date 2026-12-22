-- Companies (tenants), user roles, the modules each company has and invitations.
-- Every business row (CRM, Prospecção, Social) will carry company_id.

CREATE TABLE companies (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name       text NOT NULL,
    -- Short handle for the admin CLI, e.g. "gapcore".
    slug       text NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
    status     text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'disabled')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Which modules a company has, and which roles see each one.
CREATE TABLE company_modules (
    company_id uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    module     text NOT NULL CHECK (module IN ('crm', 'prospect', 'social', 'world')),
    roles      text[] NOT NULL DEFAULT '{admin,manager,seller}'
               CHECK (roles <@ '{admin,manager,seller}'::text[] AND 'admin' = ANY (roles)),
    enabled_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (company_id, module)
);

ALTER TABLE users
    ADD COLUMN company_id uuid REFERENCES companies (id) ON DELETE RESTRICT,
    ADD COLUMN role text NOT NULL DEFAULT 'seller' CHECK (role IN ('admin', 'manager', 'seller'));

-- Accounts created before companies existed join "GapCore" as admins, with every module.
INSERT INTO companies (name, slug)
SELECT 'GapCore', 'gapcore' WHERE EXISTS (SELECT 1 FROM users);

UPDATE users SET company_id = (SELECT id FROM companies WHERE slug = 'gapcore'), role = 'admin';

INSERT INTO company_modules (company_id, module)
SELECT c.id, m FROM companies c, unnest('{crm,prospect,social,world}'::text[]) AS m;

ALTER TABLE users ALTER COLUMN company_id SET NOT NULL;
CREATE INDEX users_company_id_idx ON users (company_id);

CREATE TABLE invitations (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id  uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    email       citext NOT NULL,
    role        text NOT NULL CHECK (role IN ('admin', 'manager', 'seller')),
    -- SHA-256 of the link token, like sessions.
    token_hash  bytea NOT NULL UNIQUE,
    invited_by  uuid REFERENCES users (id) ON DELETE SET NULL,
    created_at  timestamptz NOT NULL DEFAULT now(),
    expires_at  timestamptz NOT NULL,
    accepted_at timestamptz
);

-- At most one open invitation per e-mail in a company (re-inviting replaces it).
CREATE UNIQUE INDEX invitations_pending_uidx ON invitations (company_id, email) WHERE accepted_at IS NULL;
CREATE INDEX invitations_email_idx ON invitations (email);
CREATE INDEX invitations_invited_by_idx ON invitations (invited_by);
