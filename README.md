# Automated Identity Lifecycle (IAM JML & Access Audit)

[![Read in English](https://img.shields.io/badge/PT--BR-Switch%20to%20EN--US-1f6feb?style=flat-square)](README.en.md)

Automação do ciclo de vida de identidades (**JML — Joiner, Mover, Leaver**) e auditoria **Read-Only** de governança de acessos em **Active Directory** utilizando **PowerShell**.

Projeto desenvolvido e validado em laboratório **Windows Server 2025** (`DC01`, domínio `corp.lab`), com foco em reduzir erros manuais de provisionamento, impedir **Privilege Creep**, fazer cumprir **RBAC** e **SoD (Segregation of Duties)**, preservar rastreabilidade por chamado e detectar **Configuration Drift** de forma reproduzível.

---

## Objetivo de Governança IAM

Em ambientes Active Directory gerenciados manualmente, falhas operacionais no ciclo de vida de contas costumam gerar riscos recorrentes:
- **Contas provisionadas fora do padrão** ou atribuídas a departamentos não autorizados;
- **Privilege Creep** em movimentações internas (usuários que trocam de área mas acumulam grupos antigos);
- **Contas desligadas com acessos residuais** ou excluídas sem preservação de histórico forense (**SID**);
- **Violações de SoD** e desvios de configuração (**Configuration Drift**) que passam despercebidos sem verificação periódica.

Este repositório consolida 4 scripts PowerShell modulares que aplicam esses controles de forma auditável, gerando evidências estruturadas em CSV para cada operação e para o ciclo de auditoria.

### Escopo e Política RBAC do Laboratório (`corp.lab`)

| Departamento | OU de Destino | Grupo de Segurança (RBAC) |
| :--- | :--- | :--- |
| `TI` | `OU=TI,OU=Users,OU=Corp,DC=corp,DC=lab` | `GG_HelpDesk` |
| `Financeiro` | `OU=Financeiro,OU=Users,OU=Corp,DC=corp,DC=lab` | `GG_Financeiro` |
| Outros valores | *Bloqueado (Fail-Safe)* | *Nenhum — erro controlado registrado em log* |

---

## Estrutura do Repositório

```text
automated-identity-lifecycle/
├── README.md                                 # Documentação principal do projeto (PT-BR)
├── README.en.md                              # English version of the project documentation (EN-US)
├── .gitignore                                # Política DevSecOps (default-deny para CSVs + fail-safe de segredos)
├── scripts/
│   ├── provisionar-usuarios.ps1              # Joiner: provisionamento em lote via CSV com idempotência e fail-safe
│   ├── mover-usuario.ps1                     # Mover: troca de OU/grupo sem Privilege Creep, vinculada a chamado
│   ├── desligar-usuario.ps1                  # Leaver: desabilitação, revogação de grupos e preservação de SID
│   └── auditar-identidades.ps1               # Auditoria Read-Only: detecção de SoD e Configuration Drift
├── data/
│   └── exemplo-lote-joiner.csv               # Lote sanitizado de entrada para o fluxo Joiner
├── evidence/
│   ├── log-provisionamento-sample.csv        # Evidência real do Joiner (Pulado, Criado e Erro)
│   ├── log-mover-sample.csv                  # Evidência real do Mover (troca de grupo sem privilégio residual)
│   ├── log-leaver-sample.csv                 # Evidência real do Leaver (Desligado com SID e Erro controlado)
│   ├── relatorio-auditoria-alertas.csv       # Evidência da auditoria detectando desvios (SoD e Leaver com grupo)
│   └── relatorio-auditoria-limpo.csv         # Evidência pós-remediação com 7/7 identidades em conformidade (OK)
└── docs/
    ├── jml-workflow.md                       # Fluxo operacional JML, controles RBAC e contrato de dados CSV
    └── audit-rules.md                        # Regras da auditoria Read-Only, precedência de alertas e validação
```

---

## Scripts de Automação e Controles de Segurança

> **Pré-requisitos:** Windows Server com módulo `ActiveDirectory` do PowerShell (RSAT/ADDS) e permissões delegadas na árvore `OU=Users,OU=Corp,DC=corp,DC=lab`.

| Script | Etapa | Objetivo | Principais Controles de Segurança | Exemplo Real de Uso |
| :--- | :--- | :--- | :--- | :--- |
| [`scripts/provisionar-usuarios.ps1`](scripts/provisionar-usuarios.ps1) | **Joiner** | Provisionar contas em lote a partir de um CSV (`Nome`, `Sobrenome`, `Login`, `Departamento`, `Cargo`) e gerar log CSV. | Checagem de **idempotência** (`SamAccountName`); senha via `Read-Host -AsSecureString`; `ChangePasswordAtLogon = $true`; política **RBAC fail-safe** (rejeita departamentos não mapeados); `try/catch` com `ErrorAction = "Stop"` e log de auditoria. | `.\scripts\provisionar-usuarios.ps1 -CaminhoCsv ".\data\exemplo-lote-joiner.csv" -CaminhoLog "C:\IAM-Lab\log-provisionamento.csv"` |
| [`scripts/mover-usuario.ps1`](scripts/mover-usuario.ps1) | **Mover** | Transferir usuário entre departamentos/OUs e realinhar seus grupos de acesso. | Mitigação de **Privilege Creep** (remove todos os grupos exceto `Domain Users` antes de atribuir o novo); exige `-Chamado` obrigatório gravado em `Description` e no CSV (`-Append`); validação de departamento mapeado. | `.\scripts\mover-usuario.ps1 -SamAccountName "legolas.greenleaf" -NovoDepartamento "Financeiro" -Chamado "REQ-2026-0101"` |
| [`scripts/desligar-usuario.ps1`](scripts/desligar-usuario.ps1) | **Leaver** | Executar o desligamento seguro de uma conta no Active Directory. | **Desabilita** a conta (`Disable-ADAccount`) sem excluir, preservando o **SID** para auditoria; revoga todos os grupos exceto `Domain Users`; registra data e `-Chamado` em `Description`; captura falhas de objeto inexistente em log CSV (`-Append`). | `.\scripts\desligar-usuario.ps1 -SamAccountName "legolas.greenleaf" -Chamado "INC-2026-0205"` |
| [`scripts/auditar-identidades.ps1`](scripts/auditar-identidades.ps1) | **Auditoria (Read-Only)** | Inspecionar todas as contas sob `-SearchBase` e sinalizar desvios de governança sem alterar o AD. | Execução estritamente **Read-Only** (`Get-ADUser` e `Get-ADPrincipalGroupMembership`); detecta `ALERTA_LEAVER_COM_GRUPO`, `ALERTA_SOD_MULTI_AREA` e `ALERTA_SEM_GRUPO`; exporta evidência completa com `SID`, `Ativo`, grupos e `Description`. | `.\scripts\auditar-identidades.ps1 -SearchBase "OU=Users,OU=Corp,DC=corp,DC=lab" -CaminhoCsv "C:\IAM-Lab\relatorio-auditoria.csv"` |

---

## Evidências Reais Validadas em Laboratório

Os arquivos em [`evidence/`](evidence/) contêm saídas reais sanitizadas executadas no laboratório `corp.lab` (com identidades fictícias), demonstrando cenários de sucesso, proteção contra falhas e ciclo completo de auditoria e remediação.

### 1. Joiner — Idempotência e Fail-Safe ([`evidence/log-provisionamento-sample.csv`](evidence/log-provisionamento-sample.csv))
A partir do lote de entrada [`data/exemplo-lote-joiner.csv`](data/exemplo-lote-joiner.csv) (3 registros), o script validou os três comportamentos críticos em uma única execução:
- **Idempotência (`Pulado`):** `aragorn.elessar` já existia no AD e foi preservado sem tentativa de recriação ou erro destrutivo.
- **Provisionamento conforme RBAC (`Criado`):** `legolas.greenleaf` foi criado em `OU=TI,OU=Users,OU=Corp,DC=corp,DC=lab` e adicionado ao grupo `GG_HelpDesk`.
- **Fail-Safe de política (`Erro`):** `gimli.gloin` (`Departamento: Marketing`) foi bloqueado com a mensagem `Departamento 'Marketing' nao mapeado na politica de IAM.`, impedindo criação de conta fora das OUs/grupos homologados.

### 2. Mover — Mitigação de Privilege Creep ([`evidence/log-mover-sample.csv`](evidence/log-mover-sample.csv))
- **Chamado `REQ-2026-0101`:** `legolas.greenleaf` foi transferido de `TI` para `Financeiro`.
- O log comprova a remoção do acesso anterior (`GruposRemovidos: GG_HelpDesk`) e a concessão exclusiva do novo papel (`GrupoAdicionado: GG_Financeiro`), com status `Movido` (*"Movimentacao concluida sem privilegios residuais"*).

### 3. Leaver — Preservação de SID e Falha Controlada ([`evidence/log-leaver-sample.csv`](evidence/log-leaver-sample.csv))
- **Desligamento completo (`INC-2026-0205`):** `legolas.greenleaf` teve a conta desabilitada, o grupo `GG_Financeiro` revogado e o **SID** registrado em log (`S-1-5-21-3308513407-3500637635-2985195617-1113`), com atualização do atributo `Description` (`Desligado em 22/12/2026 - Chamado INC-2026-0205`).
- **Falha controlada (`INC-2026-0206`):** a tentativa contra o usuário inexistente `gollum.smeagol` foi capturada no bloco `catch` e gravada com status `Erro` (`Cannot find an object with identity: 'gollum.smeagol' under: 'DC=corp,DC=lab'.`), mantendo a trilha de auditoria íntegra.

### 4. Auditoria Read-Only — Detecção de Configuration Drift e Remediação (`7/7 OK`)
O script [`scripts/auditar-identidades.ps1`](scripts/auditar-identidades.ps1) foi validado em um ciclo completo de detecção e correção sobre as 7 identidades de `OU=Users,OU=Corp,DC=corp,DC=lab`, com os desvios inseridos via **simulação controlada** para testar a eficácia das regras de detecção:

1. **Execução inicial com desvios ([`evidence/relatorio-auditoria-alertas.csv`](evidence/relatorio-auditoria-alertas.csv)):**
   - **5 contas `OK`** (`arwen.undomiel`, `legolas.greenleaf`, `samwise.gamgee`, `merry.brandybuck` e `aragorn.elessar`);
   - **`frodo.baggins` → `ALERTA_SOD_MULTI_AREA`:** conta ativa em `Financeiro` acumulando `GG_Financeiro; GG_HelpDesk` (violação de **SoD**);
   - **`pippin.took` → `ALERTA_LEAVER_COM_GRUPO`:** conta desabilitada (`Ativo: False`, *Desligado em 18/12/2026*) que ainda mantinha vínculo residual com `GG_HelpDesk`.
2. **Reauditoria pós-remediação ([`evidence/relatorio-auditoria-limpo.csv`](evidence/relatorio-auditoria-limpo.csv)):**
   - Após remover `GG_HelpDesk` de `frodo.baggins` (mantendo apenas `GG_Financeiro`) e revogar o grupo residual `GG_HelpDesk` de `pippin.took`, a nova execução confirmou **7/7 identidades com status `OK`**.

---

## Boas Práticas de Segurança Aplicadas

- **Zero segredos hardcoded:** nenhuma senha, credencial ou dado sensível existe nos scripts ou evidências do repositório.
- **Entrada segura de senha:** o provisionamento coleta a senha inicial em tempo de execução com `Read-Host -AsSecureString` e exige troca imediata no primeiro logon (`ChangePasswordAtLogon = $true`).
- **Rastreabilidade por chamado e SID:** operações de Mover e Leaver exigem parâmetro obrigatório `-Chamado`, atualizam o atributo `Description` no AD e preservam o **SID** em desligamentos (desabilitação em vez de exclusão).
- **Auditoria não destrutiva:** a verificação de conformidade é estritamente **Read-Only**, separando a etapa de detecção da etapa de remediação.
- **Higiene de repositório (`.gitignore` DevSecOps):** política **default-deny** bloqueando `*.csv` globalmente com **allowlist** restrita a `!data/*.csv` e `!evidence/*.csv`, além de bloqueio de logs brutos, PowerShell transcripts, dumps de AD e uma camada final **fail-safe** para `.env`, `*.clixml`, chaves/certificados (`*.pfx`, `*.key`, `*.pem`) e nomes sensíveis (`*cred*`, `*secret*`, `*password*`, `*token*`, `*_raw.*`, `*_bruto.*`).

---

## Documentação Complementar

- [Fluxo Operacional JML (`docs/jml-workflow.md`)](docs/jml-workflow.md) — detalhamento do ciclo Joiner, Mover e Leaver, diagrama decisório, controles de segurança e contrato de colunas CSV.
- [Regras de Auditoria e Governança (`docs/audit-rules.md`)](docs/audit-rules.md) — princípio **Read-Only**, critérios de detecção de desvios, tratamento técnico de exportação CSV e validação empírica.
