-- ATHLETE 2027: challenge groups with an invite code. Additive only; run once, as the role that owns challenge_days.
-- The two tables are closed to app users. Everything goes through the functions below, which act only for the
-- signed-in user and return only display names and marked days of people who share a group with them.
BEGIN;

CREATE TABLE public.challenge_groups (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name       text NOT NULL CHECK (length(name) BETWEEN 1 AND 40),
  code       text NOT NULL UNIQUE,
  owner_id   text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.challenge_members (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id     uuid NOT NULL REFERENCES public.challenge_groups(id) ON DELETE CASCADE,
  user_id      text NOT NULL,
  display_name text NOT NULL CHECK (length(display_name) BETWEEN 1 AND 30),
  joined_at    timestamptz NOT NULL DEFAULT now(),
  UNIQUE (group_id, user_id)
);
CREATE INDEX challenge_members_user ON public.challenge_members (user_id);
ALTER TABLE public.challenge_groups  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.challenge_members ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.challenge_groups, public.challenge_members FROM PUBLIC, authenticated, anonymous;

-- 8 characters without look-alikes (40 random bits).
CREATE FUNCTION public.challenge_new_code() RETURNS text LANGUAGE sql VOLATILE SET search_path = '' AS $$
  SELECT string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + get_byte(u.b, i) % 32, 1), '')
  FROM (SELECT uuid_send(gen_random_uuid()) AS b) u, unnest(ARRAY[0,1,2,3,4,5,10,11]) AS i
$$;

CREATE FUNCTION public.challenge_create(p_name text, p_display text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE me text := auth.user_id(); g uuid;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not_signed_in'; END IF;
  IF (SELECT count(*) FROM public.challenge_members m WHERE m.user_id = me) >= 10 THEN RAISE EXCEPTION 'too_many_groups'; END IF;
  INSERT INTO public.challenge_groups (name, code, owner_id) VALUES (trim(p_name), public.challenge_new_code(), me) RETURNING id INTO g;
  INSERT INTO public.challenge_members (group_id, user_id, display_name) VALUES (g, me, trim(p_display));
END $$;

CREATE FUNCTION public.challenge_join(p_code text, p_display text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE me text := auth.user_id(); g uuid;
BEGIN
  IF me IS NULL THEN RAISE EXCEPTION 'not_signed_in'; END IF;
  SELECT id INTO g FROM public.challenge_groups WHERE code = upper(trim(p_code)) FOR UPDATE;
  IF g IS NULL THEN RAISE EXCEPTION 'bad_code'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.challenge_members m WHERE m.group_id = g AND m.user_id = me) THEN
    IF (SELECT count(*) FROM public.challenge_members m WHERE m.group_id = g) >= 50 THEN RAISE EXCEPTION 'group_full'; END IF;
    IF (SELECT count(*) FROM public.challenge_members m WHERE m.user_id = me) >= 10 THEN RAISE EXCEPTION 'too_many_groups'; END IF;
  END IF;
  INSERT INTO public.challenge_members (group_id, user_id, display_name) VALUES (g, me, trim(p_display))
  ON CONFLICT (group_id, user_id) DO UPDATE SET display_name = EXCLUDED.display_name;
END $$;

-- Removes a membership: your own, or anyone's in a group you own. Removing someone else also replaces the invite code.
CREATE FUNCTION public.challenge_remove(p_member uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE me text := auth.user_id(); m public.challenge_members; g public.challenge_groups; heir text;
BEGIN
  SELECT * INTO m FROM public.challenge_members WHERE id = p_member;
  SELECT * INTO g FROM public.challenge_groups WHERE id = m.group_id FOR UPDATE;
  IF me IS NULL OR g.id IS NULL OR (m.user_id <> me AND g.owner_id <> me) THEN RAISE EXCEPTION 'not_allowed'; END IF;
  DELETE FROM public.challenge_members WHERE id = p_member;
  IF m.user_id <> me THEN
    UPDATE public.challenge_groups SET code = public.challenge_new_code() WHERE id = g.id;
  ELSE
    SELECT user_id INTO heir FROM public.challenge_members WHERE group_id = g.id ORDER BY joined_at, id LIMIT 1;
    IF heir IS NULL THEN DELETE FROM public.challenge_groups WHERE id = g.id;
    ELSIF g.owner_id = me THEN UPDATE public.challenge_groups SET owner_id = heir WHERE id = g.id; END IF;
  END IF;
END $$;

-- The groups of the signed-in user, with each member's display name and marked days of one year. Nothing else.
CREATE FUNCTION public.challenge_board(p_year int) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('name', g.name, 'code', g.code, 'owner', g.owner_id = auth.user_id(), 'members',
    (SELECT jsonb_agg(jsonb_build_object('id', m.id, 'name', m.display_name, 'me', m.user_id = auth.user_id(), 'dates',
       (SELECT coalesce(jsonb_agg(d.date ORDER BY d.date), '[]'::jsonb) FROM public.challenge_days d
        WHERE d.user_id = m.user_id AND d.date >= make_date(p_year, 1, 1) AND d.date < make_date(p_year + 1, 1, 1))) ORDER BY m.joined_at, m.id)
     FROM public.challenge_members m WHERE m.group_id = g.id)) ORDER BY g.created_at), '[]'::jsonb)
  FROM public.challenge_groups g
  WHERE EXISTS (SELECT 1 FROM public.challenge_members x WHERE x.group_id = g.id AND x.user_id = auth.user_id())
$$;

REVOKE ALL ON FUNCTION public.challenge_new_code(), public.challenge_create(text, text), public.challenge_join(text, text),
  public.challenge_remove(uuid), public.challenge_board(int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.challenge_create(text, text), public.challenge_join(text, text),
  public.challenge_remove(uuid), public.challenge_board(int) TO authenticated;

COMMIT;
NOTIFY pgrst, 'reload schema';
