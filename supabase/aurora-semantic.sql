BEGIN;
CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA extensions;
CREATE TABLE IF NOT EXISTS public.aihub_embeddings (
 record_id uuid PRIMARY KEY REFERENCES public.aihub_records(id) ON DELETE CASCADE,
 user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
 fingerprint text NOT NULL,
 embedding extensions.vector(384) NOT NULL
);
ALTER TABLE public.aihub_embeddings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.aihub_embeddings FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.aihub_embeddings TO authenticated;
DROP POLICY IF EXISTS aihub_embedding_owner ON public.aihub_embeddings;
CREATE POLICY aihub_embedding_owner ON public.aihub_embeddings FOR ALL TO authenticated USING(user_id=(SELECT auth.uid())) WITH CHECK(user_id=(SELECT auth.uid()) AND EXISTS(SELECT 1 FROM public.aihub_records r WHERE r.id=record_id AND r.user_id=(SELECT auth.uid())));
CREATE OR REPLACE FUNCTION public.aihub_embedding_pending(batch_size integer DEFAULT 8)
RETURNS TABLE(id uuid,title text,category text,content text,fingerprint text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT r.id,r.title::text,r.category::text,left(r.content,2000),md5(jsonb_build_array(r.title,r.category,r.content)::text)
 FROM public.aihub_records r LEFT JOIN public.aihub_embeddings e ON e.record_id=r.id
 WHERE r.user_id=auth.uid() AND (e.record_id IS NULL OR e.fingerprint<>md5(jsonb_build_array(r.title,r.category,r.content)::text))
 ORDER BY r.id LIMIT greatest(1,least(batch_size,12))
$$;
CREATE OR REPLACE FUNCTION public.aihub_embedding_metrics() RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT jsonb_build_object('total',count(*),'indexed',count(*) FILTER(WHERE e.fingerprint=md5(jsonb_build_array(r.title,r.category,r.content)::text)))
 FROM public.aihub_records r LEFT JOIN public.aihub_embeddings e ON e.record_id=r.id WHERE r.user_id=auth.uid()
$$;
CREATE OR REPLACE FUNCTION public.aihub_semantic_match(query_embedding extensions.vector(384),match_count integer DEFAULT 8)
RETURNS TABLE(id uuid,similarity double precision)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT r.id,1-(e.embedding OPERATOR(extensions.<=>) query_embedding)
 FROM public.aihub_records r JOIN public.aihub_embeddings e ON e.record_id=r.id
 WHERE r.user_id=auth.uid() AND e.fingerprint=md5(jsonb_build_array(r.title,r.category,r.content)::text)
 ORDER BY e.embedding OPERATOR(extensions.<=>) query_embedding LIMIT greatest(1,least(match_count,20))
$$;
REVOKE ALL ON FUNCTION public.aihub_embedding_pending(integer),public.aihub_embedding_metrics(),public.aihub_semantic_match(extensions.vector,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.aihub_embedding_pending(integer),public.aihub_embedding_metrics(),public.aihub_semantic_match(extensions.vector,integer) TO authenticated;
COMMIT;