-- Metas por vendedor: receita e quantidade de vendas por mês, de cada pessoa
-- e da equipe (sem pessoa). O realizado vem das vendas ganhas no mês, no fuso
-- de Brasília; o sino avisa quando a pessoa passa de 50% e de 100%.

CREATE TABLE crm_goals (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id    uuid NOT NULL REFERENCES companies (id) ON DELETE CASCADE,
    -- NULL: the team's goal.
    user_id       uuid REFERENCES users (id) ON DELETE CASCADE,
    -- The first day of the month.
    month         date NOT NULL CHECK (extract(day FROM month) = 1),
    -- revenue: cents won · deals: how many sales
    metric        text NOT NULL CHECK (metric IN ('revenue', 'deals')),
    target        bigint NOT NULL CHECK (target > 0),
    -- The bell already said 50% / 100% this month.
    alerted_half  timestamptz,
    alerted_full  timestamptz,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    UNIQUE NULLS NOT DISTINCT (company_id, user_id, month, metric)
);
CREATE INDEX crm_goals_company_month_idx ON crm_goals (company_id, month);
CREATE INDEX crm_goals_user_idx ON crm_goals (user_id);

ALTER TABLE notifications DROP CONSTRAINT notifications_kind_check;
ALTER TABLE notifications ADD CONSTRAINT notifications_kind_check
    CHECK (kind IN ('lead', 'assigned', 'task', 'reminder', 'message', 'won', 'waiting', 'automation', 'proposal', 'goal'));
