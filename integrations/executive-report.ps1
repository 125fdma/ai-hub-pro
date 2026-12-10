$ErrorActionPreference='Stop'
$p=Join-Path $env:LOCALAPPDATA 'AIHubBridge'
$dest='G:\Meu Drive\Projetos TI\AI Hub Pro\Relatorios'
$today=Get-Date -Format 'yyyy-MM-dd'
$lines=New-Object 'System.Collections.Generic.List[string]'
$lines.Add("# AI Hub Pro - Relatorio executivo $today")
$lines.Add("Gerado: $(Get-Date -Format s) (horario local do Windows)")
$lines.Add('')
try {
 $cred=Import-Clixml -LiteralPath (Join-Path $p 'supabase.credential.xml')
 $base='https://trazoxmgeodchizqcpzi.supabase.co'
 $key='sb_publishable_tFnvpPqYVEd9OMGCQvzcyw_IewuPr0K'
 $body=@{email=$cred.UserName;password=$cred.GetNetworkCredential().Password}|ConvertTo-Json -Compress
 $session=Invoke-RestMethod -Method Post -Uri "$base/auth/v1/token?grant_type=password" -Headers @{apikey=$key} -ContentType 'application/json' -Body $body
 $body=$null;$cred=$null
 $m=Invoke-RestMethod -Method Post -Uri "$base/rest/v1/rpc/aihub_executive_metrics" -Headers @{apikey=$key;Authorization="Bearer $($session.access_token)"} -ContentType 'application/json' -Body '{}'
 $session=$null
 $lines.Add("## Supabase e Notion")
 $lines.Add("- Acervo: $($m.total) / 2000")
 $lines.Add("- Novos hoje: $($m.new_today)")
 $lines.Add("- Fontes habilitadas: $($m.sources)")
 $lines.Add("- Radar hoje: $($m.radar_checks) consultas, $($m.radar_inserted) insercoes, $($m.radar_errors) falhas")
 if ($m.radar_checks -eq 0) {$lines.Add("- ATENCAO: nenhuma consulta registrada hoje.")}
 $lines.Add("- Notion: $($m.notion_sent) enviados no total, $($m.notion_sent_today) hoje, $($m.notion_pending) pendentes, $($m.notion_errors) com erro ou incerteza")
 foreach($j in $m.cron){$lines.Add("- Cron $($j.jobname): ativo=$($j.active), $($j.schedule)")}
} catch { $lines.Add('## ALERTA: nao foi possivel consultar as metricas privadas do Supabase.') }
$lines.Add('')
$lines.Add('## Tarefas locais')
foreach($t in @(@{Name='AI Hub Pro - Obsidian Sync';Log='sync.log'},@{Name='AI Hub Pro - Google Drive Backup';Log='backup.log'})){
 try{
  $task=Get-ScheduledTask -TaskName $t.Name
  $info=Get-ScheduledTaskInfo -TaskName $t.Name
  $lines.Add("- $($t.Name): estado=$($task.State); ultima execucao=$($info.LastRunTime); codigo=$($info.LastTaskResult)")
  $log=Join-Path $p $t.Log
  $last=if(Test-Path -LiteralPath $log){Get-Content -LiteralPath $log -Tail 1}else{''}
  if($last -and $last.StartsWith($today)){ $lines.Add("  Log de hoje: $last") }else{$lines.Add('  ALERTA: sem log de hoje.')}
  if($task.State -eq 'Running' -or $info.LastRunTime.Date -ne (Get-Date).Date -or $info.LastTaskResult -ne 0){$lines.Add('  ATENCAO: sucesso de hoje ainda nao confirmado.')}
 }catch{$lines.Add("- ALERTA: $($t.Name) indisponivel.")}
}
$lines.Add('')
$lines.Add('O log de backup confirma a copia local e o hash; nao confirma upload remoto nem restauracao.')
$local=Join-Path $p 'Relatorios'
New-Item -ItemType Directory -Path $local -Force|Out-Null
$name="AIHub-Executive-$today-$(Get-Date -Format HHmmss).md"
$file=Join-Path $local $name
$lines|Set-Content -LiteralPath $file -Encoding UTF8
if(Test-Path -LiteralPath 'G:\Meu Drive\Projetos TI\AI Hub Pro' -PathType Container){
 New-Item -ItemType Directory -Path $dest -Force|Out-Null
 Copy-Item -LiteralPath $file -Destination (Join-Path $dest $name)
}else{Write-Warning 'Google Drive indisponivel; relatorio mantido localmente.'}
$lines|Write-Host
