BEGIN;
CREATE OR REPLACE FUNCTION public.aihub_automation_status()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE owner uuid; result jsonb;
BEGIN
 SELECT owner_id INTO STRICT owner FROM aihub_private.settings WHERE singleton;
 IF auth.uid() IS DISTINCT FROM owner THEN RAISE EXCEPTION 'Acesso negado'; END IF;
 SELECT jsonb_build_object(
 'jobs',(SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.jobname),'[]'::jsonb) FROM (
 SELECT j.jobname,j.active,j.schedule,r.status AS last_status,r.start_time,r.end_time
 FROM cron.job j LEFT JOIN LATERAL (SELECT d.status,d.start_time,d.end_time FROM cron.job_run_details d WHERE d.jobid=j.jobid ORDER BY d.start_time DESC NULLS LAST,d.runid DESC LIMIT 1) r ON true
 WHERE j.jobname IN ('aihub-official-radar-daily','aihub-notion-daily','aihub-index-daily')) t),
 'index_last',(SELECT to_jsonb(i) FROM (SELECT ran_at,indexed,failed FROM aihub_private.index_job_log ORDER BY ran_at DESC,id DESC LIMIT 1) i),
 'radar_last',(SELECT max(ran_at) FROM aihub_private.radar_log),
 'notion_last_sent',(SELECT max(s.attempted_at) FROM aihub_private.notion_sync s JOIN public.aihub_records r ON r.id=s.record_id WHERE r.user_id=owner AND s.state='sent')
 ) INTO result;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.aihub_automation_status() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.aihub_automation_status() TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
