-- GapCore World: comércios de cada cidade, vindos do OpenStreetMap.
-- O Overpass público leva 30 s ou mais (e às vezes cai), então guardamos a
-- resposta: cada cidade é buscada uma vez e serve todas as empresas. São dados
-- públicos, por isso esta tabela não tem company_id.
CREATE TABLE world_city_businesses (
    ibge       integer PRIMARY KEY,               -- código IBGE do município
    elements   jsonb NOT NULL CHECK (jsonb_typeof(elements) = 'array'),
    fetched_at timestamptz NOT NULL DEFAULT now()
);
