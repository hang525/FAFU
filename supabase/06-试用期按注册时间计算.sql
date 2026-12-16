-- 客记 · 试用期按注册时间计算（Supabase）
-- 适用于已经运行过 01/02/03/04/05 的项目：再运行本文件即可更新试用逻辑。
-- 规则：新用户免费体验 30 天，严格从账号注册时间（auth.users.created_at）起算；
--       注册满 30 天后体验到期，需开通月卡/年卡/终身卡才能继续使用专业版功能。
--       即使用户删除/重新登录，也不会重置免费期。

-- 1. 新用户注册触发器：按注册时间起算 30 天
create or replace function public.handle_new_user_membership()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.memberships (user_id, plan, status, expires_at, provider, updated_at)
  values (new.id, 'monthly', 'active', coalesce(new.created_at, now()) + interval '30 days', 'trial', now())
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_membership on auth.users;
create trigger on_auth_user_created_membership
  after insert on auth.users
  for each row execute function public.handle_new_user_membership();

-- 2. 客户端兜底补发体验：同样按注册时间起算，不按首次登录时间
create or replace function public.ensure_trial_membership()
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_created timestamptz;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'message', '请先登录');
  end if;
  select created_at into v_created from auth.users where id = v_uid;
  if v_created is null then
    v_created := now();
  end if;
  insert into public.memberships (user_id, plan, status, expires_at, provider, updated_at)
  values (v_uid, 'monthly', 'active', v_created + interval '30 days', 'trial', now())
  on conflict (user_id) do nothing;
  return jsonb_build_object('ok', true, 'trial_ends_at', v_created + interval '30 days');
end;
$$;

revoke all on function public.ensure_trial_membership() from public, anon;
grant execute on function public.ensure_trial_membership() to authenticated;
