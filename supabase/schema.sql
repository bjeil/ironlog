-- ============================================================================
-- IronLog – Supabase database schema
-- Kjør dette i Supabase Dashboard → SQL Editor (én gang) på SANDBOX-prosjektet.
-- IronLog deler prosjekt med andre apper, så alle tabeller ligger i eget
-- PostgreSQL-schema: "ironlog" (ikke public).
--
-- Etter at skriptet er kjørt:
--   1. Dashboard → Project Settings → API → "Exposed schemas": legg til `ironlog`
--      (sammen med public), slik at PostgREST/supabase-js når schemaet.
--   2. Klienten bruker db: { schema: 'ironlog' } (se src/lib/supabase.ts).
--
-- Sikkerhet: RLS er aktivert på alle tabeller — anon-nøkkelen er offentlig i
-- klienten, så hver bruker får kun tilgang til egne rader.
-- ============================================================================

create schema if not exists ironlog;

-- PostgREST og roller må få tilgang til schemaet og tabellene
grant usage on schema ironlog to anon, authenticated;
grant select, insert, update, delete on all tables in schema ironlog to anon, authenticated;
alter default privileges in schema ironlog grant select, insert, update, delete on tables to anon, authenticated;

-- 1. Øvelser: brukerens egen katalog.
--    type: 'styrke' | 'cardio'
--    category (kun styrke): 'base' | 'isolasjon'
--    body_part (kun styrke): 'bein' | 'core' | 'bryst' | 'rygg' | 'skuldre' | 'armer'
create table if not exists ironlog.exercises (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  name        text not null,
  type        text not null check (type in ('styrke', 'cardio')),
  category    text check (category is null or category in ('base', 'isolasjon')),
  body_part   text check (body_part is null or body_part in ('bein', 'core', 'bryst', 'rygg', 'skuldre', 'armer')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (user_id, name)
);

create index if not exists exercises_user_idx on ironlog.exercises (user_id);

-- 2. Planlagte økter (workouts).
create table if not exists ironlog.workouts (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  name        text not null,
  description text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index if not exists workouts_user_idx on ironlog.workouts (user_id);

-- 3. Supersets innen en planlagt økt. Ingen nøsting: et supersett inneholder
--    kun øvelser (via workout_items.superset_id), aldri andre supersets.
create table if not exists ironlog.supersets (
  id         uuid primary key default gen_random_uuid(),
  workout_id uuid not null references ironlog.workouts(id) on delete cascade,
  position   int not null,
  unique (workout_id, position)
);

-- 4. Økt-innhold: enkeltøvelser (superset_id null) eller øvelser i supersett,
--    med global rekkefølge (position). sets/reps er valgfritt og kun relevant
--    for styrkeøvelser.
create table if not exists ironlog.workout_items (
  id          uuid primary key default gen_random_uuid(),
  workout_id  uuid not null references ironlog.workouts(id) on delete cascade,
  exercise_id uuid not null references ironlog.exercises(id) on delete cascade,
  superset_id uuid references ironlog.supersets(id) on delete cascade,
  position    int not null,
  sets        int check (sets is null or sets > 0),
  reps        int check (reps is null or reps > 0),
  unique (workout_id, position)
);

create index if not exists workout_items_workout_idx on ironlog.workout_items (workout_id);

-- 5. Loggede økter: én rad per logget økt per dato per bruker.
--    kind: 'styrke' | 'cardio' (begge kan forekomme samme dag).
--    workout_id peker til planlagt økt hvis økten ble valgt derfra (kan være null
--    for egendefinerte økter). rating gjelder hele økten (1–10).
create table if not exists ironlog.workout_logs (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  date        date not null,
  workout_id  uuid references ironlog.workouts(id) on delete set null,
  kind        text not null check (kind in ('styrke', 'cardio')),
  rating      int check (rating is null or rating between 1 and 10),
  comment     text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index if not exists workout_logs_user_date_idx on ironlog.workout_logs (user_id, date);

-- 6. Loggede øvelser/sets innen en logget økt.
--    Styrke: sets + reps + weight_kg (kun kg).
--    Cardio: duration_min + intensity (1–10).
create table if not exists ironlog.log_items (
  id           uuid primary key default gen_random_uuid(),
  log_id       uuid not null references ironlog.workout_logs(id) on delete cascade,
  exercise_id  uuid not null references ironlog.exercises(id) on delete cascade,
  position     int not null,
  sets         int check (sets is null or sets > 0),
  reps         int check (reps is null or reps > 0),
  weight_kg    numeric(6,2) check (weight_kg is null or weight_kg >= 0),
  duration_min int check (duration_min is null or duration_min > 0),
  intensity    int check (intensity is null or intensity between 1 and 10),
  unique (log_id, position)
);

create index if not exists log_items_log_idx on ironlog.log_items (log_id);
create index if not exists log_items_exercise_idx on ironlog.log_items (exercise_id);

-- ============================================================================
-- Row Level Security: hver bruker ser kun egne data. Tabeller uten egen
-- user_id (supersets, workout_items, log_items) arver eierskap via forelder.
-- ============================================================================

alter table ironlog.exercises    enable row level security;
alter table ironlog.workouts     enable row level security;
alter table ironlog.supersets    enable row level security;
alter table ironlog.workout_items enable row level security;
alter table ironlog.workout_logs enable row level security;
alter table ironlog.log_items    enable row level security;

create policy "egen data" on ironlog.exercises
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "egen data" on ironlog.workouts
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "egen data" on ironlog.supersets
  for all using (
    exists (select 1 from ironlog.workouts w where w.id = supersets.workout_id and w.user_id = auth.uid())
  ) with check (
    exists (select 1 from ironlog.workouts w where w.id = supersets.workout_id and w.user_id = auth.uid())
  );

create policy "egen data" on ironlog.workout_items
  for all using (
    exists (select 1 from ironlog.workouts w where w.id = workout_items.workout_id and w.user_id = auth.uid())
  ) with check (
    exists (select 1 from ironlog.workouts w where w.id = workout_items.workout_id and w.user_id = auth.uid())
  );

create policy "egen data" on ironlog.workout_logs
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "egen data" on ironlog.log_items
  for all using (
    exists (select 1 from ironlog.workout_logs l where l.id = log_items.log_id and l.user_id = auth.uid())
  ) with check (
    exists (select 1 from ironlog.workout_logs l where l.id = log_items.log_id and l.user_id = auth.uid())
  );
