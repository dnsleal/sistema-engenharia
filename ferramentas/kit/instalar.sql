-- ============================================================================
-- Sistema Integrado de Engenharia — instalação do banco (Supabase/PostgreSQL)
-- © Eng. Civil Diego Nascimento Soares Leal — CREA-MT 37420 (ver LICENCA.md)
-- Rodar UMA vez, num projeto Supabase NOVO e vazio. Cria tabelas, regras de
-- acesso (RLS: cada usuário só vê os próprios dados), views, funções e a pasta
-- de arquivos (bucket 'fotos'). Gerado a partir das migrações 0001–0021.
-- ============================================================================


-- ---------------------------------------------------------------- 0001_nucleo_obras.sql
-- =====================================================================
-- Sistema de Engenharia — Fase 0
-- Núcleo de obras: obras, planilhas (original/aditivos), itens,
-- cronograma, medições (BM), itens medidos, fotos e notificações.
-- Cada linha pertence a um usuário (user_id) e só ele a enxerga (RLS).
-- =====================================================================

-- ---------- utilidades ----------
create or replace function public.tg_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- ---------- OBRAS ----------
create table public.obras (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null default auth.uid() references auth.users(id) on delete cascade,
  nome            text not null,
  objeto          text,
  endereco        text,
  contratante     text,
  contratada      text,
  cnpj_contratada text,
  num_contrato    text,
  processo_siged  text,
  valor_contrato  numeric(14,2),
  desconto_pct    numeric(7,4) default 0,
  bdi_pct         numeric(7,4),
  data_inicio     date,
  prazo_dias      integer,
  termino_vigente date,
  reajuste_pct    numeric(7,4) default 0,
  tipo_obra       text not null default 'obra' check (tipo_obra in ('obra','reforma')),
  status          text not null default 'em_andamento'
                  check (status in ('em_andamento','paralisada','concluida','encerrada')),
  observacoes     text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index obras_user_idx on public.obras(user_id);
create trigger obras_updated before update on public.obras
  for each row execute function public.tg_updated_at();

-- ---------- PLANILHAS (original e aditivos, medidos em separado) ----------
create table public.planilhas (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  obra_id     uuid not null references public.obras(id) on delete cascade,
  tipo        text not null check (tipo in ('original','aditivo')),
  numero      integer not null default 0,          -- 0 = original; 1, 2… = aditivo
  descricao   text,
  data        date,
  created_at  timestamptz not null default now(),
  unique (obra_id, tipo, numero),
  check ((tipo = 'original' and numero = 0) or (tipo = 'aditivo' and numero > 0))
);
create index planilhas_obra_idx on public.planilhas(obra_id);
create index planilhas_user_idx on public.planilhas(user_id);

-- ---------- ITENS da planilha (etapas e serviços) ----------
create table public.itens (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  planilha_id uuid not null references public.planilhas(id) on delete cascade,
  ordem       integer not null default 0,
  item        text,                                 -- numeração: 1, 1.1, 1.1.1
  tipo        text not null default 'servico' check (tipo in ('etapa','servico')),
  codigo      text,
  banco       text,                                 -- SINAPI, SICRO, próprio…
  descricao   text not null,
  unidade     text,
  quantidade  numeric(16,4) not null default 0,
  pu_sem_bdi  numeric(14,2),
  pu_com_bdi  numeric(14,2),
  created_at  timestamptz not null default now()
);
create index itens_planilha_idx on public.itens(planilha_id, ordem);
create index itens_user_idx on public.itens(user_id);

-- ---------- CRONOGRAMA (previsto acumulado por etapa/item e período) ----------
create table public.cronograma (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  obra_id       uuid not null references public.obras(id) on delete cascade,
  item_id       uuid references public.itens(id) on delete cascade,   -- etapa ou serviço
  periodo       integer not null check (periodo > 0),                 -- mês 1, 2, 3…
  data_fim      date,
  pct_previsto  numeric(7,4) not null check (pct_previsto between 0 and 100),
  unique (obra_id, item_id, periodo)
);
create index cronograma_obra_idx on public.cronograma(obra_id);
create index cronograma_item_idx on public.cronograma(item_id);
create index cronograma_user_idx on public.cronograma(user_id);

-- ---------- MEDIÇÕES (Boletins de Medição) ----------
create table public.medicoes (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null default auth.uid() references auth.users(id) on delete cascade,
  obra_id         uuid not null references public.obras(id) on delete cascade,
  numero          integer not null check (numero > 0),
  periodo_inicio  date,
  periodo_fim     date,
  reajuste_pct    numeric(7,4) not null default 0,
  fechada         boolean not null default false,
  fechada_em      timestamptz,
  observacoes     text,
  created_at      timestamptz not null default now(),
  unique (obra_id, numero)
);
create index medicoes_obra_idx on public.medicoes(obra_id);
create index medicoes_user_idx on public.medicoes(user_id);

create table public.medicao_itens (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  medicao_id  uuid not null references public.medicoes(id) on delete cascade,
  item_id     uuid not null references public.itens(id) on delete cascade,
  quantidade  numeric(16,4) not null default 0,     -- executado NO PERÍODO
  unique (medicao_id, item_id)
);
create index medicao_itens_item_idx on public.medicao_itens(item_id);
create index medicao_itens_user_idx on public.medicao_itens(user_id);

-- BM fechado não aceita alteração nas quantidades
create or replace function public.tg_bm_fechado()
returns trigger language plpgsql set search_path = '' as $$
declare v_fechada boolean;
begin
  select m.fechada into v_fechada
    from public.medicoes m
   where m.id = coalesce(new.medicao_id, old.medicao_id);
  if v_fechada then
    raise exception 'Este BM está fechado: reabra-o antes de alterar as quantidades.';
  end if;
  return coalesce(new, old);
end $$;
create trigger medicao_itens_bloqueio
  before insert or update or delete on public.medicao_itens
  for each row execute function public.tg_bm_fechado();

-- registra a data de fechamento automaticamente
create or replace function public.tg_bm_fechamento()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.fechada and not old.fechada then new.fechada_em := now(); end if;
  if not new.fechada then new.fechada_em := null; end if;
  return new;
end $$;
create trigger medicoes_fechamento before update on public.medicoes
  for each row execute function public.tg_bm_fechamento();

-- ---------- FOTOS (arquivo no Storage, bucket "fotos") ----------
create table public.fotos (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  obra_id     uuid not null references public.obras(id) on delete cascade,
  medicao_id  uuid references public.medicoes(id) on delete set null,
  item_id     uuid references public.itens(id) on delete set null,
  caminho     text not null,                         -- <user_id>/<obra_id>/<arquivo>
  legenda     text,
  data        date,
  ordem       integer not null default 0,
  created_at  timestamptz not null default now()
);
create index fotos_obra_idx on public.fotos(obra_id);
create index fotos_medicao_idx on public.fotos(medicao_id);
create index fotos_item_idx on public.fotos(item_id);
create index fotos_user_idx on public.fotos(user_id);

-- ---------- NOTIFICAÇÕES à contratada ----------
create table public.notificacoes (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null default auth.uid() references auth.users(id) on delete cascade,
  obra_id         uuid not null references public.obras(id) on delete cascade,
  numero          text,
  data            date not null default current_date,
  assunto         text not null,
  descricao       text,
  prazo           date,
  respondida      boolean not null default false,
  data_resposta   date,
  processo_siged  text,
  created_at      timestamptz not null default now()
);
create index notificacoes_obra_idx on public.notificacoes(obra_id);
create index notificacoes_user_idx on public.notificacoes(user_id);


-- ---------------------------------------------------------------- 0002_seguranca_rls.sql
-- =====================================================================
-- Segurança: cada usuário só lê e grava as próprias linhas (RLS).
-- Ao gravar, também se exige que o "pai" (obra, planilha, medição…)
-- pertença ao mesmo usuário — ninguém pendura dados na obra de outro.
-- =====================================================================

alter table public.obras          enable row level security;
alter table public.planilhas      enable row level security;
alter table public.itens          enable row level security;
alter table public.cronograma     enable row level security;
alter table public.medicoes       enable row level security;
alter table public.medicao_itens  enable row level security;
alter table public.fotos          enable row level security;
alter table public.notificacoes   enable row level security;

-- ---------- OBRAS ----------
create policy obras_select on public.obras for select to authenticated
  using (user_id = (select auth.uid()));
create policy obras_insert on public.obras for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy obras_update on public.obras for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy obras_delete on public.obras for delete to authenticated
  using (user_id = (select auth.uid()));

-- ---------- PLANILHAS ----------
create policy planilhas_select on public.planilhas for select to authenticated
  using (user_id = (select auth.uid()));
create policy planilhas_insert on public.planilhas for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid())));
create policy planilhas_update on public.planilhas for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid())));
create policy planilhas_delete on public.planilhas for delete to authenticated
  using (user_id = (select auth.uid()));

