#Requires -RunAsAdministrator
<#
  Conchita WINS - installation de Home Assistant OS dans Hyper-V (gratuit).
  - Télécharge l'image officielle (github.com/home-assistant/operating-system)
  - Crée la VM "Home Assistant" (Gen 2, 2 Go, 2 CPU, Secure Boot désactivé)
  - Réseau : TOUJOURS le 'Default Switch' d'Hyper-V (NAT). Home Assistant sort sur Internet par la connexion
    du PC (câble ou Wi-Fi, celle que Windows utilise) et la carte Ethernet reste entièrement au PC.
    JAMAIS de commutateur externe, ni sur le Wi-Fi (ralentissait le PC en 1.1.2), ni sur le câble
    ('HA Câble', 1.3.0 à 1.9.0 : privait Windows de l'Ethernet).
  - Accès depuis le téléphone : http://<adresse du PC>:8123, redirigé vers la VM (réseau local seulement).
  - Tâche planifiée « Conchita - réseau Home Assistant » au démarrage de Windows puis toutes les 5 min :
    garde la VM sur le Default Switch et suit son adresse pour la redirection. Elle ne touche JAMAIS à une
    carte du PC. N'écrit dans outils\reseau_auto.log que lorsqu'elle change quelque chose.
  - -Reseau : répare le réseau puis affiche un bilan complet (outils\ethernet_et_ha.log). Si Valorant est
    ouvert, ne modifie rien et fait seulement le bilan.
  - Démarrage automatique avec Windows
  Relançable sans risque : si la VM existe déjà, rien n'est recréé ; le script vérifie le réseau,
  retire les anciens commutateurs 'HA Externe' et 'HA Câble', puis attend Home Assistant.
  Journal complet : outils\installation_ha.log
#>
param([switch]$ReseauSeulement, [switch]$Reseau)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Journal  = Join-Path $PSScriptRoot $(if ($ReseauSeulement) { 'reseau_auto.log' } elseif ($Reseau) { 'ethernet_et_ha.log' } else { 'installation_ha.log' })
$Adresse  = Join-Path $PSScriptRoot 'home_assistant_adresse.txt'
$NomVM    = 'Home Assistant'
$NomNAT   = 'Default Switch'
$AnciensCommutateurs = @('HA Câble', 'HA Externe')   # créés par les versions 1.1.x à 1.9.0, à retirer
$PortPC   = 8123                          # http://<adresse du PC>:8123 depuis le téléphone
$RegleParefeu = 'ConchitaHomeAssistant8123'
$DateMigration = Join-Path $PSScriptRoot 'reseau_migration.txt'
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

# Branche la VM sur le commutateur : son câble virtuel est débranché/rebranché
# pour que Home Assistant redemande une adresse (pas de redémarrage de la VM).
function Brancher-VM($sw) {
    $na = Get-VMNetworkAdapter -VMName $NomVM | Select-Object -First 1
    $ancien = [string]$na.SwitchName
    Info "Carte de la VM : commutateur='$ancien' MAC=$(Mac-Tirets $na.MacAddress)"
    if ($ancien -ne $sw.Name) {
        if ((Get-VM -Name $NomVM).State -eq 'Running') { Disconnect-VMNetworkAdapter -VMName $NomVM; Start-Sleep -Seconds 3 }
        Connect-VMNetworkAdapter -VMName $NomVM -SwitchName $sw.Name
        Ok "VM branchée sur '$($sw.Name)' (au lieu de '$ancien') : elle va redemander une adresse"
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
    return $sw
}

function Est-Cable($a) { $a.PhysicalMediaType -eq '802.3' -and $a.InterfaceDescription -notmatch 'Hyper-V|Virtual|Bluetooth|VPN|TAP' }

function Valorant-Ouvert { [bool](Get-Process -Name 'VALORANT*' -ErrorAction SilentlyContinue) }

function Anciens-Commutateurs { @(Get-VMSwitch -ErrorAction SilentlyContinue | Where-Object { $AnciensCommutateurs -contains $_.Name }) }

function Cartes-Cable { @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { Est-Cable $_ }) }

function IPv4-De($carte) {
    @(Get-NetIPAddress -InterfaceIndex $carte.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike '169.254.*' } | ForEach-Object { $_.IPAddress })[0]
}

