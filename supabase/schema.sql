-- Banco de dados do site Torneios de Tênis de Mesa.
-- Rode este arquivo inteiro uma vez em Supabase > SQL Editor > New query > Run.

create table if not exists public.docs (
  path text primary key,
  col text not null,
  id text not null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
create index if not exists docs_col_idx on public.docs (col);
-- A quais torneios cada documento pertence (preenchido automaticamente), para carregar só o torneio aberto.
alter table public.docs add column if not exists tids text[] not null default '{}';
create index if not exists docs_tids_idx on public.docs using gin (tids);

create or replace function public.docs_tids(c text, i text, d jsonb) returns text[]
language sql immutable as $$
  select case
    when c = 'torneios' then array[i]
    when c = 'chaves' then array[split_part(i, '.', 1)]
    when c = 'inscricoes' then coalesce((select array_agg(k) from jsonb_each(coalesce(d->'torneios', '{}'::jsonb)) as e(k, v) where jsonb_typeof(v) = 'object'), '{}')
    else '{}'::text[] end
$$;

-- Donos do site (acesso total). Depois do seu primeiro login, rode:
--   insert into public.site_admins select id from auth.users where email = 'SEU_EMAIL';
create table if not exists public.site_admins (user_id uuid primary key references auth.users(id) on delete cascade);

-- ---------- funções auxiliares ----------
create or replace function public.is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from site_admins where user_id = auth.uid())
$$;

create or replace function public.tdono(tid text) returns text
language sql stable security definer set search_path = public as $$
  select data->>'dono' from docs where path = 'torneios/' || tid
$$;

