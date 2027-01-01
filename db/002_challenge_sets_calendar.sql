-- ATHLETE 2027: push-up challenge, per-set workout details, planned workouts, personal settings. Additive only; run once.
BEGIN;

ALTER TABLE public.workouts
  ADD COLUMN details  jsonb   NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(details) = 'array' AND octet_length(details::text) <= 60000),
  ADD COLUMN calories numeric NOT NULL DEFAULT 0 CHECK (calories >= 0);

CREATE TABLE public.challenge_days (
  user_id    text NOT NULL DEFAULT auth.user_id(),
  date       date NOT NULL,
  reps       integer NOT NULL CHECK (reps BETWEEN 1 AND 366),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, date)
);

CREATE TABLE public.planned (
  user_id    text NOT NULL DEFAULT auth.user_id(),
  id         text NOT NULL CHECK (length(id) BETWEEN 1 AND 64),
  date       date NOT NULL,
  category   text NOT NULL CHECK (length(category) BETWEEN 1 AND 60),
  title      text NOT NULL DEFAULT '' CHECK (length(title) <= 100),
  notes      text NOT NULL DEFAULT '' CHECK (length(notes) <= 1000),
  exercises  jsonb NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(exercises) = 'array' AND octet_length(exercises::text) <= 20000),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, id)
);

CREATE TABLE public.settings (
  user_id    text PRIMARY KEY DEFAULT auth.user_id(),
  data       jsonb NOT NULL CHECK (jsonb_typeof(data) = 'object' AND octet_length(data::text) <= 20000),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.challenge_days ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.planned        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.settings       ENABLE ROW LEVEL SECURITY;

CREATE POLICY challenge_days_own ON public.challenge_days FOR ALL TO authenticated
  USING (user_id = (SELECT auth.user_id())) WITH CHECK (user_id = (SELECT auth.user_id()));
CREATE POLICY planned_own ON public.planned FOR ALL TO authenticated
  USING (user_id = (SELECT auth.user_id())) WITH CHECK (user_id = (SELECT auth.user_id()));
CREATE POLICY settings_own ON public.settings FOR ALL TO authenticated
  USING (user_id = (SELECT auth.user_id())) WITH CHECK (user_id = (SELECT auth.user_id()));

GRANT SELECT, INSERT, UPDATE, DELETE ON public.challenge_days, public.planned, public.settings TO authenticated;

COMMIT;
NOTIFY pgrst, 'reload schema';
