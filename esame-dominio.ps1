# Esame di sito e posta di un dominio, caricato da verbale-postazione.ps1.
# Solo interrogazioni DNS, richieste web normali e una visita con Edge: nessuna scansione.

$GiorniCertificato = 30   # soglia scelta per lo strumento
# emittenti dei filtri HTTPS di antivirus e proxy: il certificato letto non è quello del sito
$FiltriTls = 'ESET|Kaspersky|Avast|AVG|Bitdefender|Fortinet|FortiGate|Zscaler|Sophos|Palo Alto|Netskope|Trend Micro|Norton|McAfee|Cisco Umbrella|WatchGuard|Untangle|SSL Filter|SSL Inspection|Web Shield'

function ConvertTo-Dominio([string]$Testo) {
    $d = $Testo.Trim().ToLowerInvariant() -replace '^[a-z]+://', ''
    $d = ($d -split '[/?#]')[0].TrimEnd('.')
    try { $d = (New-Object System.Globalization.IdnMapping).GetAscii($d) } catch { }
    if ($d -notmatch '^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]([a-z0-9-]*[a-z0-9])$') { throw "Dominio non valido: '$Testo'. Scrivere solo il nome, per esempio azienda.it." }
    $d
}

function Get-DominioBase([string]$NomeHost) {
    # approssimazione: ultime due parti, tre per i suffissi come co.uk
    $h = $NomeHost.Trim('.').ToLowerInvariant()
    if ($h -match '^[\d.]+$' -or $h -match ':') { return $h }
    $p = $h.Split('.')
    if ($p.Count -le 2) { return $h }
    $n = if ($p[-1].Length -eq 2 -and @('co', 'com', 'net', 'org', 'gov', 'edu', 'ac') -contains $p[-2]) { 3 } else { 2 }
    ($p[($p.Count - $n)..($p.Count - 1)]) -join '.'
}

# ---------------------------------------------------------------- raccolta

function Get-RecordDns([string]$Nome, [string]$Tipo) {
    # valori = $null se l'interrogazione fallisce, elenco vuoto se il record non c'è
    try {
        $r = @(Resolve-DnsName -Name $Nome -Type $Tipo -DnsOnly -ErrorAction Stop | Where-Object { "$($_.Type)" -eq $Tipo })
        if ($Tipo -eq 'TXT') { return @{ valori = @($r | ForEach-Object { $_.Strings -join '' }) } }
        if ($Tipo -eq 'MX') { return @{ valori = @($r | Sort-Object Preference | ForEach-Object { "$($_.NameExchange)" }) } }
        return @{ valori = @($r | ForEach-Object { "$($_.Name)" }) }
    } catch {
        if ($_.Exception.NativeErrorCode -eq 9003) { return @{ valori = @(); inesistente = $true } }
        return @{ valori = $null }
    }
}

function Get-Certificato([string]$NomeHost) {
    $cliente = New-Object System.Net.Sockets.TcpClient
    try {
        if (-not $cliente.ConnectAsync($NomeHost, 443).Wait(10000)) { return $null }
        $stato = @{ errori = 'None' }
        $controllo = [System.Net.Security.RemoteCertificateValidationCallback] { param($s, $c, $catena, $errori) $stato.errori = "$errori"; $true }.GetNewClosure()
        $flusso = New-Object System.Net.Security.SslStream($cliente.GetStream(), $false, $controllo)
        $flusso.ReadTimeout = 10000
        $flusso.WriteTimeout = 10000
        $flusso.AuthenticateAsClient($NomeHost, $null, [System.Security.Authentication.SslProtocols]::Tls12, $false)
        $x = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($flusso.RemoteCertificate)
        [ordered]@{ host = $NomeHost; scadenza = $x.NotAfter.ToString('yyyy-MM-dd'); emittente = $x.GetNameInfo('SimpleName', $true); errori = $stato.errori }
    } catch { $null }
    finally { $cliente.Close() }
}

