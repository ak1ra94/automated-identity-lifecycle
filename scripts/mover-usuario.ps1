param(
    [Parameter(Mandatory = $true)]
    [string]$SamAccountName,

    [Parameter(Mandatory = $true)]
    [string]$NovoDepartamento,

    [Parameter(Mandatory = $true)]
    [string]$Chamado
)

$dataHora = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
$deptoAnterior = ""
$gruposRemovidos = @()
$grupoNovo = ""

try {
    if ($NovoDepartamento -eq "TI") {
        $novaOU = "OU=TI,OU=Users,OU=Corp,DC=corp,DC=lab"
        $grupoNovo = "GG_HelpDesk"
    }
    elseif ($NovoDepartamento -eq "Financeiro") {
        $novaOU = "OU=Financeiro,OU=Users,OU=Corp,DC=corp,DC=lab"
        $grupoNovo = "GG_Financeiro"
    }
    else {
        throw "Departamento '$NovoDepartamento' nao mapeado na politica de IAM."
    }

    $usuario = Get-ADUser -Identity $SamAccountName -Properties Department -ErrorAction Stop
    $deptoAnterior = $usuario.Department

    $gruposAtuais = Get-ADPrincipalGroupMembership -Identity $SamAccountName -ErrorAction Stop
    foreach ($grupo in $gruposAtuais) {
        if ($grupo.Name -ne "Domain Users") {
            Remove-ADGroupMember -Identity $grupo.Name -Members $SamAccountName -Confirm:$false -ErrorAction Stop
            $gruposRemovidos += $grupo.Name
        }
    }

    Move-ADObject -Identity $usuario.DistinguishedName -TargetPath $novaOU -ErrorAction Stop
    Set-ADUser -Identity $SamAccountName -Department $NovoDepartamento -Description "Movido para $NovoDepartamento - Chamado $Chamado" -ErrorAction Stop
    Add-ADGroupMember -Identity $grupoNovo -Members $SamAccountName -ErrorAction Stop

    $registro = [PSCustomObject]@{
        DataHora        = $dataHora
        Chamado         = $Chamado
        Usuario         = $SamAccountName
        DeptoAnterior   = $deptoAnterior
        NovoDepto       = $NovoDepartamento
        GruposRemovidos = ($gruposRemovidos -join "; ")
        GrupoAdicionado = $grupoNovo
        Status          = "Movido"
        Detalhe         = "Movimentacao concluida sem privilegios residuais"
    }
}
catch {
    $registro = [PSCustomObject]@{
        DataHora        = $dataHora
        Chamado         = $Chamado
        Usuario         = $SamAccountName
        DeptoAnterior   = $deptoAnterior
        NovoDepto       = $NovoDepartamento
        GruposRemovidos = ($gruposRemovidos -join "; ")
        GrupoAdicionado = ""
        Status          = "Erro"
        Detalhe         = $_.Exception.Message
    }
}

$registro | Export-Csv -Path "C:\IAM-Lab\log-mover.csv" -NoTypeInformation -Encoding UTF8 -Append
$registro