-- ---------- ITENS ----------
create policy itens_select on public.itens for select to authenticated
  using (user_id = (select auth.uid()));
create policy itens_insert on public.itens for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.planilhas p where p.id = planilha_id and p.user_id = (select auth.uid())));
create policy itens_update on public.itens for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.planilhas p where p.id = planilha_id and p.user_id = (select auth.uid())));
create policy itens_delete on public.itens for delete to authenticated
  using (user_id = (select auth.uid()));

-- ---------- CRONOGRAMA ----------
create policy cronograma_select on public.cronograma for select to authenticated
  using (user_id = (select auth.uid()));
create policy cronograma_insert on public.cronograma for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid()))
    and (item_id is null or exists (select 1 from public.itens i where i.id = item_id and i.user_id = (select auth.uid()))));
create policy cronograma_update on public.cronograma for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid()))
    and (item_id is null or exists (select 1 from public.itens i where i.id = item_id and i.user_id = (select auth.uid()))));
create policy cronograma_delete on public.cronograma for delete to authenticated
  using (user_id = (select auth.uid()));

-- ---------- MEDIÇÕES ----------
create policy medicoes_select on public.medicoes for select to authenticated
  using (user_id = (select auth.uid()));
create policy medicoes_insert on public.medicoes for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid())));
create policy medicoes_update on public.medicoes for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid())));
create policy medicoes_delete on public.medicoes for delete to authenticated
  using (user_id = (select auth.uid()));

-- ---------- ITENS MEDIDOS ----------
create policy medicao_itens_select on public.medicao_itens for select to authenticated
  using (user_id = (select auth.uid()));
create policy medicao_itens_insert on public.medicao_itens for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.medicoes m where m.id = medicao_id and m.user_id = (select auth.uid()))
    and exists (select 1 from public.itens i where i.id = item_id and i.user_id = (select auth.uid())));
create policy medicao_itens_update on public.medicao_itens for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.medicoes m where m.id = medicao_id and m.user_id = (select auth.uid()))
    and exists (select 1 from public.itens i where i.id = item_id and i.user_id = (select auth.uid())));
create policy medicao_itens_delete on public.medicao_itens for delete to authenticated
  using (user_id = (select auth.uid()));

-- ---------- FOTOS ----------
create policy fotos_select on public.fotos for select to authenticated
  using (user_id = (select auth.uid()));
create policy fotos_insert on public.fotos for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid())));
create policy fotos_update on public.fotos for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid())));
create policy fotos_delete on public.fotos for delete to authenticated
  using (user_id = (select auth.uid()));

-- ---------- NOTIFICAÇÕES ----------
create policy notificacoes_select on public.notificacoes for select to authenticated
  using (user_id = (select auth.uid()));
create policy notificacoes_insert on public.notificacoes for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid())));
create policy notificacoes_update on public.notificacoes for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid())));
create policy notificacoes_delete on public.notificacoes for delete to authenticated
  using (user_id = (select auth.uid()));

-- ---------- STORAGE: bucket privado de fotos ----------
-- Caminho obrigatório: <user_id>/<obra_id>/<arquivo>
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

