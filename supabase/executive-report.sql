BEGIN;
CREATE OR REPLACE FUNCTION public.aihub_executive_metrics() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE owner uuid; day_start timestamptz; result jsonb;
BEGIN
 SELECT owner_id INTO STRICT owner FROM aihub_private.settings WHERE singleton;
 IF auth.uid() IS DISTINCT FROM owner THEN RAISE EXCEPTION 'Acesso negado'; END IF;
 day_start := date_trunc('day',now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo';
 SELECT jsonb_build_object(
 'total',(SELECT count(*) FROM public.aihub_records WHERE user_id=owner),
 'new_today',(SELECT count(*) FROM public.aihub_records WHERE user_id=owner AND created_at>=day_start),
 'sources',(SELECT count(*) FROM aihub_private.radar_sources WHERE enabled),
 'radar_checks',(SELECT count(*) FROM aihub_private.radar_log WHERE ran_at>=day_start),
 'radar_errors',(SELECT count(*) FROM aihub_private.radar_log WHERE ran_at>=day_start AND detail<>'OK'),
 'radar_inserted',(SELECT coalesce(sum(inserted),0) FROM aihub_private.radar_log WHERE ran_at>=day_start),
 'notion_sent',(SELECT count(*) FROM aihub_private.notion_sync s JOIN public.aihub_records r ON r.id=s.record_id WHERE r.user_id=owner AND s.state='sent'),
 'notion_sent_today',(SELECT count(*) FROM aihub_private.notion_sync s JOIN public.aihub_records r ON r.id=s.record_id WHERE r.user_id=owner AND s.state='sent' AND s.attempted_at>=day_start),
 'notion_pending',(SELECT count(*) FROM public.aihub_records r WHERE r.user_id=owner AND NOT EXISTS(SELECT 1 FROM aihub_private.notion_sync s WHERE s.record_id=r.id AND s.state='sent')),
 'notion_errors',(SELECT count(*) FROM aihub_private.notion_sync s JOIN public.aihub_records r ON r.id=s.record_id WHERE r.user_id=owner AND s.state IN ('retry','blocked','uncertain')),
 'cron',(SELECT coalesce(jsonb_agg(to_jsonb(j)),'[]'::jsonb) FROM (SELECT jobname,active,schedule FROM cron.job WHERE jobname IN ('aihub-official-radar-daily','aihub-notion-daily')) j)
 ) INTO result;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.aihub_executive_metrics() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.aihub_executive_metrics() TO authenticated;
COMMIT;