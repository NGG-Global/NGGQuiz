-- ============================================================
-- NGG Quiz - Supabase schema
-- Run this file in the Supabase SQL Editor.
-- The script is idempotent: it is safe to run repeatedly and on
-- any database state (fresh, partial, or an older version) - it
-- converges the database to the current shape without data loss.
-- The files in supabase/migrations/ are NOT needed if you run
-- this file; they are historical patches for the quiz's former
-- standalone project and target its `public` schema.
--
-- Shared NGG Supabase project: the NGG apps (quiz, boards,
-- simulations, auction) share one project, and each keeps its
-- tables, functions and policies in a schema of its own so their
-- names never collide. This app's schema is `quiz`. After running
-- the file, add `quiz` under Project Settings -> Data API ->
-- Exposed schemas, or the API answers every request with
-- "Invalid schema: quiz".
-- ============================================================

create extension if not exists pgcrypto with schema extensions;

-- ------------------------------------------------------------
-- App schema
-- The grants mirror what Supabase gives the public schema: the
-- API roles may use the schema and receive the default privileges
-- on new objects; RLS below does the narrowing, as before.
-- ------------------------------------------------------------

create schema if not exists quiz;

grant usage on schema quiz to anon, authenticated, service_role;

alter default privileges in schema quiz grant all on tables    to anon, authenticated, service_role;
alter default privileges in schema quiz grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema quiz grant all on functions to anon, authenticated, service_role;

-- ------------------------------------------------------------
-- Tables
-- ------------------------------------------------------------

create table if not exists quiz.folders (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id),
  name text not null,
  color text,                      -- hex color used to label the folder
  created_at timestamptz not null default now()
);

create table if not exists quiz.quizzes (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id),
  folder_id uuid references quiz.folders(id) on delete set null,
  kind text not null default 'quiz'
    check (kind in ('quiz', 'survey')),   -- a survey is unscored and ends in aggregate statistics
  title text not null,
  subtitle text,
  logo_url text,                   -- client logo shown on the opening screen
  teams_enabled boolean not null default false,
  team_mode text not null default 'manual'
    check (team_mode in ('manual', 'random')),
  teams jsonb,                     -- array of team names
  scored boolean not null default true,      -- false = live mode: no points, live results
  anonymous boolean not null default false,  -- join without a nickname (unscored quizzes only)
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists quiz.questions (
  id uuid primary key default gen_random_uuid(),
  quiz_id uuid not null references quiz.quizzes(id) on delete cascade,
  position int not null,
  qtype text not null default 'multiple_choice'
    check (qtype in ('multiple_choice', 'poll', 'word_cloud', 'ranking', 'hotspot', 'scale', 'true_false')),
  text text not null,
  options jsonb,                   -- mc/poll: answer strings; ranking: items in the CORRECT order;
                                   -- true_false: always ['נכון', 'לא נכון']
  correct_index int,               -- multiple_choice / true_false only
  meta jsonb,                      -- hotspot: {image_url, x, y} in percent coordinates;
                                   -- scale: {min, max, low_label, high_label};
                                   -- poll: {multi_select} - several options allowed;
                                   -- word_cloud: {max_entries} - words per player
  explanation text,                -- optional, shown when the answer is revealed
  time_limit int                   -- optional timer in seconds; null = no limit
);

create table if not exists quiz.game_sessions (
  id uuid primary key default gen_random_uuid(),
  quiz_id uuid not null references quiz.quizzes(id) on delete cascade,
  host_id uuid not null default auth.uid() references auth.users(id),
  pin text not null unique,
  status text not null default 'lobby'
    check (status in ('lobby', 'question', 'reveal', 'leaderboard', 'finished')),
  current_index int not null default -1,
  question_started_at timestamptz,
  lang text check (lang in ('he', 'en')),  -- interface language of the session's screens
                                           -- (projector and phones), set from the host's
                                           -- language at start; null = each device keeps its own
  created_at timestamptz not null default now()
);

