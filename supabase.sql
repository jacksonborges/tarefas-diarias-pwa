-- ============================================================
-- Tarefas Diárias PRO (PWA) — banco no Supabase
-- Rode este arquivo inteiro UMA vez em: Supabase > SQL Editor > New query > Run
-- Ele cria as tabelas novas deste app. Não apaga nada de outros projetos.
-- Pode rodar de novo sem duplicar (idempotente).
-- ============================================================

create extension if not exists pgcrypto;

-- Configuração da família (PIN dos pais, guardado só como hash)
create table if not exists public.tarefas_config (
  pai_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  pin_pai_hash text,
  pin_pai_salt text,
  criado_em timestamptz not null default now()
);

-- Crianças da família
create table if not exists public.tarefas_criancas (
  id uuid primary key default gen_random_uuid(),
  pai_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  nome text not null check (length(trim(nome)) > 0),
  avatar text not null default '⭐',
  meta_pontos integer not null default 500 check (meta_pontos > 0),
  mesada numeric(10,2) not null default 0 check (mesada >= 0),
  pin_hash text,
  pin_salt text,
  ativa boolean not null default true,
  criado_em timestamptz not null default now()
);

-- Meta/mesada de cada mês (para o histórico não mudar quando a meta mudar)
create table if not exists public.tarefas_metas_mensais (
  id uuid primary key default gen_random_uuid(),
  pai_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  crianca_id uuid not null references public.tarefas_criancas(id) on delete cascade,
  ano_mes date not null,
  meta_pontos integer not null check (meta_pontos > 0),
  mesada numeric(10,2) not null default 0 check (mesada >= 0),
  unique (crianca_id, ano_mes)
);

-- Tarefa-modelo recorrente (a rotina). Não guarda "concluída": isso é por dia.
create table if not exists public.tarefas_modelo (
  id uuid primary key default gen_random_uuid(),
  pai_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  crianca_id uuid not null references public.tarefas_criancas(id) on delete cascade,
  titulo text not null check (length(trim(titulo)) > 0),
  icone text not null default '⭐',
  pontos integer not null default 10 check (pontos > 0),
  periodo text not null default 'manha' check (periodo in ('manha','tarde','noite')),
  dias_semana integer[] not null default '{0,1,2,3,4,5,6}',
  precisa_confirmacao boolean not null default true,
  ativa boolean not null default true,
  ordem integer not null default 0,
  criado_em timestamptz not null default now(),
  check (dias_semana <@ array[0,1,2,3,4,5,6])
);

-- Conclusão de um dia específico.
-- status: aguardando (criança marcou) | confirmada (pai validou, conta pontos)
--         devolvida (pai viu que não fez) | cancelada (pai cancelou depois)
create table if not exists public.tarefas_conclusoes (
  id uuid primary key default gen_random_uuid(),
  pai_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  tarefa_id uuid not null references public.tarefas_modelo(id) on delete cascade,
  crianca_id uuid not null references public.tarefas_criancas(id) on delete cascade,
  data date not null,
  status text not null check (status in ('aguardando','confirmada','devolvida','cancelada')),
  pontos integer not null check (pontos > 0),
  marcada_em timestamptz not null default now(),
  decidida_em timestamptz
);

-- Só pode existir UMA marcação viva (aguardando/confirmada) por tarefa por dia.
-- Devolvida/cancelada ficam no histórico e a criança pode marcar de novo.
create unique index if not exists tarefas_conclusoes_viva_unica
  on public.tarefas_conclusoes (tarefa_id, data)
  where status in ('aguardando','confirmada');

create index if not exists tarefas_criancas_pai_idx on public.tarefas_criancas (pai_id);
create index if not exists tarefas_modelo_crianca_idx on public.tarefas_modelo (crianca_id, ativa);
create index if not exists tarefas_conclusoes_crianca_data_idx on public.tarefas_conclusoes (crianca_id, data);
create index if not exists tarefas_conclusoes_pai_status_idx on public.tarefas_conclusoes (pai_id, status, data);

-- Segurança: cada família só enxerga e mexe nos próprios dados.
alter table public.tarefas_config enable row level security;
alter table public.tarefas_criancas enable row level security;
alter table public.tarefas_metas_mensais enable row level security;
alter table public.tarefas_modelo enable row level security;
alter table public.tarefas_conclusoes enable row level security;

drop policy if exists "familia_config" on public.tarefas_config;
create policy "familia_config" on public.tarefas_config
  for all using (pai_id = auth.uid()) with check (pai_id = auth.uid());

drop policy if exists "familia_criancas" on public.tarefas_criancas;
create policy "familia_criancas" on public.tarefas_criancas
  for all using (pai_id = auth.uid()) with check (pai_id = auth.uid());

drop policy if exists "familia_metas" on public.tarefas_metas_mensais;
create policy "familia_metas" on public.tarefas_metas_mensais
  for all using (pai_id = auth.uid()) with check (pai_id = auth.uid());

drop policy if exists "familia_modelo" on public.tarefas_modelo;
create policy "familia_modelo" on public.tarefas_modelo
  for all using (pai_id = auth.uid()) with check (pai_id = auth.uid());

drop policy if exists "familia_conclusoes" on public.tarefas_conclusoes;
create policy "familia_conclusoes" on public.tarefas_conclusoes
  for all using (pai_id = auth.uid()) with check (pai_id = auth.uid());

-- Tempo real: o painel dos pais vê a marcação da criança sem recarregar.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin
      alter publication supabase_realtime add table public.tarefas_conclusoes;
    exception when duplicate_object then null;
    end;
    begin
      alter publication supabase_realtime add table public.tarefas_modelo;
    exception when duplicate_object then null;
    end;
    begin
      alter publication supabase_realtime add table public.tarefas_criancas;
    exception when duplicate_object then null;
    end;
  end if;
end $$;

-- Conferência rápida (deve listar as 5 tabelas)
select table_name
from information_schema.tables
where table_schema = 'public' and table_name like 'tarefas_%'
order by table_name;