create policy fotos_storage_select on storage.objects for select to authenticated
  using (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy fotos_storage_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy fotos_storage_update on storage.objects for update to authenticated
  using (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy fotos_storage_delete on storage.objects for delete to authenticated
  using (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);


-- ---------------------------------------------------------------- 0003_views_calculos.sql
-- =====================================================================
-- Cálculos por consulta: saldo, % executado, valor medido, aditivos.
-- Nada disso é gravado — é recalculado sempre, então nunca desatualiza.
-- security_invoker = on: a view respeita o RLS de quem consulta.
-- =====================================================================

-- ---------- Saldo por item ----------
create view public.v_itens_saldo with (security_invoker = on) as
select
  i.id                                   as item_id,
  i.user_id,
  p.obra_id,
  p.id                                   as planilha_id,
  p.tipo                                 as planilha_tipo,
  p.numero                               as planilha_numero,
  i.ordem, i.item, i.tipo, i.codigo, i.banco, i.descricao, i.unidade,
  i.quantidade                           as qtd_contratada,
  i.pu_com_bdi,
  round(i.quantidade * coalesce(i.pu_com_bdi, 0), 2)                          as valor_contratado,
  coalesce(sum(mi.quantidade), 0)                                             as qtd_executada,
  i.quantidade - coalesce(sum(mi.quantidade), 0)                              as qtd_saldo,
  round(coalesce(sum(mi.quantidade), 0) * coalesce(i.pu_com_bdi, 0), 2)       as valor_executado,
  round((i.quantidade - coalesce(sum(mi.quantidade), 0)) * coalesce(i.pu_com_bdi, 0), 2) as valor_saldo,
  case when i.quantidade > 0
       then round(coalesce(sum(mi.quantidade), 0) / i.quantidade * 100, 2) end as pct_executado
from public.itens i
join public.planilhas p      on p.id = i.planilha_id
left join public.medicao_itens mi on mi.item_id = i.id
group by i.id, p.id;

-- ---------- Valor de cada BM ----------
create view public.v_medicoes_resumo with (security_invoker = on) as
select
  m.id as medicao_id, m.user_id, m.obra_id, m.numero,
  m.periodo_inicio, m.periodo_fim, m.reajuste_pct, m.fechada, m.fechada_em,
  coalesce(round(sum(mi.quantidade * coalesce(i.pu_com_bdi, 0)), 2), 0)                         as valor_medido,
  coalesce(round(sum(mi.quantidade * coalesce(i.pu_com_bdi, 0)) * m.reajuste_pct / 100, 2), 0)  as valor_reajuste,
  coalesce(round(sum(mi.quantidade * coalesce(i.pu_com_bdi, 0)) * (1 + m.reajuste_pct / 100), 2), 0) as valor_total
from public.medicoes m
left join public.medicao_itens mi on mi.medicao_id = m.id
left join public.itens i          on i.id = mi.item_id
group by m.id;

-- ---------- Resumo por obra (alimenta a Central de Monitoramento) ----------
create view public.v_obras_resumo with (security_invoker = on) as
with valores as (
  select s.obra_id,
         sum(s.valor_contratado) filter (where s.planilha_tipo = 'original' and s.tipo = 'servico') as valor_original,
         sum(s.valor_contratado) filter (where s.planilha_tipo = 'aditivo'  and s.tipo = 'servico') as valor_aditivos,
         sum(s.valor_executado)  filter (where s.tipo = 'servico')                                  as valor_executado
    from public.v_itens_saldo s
   group by s.obra_id
), bms as (
  select r.obra_id, count(*) as n_bms, max(r.numero) as ultimo_bm,
         sum(r.valor_reajuste) as total_reajuste
    from public.v_medicoes_resumo r
   group by r.obra_id
)
select
  o.id as obra_id, o.user_id, o.nome, o.contratada, o.num_contrato, o.processo_siged,
  o.status, o.tipo_obra, o.data_inicio, o.termino_vigente,
  coalesce(v.valor_original, 0)                                       as valor_original,
  coalesce(v.valor_aditivos, 0)                                       as valor_aditivos,
  coalesce(v.valor_original, 0) + coalesce(v.valor_aditivos, 0)       as valor_total,
  coalesce(v.valor_executado, 0)                                      as valor_executado,
  coalesce(v.valor_original, 0) + coalesce(v.valor_aditivos, 0) - coalesce(v.valor_executado, 0) as valor_saldo,
  case when coalesce(v.valor_original, 0) + coalesce(v.valor_aditivos, 0) > 0
       then round(coalesce(v.valor_executado, 0)
                  / (coalesce(v.valor_original, 0) + coalesce(v.valor_aditivos, 0)) * 100, 2) end as pct_executado,
  case when coalesce(v.valor_original, 0) > 0
       then round(coalesce(v.valor_aditivos, 0) / v.valor_original * 100, 2) end            as pct_aditivo,
  case when o.tipo_obra = 'reforma' then 50 else 25 end                                      as limite_aditivo_pct,
  coalesce(b.n_bms, 0)            as n_bms,
  b.ultimo_bm,
  coalesce(b.total_reajuste, 0)   as total_reajuste,
  (o.termino_vigente - current_date)                                                         as dias_restantes,
  (o.termino_vigente < current_date and o.status not in ('concluida','encerrada'))           as prazo_vencido
from public.obras o
left join valores v on v.obra_id = o.id
left join bms b     on b.obra_id = o.id;


-- ---------------------------------------------------------------- 0004_bloqueio_anonimo.sql
-- =====================================================================
-- Segunda camada: quem não fez login não consulta nenhuma tabela/view.
-- (O RLS já devolvia zero linhas; aqui a consulta passa a ser recusada.)
-- =====================================================================
revoke all on public.obras, public.planilhas, public.itens, public.cronograma,
              public.medicoes, public.medicao_itens, public.fotos, public.notificacoes,
              public.v_itens_saldo, public.v_medicoes_resumo, public.v_obras_resumo
  from anon;

-- tabelas criadas no futuro também nascem fechadas para anônimos
alter default privileges in schema public revoke all on tables from anon;


-- ---------------------------------------------------------------- 0005_importacao_etapas.sql
-- =====================================================================
-- Fase 1: importação da planilha orçamentária e do cronograma.
-- - itens.etapa_id liga cada serviço à sua etapa principal (1, 2, 3…)
-- - itens.tipo ganha 'titulo' (linhas sem número, ex.: "INTERNO")
-- - cronograma passa a guardar o % DO PERÍODO (não acumulado) e os dias
-- - desconto do contrato aplicado sobre o TOTAL, como no boletim
-- - função importar_planilha: grava tudo de uma vez (ou nada)
-- =====================================================================

-- ---------- estrutura ----------
alter table public.itens drop constraint itens_tipo_check;
alter table public.itens add constraint itens_tipo_check check (tipo in ('titulo','etapa','servico'));
alter table public.itens add column etapa_id uuid references public.itens(id) on delete set null;
alter table public.itens add column nivel integer not null default 0;
create index itens_etapa_idx on public.itens(etapa_id);

alter table public.cronograma add column dias integer;            -- fim do período: 30, 60, 90…
comment on column public.cronograma.pct_previsto is '% previsto DENTRO do período (0–100), não acumulado';

alter table public.obras add column data_base text;               -- ex.: 06/2026
alter table public.obras add column fonte_precos text;            -- ex.: SINAPI 06/2026, ORSE 04/2026

-- ---------- views refeitas com desconto ----------
drop view if exists public.v_obras_resumo;
drop view if exists public.v_medicoes_resumo;
drop view if exists public.v_itens_saldo;

create view public.v_itens_saldo with (security_invoker = on) as
select
  i.id as item_id, i.user_id, p.obra_id,
  p.id as planilha_id, p.tipo as planilha_tipo, p.numero as planilha_numero,
  i.ordem, i.nivel, i.item, i.tipo, i.etapa_id, i.codigo, i.banco, i.descricao, i.unidade,
  i.quantidade as qtd_contratada, i.pu_sem_bdi, i.pu_com_bdi,
  round(i.quantidade * coalesce(i.pu_com_bdi, 0), 2)                                       as valor_contratado,
  coalesce(sum(mi.quantidade), 0)                                                          as qtd_executada,
  i.quantidade - coalesce(sum(mi.quantidade), 0)                                           as qtd_saldo,
  round(coalesce(sum(mi.quantidade), 0) * coalesce(i.pu_com_bdi, 0), 2)                    as valor_executado,
  round((i.quantidade - coalesce(sum(mi.quantidade), 0)) * coalesce(i.pu_com_bdi, 0), 2)   as valor_saldo,
  case when i.quantidade > 0 then round(coalesce(sum(mi.quantidade), 0) / i.quantidade * 100, 2) end as pct_executado
from public.itens i
join public.planilhas p on p.id = i.planilha_id
left join public.medicao_itens mi on mi.item_id = i.id
group by i.id, p.id;

-- Valor do BM: bruto (preços da planilha) → desconto do contrato → reajuste
create view public.v_medicoes_resumo with (security_invoker = on) as
with b as (
  select m.id, m.user_id, m.obra_id, m.numero, m.periodo_inicio, m.periodo_fim,
         m.reajuste_pct, m.fechada, m.fechada_em, coalesce(o.desconto_pct, 0) as desconto_pct,
         coalesce(round(sum(mi.quantidade * coalesce(i.pu_com_bdi, 0)), 2), 0) as bruto
    from public.medicoes m
    join public.obras o on o.id = m.obra_id
    left join public.medicao_itens mi on mi.medicao_id = m.id
    left join public.itens i on i.id = mi.item_id
   group by m.id, o.desconto_pct
)
select
  b.id as medicao_id, b.user_id, b.obra_id, b.numero, b.periodo_inicio, b.periodo_fim,
  b.reajuste_pct, b.fechada, b.fechada_em, b.desconto_pct,
  b.bruto                                                                      as valor_bruto,
  round(b.bruto * b.desconto_pct / 100, 2)                                     as valor_desconto,
  b.bruto - round(b.bruto * b.desconto_pct / 100, 2)                           as valor_medido,
  round((b.bruto - round(b.bruto * b.desconto_pct / 100, 2)) * b.reajuste_pct / 100, 2) as valor_reajuste,
  (b.bruto - round(b.bruto * b.desconto_pct / 100, 2))
    + round((b.bruto - round(b.bruto * b.desconto_pct / 100, 2)) * b.reajuste_pct / 100, 2) as valor_total
from b;

-- Resumo por obra: valores já com o desconto do contrato
create view public.v_obras_resumo with (security_invoker = on) as
with valores as (
  select s.obra_id,
         coalesce(sum(s.valor_contratado) filter (where s.planilha_tipo = 'original' and s.tipo = 'servico'), 0) as bruto_original,
         coalesce(sum(s.valor_contratado) filter (where s.planilha_tipo = 'aditivo'  and s.tipo = 'servico'), 0) as bruto_aditivos,
         coalesce(sum(s.valor_executado)  filter (where s.tipo = 'servico'), 0)                                  as bruto_executado
    from public.v_itens_saldo s
   group by s.obra_id
), bms as (
  select r.obra_id, count(*) as n_bms, max(r.numero) as ultimo_bm, sum(r.valor_reajuste) as total_reajuste
    from public.v_medicoes_resumo r
   group by r.obra_id
), x as (
  select o.*, (1 - coalesce(o.desconto_pct, 0) / 100) as fator,
         coalesce(v.bruto_original, 0) as bruto_original, coalesce(v.bruto_aditivos, 0) as bruto_aditivos,
         coalesce(v.bruto_executado, 0) as bruto_executado,
         coalesce(b.n_bms, 0) as n_bms, b.ultimo_bm, coalesce(b.total_reajuste, 0) as total_reajuste
    from public.obras o
    left join valores v on v.obra_id = o.id
    left join bms b on b.obra_id = o.id
)
select
  x.id as obra_id, x.user_id, x.nome, x.contratada, x.num_contrato, x.processo_siged,
  x.status, x.tipo_obra, x.data_inicio, x.termino_vigente, x.desconto_pct,
  x.bruto_original + x.bruto_aditivos                                         as valor_total_bruto,
  round(x.bruto_original * x.fator, 2)                                        as valor_original,
  round(x.bruto_aditivos * x.fator, 2)                                        as valor_aditivos,
  round((x.bruto_original + x.bruto_aditivos) * x.fator, 2)                   as valor_total,
  round(x.bruto_executado * x.fator, 2)                                       as valor_executado,
  round((x.bruto_original + x.bruto_aditivos - x.bruto_executado) * x.fator, 2) as valor_saldo,
  case when x.bruto_original + x.bruto_aditivos > 0
       then round(x.bruto_executado / (x.bruto_original + x.bruto_aditivos) * 100, 2) end as pct_executado,
  case when x.bruto_original > 0 then round(x.bruto_aditivos / x.bruto_original * 100, 2) end as pct_aditivo,
  case when x.tipo_obra = 'reforma' then 50 else 25 end                       as limite_aditivo_pct,
  x.n_bms, x.ultimo_bm, x.total_reajuste,
  (x.termino_vigente - current_date)                                          as dias_restantes,
  (x.termino_vigente < current_date and x.status not in ('concluida','encerrada')) as prazo_vencido
from x;

-- Etapas: contratado x executado x previsto no cronograma até hoje (sem tolerância)
create view public.v_etapas with (security_invoker = on) as
with serv as (
  select s.etapa_id, sum(s.valor_contratado) as contratado, sum(s.valor_executado) as executado
    from public.v_itens_saldo s
   where s.tipo = 'servico' and s.etapa_id is not null
   group by s.etapa_id
), crono as (
  select c.item_id,
         sum(c.pct_previsto) as pct_total,
         sum(c.pct_previsto) filter (where o.data_inicio is not null
                                       and c.dias is not null
                                       and o.data_inicio + c.dias <= current_date) as pct_previsto_hoje,
         max(c.dias) as dias_total
    from public.cronograma c
    join public.obras o on o.id = c.obra_id
   group by c.item_id
)
select
  e.id as etapa_id, e.user_id, p.obra_id, p.tipo as planilha_tipo, p.numero as planilha_numero,
  e.ordem, e.item, e.descricao,
  coalesce(s.contratado, 0) as valor_contratado,
  coalesce(s.executado, 0)  as valor_executado,
  case when coalesce(s.contratado, 0) > 0 then round(s.executado / s.contratado * 100, 2) end as pct_executado,
  c.pct_total               as pct_cronograma,
  coalesce(c.pct_previsto_hoje, 0) as pct_previsto_hoje,
  c.dias_total,
  (c.item_id is not null
     and coalesce(c.pct_previsto_hoje, 0) > 0
     and coalesce(s.executado, 0) / nullif(s.contratado, 0) * 100 < c.pct_previsto_hoje) as atrasada
from public.itens e
join public.planilhas p on p.id = e.planilha_id
left join serv s  on s.etapa_id = e.id
left join crono c on c.item_id = e.id
where e.tipo = 'etapa' and e.nivel = 1;

revoke all on public.v_itens_saldo, public.v_medicoes_resumo, public.v_obras_resumo, public.v_etapas from anon;

-- ---------- importação em bloco ----------
-- p_itens:      [{ordem, nivel, item, tipo, codigo, banco, descricao, unidade, quantidade, pu_sem_bdi, pu_com_bdi, etapa_ordem}]
-- p_cronograma: [{etapa_ordem, periodo, dias, pct}]   (pct de 0 a 100, do período)
-- Roda com as permissões de quem chama (RLS vale normalmente).
create or replace function public.importar_planilha(
  p_obra_id uuid, p_tipo text, p_numero integer,
  p_itens jsonb, p_cronograma jsonb default '[]'::jsonb,
  p_descricao text default null, p_data date default null
) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_pl uuid; v_medidos int; n_itens int; n_crono int;
begin
  if p_tipo not in ('original','aditivo') then raise exception 'Tipo de planilha inválido: %', p_tipo; end if;

  select id into v_pl from public.planilhas
   where obra_id = p_obra_id and tipo = p_tipo and numero = p_numero;

  if v_pl is not null then
    select count(*) into v_medidos
      from public.medicao_itens mi join public.itens i on i.id = mi.item_id
     where i.planilha_id = v_pl and mi.quantidade <> 0;
    if v_medidos > 0 then
      raise exception 'Esta planilha já tem % item(ns) medido(s). Para não perder as medições, ela não pode ser substituída.', v_medidos;
    end if;
    delete from public.cronograma c using public.itens i where c.item_id = i.id and i.planilha_id = v_pl;
    delete from public.itens where planilha_id = v_pl;
    update public.planilhas set descricao = coalesce(p_descricao, descricao), data = coalesce(p_data, data) where id = v_pl;
  else
    insert into public.planilhas (obra_id, tipo, numero, descricao, data)
    values (p_obra_id, p_tipo, p_numero, p_descricao, p_data) returning id into v_pl;
  end if;

  insert into public.itens (planilha_id, ordem, nivel, item, tipo, codigo, banco, descricao, unidade, quantidade, pu_sem_bdi, pu_com_bdi)
  select v_pl, (x->>'ordem')::int, coalesce((x->>'nivel')::int, 0), x->>'item', x->>'tipo',
         x->>'codigo', x->>'banco', x->>'descricao', x->>'unidade',
         coalesce((x->>'quantidade')::numeric, 0), (x->>'pu_sem_bdi')::numeric, (x->>'pu_com_bdi')::numeric
    from jsonb_array_elements(p_itens) x;
  get diagnostics n_itens = row_count;

  update public.itens s set etapa_id = e.id
    from jsonb_array_elements(p_itens) x, public.itens e
   where s.planilha_id = v_pl and s.ordem = (x->>'ordem')::int
     and x->>'etapa_ordem' is not null
     and e.planilha_id = v_pl and e.ordem = (x->>'etapa_ordem')::int;

  insert into public.cronograma (obra_id, item_id, periodo, dias, pct_previsto)
  select p_obra_id, e.id, (c->>'periodo')::int, (c->>'dias')::int, (c->>'pct')::numeric
    from jsonb_array_elements(p_cronograma) c
    join public.itens e on e.planilha_id = v_pl and e.ordem = (c->>'etapa_ordem')::int;
  get diagnostics n_crono = row_count;

  return jsonb_build_object('planilha_id', v_pl, 'itens', n_itens, 'cronograma', n_crono);
end $$;

revoke execute on function public.importar_planilha(uuid, text, integer, jsonb, jsonb, text, date) from public, anon;
grant execute on function public.importar_planilha(uuid, text, integer, jsonb, jsonb, text, date) to authenticated;


-- ---------------------------------------------------------------- 0006_quantidade_precisa.sql
-- =====================================================================
-- Quantidades com todas as casas decimais (como no Excel).
-- numeric(16,4) cortava quantidades como 56,99564365… e mudava o total do item.
-- As views dependem dessas colunas, por isso são recriadas iguais.
-- =====================================================================
drop view if exists public.v_etapas;
drop view if exists public.v_obras_resumo;
drop view if exists public.v_medicoes_resumo;
drop view if exists public.v_itens_saldo;

alter table public.itens         alter column quantidade type numeric;
alter table public.medicao_itens alter column quantidade type numeric;

create view public.v_itens_saldo with (security_invoker = on) as
select
  i.id as item_id, i.user_id, p.obra_id,
  p.id as planilha_id, p.tipo as planilha_tipo, p.numero as planilha_numero,
  i.ordem, i.nivel, i.item, i.tipo, i.etapa_id, i.codigo, i.banco, i.descricao, i.unidade,
  i.quantidade as qtd_contratada, i.pu_sem_bdi, i.pu_com_bdi,
  round(i.quantidade * coalesce(i.pu_com_bdi, 0), 2)                                       as valor_contratado,
  coalesce(sum(mi.quantidade), 0)                                                          as qtd_executada,
  i.quantidade - coalesce(sum(mi.quantidade), 0)                                           as qtd_saldo,
  round(coalesce(sum(mi.quantidade), 0) * coalesce(i.pu_com_bdi, 0), 2)                    as valor_executado,
  round((i.quantidade - coalesce(sum(mi.quantidade), 0)) * coalesce(i.pu_com_bdi, 0), 2)   as valor_saldo,
  case when i.quantidade > 0 then round(coalesce(sum(mi.quantidade), 0) / i.quantidade * 100, 2) end as pct_executado
from public.itens i
join public.planilhas p on p.id = i.planilha_id
left join public.medicao_itens mi on mi.item_id = i.id
group by i.id, p.id;

-- Valor do BM: bruto (preços da planilha) → desconto do contrato → reajuste
create view public.v_medicoes_resumo with (security_invoker = on) as
with b as (
  select m.id, m.user_id, m.obra_id, m.numero, m.periodo_inicio, m.periodo_fim,
         m.reajuste_pct, m.fechada, m.fechada_em, coalesce(o.desconto_pct, 0) as desconto_pct,
         coalesce(round(sum(mi.quantidade * coalesce(i.pu_com_bdi, 0)), 2), 0) as bruto
    from public.medicoes m
    join public.obras o on o.id = m.obra_id
    left join public.medicao_itens mi on mi.medicao_id = m.id
    left join public.itens i on i.id = mi.item_id
   group by m.id, o.desconto_pct
)
select
  b.id as medicao_id, b.user_id, b.obra_id, b.numero, b.periodo_inicio, b.periodo_fim,
  b.reajuste_pct, b.fechada, b.fechada_em, b.desconto_pct,
  b.bruto                                                                      as valor_bruto,
  round(b.bruto * b.desconto_pct / 100, 2)                                     as valor_desconto,
  b.bruto - round(b.bruto * b.desconto_pct / 100, 2)                           as valor_medido,
  round((b.bruto - round(b.bruto * b.desconto_pct / 100, 2)) * b.reajuste_pct / 100, 2) as valor_reajuste,
  (b.bruto - round(b.bruto * b.desconto_pct / 100, 2))
    + round((b.bruto - round(b.bruto * b.desconto_pct / 100, 2)) * b.reajuste_pct / 100, 2) as valor_total
from b;

-- Resumo por obra: valores já com o desconto do contrato
create view public.v_obras_resumo with (security_invoker = on) as
with valores as (
  select s.obra_id,
         coalesce(sum(s.valor_contratado) filter (where s.planilha_tipo = 'original' and s.tipo = 'servico'), 0) as bruto_original,
         coalesce(sum(s.valor_contratado) filter (where s.planilha_tipo = 'aditivo'  and s.tipo = 'servico'), 0) as bruto_aditivos,
         coalesce(sum(s.valor_executado)  filter (where s.tipo = 'servico'), 0)                                  as bruto_executado
    from public.v_itens_saldo s
   group by s.obra_id
), bms as (
  select r.obra_id, count(*) as n_bms, max(r.numero) as ultimo_bm, sum(r.valor_reajuste) as total_reajuste
    from public.v_medicoes_resumo r
   group by r.obra_id
), x as (
  select o.*, (1 - coalesce(o.desconto_pct, 0) / 100) as fator,
         coalesce(v.bruto_original, 0) as bruto_original, coalesce(v.bruto_aditivos, 0) as bruto_aditivos,
         coalesce(v.bruto_executado, 0) as bruto_executado,
         coalesce(b.n_bms, 0) as n_bms, b.ultimo_bm, coalesce(b.total_reajuste, 0) as total_reajuste
    from public.obras o
    left join valores v on v.obra_id = o.id
    left join bms b on b.obra_id = o.id
)
select
  x.id as obra_id, x.user_id, x.nome, x.contratada, x.num_contrato, x.processo_siged,
  x.status, x.tipo_obra, x.data_inicio, x.termino_vigente, x.desconto_pct,
  x.bruto_original + x.bruto_aditivos                                         as valor_total_bruto,
  round(x.bruto_original * x.fator, 2)                                        as valor_original,
  round(x.bruto_aditivos * x.fator, 2)                                        as valor_aditivos,
  round((x.bruto_original + x.bruto_aditivos) * x.fator, 2)                   as valor_total,
  round(x.bruto_executado * x.fator, 2)                                       as valor_executado,
  round((x.bruto_original + x.bruto_aditivos - x.bruto_executado) * x.fator, 2) as valor_saldo,
  case when x.bruto_original + x.bruto_aditivos > 0
       then round(x.bruto_executado / (x.bruto_original + x.bruto_aditivos) * 100, 2) end as pct_executado,
  case when x.bruto_original > 0 then round(x.bruto_aditivos / x.bruto_original * 100, 2) end as pct_aditivo,
  case when x.tipo_obra = 'reforma' then 50 else 25 end                       as limite_aditivo_pct,
  x.n_bms, x.ultimo_bm, x.total_reajuste,
  (x.termino_vigente - current_date)                                          as dias_restantes,
  (x.termino_vigente < current_date and x.status not in ('concluida','encerrada')) as prazo_vencido
from x;

-- Etapas: contratado x executado x previsto no cronograma até hoje (sem tolerância)
create view public.v_etapas with (security_invoker = on) as
with serv as (
  select s.etapa_id, sum(s.valor_contratado) as contratado, sum(s.valor_executado) as executado
    from public.v_itens_saldo s
   where s.tipo = 'servico' and s.etapa_id is not null
   group by s.etapa_id
), crono as (
  select c.item_id,
         sum(c.pct_previsto) as pct_total,
         sum(c.pct_previsto) filter (where o.data_inicio is not null
                                       and c.dias is not null
                                       and o.data_inicio + c.dias <= current_date) as pct_previsto_hoje,
         max(c.dias) as dias_total
    from public.cronograma c
    join public.obras o on o.id = c.obra_id
   group by c.item_id
)
select
  e.id as etapa_id, e.user_id, p.obra_id, p.tipo as planilha_tipo, p.numero as planilha_numero,
  e.ordem, e.item, e.descricao,
  coalesce(s.contratado, 0) as valor_contratado,
  coalesce(s.executado, 0)  as valor_executado,
  case when coalesce(s.contratado, 0) > 0 then round(s.executado / s.contratado * 100, 2) end as pct_executado,
  c.pct_total               as pct_cronograma,
  coalesce(c.pct_previsto_hoje, 0) as pct_previsto_hoje,
  c.dias_total,
  (c.item_id is not null
     and coalesce(c.pct_previsto_hoje, 0) > 0
     and coalesce(s.executado, 0) / nullif(s.contratado, 0) * 100 < c.pct_previsto_hoje) as atrasada
from public.itens e
join public.planilhas p on p.id = e.planilha_id
left join serv s  on s.etapa_id = e.id
left join crono c on c.item_id = e.id
where e.tipo = 'etapa' and e.nivel = 1;

revoke all on public.v_itens_saldo, public.v_medicoes_resumo, public.v_obras_resumo, public.v_etapas from anon;


-- ---------------------------------------------------------------- 0007_orcamentos.sql
-- =====================================================================
-- Fase 4: orçamentos salvos no banco (o projeto inteiro do app de orçamento
-- fica em "dados", como no arquivo .json), ligados opcionalmente a uma obra.
-- =====================================================================
create table public.orcamentos (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  titulo      text not null default 'Sem título',
  obra_id     uuid references public.obras(id) on delete set null,
  total       numeric(16,2),
  dados       jsonb not null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index orcamentos_user_idx on public.orcamentos(user_id, updated_at desc);
create index orcamentos_obra_idx on public.orcamentos(obra_id);
create trigger orcamentos_updated before update on public.orcamentos
  for each row execute function public.tg_updated_at();

alter table public.orcamentos enable row level security;
create policy orcamentos_select on public.orcamentos for select to authenticated
  using (user_id = (select auth.uid()));
create policy orcamentos_insert on public.orcamentos for insert to authenticated
  with check (user_id = (select auth.uid())
    and (obra_id is null or exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid()))));
create policy orcamentos_update on public.orcamentos for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and (obra_id is null or exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid()))));
create policy orcamentos_delete on public.orcamentos for delete to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.orcamentos from anon;