function Get-RispostaWeb([string]$Indirizzo, [bool]$SegueRinvii) {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
    $richiesta = [System.Net.HttpWebRequest]::Create($Indirizzo)
    $richiesta.AllowAutoRedirect = $SegueRinvii
    $richiesta.Timeout = 15000
    $richiesta.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) verbale-postazione'
    $risposta = $null
    try { $risposta = $richiesta.GetResponse() }
    catch { $risposta = $_.Exception.InnerException.Response }
    if (-not $risposta) { return $null }
    $r = @{ stato = [int]$risposta.StatusCode; finale = $risposta.ResponseUri; intestazioni = $risposta.Headers }
    $risposta.Close()
    $r
}

function Get-PassaggioHttps([string]$Dominio) {
    # 'si' se la richiesta in chiaro finisce su https, 'no' se resta in chiaro, $null se non si sa
    $url = "http://$Dominio/"
    for ($i = 0; $i -lt 6; $i++) {
        $r = Get-RispostaWeb $url $false
        if (-not $r) { return $null }
        if (@(301, 302, 303, 307, 308) -contains $r.stato) {
            $dove = $r.intestazioni['Location']
            if (-not $dove) { return $null }
            $url = (New-Object Uri((New-Object Uri($url)), $dove)).AbsoluteUri
            if ($url.StartsWith('https://')) { return 'si' }
            continue
        }
        if ($r.stato -eq 200) { return 'no' }
        return $null
    }
    $null
}

function Get-Edge {
    @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}

