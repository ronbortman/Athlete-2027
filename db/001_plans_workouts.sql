-- ATHLETE 2027: per-user plans and workouts. Additive only. Run once, in one transaction, AFTER the Data API is enabled
-- (that is what creates auth.user_id() and the "authenticated" role).
BEGIN;

CREATE TABLE public.plans (
  user_id    text PRIMARY KEY DEFAULT auth.user_id(),
  data       jsonb NOT NULL CHECK (jsonb_typeof(data) = 'object' AND octet_length(data::text) <= 60000),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.workouts (
  user_id    text NOT NULL DEFAULT auth.user_id(),
  id         text NOT NULL CHECK (length(id) BETWEEN 1 AND 64),
  type       text NOT NULL CHECK (length(type) BETWEEN 1 AND 60),
  date       date NOT NULL,
  km         numeric NOT NULL DEFAULT 0 CHECK (km >= 0),
  lifted     numeric NOT NULL DEFAULT 0 CHECK (lifted >= 0),
  reps       numeric NOT NULL DEFAULT 0 CHECK (reps >= 0),
  sets       numeric NOT NULL DEFAULT 0 CHECK (sets >= 0),
  duration   numeric NOT NULL DEFAULT 0 CHECK (duration >= 0),
  notes      text NOT NULL DEFAULT '' CHECK (length(notes) <= 5000),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, id)
);

ALTER TABLE public.plans    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workouts ENABLE ROW LEVEL SECURITY;

-- A user reads and writes only rows that carry their own id. No id in the token means no rows.
CREATE POLICY plans_own ON public.plans FOR ALL TO authenticated
  USING (user_id = (SELECT auth.user_id())) WITH CHECK (user_id = (SELECT auth.user_id()));
CREATE POLICY workouts_own ON public.workouts FOR ALL TO authenticated
  USING (user_id = (SELECT auth.user_id())) WITH CHECK (user_id = (SELECT auth.user_id()));

GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.plans, public.workouts TO authenticated;

COMMIT;
NOTIFY pgrst, 'reload schema';
