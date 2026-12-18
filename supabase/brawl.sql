-- Dead Drop Brawler: saves your fighter, weapons and win count on your account.
-- Run this once in the Supabase SQL editor (the game works without it, it just saves on the device only).
create table if not exists public.brawl_saves (
  user_id uuid primary key references auth.users(id) on delete cascade,
  data jsonb not null default '{}'::jsonb check (pg_column_size(data) < 2000),
  updated_at timestamptz not null default now()
);
alter table public.brawl_saves enable row level security;
drop policy if exists "own row read" on public.brawl_saves;
drop policy if exists "own row insert" on public.brawl_saves;
drop policy if exists "own row update" on public.brawl_saves;
create policy "own row read" on public.brawl_saves for select using (auth.uid() = user_id);
create policy "own row insert" on public.brawl_saves for insert with check (auth.uid() = user_id);
create policy "own row update" on public.brawl_saves for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