function Attendre-IPv4($nomCarte, $secondes = 45) {
    $fin = (Get-Date).AddSeconds($secondes)
    do {
        $c = Get-NetAdapter -Name $nomCarte -ErrorAction SilentlyContinue
        if ($c) { $ip = IPv4-De $c; if ($ip) { return $ip } }
        Start-Sleep -Seconds 3
    } while ((Get-Date) -lt $fin)
}

# Rend les cartes Ethernet à Windows : IPv4 & co réactivés, lien Hyper-V orphelin retiré, adresse obtenue.
# Une carte qui appartient encore à un commutateur externe (créé hors de Conchita) n'est pas touchée.
function Rendre-Cartes-Cable {
    $prises = @(Get-VMSwitch -SwitchType External -ErrorAction SilentlyContinue | ForEach-Object { $_.NetAdapterInterfaceDescription })
    foreach ($c in Cartes-Cable) {
        if ($c.Status -ne 'Up') { Info "Carte '$($c.Name)' : câble débranché, laissée telle quelle"; continue }
        if ($prises -contains $c.InterfaceDescription) { Info "Carte '$($c.Name)' : utilisée par un autre commutateur externe, laissée telle quelle"; continue }
        $ipv4 = Get-NetAdapterBinding -Name $c.Name -ComponentID 'ms_tcpip' -ErrorAction SilentlyContinue
        $vms  = Get-NetAdapterBinding -Name $c.Name -ComponentID 'vms_pp' -ErrorAction SilentlyContinue
        if (($ipv4 -and -not $ipv4.Enabled) -or ($vms -and $vms.Enabled)) {
            if ($vms -and $vms.Enabled) { Disable-NetAdapterBinding -Name $c.Name -ComponentID 'vms_pp'; Ok "Carte '$($c.Name)' : lien Hyper-V resté accroché, retiré" }
            foreach ($id in 'ms_tcpip', 'ms_tcpip6', 'ms_msclient', 'ms_server', 'ms_pacer', 'ms_lltdio', 'ms_rspndr') {
                $l = Get-NetAdapterBinding -Name $c.Name -ComponentID $id -ErrorAction SilentlyContinue
                if ($l -and -not $l.Enabled) { Enable-NetAdapterBinding -Name $c.Name -ComponentID $id; Ok "Carte '$($c.Name)' : protocole $id réactivé" }
            }
        }
        $ip = Attendre-IPv4 $c.Name
        if (-not $ip) {
            Info "Carte '$($c.Name)' sans adresse : redémarrage de la carte"
            Restart-NetAdapter -Name $c.Name -Confirm:$false
            $ip = Attendre-IPv4 $c.Name
        }
        if ($ip) { Ok "Carte '$($c.Name)' rendue à Windows : $ip" }
        else { Write-Host "  !!  Carte '$($c.Name)' : toujours pas d'adresse IP. Le PC garde son autre connexion." -ForegroundColor Red }
    }
}

