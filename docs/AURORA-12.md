# Aurora Intelligence OS 12.0 — roteiro operacional

## Instalação e dependências
1. Preserve o backup privado do acervo e confirme a versão atual da função.
2. Se ainda não aplicados, execute no SQL Editor, nesta ordem: supabase/aurora-performance.sql, supabase/aurora-usage.sql, supabase/aurora-fusion.sql, supabase/aurora-agents.sql. Não reaplique migrações antigas indiscriminadamente; não execute a migração de acervo novamente.
3. Publique supabase/functions/aihub-chat/index.ts na função aihub-chat. Preserve a autenticação JWT e as verificações de proprietário. Não altere a função independente aihub-index-job.
4. Abra admin.html?v=12.0 e atualize o cache. Entre e use Verificar sistema.
5. Não compartilhe chaves de API, senhas, dados corporativos ou segredos. Somente Groq e Gemini são provedores diretos.

## Homologação
Registre data, resultado e evidência de cada teste. Leitura OK não comprova escrita nem isolamento.
- [ ] Login válido e rejeição de acesso não autenticado; encerramento de sessão.
- [ ] Acervo: leitura, criação de registro de teste não sensível, edição, exportação e recuperação de versão.
- [ ] RLS: teste controlado de acesso entre identidades em ambiente de homologação, sem liberar cadastro em produção.
- [ ] Índice vetorial: contagem, atualização de registro de teste e recuperação semântica; confirme log do job diário.
- [ ] Groq e Gemini: teste mínimo autorizado para cada um; sem fallback.
- [ ] Aurora IA: modo manual e recomendação, consentimento, fontes, histórico opcional e exclusão de conversa de teste.
- [ ] Prompt Factory, Skill Factory, Troubleshooting e agentes: tarefa fictícia, isolamento, cópia e revisão antes de salvar.
- [ ] Comparador: duas respostas e avaliação manual; Fusion: consentimento separado e exportação.
- [ ] Performance: uma geração por provedor aparece nas métricas; falhas registradas quando aplicável.
- [ ] Usage: consumo por chamada, tokens reportados, limite local e bloqueio; teste limites em ambiente controlado e restaure valores.
- [ ] Radar e Notion: confirme execuções reais no cron e sincronização de registro de teste; não confunda agendamento com sucesso.
- [ ] Obsidian e Drive: confira log Windows, arquivo remoto, integridade SHA256 e restauração em pasta isolada.
- [ ] Interface desktop e celular, tabelas, cópia de código, navegação e mensagens de falha.

## Recuperação
Use exportações JSON/Markdown e ZIP privado com manifesto. Teste restauração em ambiente isolado; não sobrescreva produção sem backup e aprovação. Para regressão de interface ou motor, selecione a revisão anterior conhecida no GitHub e publique a função compatível com o schema existente. Não reverta SQL destrutivamente. Se o controle de consumo estiver indisponível, a geração é bloqueada até restaurar a estrutura. Não contorne autenticação, RLS ou limites para resolver falhas.

## Limitações
Perfis de agentes são consultivos, não executam ferramentas. Fusion não verifica fatos externamente. Limites locais não são cotas oficiais. Métricas podem estar incompletas se a gravação falhar. Tarefas Windows dependem de máquina disponível; status remoto não foi integrado. Auditoria completa, testes de runtime e restauração continuam pendentes até execução documentada.
