CREATE TABLE public.support_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES public.profiles(id) ON DELETE CASCADE,
  issue_type text NOT NULL CHECK (issue_type IN ('deposit', 'withdrawal')),
  transaction_reference text,
  description text NOT NULL CHECK (char_length(btrim(description)) BETWEEN 10 AND 1000),
  status text NOT NULL DEFAULT 'submitted'
    CHECK (status IN ('submitted', 'in_review', 'resolved', 'rejected')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT support_reports_reference_length CHECK (
    transaction_reference IS NULL
    OR char_length(btrim(transaction_reference)) BETWEEN 1 AND 100
  )
);

CREATE INDEX support_reports_user_created_at_idx
  ON public.support_reports (user_id, created_at DESC);

ALTER TABLE public.support_reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.support_reports FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON TABLE public.support_reports TO authenticated;

CREATE POLICY "Users and admins can read support reports"
  ON public.support_reports
  FOR SELECT
  TO authenticated
  USING (user_id = auth.uid() OR public.has_role(auth.uid(), 'admin'));

CREATE POLICY "Users can submit their own support reports"
  ON public.support_reports
  FOR INSERT
  TO authenticated
  WITH CHECK (user_id = auth.uid() AND status = 'submitted');

NOTIFY pgrst, 'reload schema';