create or replace function public.can_manage(tid text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(is_owner() or (auth.uid() is not null and tdono(tid) = auth.uid()::text), false)
$$;

-- Pode criar torneio? Dono do site sempre; organizador precisa de conta e de crédito
-- (1 torneio grátis + créditos comprados) ou de assinatura ativa.
create or replace function public.can_create(via_assinatura boolean) returns boolean
language sql stable security definer set search_path = public as $$
  select is_owner() or (
    exists (select 1 from docs where path = 'contas/' || auth.uid()::text) and (
      (via_assinatura and coalesce((select data->>'assinaturaAte' from docs where path = 'creditos/' || auth.uid()::text), '')
         >= to_char(now() at time zone 'America/Sao_Paulo', 'YYYY-MM-DD'))
      or (not via_assinatura and
         (select count(*) from docs where col = 'torneios' and data->>'dono' = auth.uid()::text
            and coalesce((data->>'viaAssinatura')::boolean, false) = false)
         < coalesce((select (data->>'avulsos')::int from docs where path = 'creditos/' || auth.uid()::text), 0) + 1)
    )
  )
$$;

create or replace function public.jsonb_deep_merge(a jsonb, b jsonb) returns jsonb
language sql immutable as $$
  select case
    when jsonb_typeof(a) = 'object' and jsonb_typeof(b) = 'object' then coalesce((
      select jsonb_object_agg(k,
        case when a ? k and b ? k then public.jsonb_deep_merge(a->k, b->k)
             when b ? k then b->k else a->k end)
      from (select jsonb_object_keys(a) k union select jsonb_object_keys(b)) s), '{}'::jsonb)
    else b end
$$;

-- Atualiza só os campos enviados (as regras de segurança continuam valendo).
create or replace function public.doc_merge(p_path text, p_patch jsonb) returns jsonb
language plpgsql security invoker set search_path = public as $$
declare r jsonb;
begin
  update docs set data = jsonb_deep_merge(data, p_patch) where path = p_path returning data into r;
  if not found then
    -- Documento ainda não existe: cria (as regras do gatilho valem igual).
    insert into docs (path, data) values (p_path, p_patch) returning data into r;
  end if;
  return r;
end $$;

-- ---------- regras de escrita ----------
create or replace function public.docs_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  u text := auth.uid()::text;
  r docs%rowtype;
  k text;
begin
  if TG_OP <> 'DELETE' then
    if array_length(string_to_array(NEW.path, '/'), 1) <> 2 then raise exception 'caminho inválido' using errcode = 'P0001'; end if;
    NEW.col := split_part(NEW.path, '/', 1);
    NEW.id := split_part(NEW.path, '/', 2);
    NEW.updated_at := now();
    NEW.tids := docs_tids(NEW.col, NEW.id, NEW.data);
    r := NEW;
  else
    r := OLD;
  end if;

  -- Comandos rodados direto no SQL Editor (fora do site) passam sem checagem.
  if u is null and session_user not in ('authenticator', 'anon', 'authenticated') then return coalesce(NEW, OLD); end if;
  if u is null then raise exception 'entre na sua conta' using errcode = 'P0001'; end if;
  if is_owner() then return coalesce(NEW, OLD); end if;
  -- Jogador sem conta (acesso anônimo): só pode mexer na própria inscrição.
  if coalesce((auth.jwt()->>'is_anonymous')::boolean, false) and (r.col <> 'inscricoes' or r.id <> u) then
    raise exception 'sem permissão' using errcode = 'P0001'; end if;

  if r.col = 'torneios' then
    if TG_OP = 'INSERT' then
      if NEW.data->>'dono' is distinct from u or not can_create(coalesce((NEW.data->>'viaAssinatura')::boolean, false)) then
        raise exception 'sem créditos para criar torneio' using errcode = 'P0001'; end if;
    elsif TG_OP = 'UPDATE' then
      if OLD.data->>'dono' is distinct from u or NEW.data->>'dono' is distinct from u
         or (NEW.data->'viaAssinatura') is distinct from (OLD.data->'viaAssinatura') then
        raise exception 'sem permissão' using errcode = 'P0001'; end if;
    else raise exception 'sem permissão' using errcode = 'P0001';
    end if;

  elsif r.col = 'chaves' then
    if not can_manage(split_part(r.id, '.', 1)) then raise exception 'sem permissão' using errcode = 'P0001'; end if;
    if TG_OP = 'UPDATE' and split_part(NEW.id, '.', 1) <> split_part(OLD.id, '.', 1) then raise exception 'sem permissão' using errcode = 'P0001'; end if;

  elsif r.col = 'inscricoes' then
    if r.id <> u then
      if TG_OP = 'DELETE' then raise exception 'sem permissão' using errcode = 'P0001'; end if;
      for k in
        select x from jsonb_object_keys(coalesce(NEW.data->'torneios', '{}'::jsonb)) x
        union select x from jsonb_object_keys(case when TG_OP = 'UPDATE' then coalesce(OLD.data->'torneios', '{}'::jsonb) else '{}'::jsonb end) x
      loop
        if (case when TG_OP = 'UPDATE' then OLD.data->'torneios'->k else null end) is distinct from (NEW.data->'torneios'->k)
           and not can_manage(k) then
          raise exception 'sem permissão' using errcode = 'P0001'; end if;
      end loop;
    else
      -- A própria inscrição: com as inscrições encerradas, o jogador só pode cancelar (o organizador continua podendo inscrever).
      for k in select x from jsonb_object_keys(coalesce(NEW.data->'torneios', '{}'::jsonb)) x loop
        if jsonb_typeof(NEW.data->'torneios'->k) = 'object'
           and (case when TG_OP = 'UPDATE' then OLD.data->'torneios'->k else null end) is distinct from (NEW.data->'torneios'->k)
           and not can_manage(k)
           and coalesce((select (data->>'abertas')::boolean from docs where path = 'torneios/' || k), true) = false then
          raise exception 'inscrições encerradas' using errcode = 'P0001'; end if;
      end loop;
    end if;

  elsif r.col = 'niveis' then
    if not exists (select 1 from docs where path = 'contas/' || u) then raise exception 'sem permissão' using errcode = 'P0001'; end if;

  elsif r.col = 'contas' then
    if r.id <> u then raise exception 'sem permissão' using errcode = 'P0001'; end if;

  else
    raise exception 'sem permissão' using errcode = 'P0001';
  end if;

  return coalesce(NEW, OLD);
end $$;

drop trigger if exists docs_guard on public.docs;
create trigger docs_guard before insert or update or delete on public.docs
  for each row execute function public.docs_guard();

-- ---------- tempo real ----------
-- Cada mudança vai só para quem está olhando aquele torneio (canal "t:<id>").
-- Torneios, níveis e planos vão para o canal "geral". Contas e créditos não são transmitidos.
create or replace function public.docs_broadcast() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  r docs%rowtype := coalesce(NEW, OLD);
  msg jsonb;
  t text;
begin
  if r.col in ('contas', 'creditos') then return null; end if;
  msg := jsonb_build_object('path', r.path, 'data', case when TG_OP = 'DELETE' then null else NEW.data end);
  begin
    if r.col in ('torneios', 'niveis', 'site') then
      perform realtime.send(msg, 'doc', 'geral', false);
    end if;
    if r.col in ('inscricoes', 'chaves') then
      for t in select distinct x from unnest(coalesce(NEW.tids, '{}') || coalesce(OLD.tids, '{}')) x loop
        perform realtime.send(msg, 'doc', 't:' || t, false);
      end loop;
    end if;
  exception when others then null; -- tempo real nunca pode impedir de salvar
  end;
  return null;
end $$;

drop trigger if exists docs_broadcast on public.docs;
create trigger docs_broadcast after insert or update or delete on public.docs
  for each row execute function public.docs_broadcast();

-- Quantos inscritos cada torneio tem, sem baixar as inscrições.
create or replace function public.contagens() returns table (tid text, n bigint)
language sql stable security invoker set search_path = public as $$
  select t, count(*) from docs, unnest(tids) t where col = 'inscricoes' group by t
$$;

-- ---------- regras de leitura ----------
alter table public.docs enable row level security;
alter table public.site_admins enable row level security;

drop policy if exists docs_read on public.docs;
create policy docs_read on public.docs for select using (
  col not in ('contas', 'creditos') or id = auth.uid()::text or public.is_owner()
);
-- Escrita: liberada para quem entrou; o gatilho docs_guard decide o que cada um pode mudar.
drop policy if exists docs_write on public.docs;
drop policy if exists docs_ins on public.docs;
drop policy if exists docs_upd on public.docs;
drop policy if exists docs_del on public.docs;
create policy docs_ins on public.docs for insert to authenticated with check (true);
create policy docs_upd on public.docs for update to authenticated using (true) with check (true);
create policy docs_del on public.docs for delete to authenticated using (true);

drop policy if exists admins_self on public.site_admins;
create policy admins_self on public.site_admins for select using (user_id = auth.uid());

grant select on public.docs to anon, authenticated;
grant insert, update, delete on public.docs to authenticated;
grant select on public.site_admins to authenticated;
grant execute on function public.doc_merge(text, jsonb) to authenticated;
grant execute on function public.contagens() to anon, authenticated;

-- O tempo real agora usa os canais acima; a tabela não precisa mais estar na publicação geral.
do $$ begin
  alter publication supabase_realtime drop table public.docs;
exception when others then null; end $$;

-- Preenche os torneios de cada documento que já existe.
update public.docs set tids = public.docs_tids(col, id, data);