# --- Accès depuis le téléphone : port 8123 du PC -> Home Assistant dans la VM ---
$ClePortProxy = 'HKLM:\SYSTEM\CurrentControlSet\Services\PortProxy\v4tov4\tcp'
function Redirection-Actuelle {   # "ip/port" ou $null
    $p = Get-ItemProperty -Path $ClePortProxy -ErrorAction SilentlyContinue
    if ($p) { $p."0.0.0.0/$PortPC" }
}
function Port-Ouvert($ip, $port) {
    $t = New-Object System.Net.Sockets.TcpClient
    try { return ($t.ConnectAsync($ip, [int]$port).Wait(2000) -and $t.Connected) } catch { return $false } finally { $t.Close() }
}
function Est-HomeAssistant($url) {
    try { $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 8; return ($r.StatusCode -lt 500 -and $r.Content -match 'Home Assistant|home-assistant') } catch { return $false }
}
# "ip/port" de Home Assistant dans la VM, ou $null s'il ne répond pas (encore).
function Chercher-Cible {
    $ips = @((Get-VMNetworkAdapter -VMName $NomVM).IPAddresses)
    try { $ips += @(Resolve-DnsName -Name $NomHA -Type A -ErrorAction Stop | ForEach-Object { $_.IPAddress }) } catch { }
    $ips += @(IP-Par-ARP)
    foreach ($ip in @($ips | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' } | Select-Object -Unique)) {
        foreach ($port in 80, 8123) {
            $u = if ($port -eq 80) { "http://$ip/" } else { "http://${ip}:$port/" }
            if ((Port-Ouvert $ip $port) -and (Est-HomeAssistant $u)) { return "$ip/$port" }
        }
    }
}
function Poser-Redirection($cible) {
    $ancienne = Redirection-Actuelle
    if (-not $ancienne -and @(Get-NetTCPConnection -LocalPort $PortPC -State Listen -ErrorAction SilentlyContinue).Count -gt 0) {
        Info "Port $PortPC du PC déjà pris par un autre programme : pas d'accès depuis le téléphone (Home Assistant marche quand même)."
        return
    }
    $svc = Get-Service iphlpsvc
    if ($svc.StartType -eq 'Disabled') { Set-Service iphlpsvc -StartupType Automatic }
    if ($svc.Status -ne 'Running') { Start-Service iphlpsvc }
    $ip, $port = $cible -split '/'
    if ($ancienne -ne $cible) {
        netsh interface portproxy set v4tov4 listenport=$PortPC listenaddress=0.0.0.0 connectport=$port connectaddress=$ip | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "netsh portproxy a échoué (code $LASTEXITCODE)" }
        Ok "Accès téléphone : port $PortPC du PC -> $cible (avant : $(if ($ancienne) { $ancienne } else { 'aucun' }))"
    } else { Ok "Accès téléphone : port $PortPC du PC -> $cible (inchangé)" }
    if (-not (Get-NetFirewallRule -Name $RegleParefeu -ErrorAction SilentlyContinue)) {
        New-NetFirewallRule -Name $RegleParefeu -DisplayName "Conchita - Home Assistant (port $PortPC, réseau local)" -Direction Inbound -Action Allow -Protocol TCP -LocalPort $PortPC -RemoteAddress LocalSubnet -Profile Any | Out-Null
        Ok "Pare-feu : port $PortPC ouvert au réseau local seulement"
    }
}

# Remet tout le réseau en ordre. Sans effet si tout est déjà bon.
function Reparer-Reseau {
    $sw = Preparer-Reseau-NAT
    $anciens = Anciens-Commutateurs
    $na = Get-VMNetworkAdapter -VMName $NomVM -ErrorAction SilentlyContinue | Select-Object -First 1
    if ((Valorant-Ouvert) -and ($anciens.Count -gt 0 -or ($na -and $na.SwitchName -ne $NomNAT))) {
        throw "Valorant est ouvert et cette étape coupe le réseau quelques secondes. Ferme Valorant puis relance. Rien n'a été modifié."
    }
    if ($na) {
        # La tâche d'abord : l'ancienne version recréait 'HA Câble' toutes les 2 min.
        Stop-ScheduledTask -TaskName $NomTache -ErrorAction SilentlyContinue
        Installer-Tache-Reseau
        Brancher-VM $sw
    }
    Retirer-Anciens-Commutateurs
    Rendre-Cartes-Cable
    if (-not (Test-Path $DateMigration)) { Set-Content -Path $DateMigration -Value (Get-Date).ToString('o') -Encoding ASCII }
    return $sw
}