function Get-Visita([string]$Indirizzo) {
    # Visita con Edge senza interfaccia e profilo nuovo, senza toccare nulla nella pagina.
    $edge = Get-Edge
    if (-not $edge) { return $null }
    $profilo = Join-Path ([System.IO.Path]::GetTempPath()) ('verbale-edge-' + [guid]::NewGuid().ToString('N'))
    $processo = $null
    $canale = $null
    try {
        $argomenti = '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check', '--disable-extensions', '--disable-sync',
                     '--remote-debugging-port=0', "--user-data-dir=`"$profilo`"", 'about:blank'
        $processo = Start-Process -FilePath $edge -ArgumentList $argomenti -PassThru
        $filePorta = Join-Path $profilo 'DevToolsActivePort'
        $limite = (Get-Date).AddSeconds(20)
        $porta = $null
        while (-not $porta -and (Get-Date) -lt $limite) {
            Start-Sleep -Milliseconds 300
            try { $porta = [int](Get-Content -LiteralPath $filePorta -TotalCount 1 -ErrorAction Stop) } catch { }
        }
        if (-not $porta) { return $null }
        $pagina = $null
        while (-not $pagina -and (Get-Date) -lt $limite) {
            $elenco = (Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$porta/json/list" -TimeoutSec 5).Content | ConvertFrom-Json
            $pagina = $elenco | Where-Object { $_.type -eq 'page' } | Select-Object -First 1
            if (-not $pagina) { Start-Sleep -Milliseconds 300 }
        }
        if (-not $pagina) { return $null }

        $nessuno = [System.Threading.CancellationToken]::None
        $canale = New-Object System.Net.WebSockets.ClientWebSocket
        if (-not $canale.ConnectAsync([Uri]$pagina.webSocketDebuggerUrl, $nessuno).Wait(10000)) { return $null }
        $buffer = New-Object byte[] 65536
        $messaggio = New-Object System.IO.MemoryStream
        $attesa = $null

        $invia = {
            param($id, $metodo, $parametri)
            $byte = [System.Text.Encoding]::UTF8.GetBytes((@{ id = $id; method = $metodo; params = $parametri } | ConvertTo-Json -Compress))
            [void]$canale.SendAsync((New-Object 'System.ArraySegment[byte]' -ArgumentList (, $byte)), [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $nessuno).Wait(10000)
        }
        & $invia 1 'Network.enable' @{}
        & $invia 2 'Page.enable' @{}
        & $invia 3 'Page.navigate' @{ url = $Indirizzo }

        $indirizzi = New-Object System.Collections.Generic.List[string]
        $fine = (Get-Date).AddSeconds(35)
        $caricata = $false
        $cookieChiesti = $false
        $cookie = $null
        $finale = $Indirizzo
        while ((Get-Date) -lt $fine) {
            if (-not $attesa) { $attesa = $canale.ReceiveAsync((New-Object 'System.ArraySegment[byte]' -ArgumentList (, $buffer)), $nessuno) }
            if ($attesa.Wait(200)) {
                $pezzo = $attesa.Result
                $attesa = $null
                $messaggio.Write($buffer, 0, $pezzo.Count)
                if (-not $pezzo.EndOfMessage) { continue }
                $testo = [System.Text.Encoding]::UTF8.GetString($messaggio.ToArray())
                $messaggio.SetLength(0)
                $m = $null
                try { $m = $testo | ConvertFrom-Json } catch { continue }
                if ($m.id -eq 3 -and $m.result.errorText) { return $null }
                if ($m.method -eq 'Network.requestWillBeSent') {
                    $indirizzi.Add($m.params.request.url)
                    if ($m.params.type -eq 'Document' -and $m.params.requestId -eq $m.params.loaderId) { $finale = $m.params.request.url }
                }
                if ($m.method -eq 'Page.loadEventFired' -and -not $caricata) { $caricata = $true; $fine = (Get-Date).AddSeconds(7) }
                if ($m.id -eq 4) { $cookie = @($m.result.cookies); break }
            }
            if (-not $cookieChiesti -and (Get-Date) -ge $fine.AddSeconds(-1)) {
                $cookieChiesti = $true
                & $invia 4 'Network.getAllCookies' @{}
                $fine = (Get-Date).AddSeconds(10)
            }
        }
        if ($null -eq $cookie -or $indirizzi.Count -eq 0) { return $null }
        try { & $invia 5 'Browser.close' @{} } catch { }
        [ordered]@{ finale = $finale; caricamentoCompleto = $caricata; indirizzi = @($indirizzi); cookie = $cookie }
    } catch { $null }
    finally {
        if ($canale) { $canale.Dispose() }
        if ($processo) { [void]$processo.WaitForExit(5000) }
        # chiude solo gli Edge avviati con il profilo temporaneo di questa visita
        $segno = Split-Path $profilo -Leaf
        Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -like "*$segno*" } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        for ($i = 0; $i -lt 10 -and (Test-Path -LiteralPath $profilo); $i++) {
            try { Remove-Item -LiteralPath $profilo -Recurse -Force -ErrorAction Stop } catch { Start-Sleep -Milliseconds 500 }
        }
    }
}

function ConvertTo-RiassuntoVisita($Visita, [string]$Dominio) {
    # tiene nomi e scadenze dei cookie, mai i valori
    $finale = ([Uri]$Visita.finale).Host
    $propri = @((Get-DominioBase $Dominio), (Get-DominioBase $finale)) | Sort-Object -Unique
    $contattati = @($Visita.indirizzi | Where-Object { $_ -match '^(https?|wss?)://' } | ForEach-Object { try { ([Uri]$_).Host } catch { } } | Where-Object { $_ } | Sort-Object -Unique)
    $adesso = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $cookie = @($Visita.cookie | Where-Object {
            $c = $_.domain.TrimStart('.')
            @($contattati | Where-Object { $_ -eq $c -or $_.EndsWith(".$c") }).Count
        } | ForEach-Object {
            [ordered]@{
                nome = "$($_.name)"
                dominio = "$($_.domain)".TrimStart('.')
                scadenza = $(if ($_.expires -le 0) { 'fine sessione' } else { "$([math]::Max(0, [math]::Round(($_.expires - $adesso) / 86400))) giorni" })
                terzi = ($propri -notcontains (Get-DominioBase "$($_.domain)".TrimStart('.')))
            }
        })
    [ordered]@{
        finale = $finale
        richieste = @($Visita.indirizzi).Count
        caricamentoCompleto = $Visita.caricamentoCompleto
        cookie = $cookie
        terzi = @($contattati | Where-Object { $propri -notcontains (Get-DominioBase $_) })
    }
}

function Get-DatiDominio([string]$Dominio, [bool]$ConVisita) {
    Avanza "Posta del dominio $Dominio..."
    $soa = Get-RecordDns $Dominio 'SOA'
    $risolto = if ($soa.inesistente) { $false } elseif ($null -eq $soa.valori) { $null } else { $true }
    $x = [ordered]@{ nome = $Dominio; risolto = $risolto; spf = $null; dmarc = $null; mx = $null; certificato = $null; passaggioHttps = $null; sito = $null; visita = $null }
    if ($risolto -ne $true) { return $x }

    $txt = Get-RecordDns $Dominio 'TXT'
    if ($null -ne $txt.valori) { $x.spf = @($txt.valori | Where-Object { $_ -match '^v=spf1(\s|$)' }) }
    $dm = Get-RecordDns "_dmarc.$Dominio" 'TXT'
    if ($null -ne $dm.valori) { $x.dmarc = @($dm.valori | Where-Object { $_ -match '^v=DMARC1' }) }
    $x.mx = (Get-RecordDns $Dominio 'MX').valori

    Avanza 'Sito web...'
    $x.passaggioHttps = Get-PassaggioHttps $Dominio
    $r = Get-RispostaWeb "https://$Dominio/" $true
    $nomeSito = $Dominio
    if ($r) {
        $nomeSito = $r.finale.Host
        $h = $r.intestazioni
        $csp = "$($h['Content-Security-Policy'])"
        $x.sito = [ordered]@{
            indirizzo = $r.finale.AbsoluteUri
            stato = $r.stato
            presenti = [ordered]@{
                'Strict-Transport-Security' = [bool]$h['Strict-Transport-Security']
                'Content-Security-Policy' = [bool]$csp
                'X-Content-Type-Options' = [bool]$h['X-Content-Type-Options']
                'X-Frame-Options o frame-ancestors' = ([bool]$h['X-Frame-Options'] -or $csp -match 'frame-ancestors')
                'Referrer-Policy' = [bool]$h['Referrer-Policy']
            }
        }
    }
    $x.certificato = Get-Certificato $nomeSito
    if ($ConVisita -and $r) {
        Avanza 'Visita del sito senza toccare il banner (circa mezzo minuto)...'
        $v = Get-Visita $r.finale.AbsoluteUri
        if ($v) { $x.visita = ConvertTo-RiassuntoVisita $v $Dominio }
    }
    $x
}

# ---------------------------------------------------------------- valutazione

function Get-EsitiDominio($x, [string]$Data) {
    $R = 'Regolare'; $C = 'Da correggere'; $V = 'Da verificare'; $I = 'Informazione'
    if ($x.risolto -ne $true) {
        $perche = if ($x.risolto -eq $false) { 'Il nome non risulta nel DNS.' } else { 'Il DNS non ha risposto.' }
        Riga 'Dominio' "$perche Controllare il nome e la connessione." $V
        return
    }

    if ($null -eq $x.spf) { Riga 'SPF' 'Interrogazione non riuscita.' $V }
    elseif (@($x.spf).Count -eq 0) { Riga 'SPF' 'Nessun record SPF.' $C }
    elseif (@($x.spf).Count -gt 1) { Riga 'SPF' "Record SPF presenti: $(@($x.spf).Count). Ne è ammesso uno solo." $C }
    else {
        $s = @($x.spf)[0]
        if ($s -match '(^|\s)(\+?)all(\s|$)') { Riga 'SPF' "$s. Il record autorizza qualunque mittente." $C }
        elseif ($s -match '(^|\s)-all(\s|$)') { Riga 'SPF' "$s`nChiusura -all: i mittenti non elencati vengono rifiutati." $R }
        elseif ($s -match '(^|\s)~all(\s|$)') { Riga 'SPF' "$s`nChiusura ~all: i mittenti non elencati vengono accettati ma segnalati come sospetti." $R }
        else { Riga 'SPF' "$s. Il record non chiude con -all o ~all: controllare." $V }
    }

    if ($null -eq $x.dmarc) { Riga 'DMARC' 'Interrogazione non riuscita.' $V }
    elseif (@($x.dmarc).Count -eq 0) {
        if ((Get-DominioBase $x.nome) -ne $x.nome) { Riga 'DMARC' 'Nessun record sul sottodominio: può valere quello del dominio principale.' $V }
        else { Riga 'DMARC' 'Nessun record DMARC.' $C }
    }
    elseif (@($x.dmarc).Count -gt 1) { Riga 'DMARC' "Record DMARC presenti: $(@($x.dmarc).Count). Ne è ammesso uno solo." $C }
    else {
        $m = @($x.dmarc)[0]
        if ($m -match ';\s*p\s*=\s*(quarantine|reject)') {
            if ($m -match 'pct\s*=\s*(\d+)' -and [int]$Matches[1] -lt 100) { Riga 'DMARC' "$m. Il criterio vale solo per una parte dei messaggi." $V }
            else {
                $criterio = if ($m -match ';\s*p\s*=\s*(\w+)') { $Matches[1] } else { '?' }
                $quota = if ($m -match 'pct\s*=\s*(\d+)') { $Matches[1] } else { '100' }
                $rapporti = if ($m -match 'rua\s*=') { 'indirizzo per i rapporti indicato' } else { 'nessun indirizzo per i rapporti' }
                Riga 'DMARC' "$m`nCriterio $criterio applicato al $quota% dei messaggi; $rapporti." $R
            }
        }
        elseif ($m -match ';\s*p\s*=\s*none') { Riga 'DMARC' "$m. Il criterio è di sola osservazione." $V }
        else { Riga 'DMARC' "$m. Criterio non riconosciuto." $V }
    }

    Riga 'Firma DKIM' 'Non controllata: serve conoscere il selettore usato dal servizio di posta.' $I

    if ($null -eq $x.mx) { Riga 'Posta in arrivo (MX)' 'Interrogazione non riuscita.' $V }
    elseif (@($x.mx).Count -eq 0) { Riga 'Posta in arrivo (MX)' 'Nessun record MX.' $I }
    else { Riga 'Posta in arrivo (MX)' (@($x.mx) -join ', ') $I }

    if (-not $x.certificato) { Riga 'Certificato del sito' 'Connessione cifrata non riuscita: certificato non letto.' $V }
    else {
        $cert = $x.certificato   # non $c: PowerShell non distingue le maiuscole e $C è un esito
        $giorni = ([datetime]::ParseExact($cert.scadenza, 'yyyy-MM-dd', $null) - [datetime]::ParseExact($Data.Substring(0, 10), 'yyyy-MM-dd', $null)).Days
        $testo = "$($cert.host): emesso da $($cert.emittente), scade il $(Giorno $cert.scadenza)."
        if ($cert.emittente -match $FiltriTls) { Riga 'Certificato del sito' "$testo`nL'emittente è il filtro HTTPS di un antivirus o di un proxy di questo PC: emittente e scadenza possono non essere quelli del sito. Ripetere l'esame da un PC senza filtro HTTPS." $V }
        elseif ($cert.errori -ne 'None') { Riga 'Certificato del sito' "$testo Il certificato presenta errori: $($cert.errori)." $C }
        elseif ($giorni -lt 0) { Riga 'Certificato del sito' "$testo È scaduto." $C }
        elseif ($giorni -lt $GiorniCertificato) { Riga 'Certificato del sito' "$testo Mancano meno di $GiorniCertificato giorni: controllare il rinnovo." $V }
        else { Riga 'Certificato del sito' "$testo`nMancano $giorni giorni alla scadenza." $R }
    }

    if ($x.passaggioHttps -eq 'si') { Riga 'Passaggio a HTTPS' "La richiesta a http://$($x.nome)/ viene rinviata a HTTPS." $R }
    elseif ($x.passaggioHttps -eq 'no') { Riga 'Passaggio a HTTPS' 'Il sito risponde in chiaro senza rinviare a HTTPS.' $C }
    else { Riga 'Passaggio a HTTPS' 'Non è stato possibile stabilirlo.' $V }

    if (-not $x.sito) { Riga 'Intestazioni di sicurezza' 'Il sito non ha risposto in HTTPS.' $V }
    else {
        $mancano = @($x.sito.presenti.PSObject.Properties | Where-Object { -not $_.Value } | ForEach-Object { $_.Name })
        $elenco = (@($x.sito.presenti.PSObject.Properties | ForEach-Object { "$($_.Name): $(if ($_.Value) { 'presente' } else { 'assente' })" })) -join "`n"
        $pagina = "Pagina letta: $($x.sito.indirizzo), codice $($x.sito.stato)."
        if ($x.sito.stato -ge 400) { Riga 'Intestazioni di sicurezza' "$pagina`nLette su una pagina di errore.`n$elenco" $V }
        elseif ($mancano.Count) { Riga 'Intestazioni di sicurezza' "$pagina`n$elenco" $V }
        else { Riga 'Intestazioni di sicurezza' "$pagina`n$elenco" $R }
    }

    if (-not $x.visita) {
        Riga 'Cookie al primo caricamento' 'Visita non eseguita o non riuscita.' $V
        Riga 'Domini di terzi contattati' 'Visita non eseguita o non riuscita.' $V
        return
    }
    $parziale = if (-not $x.visita.caricamentoCompleto) { ' La pagina non ha finito di caricarsi: elenco forse incompleto.' } else { '' }
    $n = @($x.visita.cookie).Count
    $visitata = if ($x.visita.richieste) { "`nPagina visitata: $($x.visita.finale), richieste fatte dalla pagina: $($x.visita.richieste)." } else { '' }
    if ($n -eq 0) { Riga 'Cookie al primo caricamento' "Nessun cookie impostato prima di una scelta del visitatore.$visitata$parziale" $(if ($parziale) { $V } else { $I }) }
    else {
        $t = @($x.visita.cookie | Where-Object { $_.terzi }).Count
        $nomi = (@($x.visita.cookie | ForEach-Object { "$($_.nome) ($($_.dominio), $($_.scadenza)$(if ($_.terzi) { ', di terzi' }))" })) -join '; '
        Riga 'Cookie al primo caricamento' "Cookie impostati prima di una scelta del visitatore: $n, di terzi: $t.`n$nomi.`nControllare che siano tutti tecnici.$visitata$parziale" $V
    }
    $z = @($x.visita.terzi).Count
    if ($z -eq 0) { Riga 'Domini di terzi contattati' "Nessuno.$parziale" $(if ($parziale) { $V } else { $I }) }
    else { Riga 'Domini di terzi contattati' "Domini contattati prima di una scelta del visitatore: $z.`n$(@($x.visita.terzi) -join '; ')$parziale" $V }
}

# ---------------------------------------------------------------- documento

function Get-ElenchiDominio($x) {
    $c = New-Object System.Text.StringBuilder
    if ($x.visita) {
        if (@($x.visita.cookie).Count) {
            [void]$c.Append((Par 'Cookie impostati al primo caricamento' 'Titolo1'))
            $r = @(foreach ($k in $x.visita.cookie) { , @($k.nome, $k.dominio, $k.scadenza, $(if ($k.terzi) { 'sì' } else { 'no' })) })
            [void]$c.Append((Tabella @(3600, 3338, 1800, 900) @('Nome', 'Dominio', 'Durata residua', 'Di terzi') $r))
        }
        if (@($x.visita.terzi).Count) {
            [void]$c.Append((Par 'Domini di terzi contattati' 'Titolo1'))
            $r = @(foreach ($t in $x.visita.terzi) { , @($t) })
            [void]$c.Append((Tabella @(9638) @('Nome') $r))
        }
    }
    $c.ToString()
}
