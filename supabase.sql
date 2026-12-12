-- À coller dans Supabase > SQL Editor > Run.
-- Peut être ré-exécuté sans risque (mise à jour d'une ancienne installation).
create table if not exists public.bms_kv (
  shop text not null,
  k text not null,
  v jsonb not null,
  updated_at timestamptz default now(),
  primary key (shop, k)
);
alter table public.bms_kv enable row level security;  -- aucun accès direct à la table

drop function if exists public.bms_put(text, text, jsonb);

create or replace function public.bms_get(p_shop text, p_keys text[] default null)
returns table (rk text, rv jsonb)
language sql security definer set search_path = public as $$
  select t.k, t.v from bms_kv t
  where t.shop = p_shop and length(p_shop) >= 12 and t.k <> 'mgr'
    and (p_keys is null or t.k = any(p_keys));
$$;

create or replace function public.bms_put(p_shop text, p_k text, p_v jsonb, p_mgr text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare h text;
begin
  if length(p_shop) < 12 then raise exception 'code boutique trop court'; end if;
  if p_k = 'mgr' then raise exception 'interdit'; end if;
  if p_k = 'staff' then
    select v->>'h' into h from bms_kv where shop = p_shop and k = 'mgr';
    if h is not null and h <> md5(p_shop || coalesce(p_mgr, '')) then
      raise exception 'code gerant requis';
    end if;
  end if;
  insert into bms_kv (shop, k, v, updated_at) values (p_shop, p_k, p_v, now())
  on conflict (shop, k) do update set v = excluded.v, updated_at = now();
end $$;

create or replace function public.bms_check(p_shop text, p_mgr text)
returns text
language plpgsql security definer set search_path = public as $$
declare h text;
begin
  if length(p_shop) < 12 then return 'bad'; end if;
  select v->>'h' into h from bms_kv where shop = p_shop and k = 'mgr';
  if h is null then return 'none'; end if;
  if h = md5(p_shop || coalesce(p_mgr, '')) then return 'ok'; end if;
  return 'bad';
end $$;

create or replace function public.bms_mgr(p_shop text, p_old text, p_new text)
returns void
language plpgsql security definer set search_path = public as $$
declare h text;
begin
  if length(p_shop) < 12 then raise exception 'code boutique trop court'; end if;
  select v->>'h' into h from bms_kv where shop = p_shop and k = 'mgr';
  if h is not null and h <> md5(p_shop || coalesce(p_old, '')) then
    raise exception 'code gerant incorrect';
  end if;
  if coalesce(p_new, '') = '' then
    delete from bms_kv where shop = p_shop and k = 'mgr';
  else
    if length(p_new) < 4 then raise exception 'code trop court'; end if;
    insert into bms_kv (shop, k, v) values (p_shop, 'mgr', jsonb_build_object('h', md5(p_shop || p_new)))
    on conflict (shop, k) do update set v = excluded.v, updated_at = now();
  end if;
end $$;

revoke all on function public.bms_get(text, text[]) from public;
revoke all on function public.bms_put(text, text, jsonb, text) from public;
revoke all on function public.bms_check(text, text) from public;
revoke all on function public.bms_mgr(text, text, text) from public;
grant execute on function public.bms_get(text, text[]) to anon;
grant execute on function public.bms_put(text, text, jsonb, text) to anon;
grant execute on function public.bms_check(text, text) to anon;
grant execute on function public.bms_mgr(text, text, text) to anon;
