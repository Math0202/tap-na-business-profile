-- Lead messaging between Tap Na profiles. Worker access uses the service role.

CREATE TABLE IF NOT EXISTS public.lead_rooms (
  id TEXT PRIMARY KEY,
  from_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  to_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  status TEXT NOT NULL DEFAULT 'accepted'
    CHECK (status IN ('accepted', 'declined')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (from_profile_id <> to_profile_id)
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_lead_rooms_pair
  ON public.lead_rooms (
    LEAST(from_profile_id, to_profile_id),
    GREATEST(from_profile_id, to_profile_id)
  );

CREATE INDEX IF NOT EXISTS idx_lead_rooms_from ON public.lead_rooms (from_profile_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_lead_rooms_to ON public.lead_rooms (to_profile_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS public.lead_messages (
  id TEXT PRIMARY KEY,
  room_id TEXT NOT NULL REFERENCES public.lead_rooms(id) ON DELETE CASCADE,
  sender_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  body TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_lead_messages_room ON public.lead_messages (room_id, created_at);

ALTER TABLE public.lead_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lead_messages ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.lead_rooms FROM anon, authenticated, PUBLIC;
REVOKE ALL ON TABLE public.lead_messages FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.lead_rooms TO service_role;
GRANT ALL ON TABLE public.lead_messages TO service_role;
