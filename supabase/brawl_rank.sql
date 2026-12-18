-- Dead Drop Brawler: ranks that the server keeps (so nobody can just type in a higher rank).
-- Run this once in the Supabase SQL editor. The game still works without it (ranks then only live on the device).
create table if not exists public.brawl_rank (
  user_id uuid primary key references auth.users(id) on delete cascade,
  pts int not null default 0 check (pts >= 0 and pts < 100000),
  peak int not null default 0 check (peak between 0 and 7),
  wins int not null default 0, losses int not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.brawl_rank enable row level security;
drop policy if exists "own rank read" on public.brawl_rank;
create policy "own rank read" on public.brawl_rank for select using (auth.uid() = user_id);
-- no insert/update policies: only the function below can change a rank

create table if not exists public.brawl_results (
  match_id text not null, user_id uuid not null references auth.users(id) on delete cascade,
  won boolean not null, size int not null, at timestamptz not null default now(), applied boolean not null default false,
  primary key (match_id, user_id)
);
alter table public.brawl_results enable row level security;   -- no policies: nobody can read or write it directly

create or replace function public.brawl_report(p_match text, p_won boolean, p_size int)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); n int; w int; l int; r record; gain int; loss int;
begin
  if uid is null or p_match is null or char_length(p_match) < 6 or char_length(p_match) > 60 or p_size is null or p_size < 1 or p_size > 3 then return; end if;
  -- at most one match result every 40 seconds per player
  if exists (select 1 from public.brawl_results where user_id = uid and at > now() - interval '40 seconds') then return; end if;
  insert into public.brawl_results (match_id, user_id, won, size) values (p_match, uid, coalesce(p_won, false), p_size) on conflict do nothing;
  select count(*), count(*) filter (where won), count(*) filter (where not won) into n, w, l from public.brawl_results where match_id = p_match;
  -- points are only given when at least two players report the same match and they agree (one side won, one side lost)
  if n >= 2 and w >= 1 and l >= 1 then
    for r in select * from public.brawl_results where match_id = p_match and not applied loop
      if (select count(*) from public.brawl_results where user_id = r.user_id and applied and at > now() - interval '1 hour') < 12 then
        gain := 22 + r.size * 3; loss := 16 + r.size * 2;
        insert into public.brawl_rank (user_id, pts, wins, losses) values (r.user_id, case when r.won then gain else 0 end, case when r.won then 1 else 0 end, case when r.won then 0 else 1 end)
        on conflict (user_id) do update set pts = greatest(0, public.brawl_rank.pts + case when r.won then gain else -loss end),
          wins = public.brawl_rank.wins + case when r.won then 1 else 0 end, losses = public.brawl_rank.losses + case when r.won then 0 else 1 end, updated_at = now();
      end if;
      update public.brawl_results set applied = true where match_id = r.match_id and user_id = r.user_id;
    end loop;
    update public.brawl_rank set peak = greatest(peak, case when pts >= 1900 then 7 when pts >= 1400 then 6 when pts >= 1000 then 5 when pts >= 700 then 4 when pts >= 450 then 3 when pts >= 250 then 2 when pts >= 100 then 1 else 0 end)
      where user_id in (select user_id from public.brawl_results where match_id = p_match);
  end if;
end $$;
revoke all on function public.brawl_report(text, boolean, int) from public;
grant execute on function public.brawl_report(text, boolean, int) to authenticated;

create or replace function public.brawl_my_rank() returns json language sql security definer set search_path = public as $$
  select coalesce((select row_to_json(t) from (select pts, peak, wins, losses from public.brawl_rank where user_id = auth.uid()) t), '{"pts":0,"peak":0,"wins":0,"losses":0}'::json);
$$;
revoke all on function public.brawl_my_rank() from public;
grant execute on function public.brawl_my_rank() to authenticated;
