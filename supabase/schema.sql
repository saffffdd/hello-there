-- NexusOps · execute no SQL Editor do Supabase.
create extension if not exists pgcrypto;

create table if not exists public.workspaces (
 id uuid primary key default gen_random_uuid(),
 name text not null default 'Meu Workspace',
 created_at timestamptz not null default now()
);
create table if not exists public.workspace_members (
 workspace_id uuid not null references public.workspaces(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 role text not null default 'member' check (role in ('owner','member')),
 created_at timestamptz not null default now(),
 primary key(workspace_id,user_id)
);
create table if not exists public.workspace_invites (
 id uuid primary key default gen_random_uuid(),
 workspace_id uuid not null references public.workspaces(id) on delete cascade,
 email text not null,
 token text not null unique default encode(gen_random_bytes(24),'hex'),
 created_by uuid not null references auth.users(id),
 expires_at timestamptz not null default now()+interval '7 days',
 accepted_at timestamptz,
 created_at timestamptz not null default now()
);
create table if not exists public.funnel_cards (
 id uuid primary key default gen_random_uuid(),
 workspace_id uuid not null references public.workspaces(id) on delete cascade,
 title text not null,
 stage integer not null default 0 check(stage between 0 and 4),
 status text not null default 'yellow' check(status in ('green','yellow','red')),
 owner_id uuid references auth.users(id),
 drive_url text not null default '',
 bot_url text not null default '',
 notes text not null default '',
 checklist jsonb not null default '[]'::jsonb,
 position integer not null default 0,
 updated_at timestamptz not null default now(),
 created_at timestamptz not null default now()
);
create table if not exists public.scripts (
 id uuid primary key default gen_random_uuid(),
 workspace_id uuid not null references public.workspaces(id) on delete cascade,
 title text not null,
 category text not null default 'Outros',
 body text not null default '',
 updated_at timestamptz not null default now(),
 created_at timestamptz not null default now()
);
create table if not exists public.workspace_notes (
 workspace_id uuid primary key references public.workspaces(id) on delete cascade,
 body text not null default '',
 tasks jsonb not null default '[]'::jsonb,
 updated_at timestamptz not null default now()
);

create or replace function public.is_workspace_member(wid uuid)
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.workspace_members m where m.workspace_id=wid and m.user_id=auth.uid()) $$;

alter table public.workspaces enable row level security;
alter table public.workspace_members enable row level security;
alter table public.workspace_invites enable row level security;
alter table public.funnel_cards enable row level security;
alter table public.scripts enable row level security;
alter table public.workspace_notes enable row level security;

create policy "members can view workspaces" on public.workspaces for select using (public.is_workspace_member(id));
create policy "authenticated can create workspace" on public.workspaces for insert with check (auth.uid() is not null);
create policy "members can view members" on public.workspace_members for select using (public.is_workspace_member(workspace_id));
create policy "owners can add members" on public.workspace_members for insert with check (
 user_id=auth.uid() or exists(select 1 from public.workspace_members m where m.workspace_id=workspace_id and m.user_id=auth.uid() and m.role='owner')
);
create policy "members can manage cards" on public.funnel_cards for all using(public.is_workspace_member(workspace_id)) with check(public.is_workspace_member(workspace_id));
create policy "members can manage scripts" on public.scripts for all using(public.is_workspace_member(workspace_id)) with check(public.is_workspace_member(workspace_id));
create policy "members can manage notes" on public.workspace_notes for all using(public.is_workspace_member(workspace_id)) with check(public.is_workspace_member(workspace_id));
create policy "members can manage invites" on public.workspace_invites for all using(public.is_workspace_member(workspace_id)) with check(public.is_workspace_member(workspace_id));

create or replace function public.create_default_nexus_workspace()
returns trigger language plpgsql security definer set search_path=public
as $$
declare wid uuid;
begin
 insert into public.workspaces(name) values ('Meu Workspace') returning id into wid;
 insert into public.workspace_members(workspace_id,user_id,role) values(wid,new.id,'owner');
 insert into public.workspace_notes(workspace_id) values(wid);
 return new;
end $$;
drop trigger if exists on_auth_user_created_nexus on auth.users;
create trigger on_auth_user_created_nexus after insert on auth.users
for each row execute procedure public.create_default_nexus_workspace();

do $$ begin
 alter publication supabase_realtime add table public.funnel_cards;
exception when duplicate_object then null; when others then null; end $$;
do $$ begin
 alter publication supabase_realtime add table public.scripts;
exception when duplicate_object then null; when others then null; end $$;
do $$ begin
 alter publication supabase_realtime add table public.workspace_notes;
exception when duplicate_object then null; when others then null; end $$;
