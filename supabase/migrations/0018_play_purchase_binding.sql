-- Durable token ownership independent of the currently selected subscription.
-- Never expose receipts through the registry to client roles.
create table public.play_purchase_claims (
  token_hash text primary key check(length(token_hash)=64),
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id text not null,
  verified_at timestamptz not null default now()
);
alter table public.play_purchase_claims enable row level security;
revoke all on public.play_purchase_claims from public,anon,authenticated;
grant all on public.play_purchase_claims to service_role;
alter table public.subscriptions add column if not exists play_verified_at timestamptz;

-- Abort rather than silently reassign any pre-existing duplicate receipt.
do $$ begin
  if exists(select 1 from public.subscriptions where platform='play' and purchase_token is not null group by purchase_token having count(*)>1) then
    raise exception 'Duplicate Play receipts require trusted ownership review before migration';
  end if;
end $$;
insert into public.play_purchase_claims(token_hash,user_id,product_id)
select encode(sha256(convert_to(purchase_token,'UTF8')),'hex'),user_id,plan_id
from public.subscriptions where platform='play' and purchase_token is not null and purchase_token<>'';

create or replace function public.apply_verified_play(p_user uuid,p_token text,p_product text,p_active boolean,p_expiry timestamptz,p_checked timestamptz)
returns void language plpgsql security definer set search_path=public,extensions as $$
declare h text:=encode(sha256(convert_to(p_token,'UTF8')),'hex'); owner uuid;
begin
  if p_product not in ('ai_teacher_premium_monthly','ai_teacher_premium_yearly') or p_expiry is null or length(p_token)<1 then raise exception 'Invalid verified purchase'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user::text,1));
  insert into public.play_purchase_claims(token_hash,user_id,product_id,verified_at) values(h,p_user,p_product,p_checked) on conflict do nothing;
  select user_id into owner from public.play_purchase_claims where token_hash=h for update;
  if owner<>p_user then raise exception 'Purchase belongs to another account' using errcode='42501'; end if;
  -- An older response must not overwrite a newer renewal/revocation check.
  if exists(select 1 from public.subscriptions where user_id=p_user and play_verified_at>p_checked) then raise exception 'Stale verification'; end if;
  update public.play_purchase_claims set product_id=p_product,verified_at=p_checked where token_hash=h;
  insert into public.subscriptions(user_id,plan_id,platform,purchase_token,is_active,expires_at,updated_at,play_verified_at)
  values(p_user,p_product,'play',p_token,p_active,p_expiry,now(),p_checked)
  on conflict(user_id) do update set plan_id=excluded.plan_id,platform='play',purchase_token=excluded.purchase_token,is_active=excluded.is_active,expires_at=excluded.expires_at,updated_at=now(),play_verified_at=excluded.play_verified_at;
end;$$;
revoke all on function public.apply_verified_play(uuid,text,text,boolean,timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function public.apply_verified_play(uuid,text,text,boolean,timestamptz,timestamptz) to service_role;

-- Play access is a short verified lease, not a permanent local purchase flag.
-- Non-Play trusted admin/manual grants keep their existing expiry semantics.
create or replace function public.is_premium(p_user uuid)
returns boolean language sql stable security definer set search_path=public as $$
select exists(select 1 from public.subscriptions s where s.user_id=p_user and s.is_active
 and (s.expires_at is null or s.expires_at>now())
 and (s.platform<>'play' or (s.expires_at is not null and s.play_verified_at>now()-interval '15 minutes')));
$$;
