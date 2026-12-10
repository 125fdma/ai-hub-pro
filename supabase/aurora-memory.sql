BEGIN;
CREATE TABLE IF NOT EXISTS public.aihub_chat_history (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
 conversation_id uuid NOT NULL,
 question text NOT NULL CHECK(char_length(question) BETWEEN 1 AND 1200),
 answer text NOT NULL CHECK(char_length(answer) BETWEEN 1 AND 60000),
 provider text NOT NULL CHECK(provider IN ('groq','gemini','openai')),
 model text NOT NULL DEFAULT '',
 sources jsonb NOT NULL DEFAULT '[]'::jsonb CHECK(jsonb_typeof(sources)='array'),
 created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.aihub_chat_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.aihub_chat_history FROM PUBLIC, anon, authenticated;
GRANT SELECT,INSERT,DELETE ON public.aihub_chat_history TO authenticated;
DROP POLICY IF EXISTS aihub_history_owner_select ON public.aihub_chat_history;
DROP POLICY IF EXISTS aihub_history_owner_insert ON public.aihub_chat_history;
DROP POLICY IF EXISTS aihub_history_owner_delete ON public.aihub_chat_history;
CREATE POLICY aihub_history_owner_select ON public.aihub_chat_history FOR SELECT TO authenticated USING ((SELECT auth.uid())=user_id);
CREATE POLICY aihub_history_owner_insert ON public.aihub_chat_history FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid())=user_id);
CREATE POLICY aihub_history_owner_delete ON public.aihub_chat_history FOR DELETE TO authenticated USING ((SELECT auth.uid())=user_id);
CREATE INDEX IF NOT EXISTS aihub_history_user_date ON public.aihub_chat_history(user_id,created_at DESC);
CREATE INDEX IF NOT EXISTS aihub_history_conversation ON public.aihub_chat_history(user_id,conversation_id,created_at);
COMMIT;