# Tâche toutes les 5 min : silencieuse si tout va bien, ne touche à aucune carte du PC.
function Entretenir-Reseau {
    $na = Get-VMNetworkAdapter -VMName $NomVM | Select-Object -First 1
    if ($na.SwitchName -ne $NomNAT) {
        Demarrer-Journal
        Etape "VM sur '$($na.SwitchName)' : retour sur le Default Switch ($(Get-Date))"
        Brancher-VM (Get-VMSwitch -Name $NomNAT)
    }
    if ((Get-VM -Name $NomVM).State -ne 'Running') { return }
    $actuelle = Redirection-Actuelle
    if ($actuelle) { $ip, $port = $actuelle -split '/'; if (Port-Ouvert $ip $port) { return } }
    $cible = Chercher-Cible
    if (-not $cible -or $cible -eq $actuelle) { return }      # Home Assistant démarre : on réessaie dans 5 min
    if (-not $script:Transcription) { Demarrer-Journal }
    Etape "Nouvelle adresse de Home Assistant ($(Get-Date))"
    Poser-Redirection $cible
}

# Adresse à ouvrir sur ce PC : la première qui répond vraiment (le fichier d'adresse peut être périmé).
function Url-Sur-PC($cible) {
    $ip, $port = $cible -split '/'
    $suffixe = if ($port -eq '80') { '' } else { ":$port" }
    $url = @("http://$NomHA$suffixe", "http://homeassistant.local$suffixe") | Where-Object { Est-HomeAssistant "$_/" } | Select-Object -First 1
    if (-not $url) { $url = "http://$ip$suffixe" }
    Set-Content -Path $Adresse -Value $url -Encoding UTF8
    return $url
}

