# Painel de Correções — CFTV e Analíticos de Vídeo

Página de acompanhamento das correções levantadas nas campanhas de validação noturna de CFTV
de 16, 17 e 18–19 de novembro de 2026.

## Escopo

Consolida **52 câmeras** únicas (56 verificações, descontados 4 retestes) distribuídas em
**113 itens de correção**, nas unidades PIR, Origem, Anambé, FU, SMC/CSMC e nos pontos de
nomenclatura genérica (`Camera_02` a `Camera_10`).

A verificação de firmware é padrão: entra como item em todas as 52 câmeras, independentemente
do resultado obtido no teste do analítico.

## Funcionalidades

- Indicadores de pendentes, em andamento, resolvidas e progresso geral
- Indicador de **resolvidas sem evidência** — itens fechados sem os dois prints
- Filtros por unidade, criticidade, tipo de correção, status, campanha e busca livre
- Filtros rápidos: só pendentes, crítica + alta, sem evidência, só firmware, exceto firmware,
  reincidentes/retestes e ações de campo
- Painel por unidade com progresso individual
- Por item: status, responsável, descrição do que foi modificado e **prints de antes e depois**
  (JPEG ou PNG, via clique, arraste ou `Ctrl+V`)
- Histórico automático de alterações por item
- Exportação do andamento em CSV

## Arquitetura

Documento HTML único, sem dependências externas. Os dados de acompanhamento não ficam no
arquivo: a página usa as capacidades de runtime de artefatos do Claude.

| Capacidade | Uso |
|---|---|
| `db` | status, responsável, observações e histórico, compartilhados entre os acessos |
| `assets` | armazenamento dos prints de antes e depois |
| `user` | identificação de quem registrou cada alteração |

As três são resolvidas por `claude.use(...)` e tratadas como opcionais: fora do ambiente de
artefatos a página carrega em modo somente leitura, com aviso ao usuário, em vez de quebrar.

Por isso, **abrir este arquivo diretamente do repositório não habilita o registro de correções
nem o upload de imagens** — serve para versionamento e revisão do código. O uso operacional é
pela página publicada como artefato.

## Fonte dos dados

Relatórios de Teste Noturno de 16/11, 17/11 e 18–19/11 de 2026, elaborados a partir das
verificações em campo acompanhadas em cada janela.