-- ---------------------------------------------------------------- 0008_laudos.sql
-- =====================================================================
-- Fase 5: laudos de avaliação (locação SMECEL e terreno urbano).
-- O formulário inteiro (campos, fotos e logo comprimidos) fica em "dados".
-- =====================================================================
create table public.laudos (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  tipo        text not null check (tipo in ('locacao','terreno')),
  titulo      text not null default 'Sem título',
  valor       numeric(16,2),
  dados       jsonb not null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index laudos_user_idx on public.laudos(user_id, updated_at desc);
create trigger laudos_updated before update on public.laudos
  for each row execute function public.tg_updated_at();

alter table public.laudos enable row level security;
create policy laudos_select on public.laudos for select to authenticated using (user_id = (select auth.uid()));
create policy laudos_insert on public.laudos for insert to authenticated with check (user_id = (select auth.uid()));
create policy laudos_update on public.laudos for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy laudos_delete on public.laudos for delete to authenticated using (user_id = (select auth.uid()));

revoke all on public.laudos from anon;


-- ---------------------------------------------------------------- 0009_documentos.sql
-- =====================================================================
-- Fase 6: a tabela de laudos passa a guardar também propostas e
-- relatórios de vistoria (documentos do mesmo tipo: formulário salvo).
-- =====================================================================
alter table public.laudos drop constraint laudos_tipo_check;
alter table public.laudos add constraint laudos_tipo_check
  check (tipo in ('locacao','terreno','proposta','relatorio'));
comment on table public.laudos is 'Documentos salvos: laudos (locação, terreno), propostas e relatórios de vistoria';


-- ---------------------------------------------------------------- 0010_processos_siged.sql
-- =====================================================================
-- Fase 7: acompanhamento de processos do SIGED.
-- O SIGED não tem integração aberta: número e movimentações são lançados
-- à mão; o sistema cuida de prazos, situação e histórico.
-- A data-limite é calculada na tela (dias corridos ou úteis, com feriados)
-- e gravada, para ordenar e filtrar no banco.
-- =====================================================================
create table public.processos (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  numero        text not null,                         -- nº do processo no SIGED
  assunto       text not null,
  interessado   text,                                  -- interessado / órgão de origem
  tipo          text,                                  -- ofício, notificação, pedido de aditivo…
  obra_id       uuid references public.obras(id) on delete set null,
  data_entrada  date not null default current_date,
  prazo_dias    integer check (prazo_dias is null or prazo_dias >= 0),
  contagem      text not null default 'corridos' check (contagem in ('corridos','uteis')),
  data_limite   date,
  status        text not null default 'recebido'
                check (status in ('recebido','em_analise','aguardando','respondido','arquivado')),
  respondido_em date,
  responsavel   text,
  link          text,
  observacoes   text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index processos_user_idx on public.processos(user_id, data_limite);
create index processos_obra_idx on public.processos(obra_id);
create trigger processos_updated before update on public.processos
  for each row execute function public.tg_updated_at();

create table public.processo_movimentos (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  processo_id  uuid not null references public.processos(id) on delete cascade,
  data         date not null default current_date,
  descricao    text not null,                          -- o que aconteceu
  destino      text,                                   -- para onde foi tramitado
  documento    text,                                   -- nº do despacho / ofício / parecer
  created_at   timestamptz not null default now()
);
create index processo_movimentos_proc_idx on public.processo_movimentos(processo_id, data);
create index processo_movimentos_user_idx on public.processo_movimentos(user_id);

alter table public.processos enable row level security;
alter table public.processo_movimentos enable row level security;

create policy processos_select on public.processos for select to authenticated using (user_id = (select auth.uid()));
create policy processos_insert on public.processos for insert to authenticated
  with check (user_id = (select auth.uid())
    and (obra_id is null or exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid()))));
