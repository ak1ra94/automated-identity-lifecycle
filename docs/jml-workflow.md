# Fluxo Operacional JML (Joiner, Mover, Leaver)

[← Voltar ao README](../README.md)

Este documento detalha a arquitetura de automação do ciclo de vida de identidades no domínio `corp.lab` (Windows Server 2025 `DC01`), implementada via PowerShell nos scripts de [`scripts/`](../scripts/).

---

## 1. Visão Geral do Ciclo JML

O gerenciamento automatizado garante que o acesso de cada colaborador acompanhe seu vínculo real com a organização, reduzindo erros manuais, evitando **Privilege Creep** e produzindo trilha auditável de todas as mudanças:

1. **Joiner ([`scripts/provisionar-usuarios.ps1`](../scripts/provisionar-usuarios.ps1)):** provisionamento padronizado em lote a partir de CSV ([`data/exemplo-lote-joiner.csv`](../data/exemplo-lote-joiner.csv)), com verificação de idempotência, alocação na OU departamental e atribuição inicial de grupo **RBAC**.
2. **Mover ([`scripts/mover-usuario.ps1`](../scripts/mover-usuario.ps1)):** transferência controlada entre departamentos/OUs vinculada a `-Chamado`, com revogação obrigatória de grupos anteriores antes da concessão do novo grupo.
3. **Leaver ([`scripts/desligar-usuario.ps1`](../scripts/desligar-usuario.ps1)):** desabilitação imediata da conta (preservando o **SID**), revogação de todos os grupos de negócio e registro de data e `-Chamado` no atributo `Description`.

### Fluxo Decisório

```mermaid
flowchart TD
    subgraph J["1. Joiner (provisionar-usuarios.ps1)"]
        J1["Ler lote CSV + senha via AsSecureString"] --> J2{"SamAccountName ja existe?"}
        J2 -- "Sim" --> J3["Registrar Status: Pulado (Idempotencia)"]
        J2 -- "Nao" --> J4{"Departamento mapeado (TI ou Financeiro)?"}
        J4 -- "Nao" --> J5["Throw Fail-Safe -> Registrar Status: Erro"]
        J4 -- "Sim" --> J6["New-ADUser (ChangePasswordAtLogon) + Add-ADGroupMember"]
        J6 --> J7["Exportar relatorio CSV do lote"]
    end

    subgraph M["2. Mover (mover-usuario.ps1)"]
        M1["Receber -SamAccountName, -NovoDepartamento, -Chamado"] --> M2{"NovoDepartamento mapeado?"}
        M2 -- "Nao" --> M3["Throw Fail-Safe -> Registrar Status: Erro"]
        M2 -- "Sim" --> M4["Revogar grupos atuais (exceto Domain Users)"]
        M4 --> M5["Move-ADObject para nova OU + atualizar Department/Description"]
        M5 --> M6["Add-ADGroupMember (novo grupo RBAC) -> Append CSV"]
    end

    subgraph L["3. Leaver (desligar-usuario.ps1)"]
        L1["Receber -SamAccountName, -Chamado"] --> L2{"Conta existe no AD?"}
        L2 -- "Nao" --> L3["Capturar erro no catch -> Append CSV (Status: Erro)"]
        L2 -- "Sim" --> L4["Disable-ADAccount (preserva SID)"]
        L4 --> L5["Revogar grupos (exceto Domain Users) + atualizar Description"]
        L5 --> L6["Registrar SID e grupos removidos -> Append CSV"]
    end
```

---

## 2. Política RBAC Mapeada (`corp.lab`)

| Departamento | OU de Destino | Grupo de Segurança (RBAC) |
| :--- | :--- | :--- |
| `TI` | `OU=TI,OU=Users,OU=Corp,DC=corp,DC=lab` | `GG_HelpDesk` |
| `Financeiro` | `OU=Financeiro,OU=Users,OU=Corp,DC=corp,DC=lab` | `GG_Financeiro` |
| Outros valores | *Rejeitado (Fail-Safe)* | *Nenhum — `throw` interrompe o provisionamento/movimentação* |

---

## 3. Controles de Segurança e Governança Aplicados

