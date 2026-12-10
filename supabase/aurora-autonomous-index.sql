-- Run after aurora-semantic.sql and deploy aihub-index-job with JWT verification OFF.
-- The dedicated random secret is mandatory; never use a service-role key as the job secret.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pg_cron;
CREATE EXTENSION IF NOT EXISTS pg_net;
CREATE TABLE IF NOT EXISTS aihub_private.index_job_log (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 ran_at timestamptz NOT NULL DEFAULT now(), indexed integer NOT NULL, failed integer NOT NULL
);
CREATE OR REPLACE FUNCTION public.aihub_job_pending()
RETURNS TABLE(id uuid,title text,category text,content text,fingerprint text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT r.id,r.title::text,r.category::text,left(r.content,2000),md5(jsonb_build_array(r.title,r.category,r.content)::text)
 FROM public.aihub_records r JOIN aihub_private.settings s ON s.singleton AND s.owner_id=r.user_id
 LEFT JOIN public.aihub_embeddings e ON e.record_id=r.id
 WHERE e.record_id IS NULL OR e.fingerprint<>md5(jsonb_build_array(r.title,r.category,r.content)::text)
 ORDER BY r.id LIMIT 8
$$;
CREATE OR REPLACE FUNCTION public.aihub_job_store(p_id uuid,p_fingerprint text,p_embedding extensions.vector(384))
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 INSERT INTO public.aihub_embeddings(record_id,user_id,fingerprint,embedding)
 SELECT r.id,r.user_id,p_fingerprint,p_embedding
 FROM public.aihub_records r JOIN aihub_private.settings s ON s.singleton AND s.owner_id=r.user_id
 WHERE r.id=p_id AND md5(jsonb_build_array(r.title,r.category,r.content)::text)=p_fingerprint
 ON CONFLICT(record_id) DO UPDATE SET fingerprint=EXCLUDED.fingerprint,embedding=EXCLUDED.embedding,user_id=EXCLUDED.user_id;
 RETURN FOUND;
END $$;
CREATE OR REPLACE FUNCTION public.aihub_job_log(p_indexed integer,p_failed integer)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 INSERT INTO aihub_private.index_job_log(indexed,failed) VALUES(p_indexed,p_failed)
$$;
REVOKE ALL ON FUNCTION public.aihub_job_pending(),public.aihub_job_store(uuid,text,extensions.vector),public.aihub_job_log(integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.aihub_job_pending(),public.aihub_job_store(uuid,text,extensions.vector),public.aihub_job_log(integer,integer) TO service_role;
CREATE OR REPLACE FUNCTION aihub_private.enqueue_index_job()
RETURNS bigint LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE job_secret text;
BEGIN
 SELECT decrypted_secret INTO STRICT job_secret FROM vault.decrypted_secrets WHERE name='aihub_index_job_secret';
 IF job_secret IS NULL OR length(job_secret)<32 THEN RAISE EXCEPTION 'Configure a dedicated index job secret in Vault'; END IF;
 RETURN net.http_post(url:='https://trazoxmgeodchizqcpzi.supabase.co/functions/v1/aihub-index-job',
 headers:=jsonb_build_object('Content-Type','application/json','x-aihub-job-secret',job_secret),
 body:='{}'::jsonb,timeout_milliseconds:=120000);
END $$;
REVOKE ALL ON FUNCTION aihub_private.enqueue_index_job() FROM PUBLIC,anon,authenticated;
COMMIT;
-- Test separately, AFTER configuring the same secret in Vault and Edge secrets:
-- SELECT aihub_private.enqueue_index_job();
-- SELECT ran_at,indexed,failed FROM aihub_private.index_job_log ORDER BY id DESC LIMIT 10;
-- Only after successful test, enable daily processing (06:15 Brasília, 09:15 UTC):
-- SELECT cron.schedule('aihub-index-daily','15 9 * * *','SELECT aihub_private.enqueue_index_job();');
-- Disable: SELECT cron.unschedule('aihub-index-daily');
