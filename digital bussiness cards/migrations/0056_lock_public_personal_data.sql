-- Public clients must not read account, card contact, or sales-client rows.
-- The Worker uses the service role, which bypasses RLS.

DROP POLICY IF EXISTS "Public can read linked profiles" ON public.profiles;
DROP POLICY IF EXISTS "Public can read cards by slug" ON public.cards;

REVOKE ALL ON TABLE public.profiles FROM anon, authenticated, PUBLIC;
REVOKE ALL ON TABLE public.cards FROM anon, authenticated, PUBLIC;
REVOKE ALL ON TABLE public.sales_clients FROM anon, authenticated, PUBLIC;
REVOKE ALL ON TABLE public.sales_client_meetings FROM anon, authenticated, PUBLIC;
REVOKE ALL ON TABLE public.sales_client_notes FROM anon, authenticated, PUBLIC;

ALTER TABLE public.sales_clients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales_client_meetings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales_client_notes ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS uses_crm boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS crm_provider text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS crm_other text NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS public.crm_connection_requests (
  id text PRIMARY KEY,
  profile_id text NOT NULL,
  crm_name text NOT NULL,
  notes text NOT NULL DEFAULT '',
  requester_email text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.crm_connection_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.crm_connection_requests FROM anon, authenticated, PUBLIC;