create policy processos_update on public.processos for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and (obra_id is null or exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid()))));
create policy processos_delete on public.processos for delete to authenticated using (user_id = (select auth.uid()));

create policy movimentos_select on public.processo_movimentos for select to authenticated using (user_id = (select auth.uid()));
create policy movimentos_insert on public.processo_movimentos for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.processos p where p.id = processo_id and p.user_id = (select auth.uid())));
create policy movimentos_update on public.processo_movimentos for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.processos p where p.id = processo_id and p.user_id = (select auth.uid())));
create policy movimentos_delete on public.processo_movimentos for delete to authenticated using (user_id = (select auth.uid()));

revoke all on public.processos, public.processo_movimentos from anon;


-- ---------------------------------------------------------------- 0011_processos_doc_resposta.sql
-- Nº do documento de resposta do processo (ofício, parecer, despacho…)
alter table public.processos add column documento_resposta text;


-- ---------------------------------------------------------------- 0012_notificacoes_contratada.sql
-- =====================================================================
-- Notificações à contratada: estrutura de documento formal de fiscalização.
-- Constatação → evidência → fundamento (contrato/norma) → determinação →
-- prazo (contado da ciência) → acompanhamento do atendimento.
-- =====================================================================
alter table public.notificacoes
  add column categoria       text,                       -- prazo, qualidade, segurança, documentação…
  add column data_constatacao date,                      -- quando o fato foi verificado em campo
  add column constatacao     text,                       -- o que foi verificado (fato objetivo)
  add column evidencia       text,                       -- fotos, diário de obra, ensaio, medição…
  add column fundamento      text,                       -- cláusula contratual, norma, projeto
  add column determinacao    text,                       -- o que a contratada deve fazer
  add column data_ciencia    date,                       -- ciência da contratada (início do prazo)
  add column prazo_dias      integer check (prazo_dias is null or prazo_dias >= 0),
  add column contagem        text not null default 'corridos' check (contagem in ('corridos','uteis')),
  add column situacao        text not null default 'aberta'
                             check (situacao in ('rascunho','aberta','respondida','atendida','nao_atendida','cancelada')),
  add column resposta        text,                       -- resumo da resposta / providências da contratada
  add column processo_id     uuid references public.processos(id) on delete set null,
  add column destinatario    text,                       -- preposto / responsável técnico da contratada
  add column signatario      text,                       -- quem assina (fiscal)
  add column cargo           text,
  add column updated_at      timestamptz not null default now();

