BEGIN;
CREATE OR REPLACE FUNCTION public.aihub_provider_daily(p_days integer DEFAULT 7)
RETURNS TABLE(day date,provider text,requests bigint,successes bigint,failures bigint,avg_success_ms numeric)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 WITH bounds AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS today, greatest(1,least(coalesce(p_days,7),30)) AS days),
 dates AS (SELECT b.today-g.n AS day FROM bounds b CROSS JOIN LATERAL generate_series(0,b.days-1) g(n)),
 agg AS (SELECT (m.created_at AT TIME ZONE 'America/Sao_Paulo')::date AS day,m.provider,count(*) AS requests,count(*) FILTER(WHERE m.outcome='success') AS successes,count(*) FILTER(WHERE m.outcome<>'success') AS failures,round(avg(m.latency_ms) FILTER(WHERE m.outcome='success')) AS avg_success_ms FROM public.aihub_provider_metrics m CROSS JOIN bounds b WHERE m.user_id=auth.uid() AND m.created_at >= ((b.today-(b.days-1))::timestamp AT TIME ZONE 'America/Sao_Paulo') AND m.created_at<=now() GROUP BY 1,2)
 SELECT d.day,p.provider,coalesce(a.requests,0),coalesce(a.successes,0),coalesce(a.failures,0),a.avg_success_ms FROM dates d CROSS JOIN (VALUES ('groq'::text),('gemini'::text)) p(provider) LEFT JOIN agg a ON a.day=d.day AND a.provider=p.provider ORDER BY d.day,p.provider
$$;
REVOKE ALL ON FUNCTION public.aihub_provider_daily(integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.aihub_provider_daily(integer) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
