-- Automações simples do CRM: "Quando… então…", ligadas e desligadas pela
-- empresa. Um motor lê crm_events com cursor próprio (como o sino) e uma
-- varredura acha as negociações paradas; cada regra roda uma única vez por
-- negociação e gatilho (crm_automation_runs).

CREATE TABLE crm_automations (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    name       text NOT NULL CHECK (length(name) BETWEEN 1 AND 80),
    -- {"type": "stage_entered", "stageId": …} | {"type": "deal_created", "by": "any|integration|person"}
    -- | {"type": "deal_stale", "days": 3, "stageId": …} | {"type": "deal_won"} | {"type": "deal_lost"}
    trigger    jsonb NOT NULL CHECK (jsonb_typeof(trigger) = 'object' AND trigger ? 'type'),
    -- {"type": "create_task", …} | {"type": "send_whatsapp", "text": …} | {"type": "assign", …} | {"type": "notify", …}
    action     jsonb NOT NULL CHECK (jsonb_typeof(action) = 'object' AND action ? 'type'),
    active     boolean NOT NULL DEFAULT true,
    -- When it was last turned on: deals that became stale before that don't count.
    activated_at timestamptz NOT NULL DEFAULT now(),
    -- Rodízio: how many deals this rule has handed out (the next one gets the next seller).
    rotation   bigint NOT NULL DEFAULT 0,
    created_by uuid REFERENCES users (id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX crm_automations_company_idx ON crm_automations (company_id) WHERE active;
CREATE INDEX crm_automations_created_by_idx ON crm_automations (created_by);

-- Each time a rule ran (or tried to) for a negotiation.
CREATE TABLE crm_automation_runs (
    id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id    uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    automation_id uuid NOT NULL REFERENCES crm_automations (id) ON DELETE CASCADE,
    entity_type   text NOT NULL DEFAULT 'deal' CHECK (entity_type IN ('deal')),
    entity_id     uuid NOT NULL,
    -- The crm_events row that triggered it (none for "parada há N dias").
    event_id      bigint,
    -- What makes it unique: the trigger, plus the stay in the stage for stale deals.
    trigger_key   text NOT NULL CHECK (length(trigger_key) BETWEEN 1 AND 120),
    -- pending: about to run · ok · skipped (nothing to do any more) · failed (final, never retried forever)
    status        text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'ok', 'skipped', 'failed')),
    error         text CHECK (length(error) <= 500),
    attempts      integer NOT NULL DEFAULT 0,
    -- An engine took it (another API instance leaves it alone for a while).
    claimed_at    timestamptz,
    created_at    timestamptz NOT NULL DEFAULT now(),
    finished_at   timestamptz,
    UNIQUE (automation_id, entity_id, trigger_key)
);
CREATE INDEX crm_automation_runs_pending_idx ON crm_automation_runs (created_at) WHERE status = 'pending';
CREATE INDEX crm_automation_runs_company_idx ON crm_automation_runs (company_id, created_at DESC);
CREATE INDEX crm_automation_runs_entity_idx ON crm_automation_runs (entity_id);

-- How far the automation engine has read crm_events. Starts at the present:
-- rules only react to what happens from now on.
CREATE TABLE automation_state (
    id            boolean PRIMARY KEY DEFAULT true CHECK (id),
    last_event_id bigint NOT NULL
);
INSERT INTO automation_state (last_event_id) SELECT coalesce(max(id), 0) FROM crm_events;

-- The bell: "Avisar no sino" and automations that could not do their job.
ALTER TABLE notifications DROP CONSTRAINT notifications_kind_check;
ALTER TABLE notifications ADD CONSTRAINT notifications_kind_check
    CHECK (kind IN ('lead', 'assigned', 'task', 'reminder', 'message', 'won', 'waiting', 'automation'));
