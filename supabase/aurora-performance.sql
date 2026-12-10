BEGIN;
CREATE TABLE IF NOT EXISTS public.aihub_provider_metrics (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
 created_at timestamptz NOT NULL DEFAULT now(),
 provider text NOT NULL CHECK(provider IN ('groq','gemini')),
 mode text NOT NULL CHECK(mode IN ('chat','compare','troubleshooting','skill_factory','prompt_factory')),
 outcome text NOT NULL CHECK(outcome IN ('success','http_error','network_error','empty_response')),
 http_status integer CHECK(http_status BETWEEN 100 AND 599),
 latency_ms integer NOT NULL CHECK(latency_ms BETWEEN 0 AND 300000)
);
ALTER TABLE public.aihub_provider_metrics ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.aihub_provider_metrics FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT ON public.aihub_provider_metrics TO authenticated;
DROP POLICY IF EXISTS aihub_metrics_read ON public.aihub_provider_metrics;
DROP POLICY IF EXISTS aihub_metrics_insert ON public.aihub_provider_metrics;
CREATE POLICY aihub_metrics_read ON public.aihub_provider_metrics FOR SELECT TO authenticated USING(user_id=(SELECT auth.uid()));
CREATE POLICY aihub_metrics_insert ON public.aihub_provider_metrics FOR INSERT TO authenticated WITH CHECK(user_id=(SELECT auth.uid()));
CREATE INDEX IF NOT EXISTS aihub_provider_metrics_date ON public.aihub_provider_metrics(user_id,created_at DESC);
CREATE OR REPLACE FUNCTION public.aihub_provider_summary(p_days integer DEFAULT 7)
RETURNS TABLE(provider text,requests bigint,successes bigint,failures bigint,avg_success_ms numeric,p95_success_ms double precision,last_at timestamptz)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT m.provider,count(*),count(*) FILTER(WHERE outcome='success'),count(*) FILTER(WHERE outcome<>'success'),
 round(avg(latency_ms) FILTER(WHERE outcome='success')),percentile_cont(0.95) WITHIN GROUP(ORDER BY latency_ms) FILTER(WHERE outcome='success'),max(created_at)
 FROM public.aihub_provider_metrics m WHERE m.user_id=auth.uid() AND created_at>=now()-make_interval(days=>greatest(1,least(coalesce(p_days,7),30))) GROUP BY m.provider
$$;
REVOKE ALL ON FUNCTION public.aihub_provider_summary(integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.aihub_provider_summary(integer) TO authenticated;
COMMIT;
