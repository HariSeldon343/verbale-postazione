#requires -Version 5.1
<#
Verbale della postazione: finestra grafica.
Usa le funzioni di verbale-postazione.ps1 ed esame-dominio.ps1; il controllo gira in sottofondo
perché la finestra resti viva. Sola lettura, come lo script.

Uso:
  verbale-finestra.ps1                                    apre la finestra
  verbale-finestra.ps1 -Anteprima f.png -DaDati v.json    disegna la finestra con un verbale salvato (per le prove)
  verbale-finestra.ps1 -Prova esito.json [-Dominio x.it]  avvia da sola il controllo, salva l'esito e si chiude (per le prove)
#>
param(
    [string]$Anteprima,
    [string]$DaDati,
    [string]$Prova,
    [string]$Dominio,
    [string]$Uscita
)

$ErrorActionPreference = 'Stop'
# lo script principale, caricato con il punto, ridefinisce i suoi parametri: i nostri si salvano prima
$opzioni = @{ Anteprima = $Anteprima; DaDati = $DaDati; Prova = $Prova; Dominio = $Dominio; Uscita = $Uscita }
$cartella = $PSScriptRoot
$percorsoFinestra = $PSCommandPath
. (Join-Path $cartella 'verbale-postazione.ps1')
if (-not $opzioni.Uscita) { $opzioni.Uscita = Join-Path $cartella 'Verbali' }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# ---------------------------------------------------------------- colori e caratteri di Fortibyte

