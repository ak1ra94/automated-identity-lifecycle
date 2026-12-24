param(
    [Parameter(Mandatory = $true)]
    [string]$SamAccountName,

    [Parameter(Mandatory = $true)]
    [string]$Chamado
)

$dataHora = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
$dataCurta = Get-Date -Format "dd/MM/yyyy"
$gruposRemovidos = @()

try {
    $usuario = Get-ADUser -Identity $SamAccountName -ErrorAction Stop

    Disable-ADAccount -Identity $SamAccountName -ErrorAction Stop

    $gruposAtuais = Get-ADPrincipalGroupMembership -Identity $SamAccountName -ErrorAction Stop
    foreach ($grupo in $gruposAtuais) {
        if ($grupo.Name -ne "Domain Users") {
            Remove-ADGroupMember -Identity $grupo.Name -Members $SamAccountName -Confirm:$false -ErrorAction Stop
            $gruposRemovidos += $grupo.Name
        }
    }

    Set-ADUser -Identity $SamAccountName -Description "Desligado em $dataCurta - Chamado $Chamado" -ErrorAction Stop

    $registro = [PSCustomObject]@{
        DataHora        = $dataHora
        Chamado         = $Chamado
        Usuario         = $SamAccountName
        SID             = $usuario.SID.Value
        GruposRemovidos = ($gruposRemovidos -join "; ")
        Status          = "Desligado"
        Detalhe         = "Conta desabilitada e acessos revogados"
    }
}
catch {
    $registro = [PSCustomObject]@{
        DataHora        = $dataHora
        Chamado         = $Chamado
        Usuario         = $SamAccountName
        SID             = ""
        GruposRemovidos = ($gruposRemovidos -join "; ")
        Status          = "Erro"
        Detalhe         = $_.Exception.Message
    }
}

$registro | Export-Csv -Path "C:\IAM-Lab\log-leaver.csv" -NoTypeInformation -Encoding UTF8 -Append
$registro
