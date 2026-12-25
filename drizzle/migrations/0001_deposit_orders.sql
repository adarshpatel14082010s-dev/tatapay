create type public.app_role as enum ('admin','user');
create table public.user_roles (id uuid primary key default gen_random_uuid(), user_id uuid references auth.users(id) on delete cascade not null, role public.app_role not null, unique(user_id, role));
grant select on public.user_roles to authenticated;
grant all on public.user_roles to service_role;
alter table public.user_roles enable row level security;
create or replace function public.has_role(_user_id uuid, _role public.app_role) returns boolean language sql stable security definer set search_path = public as $$ select exists(select 1 from public.user_roles where user_id=_user_id and role=_role) $$;
create policy "Users read own roles" on public.user_roles for select to authenticated using (auth.uid() = user_id);

create table public.deposits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid(),
  amount numeric(12,2) not null check (amount >= 100 and amount <= 10000),
  bonus numeric(12,2) generated always as (round(amount * 0.042, 2)) stored,
  utr text not null check (char_length(utr) between 6 and 50),
  proof_path text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);
grant select, insert on public.deposits to authenticated;
grant all on public.deposits to service_role;
alter table public.deposits enable row level security;
create policy "Users read own deposits" on public.deposits for select to authenticated using (auth.uid() = user_id or public.has_role(auth.uid(),'admin'));
create policy "Users create own pending deposits" on public.deposits for insert to authenticated with check (auth.uid() = user_id and status = 'pending' and reviewed_at is null);

create or replace function public.review_deposit(_id uuid, _approve boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(auth.uid(),'admin') then raise exception 'Forbidden'; end if;
  update public.deposits set status = case when _approve then 'approved' else 'rejected' end, reviewed_at = now() where id = _id and status = 'pending';
end $$;
revoke execute on function public.review_deposit(uuid, boolean) from anon, public;
grant execute on function public.review_deposit(uuid, boolean) to authenticated;

create policy "Users upload own proofs" on storage.objects for insert to authenticated with check (bucket_id='deposit-proofs' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "Users read own proofs" on storage.objects for select to authenticated using (bucket_id='deposit-proofs' and ((storage.foldername(name))[1] = auth.uid()::text or public.has_role(auth.uid(),'admin')));