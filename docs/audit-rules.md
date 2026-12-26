# Regras de Auditoria e Governança de Identidades

Este documento descreve o funcionamento do script `scripts/auditar-identidades.ps1`, responsável por realizar inspeções periódicas de conformidade nas contas do domínio `corp.lab`.

## 1. Princípio de Operação: Auditoria *Read-Only*

O script de auditoria foi projetado estritamente em modo **somente leitura (*Read-Only*)**:

- **Não modifica objetos no Active Directory:** separa a responsabilidade de **detecção** (auditoria) da responsabilidade de **correção** (remediação).
- **Retrato instantâneo (*Snapshot*) vs. Log histórico:** diferente dos scripts JML (que usam `Export-Csv -Append` para manter histórico cronológico), a auditoria gera um *snapshot* do estado atual do diretório para identificar desvios de configuração (*configuration drift*).

---

## 2. Regras de Detecção de Anomalias

Cada conta encontrada na árvore `OU=Users,OU=Corp,DC=corp,DC=lab` é avaliada contra três verificações principais de governança:

| Regra | Condição Monitorada | Risco Associado |
|---|---|---|
| **1. Conta Desabilitada com Grupos Residuais** | Usuário com `Enabled = $false` que ainda pertence a grupos de acesso (além de `Domain Users`). | Falha de *offboarding* (*Leaver* incompleto) e risco de reativação com privilégios herdados. |
| **2. Desalinhamento OU vs. Grupo RBAC** | Usuário ativo alocado em uma OU departamental (`Financeiro` ou `TI`) sem o respectivo grupo global esperado ou com grupo de outro departamento. | *Privilege Creep* (acúmulo de privilégios) ou acesso indevido entre áreas. |
| **3. Conformidade Geral da Conta** | Consolidação do status de cada identidade (`OK` vs. `ALERTA`) com listagem explícita de todas as anomalias detectadas. | Visibilidade clara para priorização de remediação pela equipe de IAM Operations. |

---

## 3. Tratamento Técnico de Exportação (CSV)

No PowerShell, quando um objeto possui múltiplos valores em uma propriedade (como vários grupos ou múltiplos alertas), exportar diretamente para CSV pode gerar o texto literal `System.Object[]`.

Para evitar perda de legibilidade e conflitos com o delimitador do CSV, o script serializa listas usando `-join "; "`, garantindo que cada célula do relatório seja legível no Excel e em ferramentas de análise.

---

## 4. Validação Empírica do Controle

A eficácia do script foi comprovada em laboratório no `DC01` por meio de um ciclo completo em três etapas:

1. **Simulação de anomalias:** introdução controlada de desvios em contas do domínio, gerando alertas reais registrados em `evidence/relatorio-auditoria-alertas.csv`.
2. **Remediação:** correção das inconsistências identificadas nas contas afetadas.
3. **Reauditoria limpa:** nova execução do script confirmando **7/7 contas em status `OK`**, registrada em `evidence/relatorio-auditoria-limpo.csv`.