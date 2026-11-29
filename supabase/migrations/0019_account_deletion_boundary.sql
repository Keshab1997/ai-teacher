-- Self-service deletion only. No caller-supplied target, and no anonymous
-- database-role execution. Authenticated guest JWTs still own their own data.
create or replace function public.delete_own_account()
returns void language plpgsql security definer set search_path = '' as $$
declare caller uuid := auth.uid();
begin
  if caller is null then
    raise exception 'Authentication required' using errcode='42501';
  end if;
  -- Auth/session/identity rows and app account-owned tables cascade. Promo
  -- issuance/redemption actor FKs intentionally become NULL (non-owner records).
  delete from auth.users where id=caller;
end;
$$;
revoke all on function public.delete_own_account() from public,anon,authenticated,service_role;
grant execute on function public.delete_own_account() to authenticated;
