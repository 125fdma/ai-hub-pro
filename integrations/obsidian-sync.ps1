param([switch]$Initialize)
$ErrorActionPreference = 'Stop'
$homeDir = Join-Path $env:LOCALAPPDATA 'AIHubBridge'
$credentialFile = Join-Path $homeDir 'supabase.credential.xml'
$vault = Join-Path $env:USERPROFILE 'AIHub-Sync'
$root = Join-Path $vault 'AI Hub Pro'
$base = 'https://trazoxmgeodchizqcpzi.supabase.co'
$key = 'sb_publishable_tFnvpPqYVEd9OMGCQvzcyw_IewuPr0K'
New-Item -ItemType Directory -Path $homeDir -Force | Out-Null
if ($Initialize) {
  $credential = Get-Credential -Message 'Informe o login do AI Hub Pro (Supabase)'
  if (!$credential) { throw 'Credencial nao informada.' }
  $credential | Export-Clixml -Path $credentialFile
}
if (!(Test-Path -LiteralPath $credentialFile)) { throw 'Execute com -Initialize primeiro.' }
if (!(Test-Path -LiteralPath $root -PathType Container)) { throw 'Pasta AI Hub Pro nao encontrada.' }
$ob = (Get-Command ob.cmd -ErrorAction Stop).Source
$mutex = New-Object System.Threading.Mutex($false,'Local\AIHubObsidianBridge')
if (!$mutex.WaitOne(0)) { $mutex.Dispose(); throw 'Outra execucao em andamento.' }
try {
  $credential = Import-Clixml -LiteralPath $credentialFile
  $authBody = @{email=$credential.UserName;password=$credential.GetNetworkCredential().Password} | ConvertTo-Json -Compress
  try {
    $session = Invoke-RestMethod -Method Post -Uri "$base/auth/v1/token?grant_type=password" -Headers @{apikey=$key} -ContentType 'application/json' -Body $authBody
  } catch { throw 'Falha de autenticacao no Supabase.' }
  finally { $authBody=$null; $credential=$null }
  $headers = @{apikey=$key;Authorization="Bearer $($session.access_token)"}
  $session=$null
  $records = New-Object 'System.Collections.Generic.List[object]'
  for ($offset=0; ; $offset+=500) {
    $url = "$base/rest/v1/aihub_records?select=id,title,category,content,source_url,status,updated_at&order=id.asc&limit=500&offset=$offset"
    $batch = @(Invoke-RestMethod -Uri $url -Headers $headers -Method Get)
    foreach ($r in $batch) { if ($null -ne $r) { $records.Add($r) } }
    if ($batch.Count -lt 500) { break }
  }
  $headers=$null
  & $ob sync --path $vault
  if ($LASTEXITCODE -ne 0) { throw 'Sincronizacao inicial falhou; nenhum arquivo gravado.' }
  $categories = @{
    'Ferramentas'='01 - Ferramentas'; 'Prompts'='02 - Prompts'; 'Suporte TI'='03 - Suporte TI'
    'MCP e APIs'='04 - MCP e APIs'; 'Skills e agentes'='05 - Skills e agentes'; 'Automações'='06 - Automacoes'
    'Segurança'='07 - Seguranca'; 'Estudos'='08 - Estudos'; 'AI Radar'='09 - AI Radar'
    'Carreira'='10 - Carreira'; 'Laboratório'='11 - Laboratorio'
  }
  $utf8 = New-Object System.Text.UTF8Encoding($false)
  $lf = [string][char]10
  $created=0; $updated=0; $unchanged=0; $conflicts=0
  $existing = @{}
  Get-ChildItem -LiteralPath $root -Filter 'AIH-*.md' -File -Recurse | ForEach-Object {
    if ($existing.ContainsKey($_.Name)) { $existing[$_.Name]=$null } else { $existing[$_.Name]=$_.FullName }
  }
  foreach ($r in $records) {
    $id = [guid]::Parse([string]$r.id).ToString()
    $name = "AIH-$id.md"
    $category = [string]$r.category
    $folderName = if ($categories.ContainsKey($category)) { $categories[$category] } else { '99 - Outros' }
    $folder = Join-Path $root $folderName
    $target = Join-Path $folder $name
    $marker = "<!-- AIHUB-MANAGED:$id -->"
    $title = ([string]$r.title) -replace '[\r\n]',' '
    $note = @(
      $marker
      "# $title"
      ''
      "- Categoria: $category"
      "- Status: $($r.status)"
      "- Fonte: $($r.source_url)"
      "- Atualizado no Supabase: $($r.updated_at)"
      "- ID: $id"
      ''
      [string]$r.content
      ''
    ) -join $lf
    if ($existing.ContainsKey($name)) {
      $target=$existing[$name]
      if (!$target) { $conflicts++; continue }
      $old=[IO.File]::ReadAllText($target)
      if (!$old.StartsWith($marker+$lf) -and !$old.StartsWith($marker+[char]13+$lf)) { $conflicts++; continue }
      if ($old -ceq $note) { $unchanged++; continue }
      $hashFile=Join-Path $homeDir "$id.sha256"
      if (!(Test-Path -LiteralPath $hashFile) -or (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne (Get-Content -LiteralPath $hashFile -Raw).Trim()) { $conflicts++; continue }
      $updated++
    } else {
      New-Item -ItemType Directory -Path $folder -Force | Out-Null
      if (Test-Path -LiteralPath $target) { $conflicts++; continue }
      $created++
    }
    $check=Get-Item -LiteralPath (Split-Path -Parent $target)
    while ($check) {
      if ($check.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Diretorio redirecionado detectado.' }
      if ($check.FullName -eq $vault) { break }
      $check=$check.Parent
    }
    if ((Test-Path -LiteralPath $target) -and ((Get-Item -LiteralPath $target).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Arquivo redirecionado detectado.' }
    [IO.File]::WriteAllText($target,$note,$utf8)
    (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash | Set-Content -LiteralPath (Join-Path $homeDir "$id.sha256") -Encoding ASCII
  }
  & $ob sync --path $vault
  if ($LASTEXITCODE -ne 0) { throw 'Arquivos locais gerados, mas sincronizacao remota falhou.' }
  $result = "$(Get-Date -Format s) | Total: $($records.Count) | Novos: $created | Atualizados: $updated | Sem mudanca: $unchanged | Conflitos preservados: $conflicts"
  Add-Content -LiteralPath (Join-Path $homeDir 'sync.log') -Value $result
  Write-Host $result
} finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
