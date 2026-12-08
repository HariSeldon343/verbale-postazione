#requires -Version 5.1
<#
Verbale della postazione (prototipo).
Legge le impostazioni di sicurezza di un PC Windows e, a richiesta, quello che un dominio espone
(posta, sito, cookie al primo caricamento), poi scrive un verbale in Word.
Sola lettura: non modifica il sistema e non invia dati a server propri.
La ricerca degli aggiornamenti mancanti interroga il servizio Windows Update configurato sul PC.

Uso:
  verbale-postazione.ps1                      controlla questo PC
  verbale-postazione.ps1 -Dominio azienda.it  controlla questo PC e il dominio, in un unico verbale
  verbale-postazione.ps1 -SoloDominio         chiede il dominio ed esamina solo sito e posta
  verbale-postazione.ps1 -Uscita D:\Verbali   salva in un'altra cartella
  verbale-postazione.ps1 -DaDati dati.json    rifà il verbale da dati salvati (per le prove)
  verbale-postazione.ps1 -ComeAmministratore  chiede l'elevazione a Windows e legge anche BitLocker
#>
param(
    [string]$Uscita,
    [string]$DaDati,
    [switch]$SenzaRicercaAggiornamenti,
    [string]$Dominio,
    [switch]$SoloDominio,
    [switch]$SenzaCookie,
    [switch]$ComeAmministratore
)

$ErrorActionPreference = 'Stop'
$Versione = '0.4.1'
$MinutiBlocco = 15   # soglia scelta per il prototipo, non è un obbligo di legge
if (-not $Uscita) { $Uscita = Join-Path $PSScriptRoot 'Verbali' }

. (Join-Path $PSScriptRoot 'esame-dominio.ps1')
if ($SoloDominio -and -not $Dominio -and -not $DaDati) { $Dominio = Read-Host 'Dominio da esaminare (per esempio azienda.it)' }
if ($SoloDominio -and -not $Dominio -and -not $DaDati) { throw 'Nessun dominio indicato.' }
if ($Dominio) { $Dominio = ConvertTo-Dominio $Dominio }

if ($ComeAmministratore) {
    # nuova finestra elevata: Windows chiede conferma all'utente
    $argomenti = "-NoProfile -ExecutionPolicy Bypass -NoExit -File `"$PSCommandPath`""
    if ($Dominio) { $argomenti += " -Dominio $Dominio" }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argomenti
    return
}

# ---------------------------------------------------------------- raccolta

function Avanza([string]$Testo) {
    # messaggio di avanzamento: in console e, se c'è, alla finestra grafica
    Write-Host $Testo
    $stato = Get-Variable -Name Avanzamento -Scope Global -ValueOnly -ErrorAction SilentlyContinue
    if ($stato) { $stato.fase = $Testo }
}

function Leggi([scriptblock]$Blocco) {
    try { & $Blocco } catch { $null }
}

function Get-SaluteWsc([uint32]$Fornitore) {
    # 0 buono, 1 non monitorato, 2 scarso, 3 sospeso; $null se non leggibile
    try {
        if (-not ('VerbalePostazione.Wsc' -as [type])) {
            Add-Type -Namespace VerbalePostazione -Name Wsc -MemberDefinition '[System.Runtime.InteropServices.DllImport("wscapi.dll")] public static extern int WscGetSecurityProviderHealth(uint providers, out int health);'
        }
        $salute = 0
        $esito = [VerbalePostazione.Wsc]::WscGetSecurityProviderHealth($Fornitore, [ref]$salute)
        if ($esito -eq 0) { $salute } else { $null }
    } catch { $null }
}

function Get-ImpostazioneEnergia([string]$Sottogruppo, [string]$Impostazione) {
    # powercfg stampa prima il valore con alimentazione di rete, poi quello a batteria: si leggono gli ultimi due numeri esadecimali
    try {
        $testo = (& powercfg.exe /qh SCHEME_CURRENT $Sottogruppo $Impostazione) -join "`n"
        $v = @([regex]::Matches($testo, '0x[0-9a-fA-F]{8}') | ForEach-Object { [Convert]::ToInt64($_.Value.Substring(2), 16) })
        if ($v.Count -ge 2) { return [ordered]@{ rete = [int]$v[-2]; batteria = [int]$v[-1] } }
    } catch { }
    $null
}