create index notificacoes_processo_idx on public.notificacoes(processo_id);
create trigger notificacoes_updated before update on public.notificacoes
  for each row execute function public.tg_updated_at();

-- coerência do campo antigo
update public.notificacoes set situacao = 'respondida' where respondida and situacao = 'aberta';

-- o processo vinculado também precisa ser do usuário
drop policy notificacoes_insert on public.notificacoes;
drop policy notificacoes_update on public.notificacoes;
create policy notificacoes_insert on public.notificacoes for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid()))
    and (processo_id is null or exists (select 1 from public.processos p where p.id = processo_id and p.user_id = (select auth.uid()))));
create policy notificacoes_update on public.notificacoes for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid()))
    and (processo_id is null or exists (select 1 from public.processos p where p.id = processo_id and p.user_id = (select auth.uid()))));


-- ---------------------------------------------------------------- 0013_laudos_spt.sql
-- Boletim de sondagem SPT (NBR 6484:2020) salvo como documento.
alter table public.laudos drop constraint laudos_tipo_check;
alter table public.laudos add constraint laudos_tipo_check
  check (tipo in ('locacao','terreno','proposta','relatorio','spt'));
comment on table public.laudos is 'Documentos salvos: laudos (locação, terreno), propostas, relatórios de vistoria e boletins de sondagem SPT';


-- ---------------------------------------------------------------- 0014_processos_categoria.sql
-- Categoria do processo, para filtrar a lista.
-- Valores fixos usados pela tela: Resposta a vereador, ACP/TAC, PSCIP,
-- Manutenção, Diversos. Em "Outros" a tela grava o texto digitado.
alter table public.processos add column if not exists categoria text;
create index if not exists processos_categoria_idx on public.processos(user_id, categoria);


-- ---------------------------------------------------------------- 0015_orcamento_obracerta.sql
-- =====================================================================
-- Fase 4b: app de orçamento ObraCerta dentro do sistema.
-- - orcamentos.app separa os orçamentos do ObraCerta ('obracerta') dos do
--   app anterior ('offline'), que continua em orcamento/classico.html
-- - composições próprias por usuário (orc_proprias)
-- - bases de preço importadas (ORSE, SEINFRA, SINAPI de outro mês…):
--   todos os usuários logados leem; só quem importou altera ou exclui
-- - importação em duas fases: as linhas entram numa "versão" nova, que só
--   passa a valer quando orc_base_publicar troca a versão ativa, numa única
--   transação. Se a importação cair no meio, a base antiga continua inteira.
-- =====================================================================

-- ---------- orçamentos: qual app gravou ----------
alter table public.orcamentos add column app text not null default 'offline'
  check (app in ('offline', 'obracerta'));