$colori = @{
    fondo = '#f4f5f2'; scheda = '#ffffff'; inchiostro = '#101921'; testo = '#3a4651'; tenue = '#5e6975'
    bordo = '#d9ddd5'; bronzo = '#8f6020'; petrolio = '#0c7064'; inversoTenue = '#9aa4ad'; inversoAccento = '#5cc8b8'
}
$esitiStile = @{
    'Regolare'      = @{ colore = '#0c7064'; fondo = '#e3f0ed' }
    'Da correggere' = @{ colore = '#a23b2a'; fondo = '#f6e5e1' }
    'Da verificare' = @{ colore = '#8f6020'; fondo = '#f4ebdf' }
    'Informazione'  = @{ colore = '#5e6975'; fondo = '#e9ece6' }
}
$caratteri = @{ titolo = 'Fraunces, Georgia'; testo = 'Inter, Segoe UI'; etichetta = 'JetBrains Mono, Cascadia Mono, Consolas' }

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Verbale della postazione" Width="1120" Height="800" MinWidth="900" MinHeight="620"
        Background="$($colori.fondo)" FontFamily="$($caratteri.testo)" FontSize="14"
        WindowStartupLocation="CenterScreen" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="Pillola" TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Background" Value="$($colori.bronzo)"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Height" Value="44"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Fondo" Background="{TemplateBinding Background}" CornerRadius="22" Padding="22,0">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Fondo" Property="Opacity" Value="0.88"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Fondo" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Secondario" TargetType="Button" BasedOn="{StaticResource Pillola}">
      <Setter Property="Foreground" Value="$($colori.inchiostro)"/>
      <Setter Property="Background" Value="#e9ece6"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Height" Value="36"/>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="$($colori.inchiostro)"/>
      <Setter Property="Margin" Value="0,0,0,10"/>
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
    </Grid.RowDefinitions>

    <Border Grid.Row="0" Background="$($colori.inchiostro)" Padding="32,22,32,24">
      <StackPanel>
        <TextBlock Text="FORTIBYTE  ·  VERBALE DELLA POSTAZIONE" FontFamily="$($caratteri.etichetta)" FontSize="11" Foreground="$($colori.inversoAccento)"/>
        <TextBlock Text="Controllo di sicurezza del computer" FontFamily="$($caratteri.titolo)" FontSize="30" Foreground="$($colori.fondo)" Margin="0,6,0,4"/>
        <TextBlock x:Name="Sottotitolo" Text="In sola lettura: non modifica nulla e scrive un verbale in Word." Foreground="$($colori.inversoTenue)"/>
      </StackPanel>
    </Border>

    <Grid Grid.Row="1" Margin="24">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="330"/>
        <ColumnDefinition Width="24"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <Border Grid.Column="0" Background="$($colori.scheda)" CornerRadius="18" BorderBrush="$($colori.bordo)" BorderThickness="1" Padding="24" VerticalAlignment="Top">
        <StackPanel>
          <TextBlock Text="QUESTO COMPUTER" FontFamily="$($caratteri.etichetta)" FontSize="11" Foreground="$($colori.tenue)"/>
          <TextBlock x:Name="PcNome" FontSize="20" FontWeight="SemiBold" Foreground="$($colori.inchiostro)" Margin="0,6,0,0"/>
          <TextBlock x:Name="PcModello" Foreground="$($colori.tenue)" TextWrapping="Wrap" Margin="0,2,0,14"/>
          <Border x:Name="AdminRiquadro" CornerRadius="12" Padding="12,10" Margin="0,0,0,18">
            <StackPanel>
              <TextBlock x:Name="AdminTesto" TextWrapping="Wrap" FontSize="13"/>
              <Button x:Name="BtnAdmin" Content="Riapri come amministratore" Style="{StaticResource Secondario}" Margin="0,10,0,0" HorizontalAlignment="Left"/>
            </StackPanel>
          </Border>

          <TextBlock Text="CHE COSA CONTROLLARE" FontFamily="$($caratteri.etichetta)" FontSize="11" Foreground="$($colori.tenue)" Margin="0,0,0,10"/>
          <CheckBox x:Name="ChkPc" Content="Le impostazioni di questo PC" IsChecked="True"/>
          <CheckBox x:Name="ChkAgg" Content="Cerca gli aggiornamenti mancanti" IsChecked="True" Margin="22,0,0,10"/>
          <CheckBox x:Name="ChkDom" Content="Sito e posta di un dominio"/>
          <TextBox x:Name="TxtDom" Margin="22,0,0,4" Padding="8,6" FontSize="14" BorderBrush="$($colori.bordo)" IsEnabled="False"/>
          <TextBlock Text="per esempio azienda.it" Foreground="$($colori.tenue)" FontSize="12" Margin="24,0,0,8"/>
          <CheckBox x:Name="ChkCookie" Content="Visita il sito per i cookie" IsChecked="True" Margin="22,0,0,18" IsEnabled="False"/>

          <Button x:Name="BtnAvvia" Content="Avvia il controllo" Style="{StaticResource Pillola}"/>
          <TextBlock Text="Il controllo legge le impostazioni e non cambia nulla. La ricerca degli aggiornamenti può richiedere qualche minuto." Foreground="$($colori.tenue)" FontSize="12" TextWrapping="Wrap" Margin="2,12,0,0"/>
        </StackPanel>
      </Border>

      <Grid Grid.Column="2">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <Border Grid.Row="0" Background="$($colori.scheda)" CornerRadius="18" BorderBrush="$($colori.bordo)" BorderThickness="1" Padding="24,20" Margin="0,0,0,16">
          <StackPanel>
            <TextBlock x:Name="StatoTitolo" Text="Pronto" FontFamily="$($caratteri.titolo)" FontSize="24" Foreground="$($colori.inchiostro)"/>
            <TextBlock x:Name="StatoFase" Text="Scegli che cosa controllare e premi Avvia il controllo." Foreground="$($colori.tenue)" TextWrapping="Wrap" Margin="0,4,0,0"/>
            <ProgressBar x:Name="Barra" Height="4" Margin="0,14,0,0" IsIndeterminate="True" Visibility="Collapsed" Foreground="$($colori.petrolio)" Background="#e9ece6" BorderThickness="0"/>
            <WrapPanel x:Name="Riepilogo" Margin="0,14,0,0" Visibility="Collapsed"/>
          </StackPanel>
        </Border>

        <ScrollViewer Grid.Row="1" x:Name="Scorrimento" VerticalScrollBarVisibility="Auto">
          <StackPanel x:Name="Risultati"/>
        </ScrollViewer>

        <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,16,0,0" HorizontalAlignment="Right">
          <Button x:Name="BtnCartella" Content="Apri la cartella dei verbali" Style="{StaticResource Secondario}" Margin="0,0,12,0"/>
          <Button x:Name="BtnWord" Content="Apri il verbale Word" Style="{StaticResource Pillola}" IsEnabled="False"/>
        </StackPanel>
      </Grid>
    </Grid>
  </Grid>