function Get-Dati {
    $elevato = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $os = Leggi { Get-CimInstance Win32_OperatingSystem }
    $cs = Leggi { Get-CimInstance Win32_ComputerSystem }
    $bios = Leggi { Get-CimInstance Win32_BIOS }
    $nt = Leggi { Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' }

    Avanza 'Antivirus e firewall...'
    $antivirus = $null
    try { $antivirus = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct | ForEach-Object { $_.displayName } | Sort-Object -Unique) } catch { }
    $firewall = $null
    try { $firewall = @(Get-NetFirewallProfile -PolicyStore ActiveStore | ForEach-Object { [ordered]@{ nome = "$($_.Name)"; attivo = ("$($_.Enabled)" -eq 'True'); ingresso = "$($_.DefaultInboundAction)" } }) } catch { }

    $difensore = $null
    $mp = Leggi { Get-MpComputerStatus }
    if ($mp) {
        $difensore = [ordered]@{
            attivo = [bool]$mp.AntivirusEnabled
            tempoReale = [bool]$mp.RealTimeProtectionEnabled
            manomissioni = [bool]$mp.IsTamperProtected
            modalita = "$($mp.AMRunningMode)"
            versione = "$($mp.AntivirusSignatureVersion)"
            aggiornate = $(if ($mp.AntivirusSignatureLastUpdated) { $mp.AntivirusSignatureLastUpdated.ToString('yyyy-MM-dd HH:mm') } else { '' })
        }
    }

    $recenti = Leggi { Get-HotFix | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 3 | ForEach-Object { [ordered]@{ id = "$($_.HotFixID)"; data = $_.InstalledOn.ToString('yyyy-MM-dd') } } }
    $ultimi = if ($recenti) { @($recenti) } else { @() }
    $ultimaRicerca = Leggi {
        $t = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\Results\Detect' -ErrorAction Stop).LastSuccessTime
        if ($t) { ([datetime]::SpecifyKind([datetime]::Parse("$t", [Globalization.CultureInfo]::InvariantCulture), [DateTimeKind]::Utc)).ToLocalTime().ToString('yyyy-MM-dd HH:mm') }
    }
    $mancanti = $null
    $definizioni = $null
    if (-not $SenzaRicercaAggiornamenti) {
        Avanza 'Ricerca degli aggiornamenti mancanti (può richiedere qualche minuto)...'
        try {
            $ricerca = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
            $trovati = $ricerca.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
            if ($trovati.ResultCode -eq 2) {
                # le definizioni antivirus escono più volte al giorno: si contano a parte
                $idDefinizioni = 'e0789628-ce08-4437-be74-2495b842f43b'
                $tutti = @($trovati.Updates | ForEach-Object { [pscustomobject]@{ titolo = $_.Title; definizione = [bool](@($_.Categories | Where-Object { $_.CategoryID -eq $idDefinizioni }).Count) } })
                $mancanti = @($tutti | Where-Object { -not $_.definizione } | ForEach-Object { $_.titolo })
                $definizioni = @($tutti | Where-Object { $_.definizione }).Count
            }
        } catch { }
    }

    Avanza 'Disco, account e blocco dello schermo...'
    $disco = [ordered]@{ unita = $env:SystemDrive; volumi = $null; valoreShell = $null }
    if ($elevato) {
        $bl = @(Leggi { Get-BitLockerVolume }) | Where-Object { $_ }
        $fissi = @(Leggi { Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object { $_.DeviceID } })
        $volumi = @($bl | Where-Object { $fissi -contains "$($_.MountPoint)" -or "$($_.MountPoint)" -eq $env:SystemDrive } | ForEach-Object {
                [ordered]@{
                    unita = "$($_.MountPoint)"; stato = "$($_.VolumeStatus)"; protezione = "$($_.ProtectionStatus)"
                    percentuale = [int]$_.EncryptionPercentage; metodo = "$($_.EncryptionMethod)"
                    protettori = @($_.KeyProtector | ForEach-Object { "$($_.KeyProtectorType)" })
                }
            })
        if ($volumi.Count) { $disco.volumi = $volumi }
    }
    $disco.valoreShell = Leggi { (New-Object -ComObject Shell.Application).NameSpace($env:SystemDrive + '\').Self.ExtendedProperty('System.Volume.BitLockerProtection') }

    $amministratori = $null
    $utenti = Leggi { Get-LocalUser }
    $disattivati = @($utenti | Where-Object { $_ -and -not $_.Enabled } | ForEach-Object { "$($_.SID)" })
    try { $amministratori = @(Get-LocalGroupMember -SID 'S-1-5-32-544' | ForEach-Object { if ($disattivati -contains "$($_.SID)") { "$($_.Name) (disattivato)" } else { $_.Name } }) }
    catch {
        # ripiego: Get-LocalGroupMember fallisce se nel gruppo c'è un account non più risolvibile
        try {
            $gruppo = (New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
            $amministratori = @(([ADSI]"WinNT://$env:COMPUTERNAME/$gruppo,group").psbase.Invoke('Members') | ForEach-Object { $_.GetType().InvokeMember('Name', 'GetProperty', $null, $_, $null) })
        } catch { }
    }
    $adminPredefinito = $null; $ospite = $null; $utentiAttivi = $null
    if ($utenti) {
        $adminPredefinito = [bool](@($utenti | Where-Object { "$($_.SID)" -like 'S-1-5-21-*-500' -and $_.Enabled }).Count)
        $ospite = [bool](@($utenti | Where-Object { "$($_.SID)" -like 'S-1-5-21-*-501' -and $_.Enabled }).Count)
        $utentiAttivi = @($utenti | Where-Object { $_.Enabled } | ForEach-Object { $_.Name })
    }

    $schermo = Leggi { Get-ItemProperty 'HKCU:\Control Panel\Desktop' }
    $criterioSchermo = Leggi { Get-ItemProperty 'HKCU:\Software\Policies\Microsoft\Windows\Control Panel\Desktop' }
    $criterio = Leggi { Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' }
    $valore = { param($nome) if ($criterioSchermo -and $null -ne $criterioSchermo.$nome) { "$($criterioSchermo.$nome)" } else { "$($schermo.$nome)" } }
    $blocco = [ordered]@{
        screensaverAttivo = ((& $valore 'ScreenSaveActive') -eq '1')
        conPassword       = ((& $valore 'ScreenSaverIsSecure') -eq '1')
        secondi           = [int]("0" + (& $valore 'ScreenSaveTimeOut'))
        salvaschermo      = [bool](& $valore 'SCRNSAVE.EXE')
        criterioSecondi   = $(if ($criterio -and $criterio.InactivityTimeoutSecs) { [int]$criterio.InactivityTimeoutSecs } else { 0 })
        schermoSpento     = (Get-ImpostazioneEnergia 'SUB_VIDEO' 'VIDEOIDLE')
        passwordRisveglio = (Get-ImpostazioneEnergia 'SUB_NONE' 'CONSOLELOCK')
    }

    $tpm = $null
    if ($elevato) {
        $t = Leggi { Get-Tpm }
        $spec = Leggi { "$((Get-CimInstance -Namespace 'root/cimv2/Security/MicrosoftTpm' -ClassName Win32_Tpm).SpecVersion)".Split(',')[0].Trim() }
        $tpm = [ordered]@{ presente = [bool]($t -and $t.TpmPresent); pronto = [bool]($t -and $t.TpmReady); versione = "$spec" }
    }

    $secureBoot = Leggi { (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State').UEFISecureBootEnabled }

    Avanza 'Programmi installati...'
    $programmi = $null
    try {
        $chiavi = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
                  'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        $programmi = @(Get-ItemProperty $chiavi -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 -and -not $_.ParentKeyName } |
            ForEach-Object { [pscustomobject]@{ nome = "$($_.DisplayName)".Trim(); versione = "$($_.DisplayVersion)"; editore = "$($_.Publisher)" } } |
            Sort-Object nome, versione -Unique)
    } catch { }

    [ordered]@{
        data = (Get-Date -Format 'yyyy-MM-dd HH:mm')
        eseguitoComeAmministratore = $elevato
        utenteCheEsegue = $env:USERNAME
        pc = [ordered]@{
            nome = $env:COMPUTERNAME
            produttore = "$($cs.Manufacturer)"
            modello = "$($cs.Model)"
            seriale = "$($bios.SerialNumber)"
            sistema = "$($os.Caption)".Replace('Microsoft ', '')
            release = "$($nt.DisplayVersion)"
            build = [int]("0" + "$($os.BuildNumber)")
            ultimoAvvio = $(if ($os.LastBootUpTime) { $os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm') } else { '' })
        }
        wsc = [ordered]@{ firewall = (Get-SaluteWsc 1); antivirus = (Get-SaluteWsc 4) }
        antivirus = $antivirus
        difensore = $difensore
        firewall = $firewall
        aggiornamenti = [ordered]@{
            ultimi = $ultimi
            ultimaRicerca = $ultimaRicerca
            mancanti = $mancanti
            definizioni = $definizioni
        }
        disco = $disco
        account = [ordered]@{ amministratori = $amministratori; utentiAttivi = $utentiAttivi; adminPredefinito = $adminPredefinito; ospite = $ospite }
        blocco = $blocco
        tpm = $tpm
        secureBoot = $secureBoot
        programmi = $programmi
    }
}

# ---------------------------------------------------------------- valutazione

function Riga($Controllo, $Rilevato, $Esito) { [pscustomobject]@{ controllo = $Controllo; rilevato = $Rilevato; esito = $Esito } }

function GiornoOra($s) {
    try { ([datetime]::ParseExact($s.Substring(0, 16), 'yyyy-MM-dd HH:mm', $null)).ToString('dd/MM/yyyy, HH:mm') } catch { $s }
}

function Durata($secondi) {
    if ($secondi -le 0) { return 'mai' }
    if ($secondi % 60 -ne 0) { return "$secondi secondi" }
    $m = [int]($secondi / 60)
    if ($m -eq 1) { '1 minuto' } else { "$m minuti" }
}

function SiNo($valore) { if ($valore) { 'sì' } else { 'no' } }

function Giorni($da, $a) {
    # giorni trascorsi fra due date 'yyyy-MM-dd HH:mm'
    try { ([datetime]::ParseExact($a.Substring(0, 10), 'yyyy-MM-dd', $null) - [datetime]::ParseExact($da.Substring(0, 10), 'yyyy-MM-dd', $null)).Days } catch { $null }
}

function Get-Esiti($d) {
    $R = 'Regolare'; $C = 'Da correggere'; $V = 'Da verificare'; $I = 'Informazione'
    $a = "`n"

    # Sistema operativo
    $win = "$($d.pc.sistema) $($d.pc.release), build $($d.pc.build)."
    $avvio = if ($d.pc.ultimoAvvio) { "${a}Ultimo avvio: $(GiornoOra $d.pc.ultimoAvvio)." } else { '' }
    if ($d.pc.build -gt 0 -and $d.pc.build -lt 22000 -and $d.pc.sistema -notmatch 'Server') {
        if ($d.pc.sistema -match 'LTS') { Riga 'Sistema operativo' "$win${a}Edizione a lungo termine: controllare la data di fine supporto.$avvio" $V }
        else { Riga 'Sistema operativo' "$win${a}Windows 10 ha chiuso il supporto il 14/10/2025: controllare se è attivo il programma di aggiornamenti estesi (ESU).$avvio" $C }
    } else { Riga 'Sistema operativo' "$win$avvio${a}Il prototipo non controlla la data di fine supporto della versione." $I }

    # Aggiornamenti
    $righe = @()
    $n = @($d.aggiornamenti.mancanti).Count
    if ($null -eq $d.aggiornamenti.mancanti) { $righe += 'In attesa: ricerca non eseguita o non riuscita.' }
    elseif ($n -eq 0) { $righe += 'In attesa: nessun aggiornamento software.' }
    else { $righe += "In attesa: $n (elenco sotto)." }
    if ($d.aggiornamenti.definizioni) { $righe += "Definizioni antivirus in attesa, non contate: $($d.aggiornamenti.definizioni)." }
    if ($d.aggiornamenti.ultimaRicerca) { $righe += "Ultima ricerca riuscita: $(GiornoOra $d.aggiornamenti.ultimaRicerca)." }
    $ultimi = @($d.aggiornamenti.ultimi | Where-Object { $_ })
    if ($ultimi.Count) { $righe += 'Ultimi installati: ' + (($ultimi | ForEach-Object { "$($_.id) del $(Giorno $_.data)" }) -join '; ') + '.' }
    elseif ($d.aggiornamenti.ultimoInstallato) { $righe += "Ultimo installato: $(Giorno $d.aggiornamenti.ultimoInstallato)." }
    $eta = if ($d.aggiornamenti.ultimaRicerca) { Giorni $d.aggiornamenti.ultimaRicerca $d.data } else { $null }
    $testoAgg = $righe -join $a
    if ($null -eq $d.aggiornamenti.mancanti) { Riga 'Aggiornamenti' $testoAgg $V }
    elseif ($n -gt 0) { Riga 'Aggiornamenti' $testoAgg $C }
    elseif ($null -ne $eta -and $eta -gt 14) { Riga 'Aggiornamenti' "$testoAgg${a}La ricerca risale a più di 14 giorni fa: soglia scelta dal prototipo." $V }
    else { Riga 'Aggiornamenti' $testoAgg $R }

    # Antivirus
    $righe = @()
    $righe += if (@($d.antivirus).Count -and $null -ne $d.antivirus) { 'Prodotti registrati: ' + (@($d.antivirus) -join ', ') + '.' } else { 'Nessun prodotto letto.' }
    $stato = switch ("$($d.wsc.antivirus)") { '0' { $R } '2' { $C } '3' { $C } default { $V } }
    $righe += switch ("$($d.wsc.antivirus)") {
        '0' { 'Centro sicurezza di Windows: stato buono.' }
        '2' { 'Centro sicurezza di Windows: segnala un rischio.' }
        '3' { 'Centro sicurezza di Windows: protezione sospesa.' }
        default { 'Centro sicurezza di Windows: stato non leggibile.' }
    }
    $dif = $d.difensore
    if ($dif) {
        $righe += "Microsoft Defender: $(if ($dif.attivo) { 'attivo' } else { 'non attivo' }), protezione in tempo reale $(if ($dif.tempoReale) { 'attiva' } else { 'non attiva' }), protezione dalle manomissioni $(if ($dif.manomissioni) { 'attiva' } else { 'non attiva' }), modalità $(switch -Regex ("$($dif.modalita)") { '^Normal' { 'normale' } 'Passive' { 'passiva' } 'Not running' { 'non in esecuzione' } 'EDR' { 'blocco EDR' } default { "$($dif.modalita)" } })."
        if ($dif.versione) { $righe += "Definizioni $($dif.versione) del $(if ($dif.aggiornate) { GiornoOra $dif.aggiornate } else { 'data non letta' })." }
        $registrato = @($d.antivirus | Where-Object { $_ -match 'Defender' }).Count
        $altriProdotti = @($d.antivirus | Where-Object { $_ -notmatch 'Defender' }).Count
        if ($altriProdotti) { $righe += 'Con un altro antivirus registrato Defender può essere in modalità passiva: le sue impostazioni non decidono l''esito.' }
        if ($stato -eq $R -and $registrato -and -not $altriProdotti -and "$($dif.modalita)" -notmatch 'Passive|EDR|Not running') {
            $vecchie = if ($dif.aggiornate) { Giorni $dif.aggiornate $d.data } else { $null }
            if (-not $dif.tempoReale) { $stato = $C; $righe += 'La protezione in tempo reale è spenta.' }
            elseif ($null -ne $vecchie -and $vecchie -gt 7) { $stato = $V; $righe += 'Le definizioni hanno più di 7 giorni: soglia scelta dal prototipo.' }
        }
    }
    Riga 'Antivirus' ($righe -join $a) $stato

    # Firewall
    if ($null -eq $d.firewall) { Riga 'Firewall' 'Profili non leggibili.' $V }
    else {
        $righe = @(foreach ($p in $d.firewall) {
                $ingresso = switch ("$($p.ingresso)") { 'Block' { ', connessioni in ingresso bloccate' } 'Allow' { ', connessioni in ingresso consentite' } '' { '' } default { ", connessioni in ingresso: $($p.ingresso)" } }
                "$($p.nome): $(if ($p.attivo) { 'attivo' } else { 'spento' })$ingresso."
            })
        $spenti = @($d.firewall | Where-Object { -not $_.attivo } | ForEach-Object { $_.nome })
        $aperti = @($d.firewall | Where-Object { $_.attivo -and "$($_.ingresso)" -eq 'Allow' } | ForEach-Object { $_.nome })
        if ($spenti.Count -eq 0 -and $aperti.Count -eq 0) { Riga 'Firewall' ($righe -join $a) $R }
        elseif ($spenti.Count -eq 0) { Riga 'Firewall' (($righe -join $a) + "${a}In ingresso è consentito tutto di default sui profili: $($aperti -join ', ').") $V }
        elseif ("$($d.wsc.firewall)" -eq '0') { Riga 'Firewall' (($righe -join $a) + "${a}Il Centro sicurezza segnala uno stato buono: controllare quale altro firewall è in uso.") $V }
        else { Riga 'Firewall' ($righe -join $a) $C }
    }

    # Cifratura del disco
    $traduciStato = @{ FullyEncrypted = 'cifratura completa'; FullyDecrypted = 'non cifrato'; EncryptionInProgress = 'cifratura in corso'; DecryptionInProgress = 'decifratura in corso'; EncryptionSuspended = 'cifratura sospesa'; DecryptionSuspended = 'decifratura sospesa' }
    $volumi = @($d.disco.volumi | Where-Object { $_ })
    if ($volumi.Count) {
        $righe = @(foreach ($vol in $volumi) {
                $prot = switch ("$($vol.protezione)") { 'On' { 'protezione attiva' } 'Off' { 'protezione non attiva' } default { 'protezione non determinata' } }
                $st = if ($traduciStato.ContainsKey("$($vol.stato)")) { $traduciStato["$($vol.stato)"] } else { "$($vol.stato)" }
                $metodo = if ($vol.metodo -and $vol.metodo -ne 'None') { ", metodo $($vol.metodo)" } else { '' }
                $protettori = if (@($vol.protettori).Count) { ', protettori: ' + (@($vol.protettori) -join ', ') } else { ', nessun protettore' }
                "$($vol.unita) BitLocker: $prot, $st ($($vol.percentuale)%)$metodo$protettori."
            })
        $sis = @($volumi | Where-Object { $_.unita -eq $d.disco.unita })
        if (-not $sis.Count) { Riga 'Cifratura del disco' (($righe -join $a) + "${a}Il volume di sistema $($d.disco.unita) non è nell'elenco letto.") $V }
        else {
            $x = $sis[0]
            $altriScoperti = @($volumi | Where-Object { $_.unita -ne $d.disco.unita -and $_.protezione -ne 'On' } | ForEach-Object { $_.unita })
            if ($x.protezione -eq 'On' -and $x.stato -eq 'FullyEncrypted') {
                if ($altriScoperti.Count) { Riga 'Cifratura del disco' (($righe -join $a) + "${a}Volumi senza protezione: $($altriScoperti -join ', ').") $V }
                else { Riga 'Cifratura del disco' ($righe -join $a) $R }
            }
            elseif ($x.protezione -eq 'On') { Riga 'Cifratura del disco' (($righe -join $a) + "${a}La cifratura non è ancora completa.") $V }
            elseif ($x.stato -eq 'FullyEncrypted' -or $x.stato -eq 'FullyDecrypted') { Riga 'Cifratura del disco' (($righe -join $a) + "${a}Il volume di sistema non è protetto.") $C }
            else { Riga 'Cifratura del disco' ($righe -join $a) $V }
        }
    } else {
        $shell = if ($null -ne $d.disco.valoreShell) { "Windows riporta per $($d.disco.unita) il valore $($d.disco.valoreShell), di significato non documentato." } else { 'Nessun valore leggibile.' }
        Riga 'Cifratura del disco' "$shell${a}Lo stato di BitLocker si legge solo come amministratore: nella finestra il pulsante Riapri come amministratore, da riga di comando il file 'Avvia verbale come amministratore'." $V
    }

    # TPM
    if ($null -eq $d.tpm) { Riga 'TPM' 'Non letto: servono i diritti di amministratore.' $I }
    elseif (-not $d.tpm.presente) { Riga 'TPM' 'Nessun TPM rilevato.' $V }
    else { Riga 'TPM' "Presente$(if ($d.tpm.versione) { ", versione $($d.tpm.versione)" }), $(if ($d.tpm.pronto) { 'pronto all''uso' } else { 'non pronto' })." $I }

    # Secure Boot
    if ("$($d.secureBoot)" -eq '1') { Riga 'Avvio protetto (Secure Boot)' 'Attivo.' $R }
    elseif ("$($d.secureBoot)" -eq '0') { Riga 'Avvio protetto (Secure Boot)' 'Non attivo.' $C }
    else { Riga 'Avvio protetto (Secure Boot)' 'Stato non leggibile.' $V }

    # Blocco dello schermo
    $limite = $MinutiBlocco * 60
    $b = $d.blocco
    $righe = @()
    if ($b.schermoSpento) { $righe += "Schermo spento dopo: rete $(Durata $b.schermoSpento.rete), batteria $(Durata $b.schermoSpento.batteria)." }
    if ($b.passwordRisveglio) { $righe += "Password richiesta al risveglio: rete $(SiNo $b.passwordRisveglio.rete), batteria $(SiNo $b.passwordRisveglio.batteria)." }
    $saverValido = [bool]($b.screensaverAttivo -and $b.salvaschermo -and $b.secondi -gt 0)
    $righe += if ($saverValido) { "Salvaschermo: dopo $(Durata $b.secondi), $(if ($b.conPassword) { 'con' } else { 'senza' }) password." } else { 'Salvaschermo: non attivo.' }
    $righe += if ($b.criterioSecondi -gt 0) { "Limite di inattività imposto da criterio: $(Durata $b.criterioSecondi)." } else { 'Limite di inattività imposto da criterio: nessuno.' }
    $efficace = @{}
    foreach ($fonte in 'rete', 'batteria') {
        $tempi = @()
        if ($b.criterioSecondi -gt 0) { $tempi += $b.criterioSecondi }
        if ($saverValido -and $b.conPassword) { $tempi += $b.secondi }
        if ($b.schermoSpento -and $b.passwordRisveglio -and $b.schermoSpento.$fonte -gt 0 -and $b.passwordRisveglio.$fonte -ne 0) { $tempi += $b.schermoSpento.$fonte }
        $efficace[$fonte] = if ($tempi.Count) { ($tempi | Measure-Object -Minimum).Minimum } else { $null }
    }
    $righe += "Impostazioni dell'utente $($d.utenteCheEsegue); il blocco dinamico con il telefono non è letto."
    $sintesi = $righe -join $a
    if ($null -ne $efficace.rete -and $null -ne $efficace.batteria) {
        $max = [math]::Max($efficace.rete, $efficace.batteria)
        $quanto = "Blocco automatico dopo $(Durata $efficace.rete) con alimentazione di rete e $(Durata $efficace.batteria) a batteria."
        if ($max -le $limite) { Riga 'Blocco automatico dello schermo' "$quanto${a}$sintesi" $R }
        else { Riga 'Blocco automatico dello schermo' "$quanto Oltre la soglia di $MinutiBlocco minuti usata da questo verbale.${a}$sintesi" $V }
    } else {
        $manca = @(if ($null -eq $efficace.rete) { 'con alimentazione di rete' }; if ($null -eq $efficace.batteria) { 'a batteria' }) -join ' e '
        Riga 'Blocco automatico dello schermo' "Non risulta un blocco automatico $manca.${a}$sintesi" $V
    }

    # Account
    if ($null -eq $d.account.amministratori) { Riga 'Amministratori del PC' 'Elenco non leggibile.' $V }
    else {
        $testo = "$(@($d.account.amministratori).Count): " + (@($d.account.amministratori) -join ', ') + '.'
        if ($d.account.utentiAttivi) { $testo += "${a}Utenti locali attivi: " + (@($d.account.utentiAttivi) -join ', ') + '.' }
        Riga 'Amministratori del PC' "$testo${a}Controllare che ciascun amministratore sia necessario." $I
    }

    if ($null -eq $d.account.adminPredefinito) { Riga 'Account predefiniti' 'Account locali non leggibili.' $V }
    else {
        $attivi = @()
        if ($d.account.adminPredefinito) { $attivi += 'Administrator' }
        if ($d.account.ospite) { $attivi += 'Guest' }
        if ($attivi.Count) { Riga 'Account predefiniti' "Account predefiniti attivi: $($attivi -join ', ')." $C }
        else { Riga 'Account predefiniti' 'Administrator predefinito e Guest disattivati.' $R }
    }

    if ($null -eq $d.programmi) { Riga 'Programmi installati' 'Elenco non leggibile.' $V }
    else {
        $remoto = @($d.programmi | Where-Object { $_.nome -match 'AnyDesk|TeamViewer|RustDesk|UltraVNC|TightVNC|RealVNC|VNC Server|Supremo|ScreenConnect|ConnectWise|LogMeIn|Splashtop|Chrome Remote Desktop|UltraViewer|Radmin|Ammyy|NinjaOne|Atera|Zoho Assist|RemotePC' } | ForEach-Object { "$($_.nome) $($_.versione)".Trim() })
        $accessoRemoto = if ($remoto.Count) { "Programmi di accesso remoto riconosciuti: $($remoto -join '; ')." } else { 'Nessun programma di accesso remoto riconosciuto fra i nomi noti al prototipo.' }
        Riga 'Programmi installati' "Programmi rilevati: $(@($d.programmi).Count), elencati in appendice.${a}$accessoRemoto${a}Il prototipo non controlla se sono ancora supportati." $I
    }
}

function Write-Esiti($esiti) {
    # schermata: per ogni controllo l'esito a colori e le righe di dettaglio
    foreach ($e in $esiti) {
        $colore = switch ($e.esito) { 'Regolare' { 'Green' } 'Da correggere' { 'Red' } 'Da verificare' { 'Yellow' } default { 'Gray' } }
        Write-Host ('{0,-16}{1}' -f "[$($e.esito)]", $e.controllo) -ForegroundColor $colore
        foreach ($riga in "$($e.rilevato)" -split "`n") { Write-Host "                $riga" }
        Write-Host ''
    }
    $conta = { param($nome) @($esiti | Where-Object { $_.esito -eq $nome }).Count }
    Write-Host "Regolare: $(& $conta 'Regolare')   Da correggere: $(& $conta 'Da correggere')   Da verificare: $(& $conta 'Da verificare')   Informazione: $(& $conta 'Informazione')"
}

function Giorno($s) {
    try { ([datetime]::ParseExact($s.Substring(0, 10), 'yyyy-MM-dd', $null)).ToString('dd/MM/yyyy') } catch { $s }
}

function Get-Differenze($prima, $d, $esiti) {
    $righe = @()
    # con e senza diritti di amministratore si leggono cose diverse: cifratura e TPM non si confrontano
    $soloAdmin = @('Cifratura del disco', 'TPM')
    $cambioDiritti = [bool]$d.pc -and ([bool]$prima.dati.eseguitoComeAmministratore -ne [bool]$d.eseguitoComeAmministratore)
    if ($cambioDiritti) {
        $righe += "Il verbale precedente è stato fatto $(if ($prima.dati.eseguitoComeAmministratore) { 'con' } else { 'senza' }) diritti di amministratore, questo $(if ($d.eseguitoComeAmministratore) { 'con' } else { 'senza' }): cifratura del disco e TPM non si confrontano."
    }
    foreach ($e in $esiti) {
        if ($cambioDiritti -and $soloAdmin -contains $e.controllo) { continue }
        $p = @($prima.esiti | Where-Object { $_.controllo -eq $e.controllo })
        if ($p.Count -and $p[0].esito -ne $e.esito) { $righe += "$($e.controllo): da '$($p[0].esito)' a '$($e.esito)'." }
    }
    if ($prima.dati.dominio.visita -and $d.dominio.visita -and $prima.dati.dominio.nome -eq $d.dominio.nome) {
        foreach ($voce in @(
                @{ nome = 'Cookie'; a = @($prima.dati.dominio.visita.cookie | ForEach-Object { "$($_.nome) ($($_.dominio))" }); b = @($d.dominio.visita.cookie | ForEach-Object { "$($_.nome) ($($_.dominio))" }) },
                @{ nome = 'Domini di terzi'; a = @($prima.dati.dominio.visita.terzi); b = @($d.dominio.visita.terzi) })) {
            $nuovi = @($voce.b | Where-Object { $voce.a -notcontains $_ })
            $tolti = @($voce.a | Where-Object { $voce.b -notcontains $_ })
            if ($nuovi.Count) { $righe += "$($voce.nome) comparsi: $($nuovi -join '; ')." }
            if ($tolti.Count) { $righe += "$($voce.nome) scomparsi: $($tolti -join '; ')." }
        }
    }
    if ($null -ne $prima.dati.programmi -and $null -ne $d.programmi) {
        $a = @($prima.dati.programmi | ForEach-Object { "$($_.nome) $($_.versione)".Trim() })
        $b = @($d.programmi | ForEach-Object { "$($_.nome) $($_.versione)".Trim() })
        $nuovi = @($b | Where-Object { $a -notcontains $_ })
        $tolti = @($a | Where-Object { $b -notcontains $_ })
        if ($nuovi.Count) { $righe += "Programmi o versioni comparsi: $($nuovi -join '; ')." }
        if ($tolti.Count) { $righe += "Programmi o versioni scomparsi: $($tolti -join '; ')." }
    }
    $righe
}

# ---------------------------------------------------------------- documento Word

function X($testo) {
    $pulito = [regex]::Replace("$testo", '[^\x09\x0A\x0D\x20-\uD7FF\uE000-\uFFFD]', '')
    [System.Security.SecurityElement]::Escape($pulito)
}

function Par($testo, $stile = 'Normale') {
    # le righe a capo diventano interruzioni di riga nello stesso paragrafo
    $righe = (@("$testo" -split "`n") | ForEach-Object { "<w:t xml:space=`"preserve`">$(X $_)</w:t>" }) -join '<w:br/>'
    "<w:p><w:pPr><w:pStyle w:val=`"$stile`"/></w:pPr><w:r>$righe</w:r></w:p>"
}

function Tabella($larghezze, $intestazione, $righe) {
    $sb = New-Object System.Text.StringBuilder
    $bordi = ('top', 'left', 'bottom', 'right', 'insideH', 'insideV' | ForEach-Object { "<w:$_ w:val=`"single`" w:sz=`"4`" w:space=`"0`" w:color=`"000000`"/>" }) -join ''
    [void]$sb.Append("<w:tbl><w:tblPr><w:tblW w:w=`"$(($larghezze | Measure-Object -Sum).Sum)`" w:type=`"dxa`"/><w:tblBorders>$bordi</w:tblBorders><w:tblLayout w:type=`"fixed`"/></w:tblPr><w:tblGrid>")
    foreach ($l in $larghezze) { [void]$sb.Append("<w:gridCol w:w=`"$l`"/>") }
    [void]$sb.Append('</w:tblGrid>')
    $tutte = @()
    if ($intestazione) { $tutte += , @{ celle = $intestazione; testa = $true } }
    foreach ($r in $righe) { $tutte += , @{ celle = $r; testa = $false } }
    foreach ($r in $tutte) {
        [void]$sb.Append('<w:tr><w:trPr><w:cantSplit/>' + $(if ($r.testa) { '<w:tblHeader/>' } else { '' }) + '</w:trPr>')
        for ($i = 0; $i -lt $larghezze.Count; $i++) {
            $stile = if ($r.testa) { 'Intestazione' } else { 'Cella' }
            [void]$sb.Append("<w:tc><w:tcPr><w:tcW w:w=`"$($larghezze[$i])`" w:type=`"dxa`"/><w:vAlign w:val=`"top`"/></w:tcPr>$(Par $r.celle[$i] $stile)</w:tc>")
        }
        [void]$sb.Append('</w:tr>')
    }
    [void]$sb.Append('</w:tbl>')
    $sb.ToString()
}

function Stile($id, $nome, $corpo, $grassetto, $prima, $dopo, $extra = '') {
    $b = if ($grassetto) { '<w:b/>' } else { '' }
    "<w:style w:type=`"paragraph`" w:styleId=`"$id`"><w:name w:val=`"$nome`"/><w:qFormat/><w:pPr>$extra<w:spacing w:before=`"$prima`" w:after=`"$dopo`"/></w:pPr><w:rPr>$b<w:sz w:val=`"$corpo`"/></w:rPr></w:style>"
}

function Write-Docx($percorso, $corpo, $piede) {
    $ns = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
    $capo = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    $parti = [ordered]@{
        '[Content_Types].xml' = "$capo<Types xmlns=`"http://schemas.openxmlformats.org/package/2006/content-types`"><Default Extension=`"rels`" ContentType=`"application/vnd.openxmlformats-package.relationships+xml`"/><Default Extension=`"xml`" ContentType=`"application/xml`"/><Override PartName=`"/word/document.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml`"/><Override PartName=`"/word/styles.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml`"/><Override PartName=`"/word/footer1.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml`"/></Types>"
        '_rels/.rels' = "$capo<Relationships xmlns=`"http://schemas.openxmlformats.org/package/2006/relationships`"><Relationship Id=`"rId1`" Type=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument`" Target=`"word/document.xml`"/></Relationships>"
        'word/_rels/document.xml.rels' = "$capo<Relationships xmlns=`"http://schemas.openxmlformats.org/package/2006/relationships`"><Relationship Id=`"rId1`" Type=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles`" Target=`"styles.xml`"/><Relationship Id=`"rId2`" Type=`"http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer`" Target=`"footer1.xml`"/></Relationships>"
        'word/styles.xml' = "$capo<w:styles $ns><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=`"Calibri`" w:hAnsi=`"Calibri`" w:eastAsia=`"Calibri`" w:cs=`"Calibri`"/><w:sz w:val=`"21`"/><w:lang w:val=`"it-IT`"/></w:rPr></w:rPrDefault></w:docDefaults>" +
            (Stile 'Normale' 'Normal' 21 $false 0 120) +
            (Stile 'Titolo' 'Title' 32 $true 0 200) +
            (Stile 'Titolo1' 'heading 1' 24 $true 240 120 '<w:keepNext/><w:outlineLvl w:val="0"/>') +
            (Stile 'Cella' 'Cella' 18 $false 20 20) +
            (Stile 'Intestazione' 'Intestazione tabella' 18 $true 20 20 '<w:keepNext/>') +
            '</w:styles>'
        'word/footer1.xml' = "$capo<w:ftr $ns><w:p><w:pPr><w:jc w:val=`"right`"/></w:pPr><w:r><w:rPr><w:sz w:val=`"16`"/></w:rPr><w:t xml:space=`"preserve`">$(X $piede) Pagina </w:t></w:r><w:fldSimple w:instr=`" PAGE `"><w:r><w:rPr><w:sz w:val=`"16`"/></w:rPr><w:t>1</w:t></w:r></w:fldSimple></w:p></w:ftr>"
        'word/document.xml' = "$capo<w:document $ns><w:body>$corpo<w:sectPr><w:footerReference w:type=`"default`" r:id=`"rId2`"/><w:pgSz w:w=`"11906`" w:h=`"16838`"/><w:pgMar w:top=`"1134`" w:right=`"1134`" w:bottom=`"1134`" w:left=`"1134`" w:header=`"567`" w:footer=`"567`" w:gutter=`"0`"/></w:sectPr></w:body></w:document>"
    }
    Add-Type -AssemblyName System.IO.Compression
    $flusso = [System.IO.File]::Open($percorso, [System.IO.FileMode]::CreateNew)
    try {
        $zip = New-Object System.IO.Compression.ZipArchive($flusso, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($nome in $parti.Keys) {
                $scrittore = New-Object System.IO.StreamWriter($zip.CreateEntry($nome).Open(), (New-Object System.Text.UTF8Encoding($false)))
                $scrittore.Write($parti[$nome])
                $scrittore.Dispose()
            }
        } finally { $zip.Dispose() }
    } finally { $flusso.Dispose() }
}

function Get-Corpo($d, $esiti, $differenze, $dataPrima) {
    $larghezza = 9638
    $conPc = [bool]$d.pc
    $conDominio = [bool]$d.dominio
    $c = New-Object System.Text.StringBuilder
    $titolo = if ($conPc) { "Verbale della postazione $($d.pc.nome)" } else { "Esame di sito e posta del dominio $($d.dominio.nome)" }
    [void]$c.Append((Par $titolo 'Titolo'))

    $id = @(, @('Data e ora del controllo', "$(Giorno $d.data), $($d.data.Substring(11))"))
    if ($conPc) {
        $id += , @('Computer', "$($d.pc.produttore) $($d.pc.modello)".Trim())
        $id += , @('Numero di serie', $d.pc.seriale)
        $id += , @('Ultimo avvio', $(if ($d.pc.ultimoAvvio) { "$(Giorno $d.pc.ultimoAvvio), $($d.pc.ultimoAvvio.Substring(11))" } else { 'non letto' }))
        $id += , @('Account che ha eseguito il controllo', "$($d.utenteCheEsegue), $(if ($d.eseguitoComeAmministratore) { 'con' } else { 'senza' }) diritti di amministratore")
    }
    if ($conDominio) { $id += , @('Dominio esaminato', $d.dominio.nome) }
    [void]$c.Append((Tabella @(3200, ($larghezza - 3200)) $null $id))

    [void]$c.Append((Par 'Esito' 'Titolo1'))
    $conta = { param($nome) @($esiti | Where-Object { $_.esito -eq $nome }).Count }
    [void]$c.Append((Par "Regolare: $(& $conta 'Regolare'). Da correggere: $(& $conta 'Da correggere'). Da verificare: $(& $conta 'Da verificare'). Informazione: $(& $conta 'Informazione')."))

    if ($conPc) {
        $righe = @(foreach ($e in @($esiti | Where-Object { $_.parte -eq 'pc' })) { , @($e.controllo, $e.rilevato, $e.esito) })
        [void]$c.Append((Tabella @(2200, 5838, 1600) @('Controllo', 'Rilevato', 'Esito') $righe))
        if (@($d.aggiornamenti.mancanti).Count -and $null -ne $d.aggiornamenti.mancanti) {
            [void]$c.Append((Par 'Aggiornamenti in attesa' 'Titolo1'))
            $r = @(foreach ($t in $d.aggiornamenti.mancanti) { , @($t) })
            [void]$c.Append((Tabella @($larghezza) @('Titolo dato da Windows Update') $r))
        }
    }
    if ($conDominio) {
        if ($conPc) { [void]$c.Append((Par "Sito e posta del dominio $($d.dominio.nome)" 'Titolo1')) }
        $righe = @(foreach ($e in @($esiti | Where-Object { $_.parte -eq 'dominio' })) { , @($e.controllo, $e.rilevato, $e.esito) })
        [void]$c.Append((Tabella @(2200, 5838, 1600) @('Controllo', 'Rilevato', 'Esito') $righe))
        [void]$c.Append((Get-ElenchiDominio $d.dominio))
    }

    if ($dataPrima) {
        [void]$c.Append((Par "Confronto con il verbale del $(Giorno $dataPrima)" 'Titolo1'))
        if (@($differenze).Count) { foreach ($riga in $differenze) { [void]$c.Append((Par $riga)) } }
        else { [void]$c.Append((Par 'Nessuna differenza negli esiti e negli elenchi confrontati.')) }
    }

    [void]$c.Append((Par 'Come leggere il verbale' 'Titolo1'))
    [void]$c.Append((Par "Il verbale fotografa quanto letto alla data indicata. Il controllo è in sola lettura. 'Da verificare' indica un dato che lo strumento non può stabilire da solo. Il verbale non è una valutazione di conformità: il giudizio sulle misure resta a chi lo firma."))
    if ($conPc) {
        [void]$c.Append((Par "Le soglie usate per il PC sono scelte del prototipo: blocco dello schermo entro $MinutiBlocco minuti, definizioni antivirus non più vecchie di 7 giorni, ultima ricerca degli aggiornamenti entro 14 giorni. I programmi di accesso remoto si riconoscono da un elenco di nomi noti."))
    }
    if ($conDominio) {
        [void]$c.Append((Par "La visita del sito è fatta con Microsoft Edge senza interfaccia, con un profilo nuovo e senza toccare il banner dei cookie: con un visitatore reale il sito può comportarsi in modo diverso. Per la parte sui cookie il riferimento sono le Linee guida cookie e altri strumenti di tracciamento del Garante per la protezione dei dati personali, 10 giugno 2021. La soglia sulla scadenza del certificato e le cinque intestazioni controllate sono scelte del prototipo."))
    }
    [void]$c.Append((Par 'Controllo eseguito da ____________________     Firma ____________________'))

    if ($conPc -and $null -ne $d.programmi -and @($d.programmi).Count) {
        [void]$c.Append((Par 'Appendice: programmi installati' 'Titolo1'))
        $r = @(foreach ($p in $d.programmi) { , @($p.nome, $p.versione, $p.editore) })
        [void]$c.Append((Tabella @(5000, 1900, 2738) @('Programma', 'Versione', 'Editore') $r))
    }
    $c.ToString()
}

# ---------------------------------------------------------------- salvataggio

function Save-Verbale($d, $Uscita) {
    # calcola gli esiti, cerca il verbale precedente dello stesso PC e scrive Word e dati
    $esiti = @()
    if ($d.pc) { $esiti += @(Get-Esiti $d | ForEach-Object { $_ | Add-Member -NotePropertyName parte -NotePropertyValue 'pc' -PassThru }) }
    if ($d.dominio) { $esiti += @(Get-EsitiDominio $d.dominio $d.data | ForEach-Object { $_ | Add-Member -NotePropertyName parte -NotePropertyValue 'dominio' -PassThru }) }
    New-Item -ItemType Directory -Force -Path $Uscita | Out-Null
    $prefisso = if ($d.pc) { "Verbale postazione $($d.pc.nome -replace '[^\w\-]', '_')" } else { "Verbale dominio $($d.dominio.nome -replace '[^\w\-\.]', '_')" }

    $prima = $null
    $precedenti = @(Get-ChildItem -LiteralPath $Uscita -Filter "$prefisso *.json" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    foreach ($file in $precedenti) {
        try { $letto = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
        # due PC possono avere lo stesso nome: contano numero di serie e modello
        if ($d.pc -and ($letto.dati.pc.seriale -ne $d.pc.seriale -or $letto.dati.pc.modello -ne $d.pc.modello)) { continue }
        $prima = $letto
        break
    }
    $differenze = @()
    $dataPrima = $null
    if ($prima) {
        # le righe del dominio si confrontano solo se il dominio è lo stesso
        $confrontabili = @($esiti | Where-Object { $_.parte -eq 'pc' -or $prima.dati.dominio.nome -eq $d.dominio.nome })
        $differenze = @(Get-Differenze $prima $d $confrontabili)
        $dataPrima = $prima.dati.data
    }

    $base = "$prefisso $($d.data.Replace(':', ''))"
    $nome = $base; $n = 2
    while ((Test-Path -LiteralPath (Join-Path $Uscita "$nome.docx")) -or (Test-Path -LiteralPath (Join-Path $Uscita "$nome.json"))) { $nome = "$base ($n)"; $n++ }

    $docx = Join-Path (Resolve-Path -LiteralPath $Uscita).ProviderPath "$nome.docx"
    $piede = if ($d.pc) { "Verbale della postazione, prototipo $Versione." } else { "Esame di sito e posta, prototipo $Versione." }
    Write-Docx $docx (Get-Corpo $d $esiti $differenze $dataPrima) $piede
    [ordered]@{ versione = $Versione; dati = $d; esiti = $esiti } | ConvertTo-Json -Depth 9 | Set-Content -LiteralPath (Join-Path $Uscita "$nome.json") -Encoding UTF8
    [pscustomobject]@{ docx = $docx; esiti = $esiti }
}

# ---------------------------------------------------------------- esecuzione
# caricato con il punto (dalla finestra o dalle prove) lo script definisce solo le funzioni

if ($MyInvocation.InvocationName -ne '.') {
    if ($DaDati) {
        $d = Get-Content -LiteralPath $DaDati -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($d.dati) { $d = $d.dati }
    } else {
        $d = if ($SoloDominio) { [ordered]@{ data = (Get-Date -Format 'yyyy-MM-dd HH:mm') } } else { Get-Dati }
        if ($Dominio) { $d.dominio = Get-DatiDominio $Dominio (-not $SenzaCookie) }
        # stesso formato dei dati riletti da file
        $d = $d | ConvertTo-Json -Depth 8 | ConvertFrom-Json
    }
    $r = Save-Verbale $d $Uscita
    Write-Host ''
    Write-Esiti $r.esiti
    Write-Host ''
    Write-Host "Verbale salvato in: $($r.docx)"
}
