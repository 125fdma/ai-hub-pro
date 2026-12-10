param([Parameter(Mandatory=$true)][string]$Destination)
$ErrorActionPreference = 'Stop'
$bridge = Join-Path $env:LOCALAPPDATA 'AIHubBridge'
$credentialPath = Join-Path $bridge 'supabase.credential.xml'
$base = 'https://trazoxmgeodchizqcpzi.supabase.co'
$key = 'sb_publishable_tFnvpPqYVEd9OMGCQvzcyw_IewuPr0K'
if (!(Test-Path -LiteralPath $credentialPath -PathType Leaf)) { throw 'Credencial local nao encontrada.' }
if (!(Test-Path -LiteralPath $Destination -PathType Container)) { throw 'Pasta de destino nao encontrada. Verifique o Google Drive para computador.' }
$dest = (Get-Item -LiteralPath $Destination).FullName
$mutex = New-Object System.Threading.Mutex($false,'Local\AIHubGoogleDriveBackup')
if (!$mutex.WaitOne(0)) { $mutex.Dispose(); throw 'Backup ja em execucao.' }
$stage = Join-Path $bridge ('backup-stage-' + [guid]::NewGuid().ToString('N'))
$zip = "$stage.zip"
$utf8 = New-Object System.Text.UTF8Encoding($false)
$lf = [string][char]10
try {
  $credential = Import-Clixml -LiteralPath $credentialPath
  $body = @{email=$credential.UserName;password=$credential.GetNetworkCredential().Password} | ConvertTo-Json -Compress
  try {
    $session = Invoke-RestMethod -Method Post -Uri "$base/auth/v1/token?grant_type=password" -Headers @{apikey=$key} -ContentType 'application/json' -Body $body
  } catch { throw 'Falha de autenticacao no Supabase.' }
  finally { $body=$null; $credential=$null }
  $headers = @{apikey=$key;Authorization="Bearer $($session.access_token)";Prefer='count=exact'}
  $session=$null
  $records = New-Object 'System.Collections.Generic.List[object]'
  $ids = New-Object 'System.Collections.Generic.HashSet[string]'
  $expected = $null
  for ($offset=0; ; $offset+=500) {
    $url="$base/rest/v1/aihub_records?select=id,title,category,content,source_url,status,created_at,updated_at&order=id.asc&limit=500&offset=$offset"
    $resp=Invoke-WebRequest -Uri $url -Headers $headers -UseBasicParsing -Method Get
    $range=[string]$resp.Headers['Content-Range']
    if ($range -notmatch '/(\d+)$') { throw 'Contagem do acervo nao confirmada.' }
    $count=[int]$Matches[1]
    if ($null -eq $expected) { $expected=$count }
    if ($count -ne $expected) { throw 'Acervo alterado durante a leitura. Execute novamente.' }
    $batch=@(($resp.Content | ConvertFrom-Json) | ForEach-Object { $_ })
    foreach ($r in $batch) {
      if ($null -eq $r) { continue }
      $id=[guid]::Parse([string]$r.id).ToString()
      if (!$ids.Add($id)) { throw 'Registro duplicado durante a leitura. Execute novamente.' }
      $records.Add($r)
    }
    if ($records.Count -ge $expected -or $batch.Count -lt 500) { break }
  }
  $headers=$null
  if ($records.Count -ne $expected) { throw 'Contagem incompleta. Nenhum backup sera publicado.' }
  if ($records.Count -eq 0) { throw 'Acervo vazio. Nenhum backup sera publicado.' }
  New-Item -ItemType Directory -Path (Join-Path $stage 'markdown') -Force | Out-Null
  $exported = (Get-Date).ToUniversalTime().ToString('o')
  $payload = @{format_version=1;exported_at=$exported;total=$records.Count;records=$records.ToArray()}
  [IO.File]::WriteAllText((Join-Path $stage 'acervo.json'),($payload | ConvertTo-Json -Depth 12),$utf8)
  foreach ($r in $records) {
    $id=[guid]::Parse([string]$r.id).ToString()
    $title=([string]$r.title) -replace '[\r\n]',' '
    $note=@("# $title",'',"- ID: $id","- Categoria: $($r.category)","- Status: $($r.status)","- Fonte: $($r.source_url)","- Atualizado: $($r.updated_at)",'',[string]$r.content,'') -join $lf
    [IO.File]::WriteAllText((Join-Path $stage "markdown\AIH-$id.md"),$note,$utf8)
  }
  $files = @(Get-ChildItem -LiteralPath $stage -File -Recurse | Sort-Object FullName | ForEach-Object {
    @{path=$_.FullName.Substring($stage.Length+1).Replace('\','/');sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()}
  })
  [IO.File]::WriteAllText((Join-Path $stage 'manifest.json'),(@{exported_at=$exported;total=$records.Count;files=$files;scope='AI Hub records only'} | ConvertTo-Json -Depth 8),$utf8)
  Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -CompressionLevel Optimal
  $hash=(Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
  $stamp=(Get-Date).ToString('yyyy-MM-dd_HH-mm-ss')
  $name="AIHub-backup-$stamp-$([guid]::NewGuid().ToString('N').Substring(0,8)).zip"
  $target=Join-Path $dest $name
  Copy-Item -LiteralPath $zip -Destination $target -ErrorAction Stop
  if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $hash) { throw 'Falha de integridade da copia.' }
  [IO.File]::WriteAllText("$target.sha256","$hash  $name",$utf8)
  $line="$(Get-Date -Format s) | OK | Registros: $($records.Count) | Arquivo: $name | SHA256: $hash"
  Add-Content -LiteralPath (Join-Path $bridge 'backup.log') -Value $line -Encoding UTF8
  Write-Host $line -ForegroundColor Green
} catch {
  Add-Content -LiteralPath (Join-Path $bridge 'backup.log') -Value "$(Get-Date -Format s) | FALHA | Backup nao confirmado. Verifique o terminal." -Encoding UTF8
  throw
} finally {
  if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
  if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
  $mutex.ReleaseMutex(); $mutex.Dispose()
}