create table if not exists quiz.players (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references quiz.game_sessions(id) on delete cascade,
  nickname text not null,
  team text,                       -- team name when the quiz runs in team mode
  score int not null default 0,
  joined_at timestamptz not null default now(),
  unique (session_id, nickname)
);

create table if not exists quiz.answers (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references quiz.game_sessions(id) on delete cascade,
  question_id uuid not null references quiz.questions(id) on delete cascade,
  player_id uuid not null references quiz.players(id) on delete cascade,
  answer_index int,                -- multiple_choice / poll: the chosen option;
                                   -- scale: the chosen value itself (min..max)
  answer jsonb,                    -- word_cloud: {text} or {texts}; poll with several
                                   -- options: {indexes}; ranking: {order}; hotspot: {x, y}
  is_correct boolean not null default false,
  points int not null default 0,
  answered_at timestamptz not null default now(),
  unique (question_id, player_id)
);

-- convergence guards: bring tables created by older versions of this
-- file up to the current shape (no-ops on a fresh database)
alter table quiz.folders add column if not exists color text;
alter table quiz.quizzes add column if not exists logo_url text;
alter table quiz.quizzes add column if not exists folder_id uuid references quiz.folders(id) on delete set null;
alter table quiz.quizzes add column if not exists teams_enabled boolean not null default false;
alter table quiz.quizzes add column if not exists team_mode text not null default 'manual';
alter table quiz.quizzes add column if not exists teams jsonb;
alter table quiz.questions add column if not exists explanation text;
alter table quiz.questions add column if not exists qtype text not null default 'multiple_choice';
alter table quiz.questions add column if not exists meta jsonb;
alter table quiz.questions alter column correct_index drop not null;
alter table quiz.questions alter column options drop not null;
alter table quiz.questions add column if not exists time_limit int;
alter table quiz.quizzes add column if not exists kind text not null default 'quiz';
alter table quiz.quizzes add column if not exists scored boolean not null default true;
alter table quiz.quizzes add column if not exists anonymous boolean not null default false;
alter table quiz.game_sessions add column if not exists lang text;
alter table quiz.players add column if not exists team text;
alter table quiz.answers add column if not exists answer jsonb;
alter table quiz.answers alter column answer_index drop not null;

-- the reads a live game makes on every phone and on the projector, so
-- they stay index lookups as the answers table grows from event to event
create index if not exists answers_session_question_idx
  on quiz.answers (session_id, question_id, answered_at, id);
create index if not exists answers_player_idx
  on quiz.answers (player_id);
create index if not exists players_session_score_idx
  on quiz.players (session_id, score desc);
create index if not exists questions_quiz_position_idx
  on quiz.questions (quiz_id, position);

-- keep the timer inside the range the editor offers
do $$
begin
  alter table quiz.questions
    add constraint questions_time_limit_range
    check (time_limit is null or (time_limit >= 5 and time_limit <= 600));
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table quiz.quizzes
    add constraint quizzes_kind_check check (kind in ('quiz', 'survey'));
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table quiz.game_sessions
    add constraint game_sessions_lang_check check (lang in ('he', 'en'));
exception when duplicate_object then null;
end $$;

-- anonymous join only makes sense without a leaderboard (anonymous => unscored),
-- and teams only make sense with one (teams => scored)
do $$
begin
  alter table quiz.quizzes
    add constraint quizzes_live_settings
    check ((not scored or not anonymous) and (scored or not teams_enabled));
exception when duplicate_object then null;
end $$;

-- the question types grew (scale, then true_false), so the constraint is
-- replaced rather than added: an older database still carries the older list
alter table quiz.questions drop constraint if exists questions_qtype_check;
alter table quiz.questions
  add constraint questions_qtype_check
  check (qtype in ('multiple_choice', 'poll', 'word_cloud', 'ranking', 'hotspot', 'scale', 'true_false'));

-- a true/false question has exactly its two answers and one of them marked
-- correct. CASE keeps jsonb_array_length away from other types, and the
-- explicit null test matters: a CHECK that evaluates to null passes
do $$
begin
  alter table quiz.questions
    add constraint questions_true_false_shape
    check (case when qtype = 'true_false'
      then options is not null and jsonb_array_length(options) = 2
           and correct_index is not null and correct_index in (0, 1)
      else true end);