create index orcamentos_app_idx on public.orcamentos(user_id, app, updated_at desc);

-- ---------- COMPOSIÇÕES PRÓPRIAS ----------
create table public.orc_proprias (
  id          text primary key,
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  codigo      text not null,
  dados       jsonb not null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index orc_proprias_user_idx on public.orc_proprias(user_id, codigo);
create trigger orc_proprias_updated before update on public.orc_proprias
  for each row execute function public.tg_updated_at();

alter table public.orc_proprias enable row level security;
create policy orc_proprias_select on public.orc_proprias for select to authenticated
  using (user_id = (select auth.uid()));
create policy orc_proprias_insert on public.orc_proprias for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy orc_proprias_update on public.orc_proprias for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy orc_proprias_delete on public.orc_proprias for delete to authenticated
  using (user_id = (select auth.uid()));

-- ---------- BASES DE PREÇO IMPORTADAS ----------
create table public.orc_bases (
  id            text primary key,              -- ex.: ORSE-SE-2026-04
  user_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  fonte         text not null,                 -- ORSE, SINAPI, SEINFRA…
  uf            text,
  referencia    text,                          -- AAAA-MM
  descricao     text,
  meta          jsonb not null default '{}'::jsonb,   -- nI, nC, nA, encargos…
  versao_itens  uuid,                          -- versão publicada dos preços (null = ainda não publicada)
  versao_anal   uuid,                          -- versão publicada do analítico
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index orc_bases_user_idx on public.orc_bases(user_id);
create trigger orc_bases_updated before update on public.orc_bases
  for each row execute function public.tg_updated_at();

create table public.orc_base_itens (
  id         bigint generated always as identity primary key,
  user_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  base_id    text not null references public.orc_bases(id) on delete cascade,
  versao     uuid not null,
  tipo       text not null check (tipo in ('I', 'C')),
  codigo     text not null,
  descricao  text,
  unidade    text,
  grupo      text,
  preco_nd   numeric,
  preco_d    numeric,
  extra      jsonb
);
create index orc_base_itens_base_idx on public.orc_base_itens(base_id, versao);
create index orc_base_itens_user_idx on public.orc_base_itens(user_id);

create table public.orc_base_analitico (
  id           bigint generated always as identity primary key,
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  base_id      text not null references public.orc_bases(id) on delete cascade,
  versao       uuid not null,
  comp_codigo  text not null,
  item_tipo    text not null check (item_tipo in ('I', 'C')),
  item_codigo  text not null,
  coef         numeric not null
);
create index orc_base_analitico_base_idx on public.orc_base_analitico(base_id, versao);
create index orc_base_analitico_user_idx on public.orc_base_analitico(user_id);

alter table public.orc_bases          enable row level security;
alter table public.orc_base_itens     enable row level security;
alter table public.orc_base_analitico enable row level security;

-- leitura: qualquer usuário logado (são tabelas de referência de preço)
create policy orc_bases_select on public.orc_bases for select to authenticated using (true);
create policy orc_base_itens_select on public.orc_base_itens for select to authenticated using (true);
create policy orc_base_analitico_select on public.orc_base_analitico for select to authenticated using (true);

-- gravação: só o dono da base
create policy orc_bases_insert on public.orc_bases for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy orc_bases_update on public.orc_bases for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy orc_bases_delete on public.orc_bases for delete to authenticated
  using (user_id = (select auth.uid()));

create policy orc_base_itens_insert on public.orc_base_itens for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.orc_bases b where b.id = base_id and b.user_id = (select auth.uid())));
create policy orc_base_itens_delete on public.orc_base_itens for delete to authenticated
  using (user_id = (select auth.uid()));

create policy orc_base_analitico_insert on public.orc_base_analitico for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.orc_bases b where b.id = base_id and b.user_id = (select auth.uid())));
create policy orc_base_analitico_delete on public.orc_base_analitico for delete to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.orc_proprias, public.orc_bases, public.orc_base_itens, public.orc_base_analitico from anon;

-- ---------- publicar a versão importada (tudo ou nada) ----------
-- Troca a versão ativa e apaga as versões antigas e as importações abandonadas.
create or replace function public.orc_base_publicar(
  p_base text, p_versao_itens uuid default null, p_versao_anal uuid default null,
  p_meta jsonb default '{}'::jsonb
) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare v_itens int; v_anal int;
begin
  if p_versao_itens is null and p_versao_anal is null then
    raise exception 'Nada para publicar.';
  end if;
  update public.orc_bases
     set versao_itens = coalesce(p_versao_itens, versao_itens),
         versao_anal  = coalesce(p_versao_anal, versao_anal),
         meta = meta || coalesce(p_meta, '{}'::jsonb)
   where id = p_base and user_id = (select auth.uid());
  if not found then
    raise exception 'Base % não encontrada ou de outro usuário.', p_base;
  end if;
  if p_versao_itens is not null then
    select count(*) into v_itens from public.orc_base_itens where base_id = p_base and versao = p_versao_itens;
    if v_itens = 0 then raise exception 'A versão importada não tem nenhum item.'; end if;
    delete from public.orc_base_itens where base_id = p_base and versao <> p_versao_itens;
  end if;
  if p_versao_anal is not null then
    select count(*) into v_anal from public.orc_base_analitico where base_id = p_base and versao = p_versao_anal;
    if v_anal = 0 then raise exception 'A versão importada não tem nenhuma linha do analítico.'; end if;
    delete from public.orc_base_analitico where base_id = p_base and versao <> p_versao_anal;
  end if;
  return jsonb_build_object('itens', v_itens, 'analitico', v_anal);
end $$;

-- Descarta uma importação que falhou no meio (a versão ativa não é tocada).
create or replace function public.orc_base_descartar(p_base text, p_versao uuid)
returns void
language plpgsql security invoker set search_path = '' as $$
begin
  delete from public.orc_base_itens i using public.orc_bases b
   where i.base_id = p_base and i.versao = p_versao and b.id = i.base_id
     and i.versao is distinct from b.versao_itens;
  delete from public.orc_base_analitico a using public.orc_bases b
   where a.base_id = p_base and a.versao = p_versao and b.id = a.base_id
     and a.versao is distinct from b.versao_anal;
  -- base criada agora e nunca publicada: some junto
  delete from public.orc_bases
   where id = p_base and user_id = (select auth.uid()) and versao_itens is null and versao_anal is null;
end $$;

revoke execute on function public.orc_base_publicar(text, uuid, uuid, jsonb) from public, anon;
grant execute on function public.orc_base_publicar(text, uuid, uuid, jsonb) to authenticated;
revoke execute on function public.orc_base_descartar(text, uuid) from public, anon;
grant execute on function public.orc_base_descartar(text, uuid) to authenticated;


-- ---------------------------------------------------------------- 0016_sismob.sql
-- =====================================================================
-- Acompanhamento das propostas no SISMOB (Ministério da Saúde/FNS).
-- O SISMOB não tem integração aberta: os dados são lançados à mão.
-- O sistema controla duas coisas por proposta:
--   1) a próxima atualização obrigatória no SISMOB (última + intervalo);
--   2) pendências/alertas/diligências com prazo de resposta (como no SIGED).
-- As datas são calculadas na tela e gravadas, para ordenar e filtrar no banco.
-- =====================================================================
create table public.sismob_propostas (
  id                    uuid primary key default gen_random_uuid(),
  user_id               uuid not null default auth.uid() references auth.users(id) on delete cascade,
  numero_proposta       text not null,                    -- nº da proposta no SISMOB / FNS
  estabelecimento       text not null,                    -- nome da unidade (ex.: UBS São João Del Rei)
  componente            text,                             -- UBS, Academia da Saúde, CAPS, UPA…
  tipo_obra             text check (tipo_obra is null or tipo_obra in ('construcao','ampliacao','reforma')),
  municipio             text,
  obra_id               uuid references public.obras(id) on delete set null,
  valor_proposta        numeric(14,2),
  valor_recebido        numeric(14,2),
  etapa                 text not null default 'acao_preparatoria'
                        check (etapa in ('acao_preparatoria','ordem_inicio','em_execucao','concluida','em_funcionamento','cancelada')),
  percentual_executado  numeric(5,2) check (percentual_executado is null or (percentual_executado >= 0 and percentual_executado <= 100)),
  ultima_atualizacao    date,
  intervalo_atualizacao integer not null default 60 check (intervalo_atualizacao > 0),
  proxima_atualizacao   date,
  -- pendência / alerta / diligência em aberto
  pendencia             text,
  pendencia_entrada     date,
  prazo_dias            integer check (prazo_dias is null or prazo_dias >= 0),
  contagem              text not null default 'corridos' check (contagem in ('corridos','uteis')),
  data_limite           date,
  pendencia_status      text not null default 'sem' check (pendencia_status in ('sem','pendente','respondida')),
  respondido_em         date,
  documento_resposta    text,
  responsavel           text,
  link                  text,
  observacoes           text,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);
