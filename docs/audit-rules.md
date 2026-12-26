# Regras de Auditoria e Governança de Identidades

[← Voltar ao README](../README.md)

Este documento descreve o funcionamento do script [`scripts/auditar-identidades.ps1`](../scripts/auditar-identidades.ps1), responsável por realizar inspeções periódicas de conformidade nas contas de `OU=Users,OU=Corp,DC=corp,DC=lab` no domínio `corp.lab` (`DC01`).

---

## 1. Princípio de Operação: Auditoria *Read-Only*

O script de auditoria foi projetado estritamente em modo **somente leitura (*Read-Only*)**, utilizando apenas `Get-ADUser` e `Get-ADPrincipalGroupMembership`:

- **Separação entre detecção e remediação:** não modifica nenhum objeto no Active Directory, garantindo que a inspeção possa ser executada com segurança antes de qualquer ação corretiva aprovada.
- **Retrato instantâneo (*Snapshot*) vs. Logs JML:** diferentemente dos scripts de movimentação e desligamento (`mover-usuario.ps1` e `desligar-usuario.ps1`, que gravam histórico incremental com `Export-Csv -Append`), a auditoria gera um *snapshot* completo do estado atual do diretório para expor **Configuration Drift**.
- **Combate ao *rubber stamping*:** em vez de depender da revisão manual de listas extensas de usuários e grupos, o script classifica objetivamente cada identidade com códigos explícitos de alerta, direcionando a atenção da equipe de IAM apenas para desvios reais.

---

## 2. Regras de Detecção e Ordem de Precedência

Cada conta encontrada sob `-SearchBase` (padrão `OU=Users,OU=Corp,DC=corp,DC=lab`) é avaliada contra a cadeia `if / elseif / elseif` abaixo. Por usar avaliação em cascata, o script atribui **um único `StatusAuditoria` por conta**, seguindo a ordem de criticidade:

| Prioridade | Código (`StatusAuditoria`) | Condição Avaliada no Script | Risco de Governança IAM |
| :--- | :--- | :--- | :--- |
| **1** | `ALERTA_LEAVER_COM_GRUPO` | `Enabled -eq $false` **e** `QtdGrupos -gt 0` (grupos além de `Domain Users`) | *Offboarding* incompleto (*Leaver* residual) e risco de reativação herdando privilégios antigos. |
| **2** | `ALERTA_SOD_MULTI_AREA` | `Enabled -eq $true` **e** membro simultâneo de `GG_HelpDesk` **e** `GG_Financeiro` | Violação de **SoD (Segregation of Duties)** e **Privilege Creep** entre áreas distintas. |
| **3** | `ALERTA_SEM_GRUPO` | `Enabled -eq $true` **e** `QtdGrupos -eq 0` (apenas `Domain Users`) | Conta ativa órfã ou provisionamento incompleto fora da política **RBAC**. |
| **4** | `OK` | Nenhuma das condições de alerta acima foi satisfeita | Identidade em conformidade com as regras monitoradas no *snapshot*. |

### Fluxo de Classificação

```mermaid
flowchart TD
    A["Get-ADUser + Get-ADPrincipalGroupMembership (exceto Domain Users)"] --> B{"Conta desabilitada E QtdGrupos > 0?"}
    B -- "Sim" --> R1["ALERTA_LEAVER_COM_GRUPO"]
    B -- "Nao" --> C{"Conta ativa E possui GG_HelpDesk E GG_Financeiro?"}
    C -- "Sim" --> R2["ALERTA_SOD_MULTI_AREA"]
    C -- "Nao" --> D{"Conta ativa E QtdGrupos == 0?"}
    D -- "Sim" --> R3["ALERTA_SEM_GRUPO"]
    D -- "Nao" --> R4["OK"]
```

---

## 3. Contrato do Relatório e Exportação CSV

No PowerShell, quando uma propriedade contém uma coleção de valores (como a lista de grupos de um usuário), a exportação direta com `Export-Csv` pode gravar o texto literal `System.Object[]`.

Para preservar legibilidade e evitar quebra de colunas pelo delimitador vírgula (`,`), o script serializa os nomes dos grupos com `-join "; "` (e grava `"Nenhum"` quando `QtdGrupos -eq 0`).

**Colunas geradas em `-CaminhoCsv` (padrão `C:\IAM-Lab\relatorio-auditoria.csv`):**
`DataAuditoria`, `SamAccountName`, `Nome`, `Departamento`, `Ativo`, `QtdGrupos`, `Grupos`, `StatusAuditoria`, `Description`, `SID`.

No console, o script também exibe um resumo rápido com `Format-Table` (`SamAccountName`, `Ativo`, `QtdGrupos`, `Grupos`, `StatusAuditoria`).

---

## 4. Validação Empírica do Controle (`DC01`)

A eficácia das regras foi comprovada em laboratório por meio de um ciclo completo em três etapas sobre as 7 identidades de `OU=Users,OU=Corp,DC=corp,DC=lab`:

1. **Simulação controlada de desvios ([`evidence/relatorio-auditoria-alertas.csv`](../evidence/relatorio-auditoria-alertas.csv)):**
   - `frodo.baggins` (`Financeiro`, `Ativo: True`) acumulando `GG_Financeiro; GG_HelpDesk` → detectado como **`ALERTA_SOD_MULTI_AREA`**.
   - `pippin.took` (`TI`, `Ativo: False`, *Desligado em 18/12/2026*) mantendo `GG_HelpDesk` → detectado como **`ALERTA_LEAVER_COM_GRUPO`**.
   - Demais 5 contas (`arwen.undomiel`, `legolas.greenleaf`, `samwise.gamgee`, `merry.brandybuck`, `aragorn.elessar`) → **`OK`**.
2. **Remediação:** remoção de `GG_HelpDesk` de `frodo.baggins` e revogação do grupo residual `GG_HelpDesk` de `pippin.took`.
3. **Reauditoria limpa ([`evidence/relatorio-auditoria-limpo.csv`](../evidence/relatorio-auditoria-limpo.csv)):** nova execução confirmando **7/7 contas em status `OK`**.

---

## 5. Limitações Conhecidas e Evoluções Futuras

- **Alerta único por precedência:** como a versão atual usa `if / elseif`, cada conta recebe apenas o alerta de maior prioridade. Uma evolução natural é acumular múltiplas violações em um array e serializá-las com `-join "; "`.
- **Desalinhamento entre `Department`/OU e grupo RBAC:** a regra atual valida conflito de **SoD** (`GG_HelpDesk` + `GG_Financeiro`), mas ainda não verifica se um usuário de `TI` possui exclusivamente `GG_Financeiro` (ou vice-versa). Essa verificação cruzada de **RBAC** é um próximo passo mapeado para uma eventual v2.