</Window>
"@

# ---------------------------------------------------------------- costruzione

function Pennello([string]$Esadecimale) { New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($Esadecimale)) }

$finestra = [System.Windows.Markup.XamlReader]::Parse($xaml)
$el = @{}
foreach ($nome in 'Sottotitolo', 'PcNome', 'PcModello', 'AdminRiquadro', 'AdminTesto', 'BtnAdmin', 'ChkPc', 'ChkAgg', 'ChkDom', 'TxtDom', 'ChkCookie', 'BtnAvvia',
    'StatoTitolo', 'StatoFase', 'Barra', 'Riepilogo', 'Scorrimento', 'Risultati', 'BtnCartella', 'BtnWord') {
    $el[$nome] = $finestra.FindName($nome)
}
$stato = @{ docx = $null; lavoro = $null; timer = $null; sync = $null }

function New-Testo([string]$Testo, $Dimensione = 14, $Colore = $colori.testo, $Peso = 'Normal', $Carattere = $caratteri.testo) {
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Testo; $t.FontSize = $Dimensione; $t.Foreground = (Pennello $Colore); $t.FontWeight = $Peso
    $t.FontFamily = New-Object System.Windows.Media.FontFamily $Carattere
    $t.TextWrapping = 'Wrap'
    $t
}

function New-Etichetta([string]$Esito, [string]$Testo) {
    $s = $esitiStile[$Esito]; if (-not $s) { $s = $esitiStile['Informazione'] }
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = 12; $b.Padding = '10,3,10,4'; $b.Background = (Pennello $s.fondo); $b.VerticalAlignment = 'Top'
    $b.Child = (New-Testo $Testo 12 $s.colore 'SemiBold')
    $b
}

function New-Scheda($e) {
    $s = $esitiStile[$e.esito]; if (-not $s) { $s = $esitiStile['Informazione'] }
    $bordo = New-Object System.Windows.Controls.Border
    $bordo.Background = (Pennello $colori.scheda); $bordo.CornerRadius = 18; $bordo.BorderBrush = (Pennello $colori.bordo)
    $bordo.BorderThickness = 1; $bordo.Margin = '0,0,0,10'; $bordo.Padding = '0,0,18,0'
    $griglia = New-Object System.Windows.Controls.Grid
    foreach ($w in 6, 18, '*', 'Auto') {
        $c = New-Object System.Windows.Controls.ColumnDefinition
        $c.Width = if ($w -is [int]) { New-Object System.Windows.GridLength $w } elseif ($w -eq '*') { New-Object System.Windows.GridLength 1, 'Star' } else { [System.Windows.GridLength]::Auto }
        $griglia.ColumnDefinitions.Add($c)
    }
    $striscia = New-Object System.Windows.Controls.Border
    $striscia.Background = (Pennello $s.colore); $striscia.CornerRadius = '18,0,0,18'
    [System.Windows.Controls.Grid]::SetColumn($striscia, 0)
    $corpo = New-Object System.Windows.Controls.StackPanel
    $corpo.Margin = '0,14,12,14'
    [void]$corpo.Children.Add((New-Testo $e.controllo 16 $colori.inchiostro 'SemiBold'))
    $dettaglio = New-Testo ("$($e.rilevato)" -replace "`r", '') 13 $colori.testo
    $dettaglio.Margin = '0,6,0,0'; $dettaglio.LineHeight = 20
    [void]$corpo.Children.Add($dettaglio)
    [System.Windows.Controls.Grid]::SetColumn($corpo, 2)
    $etichetta = New-Etichetta $e.esito $e.esito
    $etichetta.Margin = '0,14,0,0'
    [System.Windows.Controls.Grid]::SetColumn($etichetta, 3)
    foreach ($x in $striscia, $corpo, $etichetta) { [void]$griglia.Children.Add($x) }
    $bordo.Child = $griglia
    $bordo
}

