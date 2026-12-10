-- AI Hub Pro | Notion one-way incremental export
-- Prerequisites: daily-radar.sql, Vault secrets notion_api_token and notion_parent_page_id.
BEGIN;
CREATE TABLE IF NOT EXISTS aihub_private.notion_sync (
 record_id uuid PRIMARY KEY,
 notion_page_id uuid,
 state text NOT NULL CHECK(state IN ('sent','retry','uncertain','blocked')),
 detail text NOT NULL DEFAULT '',
 attempted_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON aihub_private.notion_sync FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION aihub_private.sync_notion(p_limit integer DEFAULT 25)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE
 owner uuid; secret_token text; parent_id uuid; headers extensions.http_header[];
 r record; response extensions.http_response; data jsonb; item jsonb;
 cursor_value text; remote_map jsonb:='{}'::jsonb; marker text; label text;
 blocks jsonb; body jsonb; part text; page_uuid uuid;
 sent integer:=0; reconciled integer:=0; failures integer:=0; scanned integer:=0;
BEGIN
 IF NOT pg_try_advisory_xact_lock(174052027) THEN RETURN jsonb_build_object('status','busy'); END IF;
 SELECT owner_id INTO STRICT owner FROM aihub_private.settings WHERE singleton;
 SELECT decrypted_secret INTO STRICT secret_token FROM vault.decrypted_secrets WHERE name='notion_api_token';
 SELECT decrypted_secret::uuid INTO STRICT parent_id FROM vault.decrypted_secrets WHERE name='notion_parent_page_id';
 IF secret_token IS NULL OR length(secret_token)<10 THEN RAISE EXCEPTION 'Token Notion ausente'; END IF;
 headers:=ARRAY[extensions.http_header('Authorization','Bearer '||secret_token),extensions.http_header('Notion-Version','2025-09-03')];
 PERFORM set_config('http.curlopt_timeout_msec','12000',true);
 -- Reconcile previously created pages by deterministic title marker before any writes.
 LOOP
  SELECT * INTO response FROM extensions.http(ROW('GET','https://api.notion.com/v1/blocks/'||parent_id::text||'/children?page_size=100'||CASE WHEN cursor_value IS NULL THEN '' ELSE '&start_cursor='||cursor_value END,headers,NULL,NULL)::extensions.http_request);
  IF response.status<>200 THEN RETURN jsonb_build_object('status','parent_read_failed','http',response.status); END IF;
  data:=response.content::jsonb;
  FOR item IN SELECT value FROM jsonb_array_elements(data->'results') LOOP
   IF item->>'type'='child_page' THEN
    marker:=substring(item->'child_page'->>'title' from '\[AIH:([0-9a-f-]{36})\]$');
    IF marker IS NOT NULL THEN remote_map:=remote_map||jsonb_build_object(marker,item->>'id'); END IF;
   END IF;
  END LOOP;
  EXIT WHEN NOT coalesce((data->>'has_more')::boolean,false);
  cursor_value:=data->>'next_cursor';
  IF cursor_value IS NULL THEN RAISE EXCEPTION 'Paginação Notion inválida'; END IF;
  PERFORM pg_sleep(0.4);
 END LOOP;
 -- Reconcile uncertain sends, including a database interruption after an API success.
 FOR r IN SELECT k.key::uuid AS id,k.value::uuid AS remote_id FROM jsonb_each_text(remote_map) k JOIN public.aihub_records a ON a.id::text=k.key AND a.user_id=owner LOOP
  INSERT INTO aihub_private.notion_sync(record_id,notion_page_id,state,detail) VALUES(r.id,r.remote_id,'sent','reconciled')
  ON CONFLICT(record_id) DO UPDATE SET notion_page_id=EXCLUDED.notion_page_id,state='sent',detail='reconciled',attempted_at=now() WHERE aihub_private.notion_sync.state<>'sent';
  IF FOUND THEN reconciled:=reconciled+1; END IF;
 END LOOP;
 FOR r IN SELECT a.* FROM public.aihub_records a LEFT JOIN aihub_private.notion_sync s ON s.record_id=a.id
 WHERE a.user_id=owner AND (s.record_id IS NULL OR s.state='retry')
 ORDER BY a.created_at,a.id LIMIT greatest(1,least(coalesce(p_limit,25),50))
 LOOP
  scanned:=scanned+1;
  IF length(coalesce(r.content,''))>150000 OR octet_length(coalesce(r.content,''))>350000 THEN
   INSERT INTO aihub_private.notion_sync(record_id,state,detail) VALUES(r.id,'blocked','Conteúdo excede limite de exportação') ON CONFLICT(record_id) DO UPDATE SET state='blocked',detail=EXCLUDED.detail,attempted_at=now();
   failures:=failures+1; CONTINUE;
  END IF;
  label:=left(r.category,100)||' | '||left(r.title,300)||' [AIH:'||r.id::text||']';
  blocks:=jsonb_build_array(jsonb_build_object('object','block','type','paragraph','paragraph',jsonb_build_object('rich_text',jsonb_build_array(jsonb_build_object('type','text','text',jsonb_build_object('content','Categoria: '||left(r.category,100)||' | Status: '||coalesce(r.status,'Pendente')))))));
  FOR part IN SELECT substring(coalesce(r.content,'') from n for 1800) FROM generate_series(1,length(coalesce(r.content,'')),1800) n LOOP
   blocks:=blocks||jsonb_build_array(jsonb_build_object('object','block','type','paragraph','paragraph',jsonb_build_object('rich_text',jsonb_build_array(jsonb_build_object('type','text','text',jsonb_build_object('content',part))))));
  END LOOP;
  IF coalesce(r.source_url,'')<>'' THEN
   blocks:=blocks||jsonb_build_array(jsonb_build_object('object','block','type','paragraph','paragraph',jsonb_build_object('rich_text',jsonb_build_array(jsonb_build_object('type','text','text',jsonb_build_object('content',left('Fonte: '||r.source_url,1800)))))));
  END IF;
  body:=jsonb_build_object('parent',jsonb_build_object('page_id',parent_id::text),'properties',jsonb_build_object('title',jsonb_build_object('title',jsonb_build_array(jsonb_build_object('text',jsonb_build_object('content',label))))),'children',blocks);
  BEGIN
   SELECT * INTO response FROM extensions.http(ROW('POST','https://api.notion.com/v1/pages',headers,'application/json',body::text)::extensions.http_request);
   IF response.status BETWEEN 200 AND 299 THEN
    page_uuid:=(response.content::jsonb->>'id')::uuid;
    IF page_uuid IS NULL THEN RAISE EXCEPTION 'Missing page ID'; END IF;
    INSERT INTO aihub_private.notion_sync(record_id,notion_page_id,state,detail) VALUES(r.id,page_uuid,'sent','OK') ON CONFLICT(record_id) DO UPDATE SET notion_page_id=EXCLUDED.notion_page_id,state='sent',detail='OK',attempted_at=now();
    sent:=sent+1;
   ELSE
    INSERT INTO aihub_private.notion_sync(record_id,state,detail) VALUES(r.id,CASE WHEN response.status>=500 OR response.status=409 THEN 'uncertain' WHEN response.status=400 THEN 'blocked' ELSE 'retry' END,'HTTP '||response.status)
    ON CONFLICT(record_id) DO UPDATE SET state=EXCLUDED.state,detail=EXCLUDED.detail,attempted_at=now();
    failures:=failures+1;
    IF response.status IN (401,403,404,429) OR response.status>=500 THEN EXIT; END IF;
   END IF;
  EXCEPTION WHEN OTHERS THEN
   -- Do not log raw HTTP errors or credentials. Reconcile uncertain writes on next run.
   INSERT INTO aihub_private.notion_sync(record_id,state,detail) VALUES(r.id,'uncertain','Resposta não confirmada; verificar página antes de repetir')
   ON CONFLICT(record_id) DO UPDATE SET state='uncertain',detail=EXCLUDED.detail,attempted_at=now();
   failures:=failures+1; EXIT;
  END;
  PERFORM pg_sleep(0.4);
 END LOOP;
 RETURN jsonb_build_object('status','finished','scanned',scanned,'sent',sent,'reconciled',reconciled,'failures',failures);
END $$;
REVOKE ALL ON FUNCTION aihub_private.sync_notion(integer) FROM PUBLIC, anon, authenticated;
SELECT cron.schedule('aihub-notion-daily','15 8 * * *','SELECT aihub_private.sync_notion(25);');
COMMIT;
-- Test separately: SELECT aihub_private.sync_notion(1);
-- Check status: SELECT state,count(*) FROM aihub_private.notion_sync GROUP BY state;
-- Check schedule: SELECT jobname,schedule,active FROM cron.job WHERE jobname='aihub-notion-daily';
