#Requires -RunAsAdministrator
<#
  Conchita WINS - accélère le réseau de la VM Home Assistant (Default Switch).
  Désactive le « Large Send Offload » (LSO) sur la SEULE carte virtuelle vEthernet de la VM
  (pas sur le Wi-Fi ni le câble du PC), cause connue de téléchargements lents dans les VM Hyper-V.
  La carte virtuelle se réinitialise ~2 s : la VM reprend son téléchargement d'elle-même.
  Le Software RSC du commutateur est aussi désactivé si Windows l'autorise (pas sur le Default Switch).
  Réversible : 5_accelerer_reseau_vm.bat annuler
  Journal complet : outils\reglage_reseau.log
#>
param([switch]$Annuler)
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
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
        Info "Carte virtuelle '$($h.Name)' : LSO v2 IPv4=$($lso.IPv4Enabled) IPv6=$($lso.IPv6Enabled) / RSC IPv4=$($rsc.IPv4Enabled)"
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
    if ($carte -notlike 'vEthernet (*') { throw "Carte inattendue '$carte' : rien n'est modifié" }
    if ($Annuler) {
        Etape "Annulation : LSO réactivé sur '$carte'"
        Enable-NetAdapterLso -Name $carte -IPv4 -IPv6
    } else {
        Etape "Réglage : LSO désactivé sur '$carte' (seulement la carte virtuelle)"
        Disable-NetAdapterLso -Name $carte -IPv4 -IPv6
    }
    Ok "LSO modifié sur '$carte'"
    if ($sw.Name -ne 'Default Switch') {
        try { Set-VMSwitch -Name $sw.Name -EnableSoftwareRsc ([bool]$Annuler); Ok "Software RSC du commutateur = $([bool]$Annuler)" }
        catch { Info "Software RSC non modifiable sur '$($sw.Name)' : $_" }
    } else { Info "Software RSC : non modifiable sur le Default Switch (Windows le gère), laissé tel quel" }
    Info "Attente de 15 s que la carte virtuelle revienne..."
    Start-Sleep -Seconds 15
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