function New-Sezione([string]$Testo) {
    $t = New-Testo $Testo 11 $colori.tenue 'Normal' $caratteri.etichetta
    $t.Margin = '4,6,0,10'
    $t
}

function Show-Esiti($esiti, $nomeDominio) {
    $el.Risultati.Children.Clear()
    $parti = @(@{ chiave = 'pc'; titolo = 'QUESTO PC' }, @{ chiave = 'dominio'; titolo = "SITO E POSTA  ·  $nomeDominio".ToUpper() })
    foreach ($p in $parti) {
        $gruppo = @($esiti | Where-Object { $_.parte -eq $p.chiave })
        if (-not $gruppo.Count) { continue }
        [void]$el.Risultati.Children.Add((New-Sezione $p.titolo))
        foreach ($e in $gruppo) { [void]$el.Risultati.Children.Add((New-Scheda $e)) }
    }
    $el.Riepilogo.Children.Clear()
    foreach ($nome in 'Regolare', 'Da correggere', 'Da verificare', 'Informazione') {
        $n = @($esiti | Where-Object { $_.esito -eq $nome }).Count
        $chip = New-Etichetta $nome "$nome  $n"
        $chip.Margin = '0,0,8,6'
        [void]$el.Riepilogo.Children.Add($chip)
    }
    $el.Riepilogo.Visibility = 'Visible'
    $el.Scorrimento.ScrollToTop()
}

function Set-Pronto([bool]$Pronto) {
    foreach ($n in 'BtnAvvia', 'ChkPc', 'ChkDom') { $el[$n].IsEnabled = $Pronto }
    $el.ChkAgg.IsEnabled = $Pronto -and [bool]$el.ChkPc.IsChecked
    $el.TxtDom.IsEnabled = $Pronto -and [bool]$el.ChkDom.IsChecked
    $el.ChkCookie.IsEnabled = $Pronto -and [bool]$el.ChkDom.IsChecked
    $el.Barra.Visibility = if ($Pronto) { 'Collapsed' } else { 'Visible' }
}

# ---------------------------------------------------------------- stato iniziale

$elevato = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$cs = Leggi { Get-CimInstance Win32_ComputerSystem }
$el.PcNome.Text = $env:COMPUTERNAME
$el.PcModello.Text = "$($cs.Manufacturer) $($cs.Model)".Trim()
function Set-Diritti([bool]$Amministratore) {
if ($Amministratore) {
    $el.AdminRiquadro.Background = (Pennello $esitiStile['Regolare'].fondo)
    $el.AdminTesto.Text = 'Aperto come amministratore: si leggono anche BitLocker e TPM.'
    $el.AdminTesto.Foreground = (Pennello $esitiStile['Regolare'].colore)
    $el.BtnAdmin.Visibility = 'Collapsed'
} else {
    $el.AdminRiquadro.Background = (Pennello $esitiStile['Da verificare'].fondo)
    $el.AdminTesto.Text = 'Senza diritti di amministratore: BitLocker e TPM non si leggono.'
    $el.AdminTesto.Foreground = (Pennello $esitiStile['Da verificare'].colore)
    $el.BtnAdmin.Visibility = 'Visible'
}
}
Set-Diritti $elevato

$el.ChkPc.Add_Click({ $el.ChkAgg.IsEnabled = [bool]$el.ChkPc.IsChecked })
$el.ChkDom.Add_Click({
        $el.TxtDom.IsEnabled = [bool]$el.ChkDom.IsChecked
        $el.ChkCookie.IsEnabled = [bool]$el.ChkDom.IsChecked
        if ($el.ChkDom.IsChecked) { [void]$el.TxtDom.Focus() }
    })