create index sismob_user_idx on public.sismob_propostas(user_id, proxima_atualizacao);
create index sismob_limite_idx on public.sismob_propostas(user_id, data_limite);
create index sismob_obra_idx on public.sismob_propostas(obra_id);
create trigger sismob_updated before update on public.sismob_propostas
  for each row execute function public.tg_updated_at();

create table public.sismob_movimentos (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  proposta_id  uuid not null references public.sismob_propostas(id) on delete cascade,
  data         date not null default current_date,
  descricao    text not null,                          -- o que aconteceu (atualização, alerta, parcela…)
  documento    text,                                   -- ofício, nota técnica, comprovante
  created_at   timestamptz not null default now()
);
create index sismob_mov_prop_idx on public.sismob_movimentos(proposta_id, data);
create index sismob_mov_user_idx on public.sismob_movimentos(user_id);

alter table public.sismob_propostas enable row level security;
alter table public.sismob_movimentos enable row level security;

create policy sismob_select on public.sismob_propostas for select to authenticated using (user_id = (select auth.uid()));
create policy sismob_insert on public.sismob_propostas for insert to authenticated
  with check (user_id = (select auth.uid())
    and (obra_id is null or exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid()))));
create policy sismob_update on public.sismob_propostas for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and (obra_id is null or exists (select 1 from public.obras o where o.id = obra_id and o.user_id = (select auth.uid()))));
create policy sismob_delete on public.sismob_propostas for delete to authenticated using (user_id = (select auth.uid()));

create policy sismob_mov_select on public.sismob_movimentos for select to authenticated using (user_id = (select auth.uid()));
create policy sismob_mov_insert on public.sismob_movimentos for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.sismob_propostas p where p.id = proposta_id and p.user_id = (select auth.uid())));
create policy sismob_mov_delete on public.sismob_movimentos for delete to authenticated using (user_id = (select auth.uid()));

revoke all on public.sismob_propostas, public.sismob_movimentos from anon;


-- ---------------------------------------------------------------- 0017_processo_medicao.sql
-- =====================================================================
-- Processo de medição (fase 1): responsáveis, dados do contrato e do BM
-- usados no checklist, no relatório do fiscal e no relatório do gestor.
-- Cada dado fica num só lugar; os documentos leem daqui.
-- =====================================================================

-- ---------- pessoas: fiscais, gestores… (cadastradas uma vez, usadas em várias obras)
create table public.pessoas (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  nome        text not null,
  cargo       text,                -- ex.: Fiscal Técnico do Contrato, Gestor do Contrato
  unidade     text,                -- ex.: Coordenadoria Técnica de Obras
  matricula   text,
  portaria    text,                -- ex.: Portaria nº 260/DAC/2026/SMS de 28/09/2026
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index pessoas_user_idx on public.pessoas(user_id, nome);
create trigger pessoas_updated before update on public.pessoas
  for each row execute function public.tg_updated_at();
alter table public.pessoas enable row level security;
create policy pessoas_select on public.pessoas for select to authenticated using (user_id = (select auth.uid()));
create policy pessoas_insert on public.pessoas for insert to authenticated with check (user_id = (select auth.uid()));
create policy pessoas_update on public.pessoas for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy pessoas_delete on public.pessoas for delete to authenticated using (user_id = (select auth.uid()));
revoke all on public.pessoas from anon;

-- ---------- obra / contrato
alter table public.obras
  add column codigo_credor   text,                     -- Código/Credor do checklist
  add column termo_aditivo   text,                     -- ex.: 3º Termo Aditivo
  add column empenho_numero  text,
  add column empenho_saldo   numeric(14,2),
  add column fiscal_id       uuid references public.pessoas(id) on delete set null,
  add column gestor_id       uuid references public.pessoas(id) on delete set null,
  add column fiscal_adm_id   uuid references public.pessoas(id) on delete set null;
create index obras_fiscal_idx on public.obras(fiscal_id);
create index obras_gestor_idx on public.obras(gestor_id);
create index obras_fiscal_adm_idx on public.obras(fiscal_adm_id);

-- ---------- BM: dados da nota fiscal e do processo de pagamento
alter table public.medicoes
  add column competencia          text check (competencia is null or competencia ~ '^\d{4}-\d{2}$'),   -- AAAA-MM
  add column processo_pagamento   text,                -- nº do processo do BM no SIGED
  add column nf_numero            text,
  add column nf_data              date,
  add column nf_valor             numeric(14,2),
  add column glosa                text not null default 'nao' check (glosa in ('nao','sim_ajustada','sim_nao_ajustada')),
  add column glosa_valor          numeric(14,2),
  add column imr_pct              numeric(6,2),          -- aferição do IMR (%), quando houver
  add column retencao_vinculada   text,
  add column retencao_terceirizado text,
  add column outras_retencoes     text,
  add column data_relatorio       date,                  -- data dos relatórios do fiscal e do gestor
  add column dados                jsonb not null default '{}'::jsonb;   -- textos e ajustes dos documentos (fases seguintes)


-- ---------------------------------------------------------------- 0018_bucket_documentos.sql
-- O bucket "fotos" aceitava só imagens até 5 MB; passa a aceitar os documentos da medição (PDF, Word, Excel)
-- e os arquivos de referência do SINAPI (JSON), até 20 MB.
update storage.buckets set file_size_limit = 20971520, allowed_mime_types = array[
 'image/jpeg','image/png','image/webp',
 'application/pdf',
 'application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document',
 'application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.ms-excel.sheet.macroEnabled.12',
 'text/csv','application/json','application/octet-stream'
] where id = 'fotos';


-- ---------------------------------------------------------------- 0019_laudos_despesa.sql
-- Cálculo de despesas de serviços (serviços + deslocamento/estadia/alimentação, com imposto) salvo como documento.
alter table public.laudos drop constraint laudos_tipo_check;
alter table public.laudos add constraint laudos_tipo_check
  check (tipo in ('locacao','terreno','proposta','relatorio','spt','despesa'));


-- ---------------------------------------------------------------- 0020_laudos_hidrogeo.sql
-- Estudo hidrogeológico salvo como documento (tipo já usado no banco de produção).
alter table public.laudos drop constraint laudos_tipo_check;
alter table public.laudos add constraint laudos_tipo_check
  check (tipo in ('locacao','terreno','proposta','relatorio','spt','despesa','hidrogeo'));

-- ---------------------------------------------------------------- 0021_manter_ativo.sql
-- "Sinal de vida" para o plano gratuito do Supabase não pausar o projeto.
-- O agendamento do GitHub (manter-supabase-ativo.yml) chama esta função sem login.
-- Ela só grava a data/hora da última chamada numa tabela de uma linha; não lê nem expõe dados.
create table if not exists public.batimento (
  id  smallint primary key default 1 check (id = 1),
  em  timestamptz not null default now(),
  n   bigint not null default 0
);
alter table public.batimento enable row level security;   -- sem políticas: ninguém lê direto
revoke all on public.batimento from anon, authenticated;

create or replace function public.manter_ativo()
returns timestamptz
language sql security definer set search_path = '' as $$
  insert into public.batimento (id, em, n) values (1, now(), 1)
  on conflict (id) do update set em = now(), n = public.batimento.n + 1
  returning em;
$$;
revoke execute on function public.manter_ativo() from public;
grant execute on function public.manter_ativo() to anon, authenticated;
