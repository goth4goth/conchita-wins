#Requires -RunAsAdministrator
<#
  Conchita WINS - accélère le réseau de la VM Home Assistant (Default Switch).
  Désactive le « Software RSC » (regroupement des paquets reçus) sur le commutateur virtuel,
  cause connue de téléchargements lents dans les VM Hyper-V. Ne touche à AUCUNE carte du PC,
  ne redémarre ni la VM ni le réseau. Réversible : 5_accelerer_reseau_vm.bat annuler
  Journal complet : outils\reglage_reseau.log
#>
param([switch]$Annuler)
$ProgressPreference = 'SilentlyContinue'
$Journal = Join-Path $PSScriptRoot 'reglage_reseau.log'
$NomVM   = 'Home Assistant'
Start-Transcript -Path $Journal -Append | Out-Null
function Etape($t) { Write-Host "`n=== $t ===" -ForegroundColor Yellow }
function Ok($t)    { Write-Host "  OK  $t" -ForegroundColor Green }
function Info($t)  { Write-Host "      $t" }
function Etat {
    $na = Get-VMNetworkAdapter -VMName $NomVM | Select-Object -First 1
    $sw = Get-VMSwitch -Name $na.SwitchName
    Info "VM '$NomVM' : état=$((Get-VM -Name $NomVM).State) commutateur='$($sw.Name)' type=$($sw.SwitchType) IP=$($na.IPAddresses -join ',')"
    Info "Software RSC du commutateur : $($sw.SoftwareRscEnabled)"
    $h = Get-NetAdapter -Name "vEthernet ($($sw.Name))" -ErrorAction SilentlyContinue
    if ($h) {
        $lso = Get-NetAdapterLso -Name $h.Name -ErrorAction SilentlyContinue
        $rsc = Get-NetAdapterRsc -Name $h.Name -ErrorAction SilentlyContinue
        Info "Carte hôte '$($h.Name)' : LSO v2 IPv4=$($lso.IPv4Enabled) / RSC IPv4=$($rsc.IPv4Enabled) (non modifiés par ce script)"
        $s = Get-NetAdapterStatistics -Name $h.Name -ErrorAction SilentlyContinue
        if ($s) { Info "Octets envoyés vers la VM : $([math]::Round($s.SentBytes/1MB)) Mo" }
    }
    return $sw
}
function Debit($nomCarte) {
    $a = (Get-NetAdapterStatistics -Name $nomCarte).SentBytes; Start-Sleep -Seconds 30
    $b = (Get-NetAdapterStatistics -Name $nomCarte).SentBytes
    $mbps = [math]::Round((($b - $a) * 8 / 30) / 1MB, 1)
    Info "Débit vers la VM sur 30 s : $mbps Mbit/s"
    return $mbps
}
try {
    Etape "État avant"
    $sw = Etat
    $carte = "vEthernet ($($sw.Name))"
    $avant = Debit $carte
    if ($Annuler) {
        Etape "Annulation : Software RSC réactivé"
        Set-VMSwitch -Name $sw.Name -EnableSoftwareRsc $true
    } else {
        Etape "Réglage : Software RSC désactivé sur '$($sw.Name)'"
        Set-VMSwitch -Name $sw.Name -EnableSoftwareRsc $false
    }
    Ok "Réglage appliqué (sans couper le réseau)"
    Etape "État après"
    $sw = Etat
    $apres = Debit $carte
    Ok "Débit vers la VM : avant $avant Mbit/s, après $apres Mbit/s"
}
catch {
    Write-Host "`n  !!  ERREUR : $_ (ligne $($_.InvocationInfo.ScriptLineNumber))" -ForegroundColor Red
    Write-Host "      Rien d'autre n'a été modifié. Dis-le à Claude (il lira outils\reglage_reseau.log)." -ForegroundColor Red
}
finally { Stop-Transcript | Out-Null }
