-- AI Hub Pro: daily official release radar. Run as project SQL administrator.
BEGIN;
CREATE EXTENSION IF NOT EXISTS http WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_cron;
CREATE SCHEMA IF NOT EXISTS aihub_private;
REVOKE ALL ON SCHEMA aihub_private FROM PUBLIC, anon, authenticated;
CREATE TABLE IF NOT EXISTS aihub_private.settings (
 singleton boolean PRIMARY KEY CHECK(singleton),
 owner_id uuid NOT NULL REFERENCES auth.users(id)
);
DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM aihub_private.settings) THEN
  IF (SELECT count(*) FROM auth.users) <> 1 THEN
   RAISE EXCEPTION 'A instalação automática requer exatamente um usuário. Defina o proprietário explicitamente.';
  END IF;
  INSERT INTO aihub_private.settings SELECT true,id FROM auth.users;
 END IF;
END $$;
CREATE TABLE IF NOT EXISTS aihub_private.radar_log (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 ran_at timestamptz DEFAULT now(),
 source text NOT NULL,
 inserted integer NOT NULL DEFAULT 0,
 detail text NOT NULL
);
CREATE OR REPLACE FUNCTION aihub_private.collect_releases()
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE
 owner uuid; repo text; resp extensions.http_response; item jsonb;
 link text; title_text text; n integer; affected integer; rid uuid;
BEGIN
 IF NOT pg_try_advisory_xact_lock(174052026) THEN RETURN; END IF;
 SELECT owner_id INTO STRICT owner FROM aihub_private.settings WHERE singleton;
 PERFORM set_config('http.curlopt_timeout_msec','5000',true);
 PERFORM set_config('http.curlopt_useragent','AI-Hub-Pro-Release-Radar/1.0',true);
 FOREACH repo IN ARRAY ARRAY['PowerShell/PowerShell','microsoft/winget-cli','microsoft/vscode','ollama/ollama','modelcontextprotocol/typescript-sdk','openai/openai-python'] LOOP
  n:=0;
  BEGIN
   SELECT * INTO resp FROM extensions.http_get('https://api.github.com/repos/'||repo||'/releases?per_page=3');
   IF resp.status <> 200 THEN RAISE EXCEPTION 'HTTP %',resp.status; END IF;
   FOR item IN SELECT value FROM jsonb_array_elements(resp.content::jsonb) LOOP
    IF coalesce((item->>'draft')::boolean,false) OR coalesce((item->>'prerelease')::boolean,false) THEN CONTINUE; END IF;
    link:=item->>'html_url';
    IF link IS NULL OR link NOT LIKE 'https://github.com/'||repo||'/releases/tag/%' OR item->>'id' IS NULL THEN CONTINUE; END IF;
    title_text:=left(repo||' — '||coalesce(nullif(item->>'name',''),item->>'tag_name','Release'),300);
    rid:=md5(owner::text||':official-release:'||repo||':'||(item->>'id'))::uuid;
    INSERT INTO public.aihub_records(id,user_id,title,category,content,source_url,status)
    SELECT rid,owner,title_text,'AI Radar',
      'Release oficial para revisão técnica. Publicado: '||coalesce(item->>'published_at','não informado')||E'\nVersão: '||coalesce(item->>'tag_name','não informada')||E'\nConsulte as notas oficiais e avalie compatibilidade, segurança e impacto antes de atualizar.',
      link,'Pendente'
    WHERE NOT EXISTS (SELECT 1 FROM public.aihub_records WHERE user_id=owner AND (source_url=link OR (lower(title)=lower(title_text) AND category='AI Radar')))
    ON CONFLICT(id) DO NOTHING;
    GET DIAGNOSTICS affected=ROW_COUNT;
    n:=n+affected;
   END LOOP;
   INSERT INTO aihub_private.radar_log(source,inserted,detail) VALUES(repo,n,'OK');
  EXCEPTION WHEN OTHERS THEN
   INSERT INTO aihub_private.radar_log(source,inserted,detail) VALUES(repo,0,left(SQLERRM,400));
  END;
 END LOOP;
END $$;
REVOKE ALL ON FUNCTION aihub_private.collect_releases() FROM PUBLIC, anon, authenticated;
SELECT cron.schedule('aihub-official-radar-daily','0 8 * * *','SELECT aihub_private.collect_releases();');
COMMIT;
-- Test manually in a separate query:
-- SELECT aihub_private.collect_releases();
-- SELECT * FROM aihub_private.radar_log ORDER BY id DESC LIMIT 12;
-- SELECT jobid,jobname,schedule,active FROM cron.job WHERE jobname='aihub-official-radar-daily';
