-- AI Hub Pro: private version history, non-destructive installation
BEGIN;
CREATE TABLE IF NOT EXISTS public.aihub_record_history (
 version_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL REFERENCES auth.users(id),
 record_id uuid NOT NULL,
 operation text NOT NULL CHECK(operation IN ('UPDATE','DELETE')),
 snapshot jsonb NOT NULL,
 archived_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.aihub_record_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.aihub_record_history FROM anon, authenticated;
GRANT SELECT ON public.aihub_record_history TO authenticated;
DROP POLICY IF EXISTS aihub_history_owner ON public.aihub_record_history;
CREATE POLICY aihub_history_owner ON public.aihub_record_history FOR SELECT TO authenticated USING (auth.uid()=user_id);
CREATE INDEX IF NOT EXISTS aihub_history_owner_idx ON public.aihub_record_history(user_id, archived_at DESC);
CREATE OR REPLACE FUNCTION public.aihub_archive_record() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 INSERT INTO public.aihub_record_history(user_id,record_id,operation,snapshot) VALUES(OLD.user_id,OLD.id,TG_OP,to_jsonb(OLD));
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END; $$;
REVOKE ALL ON FUNCTION public.aihub_archive_record() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS aihub_archive ON public.aihub_records;
CREATE TRIGGER aihub_archive BEFORE UPDATE OR DELETE ON public.aihub_records FOR EACH ROW EXECUTE FUNCTION public.aihub_archive_record();
CREATE OR REPLACE FUNCTION public.aihub_restore_version(p_version uuid) RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE h public.aihub_record_history%ROWTYPE;
BEGIN
 SELECT * INTO h FROM public.aihub_record_history WHERE version_id=p_version AND user_id=auth.uid();
 IF NOT FOUND THEN RAISE EXCEPTION 'Versão não encontrada'; END IF;
 INSERT INTO public.aihub_records(id,user_id,title,category,content,source_url,status,updated_at)
 VALUES(h.record_id,auth.uid(),h.snapshot->>'title',h.snapshot->>'category',h.snapshot->>'content',h.snapshot->>'source_url',h.snapshot->>'status',now())
 ON CONFLICT(id) DO UPDATE SET title=EXCLUDED.title,category=EXCLUDED.category,content=EXCLUDED.content,source_url=EXCLUDED.source_url,status=EXCLUDED.status,updated_at=now()
 WHERE public.aihub_records.user_id=auth.uid();
 RETURN h.record_id;
END; $$;
REVOKE ALL ON FUNCTION public.aihub_restore_version(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.aihub_restore_version(uuid) TO authenticated;
COMMIT;