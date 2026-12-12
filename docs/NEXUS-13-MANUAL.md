# Nexus Intelligence Platform 13.0.1 — Manual técnico e operacional

Baseline: 13.0.1 | Revisão: 2026-12-12 | Status: publicado; homologação parcial documentada.

## 1. Arquitetura
Interface estática index.html/admin.html em GitHub Pages, publicação pelo workflow Nexus Pages. Supabase fornece Auth, PostgreSQL/RLS, RPCs, pgvector e Edge Functions. Aurora (aihub-chat, motor 12.0) consulta o acervo privado sob a identidade do usuário e usa Groq e Gemini com consentimento. O worker independente aihub-index-job usa segredo dedicado e acesso restrito de serviço. Nunca publicar credenciais, conteúdo privado, logs brutos ou backups no repositório público.

## 2. Inventário funcional
- Aurora IA: roteamento manual ou por regras, busca lexical/híbrida, referências, histórico opcional.
- Agentes consultivos, Prompt Factory, Skill Factory, Troubleshooting: geração assistida, sem execução de ferramentas.
- Comparador: duas gerações independentes; Fusion: síntese com autorização adicional, uma chamada extra, sem verificação factual externa.
- Performance e Analytics: latência, sucesso/falha, histórico diário de 7/30 dias. Usage: limites locais, tokens reportados, reset à meia-noite de Brasília. Falhas também consomem reserva; não são cotas oficiais nem garantia de gratuidade.
- Knowledge Factory, busca, histórico de versões, favoritos, temas, workspace temporário e exportação Markdown.
- Governança: leituras de dependências e checklist manual; exportar antes de encerrar a sessão.

## 3. Operação
Abrir https://125fdma.github.io/ai-hub-pro/admin.html?v=13.0.1, autenticar, verificar sistema e abrir Homologação. Usar Ctrl+F5 em caso de cache antigo. Não enviar informação corporativa confidencial aos provedores. Revisar comandos e fatos antes de aplicar. Manter a versão estável e corrigir regressões pontualmente.

## 4. Rotinas previstas (Brasília)
| Hora | Rotina | Ambiente |
|---|---|---|
| 05:00 | AI Radar | Supabase cron |
| 05:15 | Notion Sync | Supabase cron |
| 05:30 | Obsidian Sync | Windows |
| 05:45 | Backup Drive | Windows |
| 06:00 | Relatório executivo | Windows |
| 06:15 | Indexação autônoma | Supabase cron |

Notion é envio incremental, não sincronização bidirecional comprovada. Obsidian usa bridge local e configuração remota bidirecional; isso não implica retorno de edições ao Supabase. Windows depende de disponibilidade da máquina e credenciais locais. Conferir Agendador, logs, artefatos e destino remoto; sucesso do cron não garante sucesso de serviço externo.

## 5. Manutenção e diagnóstico
- HTTP 503: preservar resposta bem-sucedida, retestar provedor afetado com consentimento; sem fallback automático. Evitar tentativas em excesso.
- HTTP 401/403: conferir autenticação e configuração no servidor, sem expor chaves; não desabilitar controles.
- Índice incompleto: consultar contagem e log do worker, indexar lotes quando necessário; não inventar cobertura.
- Usage indisponível: geração deve permanecer bloqueada até recuperação da dependência. Não contornar limite.
- Falha SQL/RPC: verificar migração específica, schema cache e permissões. Não reaplicar importação do acervo.
- Layout: atualizar cache; registrar versão, módulo, dispositivo e reprodução.
- Windows: consultar Get-ScheduledTask/Get-ScheduledTaskInfo e logs do bridge. Não interpretar LastTaskResult=0 isoladamente como entrega remota.

## 6. Segurança
RLS, privilégios mínimos, autenticação, autorização de proprietário nas RPCs administrativas, isolamento de dados e segredo próprio do worker. Chaves de provedores no servidor; chave publishable não é segredo de serviço. Nunca desabilitar RLS, liberar acesso anônimo ou compartilhar service_role para corrigir falhas. Testes de escrita preferencialmente em ambiente isolado com dados fictícios e rollback. Revisar acesso efetivo pela API e funções privilegiadas após mudanças.

## 7. Backup e recuperação
ZIP privado com JSON do acervo, Markdown e manifesto, acompanhado de SHA-256. Verificar hash com Get-FileHash, extrair em pasta temporária nova com Expand-Archive, interpretar JSON com ConvertFrom-Json e validar contagem, IDs, conteúdo e manifesto. Não sobrescrever produção. Restauração integral exige ambiente isolado, schema compatível, estratégia de identidades, validação de relações e autorização de mudança. Exportação do acervo não é backup integral de Auth, segredos, cron, embeddings e demais estruturas. Manter backups separados da origem, testar disponibilidade remota e política de retenção. Não publicar arquivos de backup.

## 8. Homologação
Evidências de sessão em 12/12/2026: dependências 6/6; saúde 5/5; geração Groq/Gemini, comparador, Fusion, reservas e tokens reportados validados; falha 503 isolada e reteste bem-sucedido. Cron e logs de Radar, Notion e indexação observados; tarefas Windows com retorno 0 e arquivos gerados; log de bridge local sem conflitos. ZIP com SHA-256 correspondente, extração de Markdown e dois JSON legíveis. RLS ativo nas 12 tabelas, nenhuma com privilégios anônimos testados, sete SECURITY DEFINER sem EXECUTE anônimo, cinco estruturas sem leitura por identidade fictícia, três RPCs administrativas negando identidade fictícia; acervo bloqueou UPDATE, DELETE e INSERT cruzados nos testes simulados. Evidências não constituem certificação ou auditoria completa.

## 9. Pendências e critérios de aceite
- Confirmar entrega remota no Obsidian, Drive e conteúdo no Notion.
- Testar restauração real em banco isolado, com verificação de manifesto e IDs.
- Testar segurança ponta a ponta pela API, escrita autorizada e isolamento das demais tabelas, sem expor produção.
- Validar bloqueio do limite diário em ambiente controlado, histórico opcional, recuperação de versões, agentes/factories, busca após edição e interface móvel.
- Confirmar qualidade técnica das respostas, acessibilidade e comportamento de falhas.
- Retry individual com consentimento permanece melhoria futura, não implementada.
- Não declarar homologação integral enquanto esses itens estiverem abertos.

## 10. Versionamento e rollback
12.0 motor consolidado; 12.2 Cyber; 12.3 Holographic; 12.4 Analytics; 12.5 Workspace; 12.6 Automation; 13.0 Governança; 13.0.1 navegação Fusion e legibilidade. Código em main. Verificar workflow e revisão antes de publicar. Em regressão, selecionar revisão conhecida e restaurar interface/motor compatível com schema; evitar reversão destrutiva de SQL. Consultar docs/AURORA-12.md e migrações existentes; não instalar novamente sem inventário. Registrar mudanças, evidências, riscos e plano de reversão.
