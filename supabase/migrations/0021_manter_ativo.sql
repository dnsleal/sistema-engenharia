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