function Bilan {
    Etape "BILAN ($(Get-Date))"
    Lister-Cartes
    $pb = @()
    $route = Find-NetRoute -RemoteIPAddress 1.1.1.1 -ErrorAction SilentlyContinue | Where-Object { $_.NextHop } | Select-Object -First 1
    $cable = Cartes-Cable | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1
    $parCable = [bool]($cable -and $route -and $route.InterfaceIndex -eq $cable.ifIndex)
    Info "Internet du PC passe par : $($route.InterfaceAlias)"
    if (-not $cable) { $pb += "aucun câble Ethernet branché n'est détecté" }
    elseif (-not $parCable) { $pb += "le PC passe par '$($route.InterfaceAlias)' et pas par le câble '$($cable.Name)' (adresse : $(IPv4-De $cable))" }
    foreach ($s in Anciens-Commutateurs) { $pb += "le commutateur '$($s.Name)' est encore là" }

    $na = Get-VMNetworkAdapter -VMName $NomVM | Select-Object -First 1
    Info "VM : état=$((Get-VM -Name $NomVM).State) commutateur='$($na.SwitchName)' IP=$($na.IPAddresses -join ',')"
    $t = Get-ScheduledTask -TaskName $NomTache -ErrorAction SilentlyContinue
    Info "Tâche « $NomTache » : $(if ($t) { "$($t.State) / $($t.Actions[0].Arguments)" } else { 'absente' })"
    $cible = Chercher-Cible
    if ($cible) { Ok "Home Assistant répond : $cible" } else { $pb += "Home Assistant ne répond pas" }
    Info "Redirection : port $PortPC du PC -> $(Redirection-Actuelle)"
    $ipPC = if ($route) { @(Get-NetIPAddress -InterfaceIndex $route.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { $_.IPAddress })[0] }
    $urlTel = "http://${ipPC}:$PortPC"
    $telOK = [bool]($ipPC -and (Est-HomeAssistant "$urlTel/"))
    if (-not $telOK) { $pb += "l'accès depuis le téléphone ($urlTel) ne répond pas$(if ((Valorant-Ouvert) -and -not (Redirection-Actuelle)) { ' : pas encore installé, ferme Valorant puis relance ce fichier' })" }
    if ("$($t.State)" -eq 'Disabled') { $pb += "la tâche qui suit l'adresse de Home Assistant est désactivée : ferme Valorant puis relance ce fichier" }

    $debut = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
    $jeu = Get-Process -Name 'VALORANT-Win64-Shipping' -ErrorAction SilentlyContinue | Select-Object -First 1
    $crash = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 10400; StartTime = (Get-Date).AddDays(-14) } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match 'Realtek' })
    foreach ($g in @($crash | Group-Object { $_.TimeCreated.ToString('yyyy-MM-dd') } | Sort-Object Name)) { Info "Plantages de la carte Ethernet le $($g.Name) : $($g.Count)" }
    $mig = if (Test-Path $DateMigration) { [datetime]::Parse((Get-Content $DateMigration -TotalCount 1)) } else { $debut }
    $depuis = if ($mig -gt $debut) { $mig } else { $debut }
    $recents = @($crash | Where-Object { $_.TimeCreated -gt $depuis })
    Info "Démarrage du PC : $debut / réseau séparé depuis : $mig / Valorant ouvert depuis : $(if ($jeu) { $jeu.StartTime } else { 'fermé' })"
    foreach ($e in @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Hyper-V-VmSwitch'; Id = 9, 62; StartTime = (Get-Date).AddDays(-2) } -MaxEvents 30 -ErrorAction SilentlyContinue)) { Info "Hyper-V $($e.TimeCreated.ToString('dd/MM HH:mm:ss')) : $(($e.Message -split "`n")[0])" }
    $auto = Join-Path $PSScriptRoot 'reseau_auto.log'
    if (Test-Path $auto) { Info "Fin de reseau_auto.log :"; Get-Content $auto -Tail 25 -Encoding UTF8 | ForEach-Object { Info "  | $_" } }

    Etape "RÉSULTAT"
    if ($parCable) { Ok "Ton PC utilise l'Ethernet ('$($cable.Name)', $($cable.LinkSpeed), $ipPC)" }
    if ($cible) { $urlPC = Url-Sur-PC $cible; Ok "Home Assistant marche en même temps, sur ce PC : $urlPC" }
    if ($telOK) { Ok "Depuis le téléphone (Wi-Fi de la maison) : $urlTel" }
    foreach ($x in $pb) { Write-Host "  !!  $x" -ForegroundColor Red }
    if ($recents.Count -gt 0) { Write-Host "  !!  La carte Ethernet a planté $($recents.Count) fois depuis (dernier : $($recents[0].TimeCreated)). Home Assistant ne l'utilise plus : le pilote Realtek est à revoir." -ForegroundColor Red }
    elseif ($jeu -and ((Get-Date) - $jeu.StartTime).TotalMinutes -ge 5) { Ok "Valorant ouvert depuis plus de 5 min et aucun plantage de la carte : c'est réglé" }
    elseif ($jeu) { Info "Aucun plantage de la carte, mais Valorant est ouvert depuis moins de 5 min : relance dans quelques minutes." }
    else { Info "Aucun plantage de la carte. Joue 5 min à Valorant, puis relance ce fichier sans fermer le jeu." }
}

