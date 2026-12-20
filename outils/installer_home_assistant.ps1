#Requires -RunAsAdministrator
<#
  Conchita WINS - installation de Home Assistant OS dans Hyper-V (gratuit).
  - Télécharge l'image officielle (github.com/home-assistant/operating-system)
  - Crée la VM "Home Assistant" (Gen 2, 2 Go, 2 CPU, Secure Boot désactivé)
  - Réseau, choisi automatiquement :
      * câble Ethernet branché avec Internet ET le PC a une autre connexion (Wi-Fi) : commutateur 'HA Câble'
        réservé à Home Assistant (pleine vitesse, joignable du téléphone ; le PC n'utilise pas ce câble) ;
      * sinon : 'Default Switch' d'Hyper-V (NAT), la connexion du PC n'est pas touchée.
    JAMAIS de commutateur externe sur le Wi-Fi (ralentissait tout le PC en 1.1.2).
  - Tâche planifiée « Conchita - réseau Home Assistant » au démarrage de Windows puis toutes les 2 min :
    câble débranché => repli automatique sur le Default Switch (Wi-Fi du PC), câble rebranché => retour
    sur le câble. N'écrit dans outils\reseau_auto.log que lorsqu'elle change quelque chose.
  - Démarrage automatique avec Windows
  Relançable sans risque : si la VM existe déjà, rien n'est recréé ; le script vérifie le réseau,
  retire l'ancien commutateur 'HA Externe' (v1.1.2, ralentissait le Wi-Fi), puis attend Home Assistant.
  Journal complet : outils\installation_ha.log
#>
param([switch]$ReseauSeulement)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Journal  = Join-Path $PSScriptRoot $(if ($ReseauSeulement) { 'reseau_auto.log' } else { 'installation_ha.log' })
$Adresse  = Join-Path $PSScriptRoot 'home_assistant_adresse.txt'
$NomVM    = 'Home Assistant'
$NomSwitch = 'HA Externe'
$NomNAT   = 'Default Switch'
$NomCable = 'HA Câble'
$NomTache = 'Conchita - réseau Home Assistant'
$NomHA    = 'homeassistant.mshome.net'   # nom stable fourni par le Default Switch
$Dossier  = Join-Path $env:SystemDrive 'HomeAssistantVM'
$script:Transcription = $false
function Demarrer-Journal { Start-Transcript -Path $Journal -Append | Out-Null; $script:Transcription = $true }

function Etape($t) { Write-Host "`n=== $t ===" -ForegroundColor Yellow }
function Ok($t)    { Write-Host "  OK  $t" -ForegroundColor Green }
function Info($t)  { Write-Host "      $t" }

function Mac-Tirets($m) { if ($m -and $m -ne '000000000000') { ($m -replace '(..)(?!$)', '$1-').ToUpper() } }

function Lister-Cartes {
    Info "Cartes réseau du PC :"
    foreach ($a in Get-NetAdapter | Sort-Object ifIndex) {
        $ip  = @(Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { $_.IPAddress }) -join ','
        $pr  = Get-NetConnectionProfile -InterfaceIndex $a.ifIndex -ErrorAction SilentlyContinue
        $met = (Get-NetIPInterface -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric
        Info ("  - {0} [{1}] type={7} état={2} vitesse={3} IP={4} Internet={5} métrique={6}" -f $a.Name, $a.InterfaceDescription, $a.Status, $a.LinkSpeed, $ip, $(if ($pr) { $pr.IPv4Connectivity } else { '-' }), $met, $a.PhysicalMediaType)
    }
    foreach ($s in Get-VMSwitch -ErrorAction SilentlyContinue) {
        Info ("  * commutateur '{0}' type={1} carte='{2}'" -f $s.Name, $s.SwitchType, $s.NetAdapterInterfaceDescription)
    }
}

function Cartes-Internet {
    @(Get-NetConnectionProfile -ErrorAction SilentlyContinue | Where-Object { $_.IPv4Connectivity -eq 'Internet' } |
        ForEach-Object { Get-NetAdapter -InterfaceIndex $_.InterfaceIndex -ErrorAction SilentlyContinue } | Where-Object { $_ })
}

function Hote-A-Internet($nomSwitch) {
    $h = Get-NetAdapter -Name "vEthernet ($nomSwitch)" -ErrorAction SilentlyContinue
    if (-not $h) { return $false }
    return [bool](Cartes-Internet | Where-Object { $_.ifIndex -eq $h.ifIndex })
}

# Renvoie le commutateur à utiliser ; $script:ReseauChange = $true si on l'a créé ou réparé.
function Preparer-Reseau {
    Etape "Réseau (commutateur virtuel externe)"
    $script:ReseauChange = $false
    Lister-Cartes
    $sw = Get-VMSwitch -Name $NomSwitch -ErrorAction SilentlyContinue
    if ($sw) {
        if (Hote-A-Internet $NomSwitch) {
            Ok "Commutateur '$NomSwitch' relié à '$($sw.NetAdapterInterfaceDescription)' : accès Internet OK"
            return $sw
        }
        Info "Commutateur '$NomSwitch' relié à '$($sw.NetAdapterInterfaceDescription)' : PAS d'accès Internet par cette carte, réparation."
    }
    $physiques = @(Cartes-Internet | Where-Object { $_.InterfaceDescription -notmatch 'Hyper-V' } |
        Sort-Object { (Get-NetIPInterface -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric })
    if ($physiques.Count -eq 0) {
        # Internet passe peut-être déjà par un autre commutateur externe (créé hors de ce script) : on le réutilise.
        $autre = Get-VMSwitch -SwitchType External -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne $NomSwitch -and (Hote-A-Internet $_.Name) } | Select-Object -First 1
        if ($autre) {
            Ok "Commutateur externe existant réutilisé (accès Internet OK) : $($autre.Name)"
            $script:ReseauChange = $true
            return $autre
        }
        throw "Aucune carte réseau avec accès Internet trouvée (Wi-Fi ou câble). Vérifie que le PC a Internet, puis relance."
    }
    $carte = $physiques[0]
    Info "Carte choisie (celle qui a Internet) : $($carte.Name) ($($carte.InterfaceDescription))"
    Info "La connexion du PC va se couper quelques secondes..."
    if ($sw) {
        Set-VMSwitch -Name $NomSwitch -NetAdapterName $carte.Name -AllowManagementOS $true
        Ok "Commutateur '$NomSwitch' réparé : maintenant relié à $($carte.Name)"
    } else {
        $sw = New-VMSwitch -Name $NomSwitch -NetAdapterName $carte.Name -AllowManagementOS $true
        Ok "Commutateur '$NomSwitch' créé sur $($carte.Name)"
    }
    $script:ReseauChange = $true
    $fin = (Get-Date).AddSeconds(90)
    while ((Get-Date) -lt $fin -and -not (Hote-A-Internet $NomSwitch)) { Start-Sleep -Seconds 5 }
    if (Hote-A-Internet $NomSwitch) { Ok "Le PC a retrouvé Internet par '$NomSwitch'" }
    else { Info "Le PC n'a pas encore retrouvé Internet par '$NomSwitch' après 90 s (on continue, c'est noté)." ; Lister-Cartes }
    return (Get-VMSwitch -Name $NomSwitch)
}

# Branche la VM sur le commutateur ; si le réseau a changé, débranche/rebranche le câble virtuel
# pour que Home Assistant redemande une adresse (pas de redémarrage de la VM).
function Brancher-VM($sw) {
    $na = Get-VMNetworkAdapter -VMName $NomVM | Select-Object -First 1
    $ancien = [string]$na.SwitchName
    Info "Carte de la VM : commutateur='$ancien' MAC=$(Mac-Tirets $na.MacAddress)"
    if ($ancien -ne $sw.Name) {
        if ((Get-VM -Name $NomVM).State -eq 'Running') { Disconnect-VMNetworkAdapter -VMName $NomVM; Start-Sleep -Seconds 3 }
        Connect-VMNetworkAdapter -VMName $NomVM -SwitchName $sw.Name
        Ok "VM branchée sur '$($sw.Name)' (au lieu de '$ancien') : elle va redemander une adresse"
    } elseif ($script:ReseauChange -and (Get-VM -Name $NomVM).State -eq 'Running') {
        Disconnect-VMNetworkAdapter -VMName $NomVM
        Start-Sleep -Seconds 3
        Connect-VMNetworkAdapter -VMName $NomVM -SwitchName $sw.Name
        Ok "Câble virtuel de la VM débranché/rebranché : elle va redemander une adresse"
    }
}

# Réseau recommandé : Default Switch (NAT). Ne touche à aucune carte du PC.
function Preparer-Reseau-NAT {
    Etape "Réseau : Default Switch (NAT, la connexion du PC n'est pas touchée)"
    Lister-Cartes
    $sw = Get-VMSwitch -Name $NomNAT -ErrorAction SilentlyContinue
    if (-not $sw) {
        throw "Default Switch introuvable sur ce PC (Windows 10 récent requis). Rien n'est modifié : dis-le à Claude." 
    }
    Ok "Default Switch disponible (type $($sw.SwitchType))"
    $script:ReseauChange = $false
    return $sw
}

function Est-Cable($a) { $a.PhysicalMediaType -eq '802.3' -and $a.InterfaceDescription -notmatch 'Hyper-V|Virtual|Bluetooth|VPN|TAP' }

# Choix automatique : câble réservé à HA si possible, sinon Default Switch. Jamais d'externe sur le Wi-Fi.
function Preparer-Reseau-Auto {
    Etape "Réseau : choix automatique (câble réservé à Home Assistant si branché, sinon Default Switch)"
    $swC = Get-VMSwitch -Name $NomCable -ErrorAction SilentlyContinue
    if ($swC) {
        $a = Get-NetAdapter -InterfaceDescription $swC.NetAdapterInterfaceDescription -ErrorAction SilentlyContinue
        Info "Commutateur '$NomCable' existant, câble '$($a.Name)' état=$($a.Status)"
        if ($a -and $a.Status -eq 'Up') {
            Lister-Cartes
            Ok "Câble branché : VM sur '$NomCable' (le PC garde sa propre connexion)"
            $script:ReseauChange = $false
            return $swC
        }
        Info "Câble débranché : repli sur le Default Switch (retour automatique sur le câble quand il sera rebranché)"
        return Preparer-Reseau-NAT
    }
    $internet = Cartes-Internet
    $cable = $internet | Where-Object { Est-Cable $_ } | Select-Object -First 1
    $autres = @($internet | Where-Object { $_.InterfaceDescription -notmatch 'Hyper-V' -and -not (Est-Cable $_) })
    if ($cable -and $autres.Count -gt 0) {
        Lister-Cartes
        Info "Câble avec Internet : $($cable.Name) ($($cable.InterfaceDescription)) / le PC garde : $(($autres | ForEach-Object { $_.Name }) -join ', ')"
        Info "Le câble est réservé à Home Assistant : ton PC continue d'utiliser $(($autres | ForEach-Object { $_.Name }) -join ', ')."
        $swC = New-VMSwitch -Name $NomCable -NetAdapterName $cable.Name -AllowManagementOS $false
        Ok "Commutateur '$NomCable' créé sur $($cable.Name) (non partagé avec le PC)"
        $script:ReseauChange = $true
        return $swC
    }
    if ($cable) { Info "Le câble $($cable.Name) est la SEULE connexion du PC : on ne le réserve pas (le PC perdrait Internet). Default Switch." }
    else { Info "Pas de câble Ethernet avec Internet : Default Switch" }
    return Preparer-Reseau-NAT
}

# Faut-il changer le réseau de la VM ? (vérification rapide et silencieuse, pour la tâche toutes les 2 min)
function Reseau-A-Changer {
    $na  = Get-VMNetworkAdapter -VMName $NomVM | Select-Object -First 1
    $swC = Get-VMSwitch -Name $NomCable -ErrorAction SilentlyContinue
    $cableUp = $false
    if ($swC) { $a = Get-NetAdapter -InterfaceDescription $swC.NetAdapterInterfaceDescription -ErrorAction SilentlyContinue; $cableUp = [bool]($a -and $a.Status -eq 'Up') }
    if ($na.SwitchName -eq $NomCable) { return (-not $cableUp) }          # câble débranché => repli
    if ($na.SwitchName -eq $NomNAT) {
        if ($swC) { return $cableUp }                                        # câble rebranché => retour
        $internet = Cartes-Internet
        $cable  = $internet | Where-Object { Est-Cable $_ } | Select-Object -First 1
        $autres = @($internet | Where-Object { $_.InterfaceDescription -notmatch 'Hyper-V' -and -not (Est-Cable $_) })
        return [bool]($cable -and $autres.Count -gt 0)                       # nouveau câble branché
    }
    return $true                                                             # autre commutateur : on normalise
}

# Tâche planifiée : au démarrage de Windows puis toutes les 2 min, refait le choix du réseau si besoin.
function Installer-Tache-Reseau {
    $ps = Join-Path $PSScriptRoot 'installer_home_assistant.ps1'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ps`" -ReseauSeulement"
    $rep = (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 2)).Repetition
    $t1 = New-ScheduledTaskTrigger -AtStartup
    $t1.Delay = 'PT1M'
    $t1.Repetition = $rep
    $t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1)
    $t2.Repetition = $rep
    $princ = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -RunLevel Highest -LogonType ServiceAccount
    $reg = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 10) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
    Register-ScheduledTask -TaskName $NomTache -Action $action -Trigger @($t1, $t2) -Principal $princ -Settings $reg -Force | Out-Null
    $t = Get-ScheduledTask -TaskName $NomTache
    Ok "Tâche « $NomTache » : au démarrage puis toutes les 2 min (état $($t.State)), journal outils\reseau_auto.log seulement en cas de changement"
}

# Retire l'ancien commutateur externe 'HA Externe' s'il ne sert plus à aucune VM (il ralentissait le Wi-Fi du PC).
function Retirer-Ancien-Commutateur($swUtilise) {
    if ($swUtilise.Name -eq $NomSwitch) { return }
    $old = Get-VMSwitch -Name $NomSwitch -ErrorAction SilentlyContinue
    if (-not $old) { Info "Pas d'ancien commutateur '$NomSwitch' : rien à retirer"; return }
    $autres = @(Get-VMNetworkAdapter -All | Where-Object { -not $_.IsManagementOs -and $_.SwitchName -eq $NomSwitch -and $_.VMName -ne $NomVM })
    if ($autres.Count -gt 0) { Info "'$NomSwitch' sert encore à : $(($autres | ForEach-Object { $_.VMName }) -join ', ') : on le garde"; return }
    Info "Retrait de l'ancien commutateur '$NomSwitch' (relié à '$($old.NetAdapterInterfaceDescription)') : la carte retrouve sa connexion normale."
    Info "La connexion du PC va se couper quelques secondes..."
    Remove-VMSwitch -Name $NomSwitch -Force
    Ok "Ancien commutateur '$NomSwitch' retiré"
    $fin = (Get-Date).AddSeconds(90)
    while ((Get-Date) -lt $fin -and (Cartes-Internet).Count -eq 0) { Start-Sleep -Seconds 5 }
    if ((Cartes-Internet).Count -gt 0) { Ok "Le PC a Internet par : $((Cartes-Internet | ForEach-Object { $_.Name }) -join ', ')" }
    else { Info "Le PC n'a pas encore retrouvé Internet après 90 s (c'est noté)." }
    Lister-Cartes
}

# Cherche l'IP de la VM par son adresse MAC dans la table ARP (marche même si Hyper-V n'affiche pas l'IP).
function IP-Par-ARP {
    $mac = Mac-Tirets ((Get-VMNetworkAdapter -VMName $NomVM | Select-Object -First 1).MacAddress)
    if (-not $mac) { return @() }
    $sw = (Get-VMNetworkAdapter -VMName $NomVM | Select-Object -First 1).SwitchName
    $h = Get-NetAdapter -Name "vEthernet ($sw)" -ErrorAction SilentlyContinue
    $ipHote = if ($h) { Get-NetIPAddress -InterfaceIndex $h.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '169.254*' } | Select-Object -First 1 }
    if ($ipHote -and $ipHote.PrefixLength -ge 24) {
        $pref = $ipHote.IPAddress -replace '\.\d+$', ''
        $pings = 1..254 | ForEach-Object { (New-Object System.Net.NetworkInformation.Ping).SendPingAsync("$pref.$_", 300) }
        try { [System.Threading.Tasks.Task]::WaitAll($pings) } catch { }
    }
    @(Get-NetNeighbor -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.LinkLayerAddress -eq $mac -and $_.State -ne 'Unreachable' } | ForEach-Object { $_.IPAddress })
}

function Attendre-HomeAssistant {
    Etape "Attente du démarrage de Home Assistant (jusqu'à 25 min la première fois)"
    $fin = (Get-Date).AddMinutes(25)
    while ((Get-Date) -lt $fin) {
        $vm  = Get-VM -Name $NomVM
        $ips = @((Get-VMNetworkAdapter -VMName $NomVM).IPAddresses | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' })
        $arp = @(IP-Par-ARP)
        $candidats = @($NomHA) + @($ips + $arp | Select-Object -Unique) + @('homeassistant.local')
        # Depuis Home Assistant 2026.8, une installation neuve écoute sur le port 80 (8123 avant, ou pendant la préparation).
        foreach ($h in $candidats) {
            foreach ($port in @(80, 8123)) {
                $suffixe = if ($port -eq 80) { '' } else { ":$port" }
                try {
                    $r = Invoke-WebRequest -Uri "http://${h}${suffixe}/" -UseBasicParsing -TimeoutSec 5
                    if ($r.StatusCode -lt 500 -and $r.Content -match 'Home Assistant|home-assistant') {
                        $url = "http://${h}${suffixe}"
                        # Un nom stable vaut mieux qu'une IP (qui peut changer) : on garde le premier nom qui répond.
                        foreach ($nom in @($NomHA, 'homeassistant.local')) {
                            if ($h -eq $nom) { break }
                            try { $r2 = Invoke-WebRequest -Uri "http://${nom}${suffixe}/" -UseBasicParsing -TimeoutSec 5; if ($r2.StatusCode -lt 500) { $url = "http://${nom}${suffixe}"; break } } catch { Info "Nom $nom pas résolu" }
                        }
                        Set-Content -Path $Adresse -Value $url -Encoding UTF8
                        Ok "Home Assistant répond : $url  (port $port / IP Hyper-V : $($ips -join ', ') / IP ARP : $($arp -join ', '))"
                        return $url
                    }
                } catch { }
            }
        }
        Info ("{0:HH:mm:ss} pas encore prêt | VM={1} cœur={2} | IP Hyper-V={3} | IP ARP={4}" -f (Get-Date), $vm.State, $vm.Heartbeat,
            $(if ($ips) { $ips -join ', ' } else { 'aucune' }), $(if ($arp) { $arp -join ', ' } else { 'aucune' }))
        Start-Sleep -Seconds 20
    }
    Lister-Cartes
    Write-Host "  !!  Pas de réponse après 25 min. Lance 4_diagnostic_home_assistant.bat puis dis-le à Claude (il lira outils\installation_ha.log et outils\diagnostic_ha.log)." -ForegroundColor Red
    return $null
}

try {
    if ($ReseauSeulement) {
        Import-Module Hyper-V
        if (-not (Get-VM -Name $NomVM -ErrorAction SilentlyContinue)) { return }
        if (-not (Reseau-A-Changer)) { return }          # rien à faire : aucune trace, aucun changement
        Demarrer-Journal
        Etape "Changement de réseau détecté ($(Get-Date))"
        $sw = Preparer-Reseau-Auto
        Brancher-VM $sw
        Retirer-Ancien-Commutateur $sw
        $na = Get-VMNetworkAdapter -VMName $NomVM | Select-Object -First 1
        Ok "VM sur '$($na.SwitchName)' / état $((Get-VM -Name $NomVM).State)"
        return
    }
    Demarrer-Journal
    Etape "Informations système"
    $os = Get-CimInstance Win32_OperatingSystem
    Info "$($os.Caption) $($os.Version) / RAM libre : $([math]::Round($os.FreePhysicalMemory/1MB,1)) Go"
    $disque = Get-PSDrive ($env:SystemDrive.TrimEnd(':'))
    Info "Espace libre sur $($env:SystemDrive) : $([math]::Round($disque.Free/1GB,1)) Go"
    if ($disque.Free -lt 40GB) { throw "Moins de 40 Go libres sur $($env:SystemDrive) : libère de la place avant de continuer." }

    $hv = Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All
    Info "Hyper-V : $($hv.State)"
    if ($hv.State -ne 'Enabled') { throw "Hyper-V n'est pas activé. Dis-le à Claude (l'activation demande un redémarrage)." }
    Import-Module Hyper-V
    Ok "Hyper-V disponible"
    $vmms = Get-Service vmms
    if ($vmms.StartType -ne 'Automatic') { Set-Service vmms -StartupType Automatic; Ok "Service Hyper-V (vmms) mis en démarrage automatique" }
    else { Ok "Service Hyper-V (vmms) : démarrage automatique" }

    $vm = Get-VM -Name $NomVM -ErrorAction SilentlyContinue
    if ($vm) {
        Etape "La VM '$NomVM' existe déjà : vérification seulement (rien n'est recréé)"
        Info "État : $($vm.State) / démarrage auto : $($vm.AutomaticStartAction)"
        if ($vm.AutomaticStartAction -ne 'Start') {
            Set-VM -Name $NomVM -AutomaticStartAction Start -AutomaticStartDelay 30 -AutomaticStopAction ShutDown
            Ok "Démarrage automatique avec Windows réactivé"
        } else { Ok "Démarrage automatique avec Windows : actif (délai $($vm.AutomaticStartDelay) s)" }
        $sw = Preparer-Reseau-Auto
        Brancher-VM $sw
        Retirer-Ancien-Commutateur $sw
        Installer-Tache-Reseau
        if ($vm.State -ne 'Running') { Start-VM -Name $NomVM; Ok "VM démarrée" }
        $url = Attendre-HomeAssistant
        if ($url) { Write-Host "`nTERMINÉ. Ouvre $url dans ton navigateur (adresse aussi dans outils\home_assistant_adresse.txt)." -ForegroundColor Green }
        return
    }

    Etape "Recherche de la dernière version officielle de Home Assistant OS"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    # Certaines versions (ex. 18.5) ne concernent que quelques cartes (Raspberry Pi, Yellow)
    # et ne publient PAS d'image Hyper-V : on prend la plus récente version stable qui en a une.
    $rels = Invoke-RestMethod -Uri 'https://api.github.com/repos/home-assistant/operating-system/releases?per_page=30' -Headers @{ 'User-Agent' = 'conchita-wins' }
    $rel = $null; $asset = $null
    foreach ($r in $rels) {
        if ($r.draft -or $r.prerelease) { Info "$($r.tag_name) : ignorée (préversion)"; continue }
        $a = $r.assets | Where-Object { $_.name -match '^haos_ova-.*\.vhdx\.zip$' } | Select-Object -First 1
        if ($a) { $rel = $r; $asset = $a; break }
        $noms = @($r.assets | ForEach-Object { $_.name } | Select-Object -First 6) -join ', '
        Info "$($r.tag_name) : pas d'image Hyper-V (version limitée à certaines cartes). Fichiers : $noms"
    }
    if (-not $asset) { throw "Aucune image Hyper-V (haos_ova-*.vhdx.zip) dans les 30 dernières versions stables de Home Assistant OS" }
    Ok "Version $($rel.tag_name) : $($asset.name) ($([math]::Round($asset.size/1MB)) Mo)"

    New-Item -ItemType Directory -Force -Path $Dossier | Out-Null
    $zip = Join-Path $Dossier $asset.name
    if (-not (Test-Path $zip) -or (Get-Item $zip).Length -ne $asset.size) {
        Etape "Téléchargement (quelques minutes)"
        try { Start-BitsTransfer -Source $asset.browser_download_url -Destination $zip -DisplayName 'Home Assistant OS' }
        catch { Info "BITS indisponible ($_), téléchargement classique..."; Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing }
    }
    if ((Get-Item $zip).Length -ne $asset.size) { throw "Téléchargement incomplet ($((Get-Item $zip).Length) / $($asset.size) octets). Relance le script." }
    Ok "Image téléchargée et taille vérifiée"

    Etape "Décompression"
    Expand-Archive -Path $zip -DestinationPath $Dossier -Force
    $vhdx = Get-ChildItem $Dossier -Filter '*.vhdx' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    Ok "Disque : $($vhdx.FullName)"
    Remove-Item $zip -Force
    Resize-VHD -Path $vhdx.FullName -SizeBytes 32GB -ErrorAction SilentlyContinue
    Ok "Disque agrandi à 32 Go (espace utilisé seulement si nécessaire)"

    $sw = Preparer-Reseau-Auto
    Retirer-Ancien-Commutateur $sw

    Etape "Création de la VM '$NomVM'"
    New-VM -Name $NomVM -Generation 2 -MemoryStartupBytes 2GB -VHDPath $vhdx.FullName -SwitchName $sw.Name -Path $Dossier | Out-Null
    Set-VMProcessor -VMName $NomVM -Count 2
    Set-VMMemory    -VMName $NomVM -DynamicMemoryEnabled $false
    Set-VMFirmware  -VMName $NomVM -EnableSecureBoot Off
    Set-VM -Name $NomVM -AutomaticStartAction Start -AutomaticStartDelay 30 -AutomaticStopAction ShutDown -CheckpointType Disabled
    Ok "VM créée : Gen 2, 2 Go, 2 CPU, Secure Boot off, démarrage automatique avec Windows"

    Installer-Tache-Reseau
    Start-VM -Name $NomVM
    Ok "VM démarrée"
    $url = Attendre-HomeAssistant
    if ($url) {
        Write-Host "`nTERMINÉ. Ouvre $url dans ton navigateur (adresse aussi dans outils\home_assistant_adresse.txt)." -ForegroundColor Green
    }
}
catch {
    if (-not $script:Transcription) { Demarrer-Journal }
    Write-Host "`n  !!  ERREUR : $_" -ForegroundColor Red
    Write-Host "      Ligne $($_.InvocationInfo.ScriptLineNumber) : $($_.InvocationInfo.Line.Trim())"
    Write-Host "      Envoie outils\installation_ha.log à Claude." -ForegroundColor Red
}
finally {
    if ($script:Transcription) { Stop-Transcript | Out-Null }
}