exception when duplicate_object then null;
end $$;

-- ------------------------------------------------------------
-- Scoring: computed on the server so clients cannot tamper.
-- A question may carry an optional timer (questions.time_limit, in
-- seconds); once it passes, answers are rejected here as well and not
-- only in the interface. Speed always matters: the speed base is
-- 500-1000 points with an exponential decay by response time
-- (instant -> 1000, ~30s -> ~684, several minutes -> ~500).
--   multiple_choice / true_false: full base when correct, 0 otherwise
--   ranking:         base scaled by Kendall-tau similarity
--   hotspot:         base scaled by distance from the target
--   poll/word_cloud: participation only, no points; a poll may take
--                    several options and a word cloud several words
--                    when the question allows it (see questions.meta)
-- A quiz with scored = false (live mode) still marks answers right or
-- wrong, but every answer earns 0 points.
-- ------------------------------------------------------------

create or replace function quiz.score_answer()
returns trigger
language plpgsql
security definer
set search_path = quiz
as $$
declare
  q record;
  s record;
  quiz_scored boolean;
  elapsed numeric;
  base numeric;
  arr jsonb;
  n int;
  d int;
  i int;
  j int;
  sim numeric;
  dist numeric;
begin
  select quiz_id, qtype, correct_index, options, meta, time_limit into q from quiz.questions where id = new.question_id;
  select status, question_started_at into s from quiz.game_sessions where id = new.session_id;

  if s.status is distinct from 'question' then
    raise exception 'session is not accepting answers';
  end if;

  select scored into quiz_scored from quiz.quizzes where id = q.quiz_id;

  elapsed := greatest(0, extract(epoch from (now() - s.question_started_at)));

  -- a timed question stops accepting answers at its deadline; the 2 second
  -- grace window keeps an answer sent in time over a slow mobile network
  if q.time_limit is not null and elapsed > q.time_limit + 2 then
    raise exception 'the time for this question is up';
  end if;

  base := 500 + 500 * exp(-elapsed / 30.0);

  if q.qtype in ('multiple_choice', 'true_false') then
    -- a true/false answer can only be one of its two options; anything else
    -- comes from a tampered client, not from a wrong answer
    if q.qtype = 'true_false'
       and (new.answer_index is null or new.answer_index not in (0, 1)) then
      raise exception 'invalid true/false answer';
    end if;
    new.is_correct := (new.answer_index = q.correct_index);
    new.points := case when new.is_correct then round(base) else 0 end;

  elsif q.qtype = 'ranking' then
    -- answer.order holds the original item indices in the player's
    -- chosen order; the correct order is 0..n-1, so the Kendall
    -- distance equals the number of inversions in the permutation
    arr := new.answer -> 'order';
    n := coalesce(jsonb_array_length(q.options), 0);
    if arr is null or jsonb_array_length(arr) <> n or n < 2 then
      raise exception 'invalid ranking answer';
    end if;
    d := 0;
    for i in 0 .. n - 2 loop
      for j in i + 1 .. n - 1 loop
        if (arr ->> i)::int > (arr ->> j)::int then
          d := d + 1;
        end if;
      end loop;
    end loop;
    sim := 1 - d / (n * (n - 1) / 2.0);
    new.is_correct := (d = 0);
    new.points := round(base * sim);

  elsif q.qtype = 'hotspot' then
    -- percent-coordinate distance: full credit within 5, nothing
    -- beyond 40, linear in between
    dist := sqrt(
      power((q.meta ->> 'x')::numeric - (new.answer ->> 'x')::numeric, 2) +
      power((q.meta ->> 'y')::numeric - (new.answer ->> 'y')::numeric, 2)
    );
    sim := greatest(0, least(1, (40 - dist) / 35.0));
    new.is_correct := sim >= 0.5;
    new.points := round(base * sim);

  elsif q.qtype = 'scale' then
    -- unscored like a poll, but the value has to be a point on the scale:
    -- anything else would quietly skew the survey's statistics
    if new.answer_index is null
       or new.answer_index < (q.meta ->> 'min')::int
       or new.answer_index > (q.meta ->> 'max')::int then
      raise exception 'answer is outside the scale';
    end if;
    new.is_correct := false;
    new.points := 0;

  elsif q.qtype = 'poll' then
    -- no right answer and no points, but every chosen option has to exist:
    -- one option, or - when the author allowed it (meta.multi_select) -
    -- several in answer.indexes, none of them twice
    n := coalesce(jsonb_array_length(q.options), 0);
    if jsonb_typeof(new.answer -> 'indexes') = 'array' then
      arr := new.answer -> 'indexes';
      if coalesce((q.meta ->> 'multi_select')::boolean, false) is not true
         or jsonb_array_length(arr) = 0
         or jsonb_array_length(arr) > n
         or exists (select 1 from jsonb_array_elements(arr) e
                     where (e #>> '{}') !~ '^[0-9]+$' or (e #>> '{}')::int >= n)
         or (select count(distinct e) from jsonb_array_elements(arr) e) <> jsonb_array_length(arr) then
        raise exception 'invalid poll answer';
      end if;
      new.answer_index := null;
    elsif new.answer_index is null or new.answer_index < 0 or new.answer_index >= n then
      raise exception 'invalid poll answer';
    end if;
    new.is_correct := false;
    new.points := 0;

  elsif q.qtype = 'word_cloud' then
    -- short words only, and no more of them than the author allowed
    -- (meta.max_entries; one when unset)
    if jsonb_typeof(new.answer -> 'texts') = 'array' then
      arr := new.answer -> 'texts';
      n := least(greatest(coalesce((q.meta ->> 'max_entries')::int, 1), 1), 10);
      if jsonb_array_length(arr) = 0
         or jsonb_array_length(arr) > n
         or exists (select 1 from jsonb_array_elements(arr) e
                     where jsonb_typeof(e) <> 'string'
                        or char_length(btrim(e #>> '{}')) not between 1 and 60) then
        raise exception 'invalid word cloud answer';
      end if;
    elsif jsonb_typeof(new.answer -> 'text') is distinct from 'string'
          or char_length(btrim(new.answer ->> 'text')) not between 1 and 60 then
      raise exception 'invalid word cloud answer';
    end if;
    new.is_correct := false;
    new.points := 0;

  else
    new.is_correct := false;
    new.points := 0;
  end if;

  -- live mode (an unscored quiz) earns no points, so players.score stays 0;
  -- is_correct is still set above because the answer slide counts it
  if quiz_scored is false then
    new.points := 0;
  end if;

  return new;
end;
$$;

drop trigger if exists answers_score on quiz.answers;
create trigger answers_score
  before insert on quiz.answers
  for each row execute function quiz.score_answer();

create or replace function quiz.apply_points()
returns trigger
language plpgsql
security definer
set search_path = quiz
as $$
begin
  update quiz.players set score = score + new.points where id = new.player_id;
  return new;
end;
$$;

-- only an answer that earned points touches its player: live mode, polls
-- and surveys would otherwise rewrite a players row (and send Realtime a
-- change to process) for every answer, to add zero
drop trigger if exists answers_apply_points on quiz.answers;
create trigger answers_apply_points
  after insert on quiz.answers
  for each row
  when (new.points <> 0)
  execute function quiz.apply_points();

-- keep quizzes.updated_at fresh
create or replace function quiz.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists quizzes_touch on quiz.quizzes;
create trigger quizzes_touch
  before update on quiz.quizzes
  for each row execute function quiz.touch_updated_at();

-- ------------------------------------------------------------
-- start_question: sets the question start time with the DATABASE
-- clock, so scoring is immune to the host machine's clock skew.
-- Only the session host may call it, and calling it again for the
-- question that is already open changes nothing.
-- ------------------------------------------------------------

create or replace function quiz.start_question(p_session uuid, p_index int)
returns void
language plpgsql
security definer
set search_path = quiz
as $$
declare
  s record;
begin
  select host_id, status, current_index into s
    from quiz.game_sessions
   where id = p_session
     for update;

  if not found or s.host_id is distinct from auth.uid() then
    raise exception 'not authorized or session not found';
  end if;

  -- the question is already open: a second call (a double click, a retry
  -- after a lost response) must not restart its clock
  if s.status = 'question' and s.current_index = p_index then
    return;
  end if;

  update quiz.game_sessions
     set status = 'question',
         current_index = p_index,
         question_started_at = now()
   where id = p_session;
end;
$$;

grant execute on function quiz.start_question(uuid, int) to authenticated;

-- ------------------------------------------------------------
-- Live-session reads for phones
-- player_standing: one player's score and rank (players on the same
-- score share a rank) and the player count, so a phone does not
-- download every player to find its own place.
-- server_time: the database clock, so the countdowns on phones and on
-- the projector run on the same clock as the scoring.
-- ------------------------------------------------------------

create or replace function quiz.player_standing(p_player uuid)
returns table (score int, rank int, total int)
language sql
stable
set search_path = quiz
as $$
  select me.score,
         (select count(*)::int + 1 from quiz.players p
           where p.session_id = me.session_id and p.score > me.score),
         (select count(*)::int from quiz.players p
           where p.session_id = me.session_id)
    from quiz.players me
   where me.id = p_player
$$;

grant execute on function quiz.player_standing(uuid) to anon, authenticated;

create or replace function quiz.server_time()
returns timestamptz
language sql
stable
as $$
  select now()
$$;

grant execute on function quiz.server_time() to anon, authenticated;

-- ------------------------------------------------------------
-- Admin access: any account with an @nggconsult.com email.
-- 1) a trigger on auth.users blocks sign-ups from other domains
-- 2) is_admin() re-checks the domain inside the RLS policies
-- Players never authenticate, so none of this affects them.
-- ------------------------------------------------------------

create or replace function quiz.is_admin()
returns boolean
language sql
stable
as $$
  select coalesce(auth.jwt() ->> 'email', '') ilike '%@nggconsult.com'
$$;

create or replace function quiz.enforce_admin_email_domain()
returns trigger
language plpgsql
security definer
set search_path = quiz
as $$
begin
  if new.email is null or new.email not ilike '%@nggconsult.com' then
    raise exception 'registration is limited to @nggconsult.com accounts';
  end if;
  return new;
end;
$$;

-- auth.users is shared by every app in the NGG project, so the trigger
-- name carries this app's prefix
drop trigger if exists quiz_enforce_admin_email_domain on auth.users;
create trigger quiz_enforce_admin_email_domain
  before insert on auth.users
  for each row execute function quiz.enforce_admin_email_domain();

-- ------------------------------------------------------------
-- Row Level Security
-- Admins (@nggconsult.com accounts) manage their own quizzes and
-- sessions. Players (anon) may read game data, join and answer.
-- ------------------------------------------------------------

alter table quiz.folders enable row level security;
alter table quiz.quizzes enable row level security;
alter table quiz.questions enable row level security;
alter table quiz.game_sessions enable row level security;
alter table quiz.players enable row level security;
alter table quiz.answers enable row level security;

-- folders: shared library structure, only the creator manages
drop policy if exists "folders_select" on quiz.folders;
create policy "folders_select" on quiz.folders
  for select using (true);
drop policy if exists "folders_insert" on quiz.folders;
create policy "folders_insert" on quiz.folders
  for insert to authenticated with check (quiz.is_admin() and owner_id = auth.uid());
drop policy if exists "folders_update" on quiz.folders;
create policy "folders_update" on quiz.folders
  for update to authenticated using (owner_id = auth.uid());
drop policy if exists "folders_delete" on quiz.folders;
create policy "folders_delete" on quiz.folders
  for delete to authenticated using (owner_id = auth.uid());

-- quizzes: shared library - every admin can read and edit every
-- quiz; deletion stays with the quiz owner
drop policy if exists "quizzes_select" on quiz.quizzes;
create policy "quizzes_select" on quiz.quizzes
  for select using (true);
drop policy if exists "quizzes_insert" on quiz.quizzes;
create policy "quizzes_insert" on quiz.quizzes
  for insert to authenticated with check (quiz.is_admin() and owner_id = auth.uid());
drop policy if exists "quizzes_update" on quiz.quizzes;
create policy "quizzes_update" on quiz.quizzes
  for update to authenticated using (quiz.is_admin());
drop policy if exists "quizzes_delete" on quiz.quizzes;
create policy "quizzes_delete" on quiz.quizzes
  for delete to authenticated using (owner_id = auth.uid());

-- questions: readable by all (players need option texts),
-- editable by every admin (part of editing any quiz)
drop policy if exists "questions_select" on quiz.questions;
create policy "questions_select" on quiz.questions
  for select using (true);
drop policy if exists "questions_insert" on quiz.questions;
create policy "questions_insert" on quiz.questions
  for insert to authenticated with check (quiz.is_admin());
drop policy if exists "questions_update" on quiz.questions;
create policy "questions_update" on quiz.questions
  for update to authenticated using (quiz.is_admin());
drop policy if exists "questions_delete" on quiz.questions;
create policy "questions_delete" on quiz.questions
  for delete to authenticated using (quiz.is_admin());

-- game sessions: anyone can look up by PIN, only the host controls
drop policy if exists "sessions_select" on quiz.game_sessions;
create policy "sessions_select" on quiz.game_sessions
  for select using (true);
drop policy if exists "sessions_insert" on quiz.game_sessions;
create policy "sessions_insert" on quiz.game_sessions
  for insert to authenticated with check (quiz.is_admin() and host_id = auth.uid());
drop policy if exists "sessions_update" on quiz.game_sessions;
create policy "sessions_update" on quiz.game_sessions
  for update to authenticated using (host_id = auth.uid());

-- players: anyone may join a running session; scores change only
-- through the security-definer trigger, never directly by clients
drop policy if exists "players_select" on quiz.players;
create policy "players_select" on quiz.players
  for select using (true);
drop policy if exists "players_insert" on quiz.players;
create policy "players_insert" on quiz.players
  for insert with check (
    exists (select 1 from quiz.game_sessions s
            where s.id = session_id and s.status <> 'finished')
  );

-- answers: players submit while a question is open
drop policy if exists "answers_select" on quiz.answers;
create policy "answers_select" on quiz.answers
  for select using (true);
drop policy if exists "answers_insert" on quiz.answers;
create policy "answers_insert" on quiz.answers
  for insert with check (
    exists (select 1 from quiz.game_sessions s
            where s.id = session_id and s.status = 'question')
  );

-- ------------------------------------------------------------
-- Storage: public bucket for client logos
-- Bucket ids and storage.objects policy names are shared by every
-- app in the NGG project, so both carry the quiz prefix.
-- ------------------------------------------------------------

insert into storage.buckets (id, name, public)
values ('quiz-logos', 'quiz-logos', true)
on conflict (id) do nothing;

-- question images (hotspot questions)
insert into storage.buckets (id, name, public)
values ('quiz-media', 'quiz-media', true)
on conflict (id) do nothing;

drop policy if exists "quiz_storage_read" on storage.objects;
create policy "quiz_storage_read" on storage.objects
  for select using (bucket_id in ('quiz-logos', 'quiz-media'));

-- uploads stay with admins (@nggconsult.com accounts): other
-- accounts in the shared project have no business in these buckets
drop policy if exists "quiz_storage_write" on storage.objects;
create policy "quiz_storage_write" on storage.objects
  for insert to authenticated with check (bucket_id in ('quiz-logos', 'quiz-media') and quiz.is_admin());

-- ------------------------------------------------------------
-- Realtime: broadcast changes for the live game screens
-- ------------------------------------------------------------

do $$
begin
  alter publication supabase_realtime add table quiz.game_sessions;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table quiz.players;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table quiz.answers;
exception when duplicate_object then null;
end $$;