$el.BtnAdmin.Add_Click({
        try {
            Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$percorsoFinestra`""
            $finestra.Close()
        } catch {
            $el.StatoFase.Text = 'Richiesta di amministratore annullata o non riuscita.'
        }
    })

$el.BtnWord.Add_Click({ if ($stato.docx -and (Test-Path -LiteralPath $stato.docx)) { Invoke-Item -LiteralPath $stato.docx } })
$el.BtnCartella.Add_Click({
        New-Item -ItemType Directory -Force -Path $opzioni.Uscita | Out-Null
        Start-Process explorer.exe -ArgumentList "`"$($opzioni.Uscita)`""
    })

# ---------------------------------------------------------------- controllo in sottofondo

$lavoro = {
    param($cartella, $conPc, $conAgg, $nomeDominio, $conCookie, $cartellaVerbali)
    # attenzione: caricare lo script azzera le variabili con il nome dei suoi parametri ($Dominio, $Uscita...)
    $scelte = @{ pc = $conPc; agg = $conAgg; dominio = $nomeDominio; cookie = $conCookie; uscita = $cartellaVerbali }
    try {
        $ErrorActionPreference = 'Stop'
        . (Join-Path $cartella 'verbale-postazione.ps1')
        $SenzaRicercaAggiornamenti = -not $scelte.agg
        $d = if ($scelte.pc) { Get-Dati } else { [ordered]@{ data = (Get-Date -Format 'yyyy-MM-dd HH:mm') } }
        if ($scelte.dominio) { $d.dominio = Get-DatiDominio $scelte.dominio $scelte.cookie }
        $d = $d | ConvertTo-Json -Depth 8 | ConvertFrom-Json
        Avanza 'Scrittura del verbale Word...'
        $r = Save-Verbale $d $scelte.uscita
        $Avanzamento.risultato = (@{ docx = $r.docx; esiti = @($r.esiti) } | ConvertTo-Json -Depth 5)
    } catch {
        $Avanzamento.errore = "$($_.Exception.Message)"
    } finally {
        $Avanzamento.finito = $true
    }
}

function Start-Controllo {
    $conPc = [bool]$el.ChkPc.IsChecked
    $dominio = $null
    if ($el.ChkDom.IsChecked) {
        try { $dominio = ConvertTo-Dominio $el.TxtDom.Text }
        catch { $el.StatoTitolo.Text = 'Dominio non valido'; $el.StatoFase.Text = 'Scrivi solo il nome, per esempio azienda.it.'; return }
    }
    if (-not $conPc -and -not $dominio) { $el.StatoTitolo.Text = 'Niente da controllare'; $el.StatoFase.Text = 'Scegli il PC, un dominio o tutti e due.'; return }

    $sync = [hashtable]::Synchronized(@{ fase = 'Avvio...'; finito = $false; errore = $null; risultato = $null })
    $spazio = [runspacefactory]::CreateRunspace()
    $spazio.ApartmentState = 'STA'
    $spazio.ThreadOptions = 'ReuseThread'
    $spazio.Open()
    $spazio.SessionStateProxy.SetVariable('Avanzamento', $sync)
    $ps = [powershell]::Create()
    $ps.Runspace = $spazio
    [void]$ps.AddScript($lavoro).AddArgument($cartella).AddArgument($conPc).AddArgument([bool]$el.ChkAgg.IsChecked).AddArgument($dominio).AddArgument([bool]$el.ChkCookie.IsChecked).AddArgument($opzioni.Uscita)
    $stato.lavoro = @{ ps = $ps; spazio = $spazio; handle = $ps.BeginInvoke(); dominio = $dominio; inizio = Get-Date }
    $stato.sync = $sync

    $el.Risultati.Children.Clear()
    $el.Riepilogo.Visibility = 'Collapsed'
    $el.BtnWord.IsEnabled = $false
    $el.StatoTitolo.Text = 'Controllo in corso'
    Set-Pronto $false

    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(300)
    $timer.Add_Tick({
            $s = $stato.sync
            $secondi = [int]((Get-Date) - $stato.lavoro.inizio).TotalSeconds
            $el.StatoFase.Text = "$($s.fase)  ($secondi s)"
            if (-not $s.finito) { return }
            $stato.timer.Stop()
            try { $stato.lavoro.ps.EndInvoke($stato.lavoro.handle) | Out-Null } catch { }
            $stato.lavoro.ps.Dispose(); $stato.lavoro.spazio.Dispose()
            Set-Pronto $true
            if ($s.errore) {
                $el.StatoTitolo.Text = 'Il controllo non è riuscito'
                $el.StatoFase.Text = $s.errore
            } else {
                $r = $s.risultato | ConvertFrom-Json
                $stato.docx = $r.docx
                $el.StatoTitolo.Text = 'Controllo completato'
                $el.StatoFase.Text = "Verbale salvato: $(Split-Path $r.docx -Leaf)"
                Show-Esiti @($r.esiti) $stato.lavoro.dominio
                $el.BtnWord.IsEnabled = $true
            }
            if ($opzioni.Prova) { Complete-Prova }
        })
    $stato.timer = $timer
    $timer.Start()
}

$el.BtnAvvia.Add_Click({ Start-Controllo })
$el.TxtDom.Add_KeyDown({ param($s, $a) if ($a.Key -eq 'Return') { Start-Controllo } })

# ---------------------------------------------------------------- prove

function Save-Immagine([string]$Percorso) {
    # disegna la finestra senza fotografare lo schermo
    $radice = $finestra.Content
    $l = [int]$finestra.Width; $a = [int]$finestra.Height
    $radice.Measure((New-Object System.Windows.Size $l, $a))
    $radice.Arrange((New-Object System.Windows.Rect 0, 0, $l, $a))
    $radice.UpdateLayout()
    $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $l, $a, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $sfondo = New-Object System.Windows.Media.DrawingVisual
    $dc = $sfondo.RenderOpen(); $dc.DrawRectangle((Pennello $colori.fondo), $null, (New-Object System.Windows.Rect 0, 0, $l, $a)); $dc.Close()
    $bmp.Render($sfondo); $bmp.Render($radice)
    $codifica = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $codifica.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $f = [System.IO.File]::Create($Percorso); try { $codifica.Save($f) } finally { $f.Dispose() }
}

function Complete-Prova {
    $esito = @{ titolo = $el.StatoTitolo.Text; fase = $el.StatoFase.Text; docx = $stato.docx; schede = $el.Risultati.Children.Count; parolaWord = [bool]$el.BtnWord.IsEnabled }
    $esito | ConvertTo-Json | Set-Content -LiteralPath $opzioni.Prova -Encoding UTF8
    $finestra.Close()
}

if ($opzioni.Anteprima) {
    $v = Get-Content -LiteralPath $opzioni.DaDati -Raw -Encoding UTF8 | ConvertFrom-Json
    $el.StatoTitolo.Text = 'Controllo completato'
    $el.StatoFase.Text = 'Verbale salvato: anteprima'
    $el.BtnWord.IsEnabled = $true
    $nomeDom = if ($v.dati.dominio) { $v.dati.dominio.nome } else { '' }
    # l'anteprima mostra le scelte e i diritti del verbale, non quelli del PC che la disegna
    if ($v.dati.pc) { $el.PcNome.Text = $v.dati.pc.nome; $el.PcModello.Text = "$($v.dati.pc.produttore) $($v.dati.pc.modello)".Trim() }
    Set-Diritti ([bool]$v.dati.eseguitoComeAmministratore)
    $el.ChkPc.IsChecked = [bool]$v.dati.pc
    if ($v.dati.dominio) { $el.ChkDom.IsChecked = $true; $el.TxtDom.Text = $v.dati.dominio.nome; $el.TxtDom.IsEnabled = $true; $el.ChkCookie.IsEnabled = $true }
    Show-Esiti @($v.esiti) $nomeDom
    Save-Immagine $opzioni.Anteprima
    return
}

if ($opzioni.Prova) {
    $finestra.WindowState = 'Minimized'
    $finestra.ShowInTaskbar = $false
    $el.ChkAgg.IsChecked = $false
    if ($opzioni.Dominio) { $el.ChkDom.IsChecked = $true; $el.TxtDom.Text = $opzioni.Dominio; $el.ChkCookie.IsChecked = $true }
    $finestra.Add_Loaded({ Start-Controllo })
}

try { [void]$finestra.ShowDialog() }
catch { [System.Windows.MessageBox]::Show("La finestra si è chiusa per un errore: $($_.Exception.Message)", 'Verbale della postazione') | Out-Null }