| Controle | Onde é aplicado | Objetivo de Segurança |
| :--- | :--- | :--- |
| **Entrada Segura de Senha e Troca Obrigatória** | [`provisionar-usuarios.ps1`](../scripts/provisionar-usuarios.ps1) | Coleta a senha inicial via `Read-Host -AsSecureString` (zero credenciais *hardcoded*) e exige troca imediata no primeiro logon (`ChangePasswordAtLogon = $true`). |
| **Idempotência** | [`provisionar-usuarios.ps1`](../scripts/provisionar-usuarios.ps1) | Consulta o `SamAccountName` antes de criar a conta; se já existir, marca como `Pulado` sem sobrescrever ou gerar falha em reprocessamento de lotes. |
| **RBAC *Fail-Safe*** | [`provisionar-usuarios.ps1`](../scripts/provisionar-usuarios.ps1) e [`mover-usuario.ps1`](../scripts/mover-usuario.ps1) | Valida o departamento contra o mapeamento homologado (`TI` / `Financeiro`) antes de alterar o AD; qualquer valor fora da política dispara `throw` sem conceder acesso indevido. |
| **Prevenção de *Privilege Creep*** | [`mover-usuario.ps1`](../scripts/mover-usuario.ps1) | Enumera os grupos atuais via `Get-ADPrincipalGroupMembership` e remove todos (exceto `Domain Users`) antes de atribuir o novo grupo departamental. |
| **Rastreabilidade por Chamado** | [`mover-usuario.ps1`](../scripts/mover-usuario.ps1) e [`desligar-usuario.ps1`](../scripts/desligar-usuario.ps1) | Exige parâmetro obrigatório `-Chamado`, gravando o identificador diretamente no atributo `Description` da conta no AD e no log CSV. |
| **Preservação de SID** | [`desligar-usuario.ps1`](../scripts/desligar-usuario.ps1) | Desabilita a conta (`Disable-ADAccount`) em vez de excluí-la, mantendo o **SID** intacto para correlação de logs de segurança e auditorias forenses. |
| **Tratamento Controlado de Erros** | Todos os scripts JML | Usa `try/catch` com `-ErrorAction Stop` para capturar falhas de política ou objetos inexistentes e registrá-las com status `Erro` na trilha de auditoria. |
| **Trilha de Auditoria em CSV** | Todos os scripts JML | [`mover-usuario.ps1`](../scripts/mover-usuario.ps1) e [`desligar-usuario.ps1`](../scripts/desligar-usuario.ps1) gravam histórico cronológico incremental com `Export-Csv -Append`; [`provisionar-usuarios.ps1`](../scripts/provisionar-usuarios.ps1) exporta um relatório consolidado por execução de lote (`$CaminhoLog`). |

---

## 4. Contrato de Dados (Entrada e Logs CSV)

| Arquivo / Fluxo | Modo de Escrita | Colunas |
| :--- | :--- | :--- |
| Entrada Joiner ([`data/exemplo-lote-joiner.csv`](../data/exemplo-lote-joiner.csv)) | Leitura (`Import-Csv`) | `Nome`, `Sobrenome`, `Login`, `Departamento`, `Cargo` |
| Log Joiner (`$CaminhoLog`) | Relatório por lote (`Export-Csv`) | `DataHora`, `Login`, `Departamento`, `Status`, `Detalhes` |
| Log Mover (`C:\IAM-Lab\log-mover.csv`) | Incremental (`Export-Csv -Append`) | `DataHora`, `Chamado`, `Usuario`, `DeptoAnterior`, `NovoDepto`, `GruposRemovidos`, `GrupoAdicionado`, `Status`, `Detalhe` |
| Log Leaver (`C:\IAM-Lab\log-leaver.csv`) | Incremental (`Export-Csv -Append`) | `DataHora`, `Chamado`, `Usuario`, `SID`, `GruposRemovidos`, `Status`, `Detalhe` |

---

## 5. Evidências de Execução

As amostras sanitizadas das execuções reais realizadas no `DC01` (`corp.lab`) estão disponíveis em [`evidence/`](../evidence/):

- [`evidence/log-provisionamento-sample.csv`](../evidence/log-provisionamento-sample.csv) — comprova idempotência (`aragorn.elessar` → `Pulado`), criação RBAC (`legolas.greenleaf` → `Criado`) e bloqueio *fail-safe* (`gimli.gloin` / `Marketing` → `Erro`).
- [`evidence/log-mover-sample.csv`](../evidence/log-mover-sample.csv) — comprova movimentação vinculada ao chamado `REQ-2026-0101` (`legolas.greenleaf`: `GG_HelpDesk` removido → `GG_Financeiro` atribuído).
- [`evidence/log-leaver-sample.csv`](../evidence/log-leaver-sample.csv) — comprova desligamento com preservação de **SID** (`INC-2026-0205`, `legolas.greenleaf`) e tratamento controlado de conta inexistente (`INC-2026-0206`, `gollum.smeagol` → `Erro`).