# Tâche planifiée : au démarrage de Windows puis toutes les 5 min (voir Entretenir-Reseau).
function Installer-Tache-Reseau {
    $ps = Join-Path $PSScriptRoot 'installer_home_assistant.ps1'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ps`" -ReseauSeulement"
    $rep = (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5)).Repetition
    $t1 = New-ScheduledTaskTrigger -AtStartup
    $t1.Delay = 'PT1M'
    $t1.Repetition = $rep
    $t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1)
    $t2.Repetition = $rep
    $princ = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -RunLevel Highest -LogonType ServiceAccount
    $reg = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 10) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
    Register-ScheduledTask -TaskName $NomTache -Action $action -Trigger @($t1, $t2) -Principal $princ -Settings $reg -Force | Out-Null
    $t = Get-ScheduledTask -TaskName $NomTache
    Ok "Tâche « $NomTache » : au démarrage puis toutes les 5 min (état $($t.State)), journal outils\reseau_auto.log seulement en cas de changement"
}

# Retire les commutateurs externes créés par les anciennes versions, sauf s'ils servent à une autre VM.
function Retirer-Anciens-Commutateurs {
    $anciens = Anciens-Commutateurs
    if ($anciens.Count -eq 0) { Info "Aucun ancien commutateur ($($AnciensCommutateurs -join ', ')) : rien à retirer"; return }
    foreach ($old in $anciens) {
        $autres = @(Get-VMNetworkAdapter -All | Where-Object { -not $_.IsManagementOs -and $_.SwitchName -eq $old.Name -and $_.VMName -ne $NomVM })
        if ($autres.Count -gt 0) { Info "'$($old.Name)' sert encore à : $(($autres | ForEach-Object { $_.VMName }) -join ', ') : on le garde"; continue }
        Info "Retrait de '$($old.Name)' (relié à '$($old.NetAdapterInterfaceDescription)') : la connexion peut se couper quelques secondes..."
        Remove-VMSwitch -Name $old.Name -Force
        Ok "Commutateur '$($old.Name)' retiré"
    }
    Start-Sleep -Seconds 5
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

function Attendre-HomeAssistant($minutes = 25) {
    Etape "Attente de Home Assistant (jusqu'à $minutes min)"
    $fin = (Get-Date).AddMinutes($minutes)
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
    Write-Host "  !!  Pas de réponse après $minutes min. Lance 4_diagnostic_home_assistant.bat puis dis-le à Claude (il lira outils\installation_ha.log et outils\diagnostic_ha.log)." -ForegroundColor Red
    return $null
}

try {
    if ($ReseauSeulement) {
        Import-Module Hyper-V
        if (-not (Get-VM -Name $NomVM -ErrorAction SilentlyContinue)) { return }
        Entretenir-Reseau
        return
    }
    if ($Reseau) {
        Demarrer-Journal
        Import-Module Hyper-V
        if (-not (Get-VM -Name $NomVM -ErrorAction SilentlyContinue)) { throw "La VM '$NomVM' n'existe pas sur ce PC. Rien n'a été modifié." }
        if (Valorant-Ouvert) { Info "Valorant est ouvert : bilan seulement, rien n'est modifié." }
        else {
            Reparer-Reseau | Out-Null
            if ((Get-VM -Name $NomVM).State -ne 'Running') { Start-VM -Name $NomVM; Ok "VM démarrée" }
            $url = Attendre-HomeAssistant 5
            if (-not $url) {
                Info "Redémarrage propre de la VM pour qu'elle redemande une adresse..."
                Stop-VM -Name $NomVM -Force
                Start-VM -Name $NomVM
                $url = Attendre-HomeAssistant 8
            }
            $cible = Chercher-Cible
            if ($cible) { Poser-Redirection $cible }
        }
        Bilan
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
        $sw = Reparer-Reseau
        if ($vm.State -ne 'Running') { Start-VM -Name $NomVM; Ok "VM démarrée" }
        $url = Attendre-HomeAssistant
        $cible = Chercher-Cible
        if ($cible) { Poser-Redirection $cible }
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

    $sw = Reparer-Reseau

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
    $cible = Chercher-Cible
    if ($cible) { Poser-Redirection $cible }
    if ($url) {
        Write-Host "`nTERMINÉ. Ouvre $url dans ton navigateur (adresse aussi dans outils\home_assistant_adresse.txt)." -ForegroundColor Green
    }
}
catch {
    if (-not $script:Transcription) { Demarrer-Journal }
    Write-Host "`n  !!  ERREUR : $_" -ForegroundColor Red
    Write-Host "      Ligne $($_.InvocationInfo.ScriptLineNumber) : $($_.InvocationInfo.Line.Trim())"
    Write-Host "      Envoie outils\$(Split-Path $Journal -Leaf) à Claude." -ForegroundColor Red
}
finally {
    if ($script:Transcription) { Stop-Transcript | Out-Null }
}
