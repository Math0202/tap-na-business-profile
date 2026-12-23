-- App-only profiles get a long public slug that cannot collide with 6-character NFC card slugs.
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS app_share_slug TEXT NOT NULL DEFAULT '';
CREATE UNIQUE INDEX IF NOT EXISTS idx_profiles_app_share_slug
  ON public.profiles (app_share_slug)
  WHERE app_share_slug <> '';
