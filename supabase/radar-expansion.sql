-- Requires daily-radar.sql already installed. 50 candidate official project repositories, 10 per day.
BEGIN;
CREATE TABLE IF NOT EXISTS aihub_private.radar_sources(repository text PRIMARY KEY,cohort integer NOT NULL CHECK(cohort BETWEEN 0 AND 4),enabled boolean NOT NULL DEFAULT true);
INSERT INTO aihub_private.radar_sources(repository,cohort) VALUES
('PowerShell/PowerShell',0),
('microsoft/winget-cli',1),
('microsoft/vscode',2),
('ollama/ollama',3),
('modelcontextprotocol/typescript-sdk',4),
('openai/openai-python',0),
('openai/openai-node',1),
('anthropics/anthropic-sdk-python',2),
('anthropics/anthropic-sdk-typescript',3),
('googleapis/python-genai',4),
('googleapis/js-genai',0),
('modelcontextprotocol/python-sdk',1),
('modelcontextprotocol/inspector',2),
('microsoft/semantic-kernel',3),
('microsoft/autogen',4),
('langchain-ai/langchain',0),
('langchain-ai/langgraph',1),
('run-llama/llama_index',2),
('huggingface/transformers',3),
('huggingface/diffusers',4),
('huggingface/peft',0),
('huggingface/accelerate',1),
('pytorch/pytorch',2),
('tensorflow/tensorflow',3),
('scikit-learn/scikit-learn',4),
('pandas-dev/pandas',0),
('numpy/numpy',1),
('jupyterlab/jupyterlab',2),
('jupyter/notebook',3),
('n8n-io/n8n',4),
('node-red/node-red',0),
('ansible/ansible',1),
('ansible/awx',2),
('hashicorp/terraform',3),
('kubernetes/kubernetes',4),
('docker/compose',0),
('moby/moby',1),
('microsoft/PowerToys',2),
('microsoft/terminal',3),
('microsoft/WSL',4),
('microsoft/TypeScript',0),
('dotnet/runtime',1),
('dotnet/aspnetcore',2),
('curl/curl',3),
('git/git',4),
('cli/cli',0),
('Wireshark/wireshark',1),
('grafana/grafana',2),
('prometheus/prometheus',3),
('supabase/supabase',4)
ON CONFLICT(repository) DO NOTHING;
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
 FOR repo IN SELECT repository FROM aihub_private.radar_sources WHERE enabled AND cohort=mod(((now() AT TIME ZONE 'America/Sao_Paulo')::date-date '2026-01-01'),5) ORDER BY repository LOOP
  n:=0;
  BEGIN
   SELECT * INTO resp FROM extensions.http_get('https://api.github.com/repos/'||repo||'/releases?per_page=10');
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

CREATE OR REPLACE FUNCTION public.aihub_radar_metrics() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE result jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM aihub_private.settings WHERE singleton AND owner_id=auth.uid()) THEN RAISE EXCEPTION 'Acesso negado'; END IF;
 SELECT jsonb_build_object('sources',(SELECT count(*) FROM aihub_private.radar_sources WHERE enabled),'records',(SELECT count(*) FROM public.aihub_records WHERE user_id=auth.uid()),'runs',(SELECT count(*) FROM aihub_private.radar_log WHERE ran_at>now()-interval '7 days'),'errors',(SELECT count(*) FROM aihub_private.radar_log WHERE ran_at>now()-interval '7 days' AND detail<>'OK'),'inserted',(SELECT coalesce(sum(inserted),0) FROM aihub_private.radar_log WHERE ran_at>now()-interval '7 days'),'latest',(SELECT coalesce(jsonb_agg(to_jsonb(l)),'[]'::jsonb) FROM (SELECT ran_at,source,inserted,detail FROM aihub_private.radar_log ORDER BY id DESC LIMIT 20) l)) INTO result;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.aihub_radar_metrics() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.aihub_radar_metrics() TO authenticated;
COMMIT;
-- Existing cron remains unchanged. Test: SELECT aihub_private.collect_releases();
