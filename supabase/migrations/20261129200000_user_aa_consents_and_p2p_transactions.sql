CREATE TABLE public.user_aa_consents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  aa_handle text NOT NULL CHECK (char_length(btrim(aa_handle)) BETWEEN 2 AND 100),
  consent_id text NOT NULL UNIQUE CHECK (char_length(btrim(consent_id)) BETWEEN 3 AND 100),
  status text NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'ACTIVE', 'EXPIRED', 'REVOKED')),
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX user_aa_consents_user_id_idx ON public.user_aa_consents (user_id);
CREATE INDEX user_aa_consents_status_idx ON public.user_aa_consents (status);

ALTER TABLE public.user_aa_consents ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.user_aa_consents FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.user_aa_consents TO authenticated;
GRANT ALL ON TABLE public.user_aa_consents TO service_role;

CREATE POLICY "Users read own aa consents"
  ON public.user_aa_consents
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid() OR public.has_role(auth.uid(), 'admin'));

CREATE POLICY "Users create own aa consents"
  ON public.user_aa_consents
  FOR INSERT
  TO authenticated
  WITH CHECK (user_id = auth.uid() AND status = 'PENDING');

CREATE POLICY "Users update own aa consents"
  ON public.user_aa_consents
  FOR UPDATE
  TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());


CREATE TABLE public.p2p_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  sender_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  receiver_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  expected_amount numeric(12, 2) NOT NULL CHECK (expected_amount > 0 AND expected_amount <= 10000000),
  extracted_utr text NOT NULL UNIQUE CHECK (char_length(btrim(extracted_utr)) BETWEEN 6 and 50),
  screenshot_url text NOT NULL CHECK (char_length(btrim(screenshot_url)) BETWEEN 1 and 1000),
  status text NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'VERIFIED', 'REJECTED', 'DISPUTED')),
  verified_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT p2p_transactions_not_self_check CHECK (sender_id <> receiver_id)
);

CREATE INDEX p2p_transactions_sender_id_idx ON public.p2p_transactions (sender_id);
CREATE INDEX p2p_transactions_receiver_id_idx ON public.p2p_transactions (receiver_id);
CREATE INDEX p2p_transactions_status_idx ON public.p2p_transactions (status);

ALTER TABLE public.p2p_transactions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.p2p_transactions FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON TABLE public.p2p_transactions TO authenticated;
GRANT ALL ON TABLE public.p2p_transactions TO service_role;

CREATE POLICY "Users read own p2p transactions"
  ON public.p2p_transactions
  FOR SELECT
  TO authenticated
  USING (sender_id = auth.uid() OR receiver_id = auth.uid() OR public.has_role(auth.uid(), 'admin'));

CREATE POLICY "Users create own p2p transactions"
  ON public.p2p_transactions
  FOR INSERT
  TO authenticated
  WITH CHECK (sender_id = auth.uid() AND status = 'PENDING' AND verified_at IS NULL);

NOTIFY pgrst, 'reload schema';
