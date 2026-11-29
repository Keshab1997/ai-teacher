-- Server-owned reservations, independent of client-reported ai_usage analytics.
create table public.teacher_ai_requests (
  request_id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  study_id uuid not null,
  action text not null check (action in ('inspect','scan','doubt')),
  meter text not null check (meter in ('scan','doubt')),
  units integer not null check (units in (0,1)),
  day date not null default (now() at time zone 'Asia/Kolkata')::date,
  input_hash text not null,
  status text not null default 'reserved' check (status in ('reserved','succeeded','failed')),
  response jsonb,
  created_at timestamptz not null default now(),
  unique(user_id,study_id,action)
);
create index teacher_ai_requests_meter_idx on public.teacher_ai_requests(user_id,day,meter);
alter table public.teacher_ai_requests enable row level security;
revoke all on public.teacher_ai_requests from public,anon,authenticated;
grant select,insert,update,delete on public.teacher_ai_requests to service_role;

create or replace function public.teacher_gate_status()
returns jsonb language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); c public.app_config%rowtype; a boolean; p boolean; s integer; d integer;
begin
  if u is null then raise exception 'Authentication required' using errcode='42501'; end if;
  select * into c from public.app_config where id=1;
  a := public.is_admin(u); p := public.is_premium(u);
  select coalesce(sum(units) filter(where meter='scan'),0),coalesce(sum(units) filter(where meter='doubt'),0)
    into s,d from public.teacher_ai_requests where user_id=u and day=(now() at time zone 'Asia/Kolkata')::date;
  return jsonb_build_object('admin',a,'premium',p,'ai_enabled',coalesce(c.ai_enabled,false) and not coalesce(c.maintenance_mode,false),
    'scans_used',s,'doubts_used',d,'scan_limit',case when a or p then -1 else coalesce(c.free_scans_per_day,3) end,
    'doubt_limit',case when a or p then -1 else coalesce(c.free_doubts_per_day,2) end);
end;
$$;
revoke all on function public.teacher_gate_status() from public,anon;
grant execute on function public.teacher_gate_status() to authenticated,service_role;

-- Called only by the trusted Edge Function after validating the caller JWT.
create or replace function public.reserve_teacher_ai(p_user uuid,p_request uuid,p_study uuid,p_action text,p_hash text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare c public.app_config%rowtype; r public.teacher_ai_requests%rowtype; m text; charge integer:=1; lim integer; used integer; unlim boolean;
begin
  if p_action not in ('inspect','scan','doubt') or length(p_hash)<>64 then raise exception 'Invalid request'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user::text,0));
  select * into c from public.app_config where id=1;
  -- Even admins obey operational shutdown. Missing config fails closed.
  if c.id is null or not c.ai_enabled or c.maintenance_mode then return jsonb_build_object('error','ai_paused'); end if;
  select * into r from public.teacher_ai_requests where request_id=p_request or (user_id=p_user and study_id=p_study and action=p_action) limit 1;
  if found then
    if r.user_id<>p_user or r.study_id<>p_study or r.action<>p_action or r.input_hash<>p_hash then return jsonb_build_object('error','request_conflict'); end if;
    if r.status='succeeded' and r.created_at > now()-interval '1 day' and r.response is not null then return jsonb_build_object('cached',r.response); end if;
    return jsonb_build_object('error',case when r.status='reserved' then 'request_in_progress' else 'request_finished' end);
  end if;
  m := case when p_action='doubt' then 'doubt' else 'scan' end;
  -- One paid scan allows at most one inspection plus one first explanation.
  -- A manual subject choice can skip inspection and pays for its explanation.
  if p_action='scan' and exists(select 1 from public.teacher_ai_requests where user_id=p_user and study_id=p_study and action='inspect' and created_at>now()-interval '30 minutes') then charge:=0; end if;
  if p_action='inspect' and exists(select 1 from public.teacher_ai_requests where user_id=p_user and study_id=p_study and action='scan') then return jsonb_build_object('error','request_conflict'); end if;
  unlim := public.is_admin(p_user) or public.is_premium(p_user);
  lim := case when m='scan' then c.free_scans_per_day else c.free_doubts_per_day end;
  select coalesce(sum(units),0) into used from public.teacher_ai_requests where user_id=p_user and day=(now() at time zone 'Asia/Kolkata')::date and meter=m;
  if not unlim and lim>=0 and used+charge>lim then return jsonb_build_object('error','premium_required'); end if;
  insert into public.teacher_ai_requests(request_id,user_id,study_id,action,meter,units,input_hash) values(p_request,p_user,p_study,p_action,m,charge,p_hash);
  -- Cached text is short-lived; usage rows remain for accurate daily accounting.
  update public.teacher_ai_requests set response=null where user_id=p_user and created_at<now()-interval '1 day' and response is not null;
  return jsonb_build_object('reserved',true,'unlimited',unlim or lim<0);
end;
$$;
revoke all on function public.reserve_teacher_ai(uuid,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.reserve_teacher_ai(uuid,uuid,uuid,text,text) to service_role;
