# Automated Identity Lifecycle (IAM JML & Access Audit)

[![Ler em Português](https://img.shields.io/badge/EN--US-Mudar%20para%20PT--BR-1f6feb?style=flat-square)](README.md)

Identity lifecycle automation (**JML — Joiner, Mover, Leaver**) and **Read-Only** access governance auditing in **Active Directory** using **PowerShell**.

Built and validated in a **Windows Server 2025** lab (`DC01`, domain `corp.lab`), focused on reducing manual provisioning errors, preventing **Privilege Creep**, enforcing **RBAC** and **SoD (Segregation of Duties)**, preserving ticket-based traceability, and detecting **Configuration Drift** in a reproducible way.

---

## IAM Governance Objective

In manually managed Active Directory environments, operational gaps across the account lifecycle commonly introduce recurring risks:
- **Non-standard provisioned accounts** or accounts assigned to unauthorized departments;
- **Privilege Creep** during internal transfers (users changing departments while retaining legacy security groups);
- **Offboarded accounts with residual access** or deleted accounts without preserving forensic history (**SID**);
- **SoD violations** and **Configuration Drift** that go unnoticed without periodic verification.

This repository consolidates 4 modular PowerShell scripts that enforce these controls in an auditable manner, producing structured CSV evidence for every lifecycle operation and audit cycle.

### Lab Scope and RBAC Policy (`corp.lab`)

| Department (`Departamento`) | Target OU | Security Group (RBAC) |
| :--- | :--- | :--- |
| `TI` | `OU=TI,OU=Users,OU=Corp,DC=corp,DC=lab` | `GG_HelpDesk` |
| `Financeiro` | `OU=Financeiro,OU=Users,OU=Corp,DC=corp,DC=lab` | `GG_Financeiro` |
| Any other value | *Blocked (Fail-Safe)* | *None — controlled error logged to CSV* |

---

## Repository Structure

```text
automated-identity-lifecycle/
├── README.md                                 # Main project documentation (PT-BR)
├── README.en.md                              # English version of the project documentation (EN-US)
├── .gitignore                                # DevSecOps policy (default-deny for CSVs + secrets fail-safe)
├── scripts/
│   ├── provisionar-usuarios.ps1              # Joiner: batch CSV provisioning with idempotency and fail-safe
│   ├── mover-usuario.ps1                     # Mover: OU/group change preventing Privilege Creep, tied to ticket
│   ├── desligar-usuario.ps1                  # Leaver: account disablement, group revocation, and SID preservation
│   └── auditar-identidades.ps1               # Read-Only Audit: SoD and Configuration Drift detection
├── data/
│   └── exemplo-lote-joiner.csv               # Sanitized input batch for the Joiner workflow
├── evidence/
│   ├── log-provisionamento-sample.csv        # Real Joiner evidence (Pulado, Criado, and Erro)
│   ├── log-mover-sample.csv                  # Real Mover evidence (group swap with zero residual privileges)
│   ├── log-leaver-sample.csv                 # Real Leaver evidence (Desligado with SID and controlled Erro)
│   ├── relatorio-auditoria-alertas.csv       # Audit evidence detecting drift (SoD and Leaver with group)
│   └── relatorio-auditoria-limpo.csv         # Post-remediation evidence with 7/7 compliant identities (OK)
└── docs/
    ├── jml-workflow.md                       # JML operational workflow, RBAC controls, and CSV data contract
    └── audit-rules.md                        # Read-Only audit rules, anomaly detection, and validation cycle
```

---

## Automation Scripts and Security Controls

> **Prerequisites:** Windows Server with the PowerShell `ActiveDirectory` module (RSAT/ADDS) and delegated permissions on `OU=Users,OU=Corp,DC=corp,DC=lab`.

| Script | Stage | Objective | Key Security Controls | Real Usage Example |
| :--- | :--- | :--- | :--- | :--- |
| [`scripts/provisionar-usuarios.ps1`](scripts/provisionar-usuarios.ps1) | **Joiner** | Batch-provision accounts from a CSV (`Nome`, `Sobrenome`, `Login`, `Departamento`, `Cargo`) and export a CSV audit log. | **Idempotency** check (`SamAccountName`); password prompted via `Read-Host -AsSecureString`; `ChangePasswordAtLogon = $true`; **RBAC fail-safe** policy (rejects unmapped departments); `try/catch` with `ErrorAction = "Stop"` and CSV logging. | `.\scripts\provisionar-usuarios.ps1 -CaminhoCsv ".\data\exemplo-lote-joiner.csv" -CaminhoLog "C:\IAM-Lab\log-provisionamento.csv"` |
| [`scripts/mover-usuario.ps1`](scripts/mover-usuario.ps1) | **Mover** | Transfer a user across departments/OUs and realign security group memberships. | **Privilege Creep** mitigation (removes all groups except `Domain Users` before granting the new group); mandatory `-Chamado` parameter written to `Description` and CSV (`-Append`); mapped-department validation. | `.\scripts\mover-usuario.ps1 -SamAccountName "legolas.greenleaf" -NovoDepartamento "Financeiro" -Chamado "REQ-2026-0101"` |
| [`scripts/desligar-usuario.ps1`](scripts/desligar-usuario.ps1) | **Leaver** | Perform secure account offboarding in Active Directory. | **Disables** the account (`Disable-ADAccount`) instead of deleting it, preserving the **SID** for auditing; revokes all groups except `Domain Users`; records date and `-Chamado` in `Description`; captures missing-object errors in CSV (`-Append`). | `.\scripts\desligar-usuario.ps1 -SamAccountName "legolas.greenleaf" -Chamado "INC-2026-0205"` |
| [`scripts/auditar-identidades.ps1`](scripts/auditar-identidades.ps1) | **Audit (Read-Only)** | Inspect all accounts under `-SearchBase` and flag governance drift without modifying AD. | Strictly **Read-Only** execution (`Get-ADUser` and `Get-ADPrincipalGroupMembership`); flags `ALERTA_LEAVER_COM_GRUPO`, `ALERTA_SOD_MULTI_AREA`, and `ALERTA_SEM_GRUPO`; exports full CSV evidence with `SID`, `Ativo`, groups, and `Description`. | `.\scripts\auditar-identidades.ps1 -SearchBase "OU=Users,OU=Corp,DC=corp,DC=lab" -CaminhoCsv "C:\IAM-Lab\relatorio-auditoria.csv"` |

---

## Real Lab-Validated Evidence

The files under [`evidence/`](evidence/) contain real sanitized outputs generated in the `corp.lab` lab (using fictional identities), demonstrating success paths, failure handling, and the complete audit-to-remediation cycle.

### 1. Joiner — Idempotency and Fail-Safe ([`evidence/log-provisionamento-sample.csv`](evidence/log-provisionamento-sample.csv))
From the input batch [`data/exemplo-lote-joiner.csv`](data/exemplo-lote-joiner.csv) (3 records), the script validated three core behaviors in a single run:
- **Idempotency (`Pulado`):** `aragorn.elessar` already existed in AD and was skipped without overwriting or throwing a destructive error.
- **RBAC-compliant provisioning (`Criado`):** `legolas.greenleaf` was created in `OU=TI,OU=Users,OU=Corp,DC=corp,DC=lab` and added to `GG_HelpDesk`.
- **Policy Fail-Safe (`Erro`):** `gimli.gloin` (`Departamento: Marketing`) was blocked with `Departamento 'Marketing' nao mapeado na politica de IAM.`, preventing account creation outside approved OUs/groups.

### 2. Mover — Privilege Creep Mitigation ([`evidence/log-mover-sample.csv`](evidence/log-mover-sample.csv))
- **Ticket `REQ-2026-0101`:** `legolas.greenleaf` was transferred from `TI` to `Financeiro`.
- The log proves removal of the previous group (`GruposRemovidos: GG_HelpDesk`) and exclusive assignment of the new role (`GrupoAdicionado: GG_Financeiro`), with status `Movido` (*"Movimentacao concluida sem privilegios residuais"*).

### 3. Leaver — SID Preservation and Controlled Failure ([`evidence/log-leaver-sample.csv`](evidence/log-leaver-sample.csv))
- **Complete offboarding (`INC-2026-0205`):** `legolas.greenleaf` was disabled, `GG_Financeiro` was revoked, and the **SID** was recorded in the log (`S-1-5-21-3308513407-3500637635-2985195617-1113`), along with updating `Description` (`Desligado em 22/12/2026 - Chamado INC-2026-0205`).
- **Controlled failure (`INC-2026-0206`):** running against the non-existent user `gollum.smeagol` was caught in the `catch` block and recorded with status `Erro` (`Cannot find an object with identity: 'gollum.smeagol' under: 'DC=corp,DC=lab'.`), keeping the audit trail intact.

### 4. Read-Only Audit — Configuration Drift Detection and Remediation (`7/7 OK`)
[`scripts/auditar-identidades.ps1`](scripts/auditar-identidades.ps1) was validated through a full detection-and-remediation cycle across all 7 identities in `OU=Users,OU=Corp,DC=corp,DC=lab`, with drift scenarios introduced via **controlled simulation** to verify the detection rules:

1. **Initial run detecting drift ([`evidence/relatorio-auditoria-alertas.csv`](evidence/relatorio-auditoria-alertas.csv)):**
   - **5 `OK` accounts** (`arwen.undomiel`, `legolas.greenleaf`, `samwise.gamgee`, `merry.brandybuck`, and `aragorn.elessar`);
   - **`frodo.baggins` → `ALERTA_SOD_MULTI_AREA`:** active account in `Financeiro` holding both `GG_Financeiro; GG_HelpDesk` (**SoD** violation);
   - **`pippin.took` → `ALERTA_LEAVER_COM_GRUPO`:** disabled account (`Ativo: False`, *Desligado em 18/12/2026*) still retaining residual membership in `GG_HelpDesk`.
2. **Post-remediation re-audit ([`evidence/relatorio-auditoria-limpo.csv`](evidence/relatorio-auditoria-limpo.csv)):**
   - After removing `GG_HelpDesk` from `frodo.baggins` (retaining only `GG_Financeiro`) and revoking the residual `GG_HelpDesk` group from `pippin.took`, the follow-up audit confirmed **7/7 identities as `OK`**.

---

## Security Best Practices Applied

- **Zero hardcoded secrets:** no passwords, credentials, or sensitive data exist anywhere in the scripts or evidence files.
- **Secure password handling:** provisioning collects the initial password at runtime using `Read-Host -AsSecureString` and enforces password change on first logon (`ChangePasswordAtLogon = $true`).
- **Ticket and SID traceability:** Mover and Leaver operations require a mandatory `-Chamado` parameter, update the AD `Description` attribute, and preserve the **SID** during offboarding (disablement instead of deletion).
- **Non-destructive auditing:** compliance verification is strictly **Read-Only**, separating drift detection from remediation.
- **Repository hygiene (DevSecOps `.gitignore`):** **default-deny** policy blocking `*.csv` globally with an explicit **allowlist** restricted to `!data/*.csv` and `!evidence/*.csv`, blocking raw logs, PowerShell transcripts, and AD dumps, plus a final **fail-safe** layer for `.env`, `*.clixml`, keys/certificates (`*.pfx`, `*.key`, `*.pem`), and sensitive patterns (`*cred*`, `*secret*`, `*password*`, `*token*`, `*_raw.*`, `*_bruto.*`).

---

## Additional Documentation

- [JML Operational Workflow (`docs/jml-workflow.md`)](docs/jml-workflow.md) — Joiner, Mover, and Leaver lifecycle details, decision flowchart, security controls, and CSV data contract *(PT-BR)*.
- [Audit and Governance Rules (`docs/audit-rules.md`)](docs/audit-rules.md) — **Read-Only** audit design, anomaly detection rules, CSV serialization handling, and empirical validation *(PT-BR)*.
