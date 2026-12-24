param(
    [Parameter(Mandatory = $false)]
    [string]$SearchBase = "OU=Users,OU=Corp,DC=corp,DC=lab",

    [Parameter(Mandatory = $false)]
    [string]$CaminhoCsv = "C:\IAM-Lab\relatorio-auditoria.csv"
)

$dataAuditoria = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
$usuarios = Get-ADUser -Filter * -SearchBase $SearchBase -Properties Department, Title, Description
$relatorio = @()

foreach ($u in $usuarios) {
    $grupos = @(Get-ADPrincipalGroupMembership -Identity $u.SamAccountName | Where-Object { $_.Name -ne "Domain Users" })
    $nomesGrupos = @($grupos | Select-Object -ExpandProperty Name)
    $textoGrupos = if ($grupos.Count -gt 0) { $nomesGrupos -join "; " } else { "Nenhum" }

    $statusAuditoria = "OK"

    if (-not $u.Enabled -and $grupos.Count -gt 0) {
        $statusAuditoria = "ALERTA_LEAVER_COM_GRUPO"
    }
    elseif ($u.Enabled -and ($nomesGrupos -contains "GG_HelpDesk") -and ($nomesGrupos -contains "GG_Financeiro")) {
        $statusAuditoria = "ALERTA_SOD_MULTI_AREA"
    }
    elseif ($u.Enabled -and $grupos.Count -eq 0) {
        $statusAuditoria = "ALERTA_SEM_GRUPO"
    }

    $linha = [PSCustomObject]@{
        DataAuditoria   = $dataAuditoria
        SamAccountName  = $u.SamAccountName
        Nome            = $u.Name
        Departamento    = $u.Department
        Ativo           = $u.Enabled
        QtdGrupos       = $grupos.Count
        Grupos          = $textoGrupos
        StatusAuditoria = $statusAuditoria
        Description     = $u.Description
        SID             = $u.SID.Value
    }

    $relatorio += $linha
}

$relatorio | Export-Csv -Path $CaminhoCsv -NoTypeInformation -Encoding UTF8
Write-Host "Auditoria concluida! Relatorio salvo em: $CaminhoCsv" -ForegroundColor Green
$relatorio | Format-Table SamAccountName, Ativo, QtdGrupos, Grupos, StatusAuditoria -AutoSize
