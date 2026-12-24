-- Notices sent when a lead is messaged. SMS stays in draft until a provider is configured.

CREATE TABLE IF NOT EXISTS public.lead_message_notices (
  id TEXT PRIMARY KEY,
  from_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  contact_id TEXT NOT NULL DEFAULT '',
  room_id TEXT NOT NULL DEFAULT '',
  channel TEXT NOT NULL CHECK (channel IN ('email', 'sms')),
  destination TEXT NOT NULL DEFAULT '',
  body TEXT NOT NULL DEFAULT '',
  message_body TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'draft'
    CHECK (status IN ('sent', 'draft', 'failed', 'skipped')),
  detail TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_lead_message_notices_from
  ON public.lead_message_notices (from_profile_id, created_at DESC);

ALTER TABLE public.lead_message_notices ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.lead_message_notices FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.lead_message_notices TO service_role;
