param(
    [string]$CaminhoCsv = "C:\IAM-Lab\lote-aula35.csv",
    [string]$CaminhoLog = "C:\IAM-Lab\log-provisionamento.csv"
)

$senha = Read-Host -Prompt "Digite a senha inicial padrao" -AsSecureString
$usuarios = Import-Csv -Path $CaminhoCsv
$log = @()

foreach ($u in $usuarios) {
    $dataHora = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $login = $u.Login

    # 1. Checagem de idempotencia
    $existe = Get-ADUser -Filter "SamAccountName -eq '$login'"
    if ($existe) {
        Write-Host "[PULADO] $login ja existe no AD." -ForegroundColor Yellow
        $log += [PSCustomObject]@{
            DataHora     = $dataHora
            Login        = $login
            Departamento = $u.Departamento
            Status       = "Pulado"
            Detalhes     = "Usuario ja existente no AD"
        }
        continue
    }

    # 2. Tentativa controlada de provisionamento
    try {
        if ($u.Departamento -eq "TI") {
            $ou = "OU=TI,OU=Users,OU=Corp,DC=corp,DC=lab"
            $grupo = "GG_HelpDesk"
        }
        elseif ($u.Departamento -eq "Financeiro") {
            $ou = "OU=Financeiro,OU=Users,OU=Corp,DC=corp,DC=lab"
            $grupo = "GG_Financeiro"
        }
        else {
            throw "Departamento '$($u.Departamento)' nao mapeado na politica de IAM."
        }

        $paramsUsuario = @{
            Name                  = "$($u.Nome) $($u.Sobrenome)"
            GivenName             = $u.Nome
            Surname               = $u.Sobrenome
            SamAccountName        = $login
            UserPrincipalName     = "$login@corp.lab"
            Department            = $u.Departamento
            Title                 = $u.Cargo
            Path                  = $ou
            AccountPassword       = $senha
            Enabled               = $true
            ChangePasswordAtLogon = $true
            ErrorAction           = "Stop"
        }

        New-ADUser @paramsUsuario
        Add-ADGroupMember -Identity $grupo -Members $login -ErrorAction Stop

        Write-Host "[CRIADO] $login em $ou ($grupo)." -ForegroundColor Green
        $log += [PSCustomObject]@{
            DataHora     = $dataHora
            Login        = $login
            Departamento = $u.Departamento
            Status       = "Criado"
            Detalhes     = "Conta criada em $ou e adicionada ao grupo $grupo"
        }
    }
    catch {
        Write-Host "[ERRO] Falha ao provisionar $login : $($_.Exception.Message)" -ForegroundColor Red
        $log += [PSCustomObject]@{
            DataHora     = $dataHora
            Login        = $login
            Departamento = $u.Departamento
            Status       = "Erro"
            Detalhes     = $_.Exception.Message
        }
    }
}

$log | Export-Csv -Path $CaminhoLog -NoTypeInformation -Encoding UTF8
Write-Host "`nLog de auditoria salvo em: $CaminhoLog" -ForegroundColor Cyan
