-- Event hub: additive tables. Existing cards/profiles/claim flows are unchanged.

CREATE TABLE IF NOT EXISTS public.event_hubs (
  id TEXT PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL DEFAULT '',
  venue TEXT NOT NULL DEFAULT '',
  starts_at TIMESTAMPTZ,
  ends_at TIMESTAMPTZ,
  date_label TEXT NOT NULL DEFAULT '',
  blurb TEXT NOT NULL DEFAULT '',
  image_url TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'published', 'archived')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted BOOLEAN NOT NULL DEFAULT false,
  deleted_at TIMESTAMPTZ,
  deleted_by TEXT NOT NULL DEFAULT ''
);

CREATE INDEX IF NOT EXISTS idx_event_hubs_status ON public.event_hubs (status, deleted);

CREATE TABLE IF NOT EXISTS public.event_organizers (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  profile_id TEXT REFERENCES public.profiles(id) ON DELETE SET NULL,
  email TEXT NOT NULL DEFAULT '',
  name TEXT NOT NULL DEFAULT '',
  invite_token TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'invited'
    CHECK (status IN ('invited', 'active', 'revoked')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_event_organizers_event_email
  ON public.event_organizers (event_id, email);
CREATE INDEX IF NOT EXISTS idx_event_organizers_profile
  ON public.event_organizers (profile_id);

CREATE TABLE IF NOT EXISTS public.event_orgs (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  name TEXT NOT NULL DEFAULT '',
  role TEXT NOT NULL DEFAULT 'exhibitor'
    CHECK (role IN ('sponsor', 'partner', 'exhibitor')),
  website TEXT NOT NULL DEFAULT '',
  logo_url TEXT NOT NULL DEFAULT '',
  about TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted BOOLEAN NOT NULL DEFAULT false
);

CREATE INDEX IF NOT EXISTS idx_event_orgs_event ON public.event_orgs (event_id, deleted);

CREATE TABLE IF NOT EXISTS public.event_org_reps (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  org_id TEXT NOT NULL REFERENCES public.event_orgs(id) ON DELETE CASCADE,
  profile_id TEXT REFERENCES public.profiles(id) ON DELETE SET NULL,
  name TEXT NOT NULL DEFAULT '',
  email TEXT NOT NULL DEFAULT '',
  phone TEXT NOT NULL DEFAULT '',
  can_edit_org BOOLEAN NOT NULL DEFAULT true,
  invite_status TEXT NOT NULL DEFAULT 'pending',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_org_reps_org ON public.event_org_reps (org_id);

CREATE TABLE IF NOT EXISTS public.event_attendees (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  profile_id TEXT REFERENCES public.profiles(id) ON DELETE SET NULL,
  org_id TEXT REFERENCES public.event_orgs(id) ON DELETE SET NULL,
  role TEXT NOT NULL DEFAULT 'delegate'
    CHECK (role IN ('sponsor', 'partner', 'exhibitor', 'speaker', 'delegate')),
  title TEXT NOT NULL DEFAULT '',
  join_source TEXT NOT NULL DEFAULT 'staff'
    CHECK (join_source IN ('staff', 'self', 'invite')),
  profile_status TEXT NOT NULL DEFAULT 'invited'
    CHECK (profile_status IN ('invited', 'complete', 'deleted', 'conflict')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_event_attendees_event_profile
  ON public.event_attendees (event_id, profile_id)
  WHERE profile_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_event_attendees_event ON public.event_attendees (event_id);

CREATE TABLE IF NOT EXISTS public.event_invites (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  attendee_id TEXT REFERENCES public.event_attendees(id) ON DELETE SET NULL,
  org_rep_id TEXT REFERENCES public.event_org_reps(id) ON DELETE SET NULL,
  email TEXT NOT NULL DEFAULT '',
  phone TEXT NOT NULL DEFAULT '',
  token TEXT NOT NULL UNIQUE,
  kind TEXT NOT NULL DEFAULT 'attendee'
    CHECK (kind IN ('attendee', 'representative', 'organizer')),
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'sent', 'accepted', 'declined', 'conflict', 'expired')),
  conflict_reason TEXT NOT NULL DEFAULT '',
  sms_status TEXT NOT NULL DEFAULT 'deferred',
  sent_at TIMESTAMPTZ,
  accepted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_invites_event ON public.event_invites (event_id, status);
CREATE INDEX IF NOT EXISTS idx_event_invites_email ON public.event_invites (email);

CREATE TABLE IF NOT EXISTS public.event_badges (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  attendee_id TEXT NOT NULL REFERENCES public.event_attendees(id) ON DELETE CASCADE,
  profile_id TEXT REFERENCES public.profiles(id) ON DELETE SET NULL,
  slug TEXT NOT NULL UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_badges_event ON public.event_badges (event_id);
CREATE INDEX IF NOT EXISTS idx_event_badges_attendee ON public.event_badges (attendee_id);

CREATE TABLE IF NOT EXISTS public.profile_interests (
  id TEXT PRIMARY KEY,
  profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  label TEXT NOT NULL DEFAULT '',
  source TEXT NOT NULL DEFAULT 'preset'
    CHECK (source IN ('preset', 'custom')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_profile_interests_unique
  ON public.profile_interests (profile_id, label);

CREATE TABLE IF NOT EXISTS public.event_products (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  org_id TEXT REFERENCES public.event_orgs(id) ON DELETE SET NULL,
  name TEXT NOT NULL DEFAULT '',
  company TEXT NOT NULL DEFAULT '',
  category TEXT NOT NULL DEFAULT '',
  image_url TEXT NOT NULL DEFAULT '',
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_products_event ON public.event_products (event_id);

CREATE TABLE IF NOT EXISTS public.event_sessions (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  title TEXT NOT NULL DEFAULT '',
  time_label TEXT NOT NULL DEFAULT '',
  venue TEXT NOT NULL DEFAULT '',
  speaker TEXT NOT NULL DEFAULT '',
  speaker_avatar_url TEXT NOT NULL DEFAULT '',
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_sessions_event ON public.event_sessions (event_id);

CREATE TABLE IF NOT EXISTS public.event_floor_zones (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  name TEXT NOT NULL DEFAULT '',
  hall TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  image_url TEXT NOT NULL DEFAULT '',
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_floor_zones_event ON public.event_floor_zones (event_id);

CREATE TABLE IF NOT EXISTS public.event_rooms (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  from_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  to_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  topic TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'accepted', 'declined')),
  meet_time_label TEXT NOT NULL DEFAULT '',
  meet_venue TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_rooms_event ON public.event_rooms (event_id, status);
CREATE INDEX IF NOT EXISTS idx_event_rooms_from ON public.event_rooms (from_profile_id);
CREATE INDEX IF NOT EXISTS idx_event_rooms_to ON public.event_rooms (to_profile_id);

CREATE TABLE IF NOT EXISTS public.event_messages (
  id TEXT PRIMARY KEY,
  room_id TEXT NOT NULL REFERENCES public.event_rooms(id) ON DELETE CASCADE,
  sender_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  body TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_messages_room ON public.event_messages (room_id, created_at);

CREATE TABLE IF NOT EXISTS public.event_taps (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  from_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  to_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  source TEXT NOT NULL DEFAULT 'qr'
    CHECK (source IN ('nfc', 'qr', 'badge')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_taps_event_from ON public.event_taps (event_id, from_profile_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.event_connect_requests (
  id TEXT PRIMARY KEY,
  event_id TEXT REFERENCES public.event_hubs(id) ON DELETE CASCADE,
  from_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  to_profile_id TEXT NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  badge_id TEXT REFERENCES public.event_badges(id) ON DELETE SET NULL,
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'accepted', 'declined')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_connect_to ON public.event_connect_requests (to_profile_id, status);
CREATE UNIQUE INDEX IF NOT EXISTS idx_event_connect_pair
  ON public.event_connect_requests (from_profile_id, to_profile_id, COALESCE(event_id, ''));

CREATE TABLE IF NOT EXISTS public.event_activity (
  id TEXT PRIMARY KEY,
  event_id TEXT REFERENCES public.event_hubs(id) ON DELETE SET NULL,
  profile_id TEXT REFERENCES public.profiles(id) ON DELETE SET NULL,
  action TEXT NOT NULL DEFAULT '',
  detail TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_event_activity_event ON public.event_activity (event_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.app_activity (
  id TEXT PRIMARY KEY,
  profile_id TEXT REFERENCES public.profiles(id) ON DELETE SET NULL,
  action TEXT NOT NULL DEFAULT '',
  detail TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_app_activity_created ON public.app_activity (created_at DESC);

ALTER TABLE public.event_hubs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_organizers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_orgs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_org_reps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_attendees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_invites ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_badges ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profile_interests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_floor_zones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_taps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_connect_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_activity ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_activity ENABLE ROW LEVEL SECURITY;

GRANT ALL ON TABLE public.event_hubs TO service_role;
GRANT ALL ON TABLE public.event_organizers TO service_role;
GRANT ALL ON TABLE public.event_orgs TO service_role;
GRANT ALL ON TABLE public.event_org_reps TO service_role;
GRANT ALL ON TABLE public.event_attendees TO service_role;
GRANT ALL ON TABLE public.event_invites TO service_role;
GRANT ALL ON TABLE public.event_badges TO service_role;
GRANT ALL ON TABLE public.profile_interests TO service_role;
GRANT ALL ON TABLE public.event_products TO service_role;
GRANT ALL ON TABLE public.event_sessions TO service_role;
GRANT ALL ON TABLE public.event_floor_zones TO service_role;
GRANT ALL ON TABLE public.event_rooms TO service_role;
GRANT ALL ON TABLE public.event_messages TO service_role;
GRANT ALL ON TABLE public.event_taps TO service_role;
GRANT ALL ON TABLE public.event_connect_requests TO service_role;
GRANT ALL ON TABLE public.event_activity TO service_role;
GRANT ALL ON TABLE public.app_activity TO service_role;

INSERT INTO public.event_hubs (id, slug, name, venue, starts_at, ends_at, date_label, blurb, image_url, status)
VALUES
  ('evt_africa_tech', 'africa-tech-summit', 'Africa Tech Summit', 'KICC, Nairobi', '2026-03-12', '2026-03-14', '12-14 Mar 2026', 'Connect with sponsors, exhibitors, investors, and partners across African tech.', 'https://images.unsplash.com/photo-1540575467063-178a50c2df87?w=1200&q=80', 'published'),
  ('evt_ea_trade', 'east-africa-trade-expo', 'East Africa Trade Expo', 'Sarit Centre, Nairobi', '2026-05-05', '2026-05-07', '5-7 May 2026', 'B2B matchmaking for manufacturers, distributors, and growth-stage buyers.', 'https://images.unsplash.com/photo-1511578314322-379afb476865?w=1200&q=80', 'published'),
  ('evt_fintech', 'fintech-connect', 'Fintech Connect Africa', 'Radisson Blu, Nairobi', '2026-06-18', '2026-06-19', '18-19 Jun 2026', 'Meet founders, banks, and investors shaping the next wave of payments.', 'https://images.unsplash.com/photo-1556761175-5973dc0f32e7?w=1200&q=80', 'published'),
  ('evt_green', 'green-energy-forum', 'Green Energy Forum', 'Safari Park Hotel', '2026-09-02', '2026-09-03', '2-3 Sep 2026', 'Discover products, services, and partners in renewable energy and climate tech.', 'https://images.unsplash.com/photo-1492684223066-81342ee5ff30?w=1200&q=80', 'published'),
  ('evt_nicsc', 'nicsc-2027', 'Namibia International Cybersecurity Conference', 'Windhoek, Namibia', '2027-04-21', '2027-04-23', '21-23 Apr 2027', 'EOIs open for speakers, sponsors, exhibitors, and delegates at Namibia''s premier cybersecurity gathering.', 'https://www.dstech.com.na/assets/custom/images/cyber-conference/flyers/flyer-1.jpeg', 'published')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.event_sessions (id, event_id, title, time_label, venue, speaker, sort_order)
SELECT 'ses_' || e.id || '_1', e.id, 'Opening keynote: Building for scale', 'Day 1 · 09:00', 'Main Hall', 'Event hosts', 1
FROM public.event_hubs e
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.event_floor_zones (id, event_id, name, hall, note, sort_order)
SELECT 'zone_' || e.id || '_1', e.id, 'Registration and badges', 'Lobby', 'Open from 08:00', 1
FROM public.event_hubs e
ON CONFLICT (id) DO NOTHING;
