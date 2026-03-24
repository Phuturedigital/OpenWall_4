/*
  # Production Readiness Migration

  Ensures all columns referenced in the application code exist, adds missing
  data-integrity constraints, and tightens security.

  Changes:
  1. Ensure notes.area and notes.work_mode columns exist
  2. Ensure profiles.display_name column exists
  3. Add CHECK constraints for budget and amount values
  4. Add index for notes.area searches
  5. Ensure welcome_emails_sent RLS is correct
  6. Add constraint to prevent negative budget on notes
*/

-- =============================================
-- 1. NOTES: ensure area and work_mode columns
-- =============================================

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'notes' AND column_name = 'area'
  ) THEN
    ALTER TABLE notes ADD COLUMN area text;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'notes' AND column_name = 'work_mode'
  ) THEN
    ALTER TABLE notes ADD COLUMN work_mode text
      CHECK (work_mode IN ('on-site', 'remote', 'both', 'either'));
  END IF;
END $$;

-- =============================================
-- 2. PROFILES: ensure all app-used columns exist
-- =============================================

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'profiles' AND column_name = 'company_name'
  ) THEN
    ALTER TABLE profiles ADD COLUMN company_name text;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'profiles' AND column_name = 'area'
  ) THEN
    ALTER TABLE profiles ADD COLUMN area text;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'profiles' AND column_name = 'intent'
  ) THEN
    ALTER TABLE profiles ADD COLUMN intent text DEFAULT 'offer_services'
      CHECK (intent IN ('offer_services', 'post_request'));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'profiles' AND column_name = 'discovery_preference'
  ) THEN
    ALTER TABLE profiles ADD COLUMN discovery_preference text DEFAULT 'my_city'
      CHECK (discovery_preference IN ('near_me', 'my_city', 'anywhere'));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'profiles' AND column_name = 'service_category'
  ) THEN
    ALTER TABLE profiles ADD COLUMN service_category text;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'profiles' AND column_name = 'services_offered'
  ) THEN
    ALTER TABLE profiles ADD COLUMN services_offered text[];
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'profiles' AND column_name = 'work_mode'
  ) THEN
    ALTER TABLE profiles ADD COLUMN work_mode text;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'profiles' AND column_name = 'help_needed'
  ) THEN
    ALTER TABLE profiles ADD COLUMN help_needed text[];
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_name = 'profiles' AND column_name = 'updated_at'
  ) THEN
    ALTER TABLE profiles ADD COLUMN updated_at timestamptz DEFAULT now();
  END IF;
END $$;

-- =============================================
-- 3. DATA INTEGRITY CONSTRAINTS
-- =============================================

-- Budget must be positive (in cents)
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'notes_budget_positive'
  ) THEN
    ALTER TABLE notes ADD CONSTRAINT notes_budget_positive
      CHECK (budget IS NULL OR budget > 0);
  END IF;
END $$;

-- Transaction amount must be positive (in cents)
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'transactions_amount_positive'
  ) THEN
    ALTER TABLE transactions ADD CONSTRAINT transactions_amount_positive
      CHECK (amount > 0);
  END IF;
END $$;

-- =============================================
-- 4. ADDITIONAL INDEXES
-- =============================================

CREATE INDEX IF NOT EXISTS idx_notes_area
  ON notes(area) WHERE status = 'open' AND area IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_notes_work_mode
  ON notes(work_mode) WHERE status = 'open' AND work_mode IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_profiles_intent
  ON profiles(intent) WHERE intent IS NOT NULL;

-- =============================================
-- 5. WELCOME EMAILS SENT TABLE - ensure it exists
-- =============================================

CREATE TABLE IF NOT EXISTS welcome_emails_sent (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  sent_at timestamptz DEFAULT now() NOT NULL,
  UNIQUE(user_id)
);

ALTER TABLE welcome_emails_sent ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own welcome email status" ON welcome_emails_sent;
CREATE POLICY "Users can view own welcome email status"
  ON welcome_emails_sent FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS "System can insert welcome email records" ON welcome_emails_sent;
CREATE POLICY "System can insert welcome email records"
  ON welcome_emails_sent FOR INSERT
  TO authenticated
  WITH CHECK (user_id = auth.uid());

-- =============================================
-- 6. UPDATE updated_at TRIGGER ON PROFILES
-- =============================================

CREATE OR REPLACE FUNCTION update_profiles_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profiles_updated_at_trigger ON profiles;
CREATE TRIGGER profiles_updated_at_trigger
  BEFORE UPDATE ON profiles
  FOR EACH ROW
  EXECUTE FUNCTION update_profiles_updated_at();
