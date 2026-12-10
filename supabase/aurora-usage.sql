BEGIN;
ALTER TABLE public.aihub_provider_metrics ADD COLUMN IF NOT EXISTS input_tokens bigint CHECK(input_tokens>=0), ADD COLUMN IF NOT EXISTS output_tokens bigint CHECK(output_tokens>=0), ADD COLUMN IF NOT EXISTS total_tokens bigint CHECK(total_tokens>=0);
CREATE TABLE IF NOT EXISTS public.aihub_usage_limits (
 user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
 provider text NOT NULL CHECK(provider IN ('groq','gemini')),
 daily_requests integer NOT NULL DEFAULT 50 CHECK(daily_requests BETWEEN 1 AND 10000),
 PRIMARY KEY(user_id,provider)
);
ALTER TABLE public.aihub_usage_limits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.aihub_usage_limits FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE ON public.aihub_usage_limits TO authenticated;
DROP POLICY IF EXISTS aihub_usage_owner ON public.aihub_usage_limits;
CREATE POLICY aihub_usage_owner ON public.aihub_usage_limits FOR ALL TO authenticated USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
CREATE TABLE IF NOT EXISTS public.aihub_usage_reservations (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
 provider text NOT NULL CHECK(provider IN ('groq','gemini')),
 created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.aihub_usage_reservations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.aihub_usage_reservations FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT ON public.aihub_usage_reservations TO authenticated;
DROP POLICY IF EXISTS aihub_usage_reservation_owner ON public.aihub_usage_reservations;
CREATE POLICY aihub_usage_reservation_owner ON public.aihub_usage_reservations FOR ALL TO authenticated USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
CREATE INDEX IF NOT EXISTS aihub_usage_reservation_date ON public.aihub_usage_reservations(user_id,provider,created_at);
CREATE OR REPLACE FUNCTION public.aihub_usage_reserve(p_provider text)
RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); n bigint; lim integer; start_day timestamptz;
BEGIN
 IF uid IS NULL OR p_provider NOT IN ('groq','gemini') THEN RETURN false; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(uid::text||':'||p_provider,0));
 start_day:=date_trunc('day',now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo';
 SELECT daily_requests INTO lim FROM public.aihub_usage_limits WHERE user_id=uid AND provider=p_provider;
 SELECT count(*) INTO n FROM public.aihub_usage_reservations WHERE user_id=uid AND provider=p_provider AND created_at>=start_day;
 IF n>=coalesce(lim,50) THEN RETURN false; END IF;
 INSERT INTO public.aihub_usage_reservations(provider) VALUES(p_provider);
 RETURN true;
END $$;
CREATE OR REPLACE FUNCTION public.aihub_usage_summary()
RETURNS TABLE(provider text,daily_limit integer,attempts_today bigint,input_tokens bigint,output_tokens bigint,total_tokens bigint,reported_calls bigint)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 WITH d AS (SELECT date_trunc('day',now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo' AS start_day)
 SELECT p.provider,coalesce(l.daily_requests,50),
 (SELECT count(*) FROM public.aihub_usage_reservations r,d WHERE r.user_id=auth.uid() AND r.provider=p.provider AND r.created_at>=d.start_day),
 (SELECT sum(m.input_tokens)::bigint FROM public.aihub_provider_metrics m,d WHERE m.user_id=auth.uid() AND m.provider=p.provider AND m.created_at>=d.start_day),
 (SELECT sum(m.output_tokens)::bigint FROM public.aihub_provider_metrics m,d WHERE m.user_id=auth.uid() AND m.provider=p.provider AND m.created_at>=d.start_day),
 (SELECT sum(m.total_tokens)::bigint FROM public.aihub_provider_metrics m,d WHERE m.user_id=auth.uid() AND m.provider=p.provider AND m.created_at>=d.start_day),
 (SELECT count(*) FROM public.aihub_provider_metrics m,d WHERE m.user_id=auth.uid() AND m.provider=p.provider AND m.created_at>=d.start_day AND m.total_tokens IS NOT NULL)
 FROM (VALUES ('groq'::text),('gemini'::text)) p(provider) LEFT JOIN public.aihub_usage_limits l ON l.provider=p.provider AND l.user_id=auth.uid()
$$;
REVOKE ALL ON FUNCTION public.aihub_usage_reserve(text),public.aihub_usage_summary() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.aihub_usage_reserve(text),public.aihub_usage_summary() TO authenticated;
COMMIT;