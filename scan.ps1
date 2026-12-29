# Scan. Schreibt ergebnis.json und seite.html.
# -Test    rechnet zusaetzlich den Rueckblick neu (test.json)
# -Live    rechnet den laufenden Handelstag mit
param([switch]$Test, [switch]$Live)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
$dir = $PSScriptRoot
$utf8 = New-Object Text.UTF8Encoding $false
Add-Type -Path (Join-Path $dir 'Strategie.cs')

function Read-Text($name) { [IO.File]::ReadAllText((Join-Path $dir $name), $utf8) }
function Write-Text($name, $text) { [IO.File]::WriteAllText((Join-Path $dir $name), $text, $utf8) }
function Get-Yahoo($url) {
    for ($k = 1; ; $k++) {
        try { return Invoke-RestMethod -UserAgent 'Mozilla/5.0' -Uri $url -TimeoutSec 60 }
        catch { if ($k -ge 3) { throw }; Start-Sleep -Seconds (3 * $k) }
    }
}

$liste = Read-Text 'aktien.json' | ConvertFrom-Json
$jetzt = [DateTime]::UtcNow
$p2 = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
# Ein laufender US-Handelstag zaehlt erst nach Boersenschluss
$bis = if ($Live -or $jetzt.Hour -ge 21) { $jetzt.ToString('yyyy-MM-dd') } else { $jetzt.AddDays(-1).ToString('yyyy-MM-dd') }

function Get-Kurse($s) {
    $x = (Get-Yahoo "https://query1.finance.yahoo.com/v8/finance/chart/$([uri]::EscapeDataString($s))?period1=1262304000&period2=$p2&interval=1d&events=div%2Csplit").chart.result[0]
    if ($s -eq 'URTH') { $script:meta = $x.meta }
    $q = $x.indicators.quote[0]
    $a = if ($x.indicators.adjclose) { $x.indicators.adjclose[0].adjclose } else { $q.close }
    $shift = if ($s -eq 'EURUSD=X') { 7200 } else { 0 }
    $ts = [long[]]$x.timestamp; $o = [double[]]$q.open; $h = [double[]]$q.high; $l = [double[]]$q.low; $c = [double[]]$q.close; $a = [double[]]$a
    if (-not $shift) {
        # Letzter Tag: immer der juengste gemeldete Kurs, auch wenn die Tageszeile noch fehlt oder leer ist
        $m = $x.meta; $script:um = [long]$m.regularMarketTime; $kp = [double]$m.regularMarketPrice
        if ($kp -gt 0 -and $um -gt 0) {
            if ([Math]::Floor($um / 86400) -gt [Math]::Floor($ts[-1] / 86400)) { $ts += $um; $o += 0; $h += 0; $l += 0; $c += 0; $a += 0 }
            if ([Math]::Floor($um / 86400) -eq [Math]::Floor($ts[-1] / 86400)) {
                $c[-1] = $kp; $a[-1] = $kp; if ($o[-1] -le 0) { $o[-1] = $kp }
                $h[-1] = [Math]::Max($h[-1], $kp); $l[-1] = if ($l[-1] -gt 0) { [Math]::Min($l[-1], $kp) } else { $kp }
            }
        }
    }
    [Aktie]::Laden($s, $ts, $o, $h, $l, $c, $a, $shift, $bis)
}

# 5 Fundamental-Punkte aus den gemeldeten Zahlen
function Get-Fundamental($s) {
    $typen = 'annualOperatingRevenue,quarterlyOperatingRevenue,annualNetIncome,annualOperatingIncome,annualFreeCashFlow'
    $r = Get-Yahoo "https://query1.finance.yahoo.com/ws/fundamentals-timeseries/v1/finance/timeseries/${s}?symbol=$s&type=$typen&period1=1546300800&period2=$p2"
    $w = @{}
    foreach ($x in $r.timeseries.result) { $n = $x.meta.type[0]; $w[$n] = @($x.$n | Where-Object { $_ } | Sort-Object asOfDate) }
    $lz = { param($n, $k) $v = $w[$n]; if ($v -and $v.Count -ge $k) { [double]$v[$v.Count - $k].reportedValue.raw } else { $null } }
    $u1 = & $lz 'annualOperatingRevenue' 1; $u2 = & $lz 'annualOperatingRevenue' 2
    $uj = if ($u1 -and $u2) { $u1 / $u2 - 1 } else { $null }
    # Quartal gegen Vorjahresquartal: ueber das Datum suchen, nicht ueber die Position
    $uq = $null; $qd = $null; $qs = $w['quarterlyOperatingRevenue']
    if ($qs) {
        $n = $qs[-1]; $qd = $n.asOfDate; $ziel = ([DateTime]$qd).AddYears(-1)
        $v = $qs | Where-Object { [Math]::Abs((([DateTime]$_.asOfDate) - $ziel).TotalDays) -le 20 } | Select-Object -First 1
        if ($v) { $uq = $n.reportedValue.raw / $v.reportedValue.raw - 1 }
    }
    $g = & $lz 'annualNetIncome' 1; $b1 = & $lz 'annualOperatingIncome' 1; $b2 = & $lz 'annualOperatingIncome' 2; $f = & $lz 'annualFreeCashFlow' 1
    $pk = [ordered]@{
        umsatzJahr = ($null -ne $uj -and $uj -gt 0.05); umsatzQuartal = ($null -ne $uq -and $uq -gt 0.05)
        gewinn = ($null -ne $g -and $g -gt 0); ergebnisWaechst = ($null -ne $b1 -and $null -ne $b2 -and $b1 -gt $b2); cashflow = ($null -ne $f -and $f -gt 0)
    }
    [ordered]@{ punkte = @($pk.Values | Where-Object { $_ }).Count; details = $pk; umsatzJahr = $uj; umsatzQuartal = $uq; quartal = $qd; fehlt = @($uj, $uq, $g, $b1, $f | Where-Object { $null -eq $_ }).Count }
}

# Geschaeftszahlen nur einmal am Tag abrufen
$fc = Join-Path $dir 'fundamental.json'; $tag = $jetzt.ToString('yyyy-MM-dd'); $fund = @{}
if (Test-Path $fc) { $j = Read-Text 'fundamental.json' | ConvertFrom-Json; if ($j.tag -eq $tag) { foreach ($p in $j.werte.PSObject.Properties) { $fund[$p.Name] = $p.Value } } }

# Zweite Kursquelle zum Gegenpruefen
function Get-Zweit($syms) {
    $w = @{}
    try {
        $r = Invoke-RestMethod -UserAgent 'Mozilla/5.0' -TimeoutSec 20 -Uri "https://quote.cnbc.com/quote-html-webservice/restQuote/symbolType/symbol?symbols=$($syms -join '%7C')&requestMethod=itv&noform=1&partnerId=2&fund=1&exthrs=1&output=json"
        $inv = [Globalization.CultureInfo]::InvariantCulture; $z = 0.0; $v = 0.0
        foreach ($q in $r.FormattedQuoteResult.FormattedQuote) {
            if ([double]::TryParse([string]$q.last, 'Number', $inv, [ref]$z) -and $z -gt 0) { $null = [double]::TryParse([string]$q.previous_day_closing, 'Number', $inv, [ref]$v); $w[$q.symbol] = @{ kurs = $z; vortag = $v } }
        }
    } catch { Write-Warning "Zweite Kursquelle: $($_.Exception.Message)" }
    $w
}
# Abweichung in Prozentpunkten, $null ohne zweite Quelle. Den Vortag nur im laufenden Handel vergleichen.
function Get-Abweichung($k, $z, $offen) {
    if (-not $z) { return $null }
    $d = [Math]::Abs($k.C[-1] / $z.kurs - 1); if ($offen -and $z.vortag -gt 0) { $d = [Math]::Max($d, [Math]::Abs($k.C[-2] / $z.vortag - 1)) }; $d
}

$etf = Get-Kurse 'URTH'; $eur = Get-Kurse 'EURUSD=X'
$offen = $etf.D[-1] -eq $tag -and $p2 -ge [long]$meta.currentTradingPeriod.regular.start -and $p2 -lt [long]$meta.currentTradingPeriod.regular.end
$nf = Join-Path $dir 'nachrichten.json'; $nr = if (Test-Path $nf) { Read-Text 'nachrichten.json' | ConvertFrom-Json } else { $null }
$kurs = @{}; $zeilen = @(); $fehler = @(); $zweit = Get-Zweit $liste.sym
foreach ($a in $liste) {
    try {
        $k = Get-Kurse $a.sym; $z = $zweit[$a.sym]; $ab = Get-Abweichung $k $z $offen
        # Weicht der Kurs ab, beide Quellen noch einmal frisch holen
        if ($null -ne $ab -and $ab -gt 0.01) { Start-Sleep -Seconds 3; $k = Get-Kurse $a.sym; $ab = Get-Abweichung $k (Get-Zweit @($a.sym))[$a.sym] $offen }
        # Im Handel darf der letzte Kurs hoechstens 20 Minuten alt sein
        $alt = $offen -and $p2 - $um -gt 1200; $sicher = -not $alt -and ($null -eq $ab -or $ab -le 0.01)
        $kurs[$a.sym] = $k; if (-not $fund[$a.sym]) { $fund[$a.sym] = Get-Fundamental $a.sym }; $f = $fund[$a.sym]
        $i = $k.N - 1; $l = [Strategie]::Pruefe($k, $i)
        if ($k.D[$i] -ne $etf.D[-1]) { throw "Kurs veraltet ($($k.D[$i]))" }
        $von = [Math]::Max(0, $i - 503); $verlauf = @(for ($j = $i; $j -ge $von; $j--) { [Math]::Round($k.C[$j], 2) }); [array]::Reverse($verlauf)
        $zeilen += [ordered]@{
            sym = $a.sym; name = $a.name; ki = $a.ki; datum = $k.D[$i]; gueltig = $l.Gueltig; punkte = $l.Punkte; kurs = $l.Kurs; vomHoch = $l.VomHoch; rsi = $l.Rsi; rsiMin = $l.RsiMin
            tief = $l.Tief; tageSeitTief = $l.TageSeitTief; beruehrungen = $l.Beruehrungen; stop = $l.Stop; zielKlein = $l.ZielKlein; zielGross = $l.ZielGross
            regeln = @($l.Trend, $l.Abstand, $l.HoeheresTief, $l.Boden, $l.Unterstuetzung, $l.RsiTief, $l.Dreht)
            fund = $f; treffer = ($sicher -and $l.Alle -and $f.punkte -ge 4); fast = ($sicher -and $l.Gueltig -and $l.Punkte -eq 6 -and $f.punkte -ge 4); um = $um; sicher = $sicher; zweit = ($null -ne $ab); abweichung = $ab; termin = $(if ($nr) { $nr.termine.($a.sym) }); news = @(if ($nr) { $nr.firmen.($a.sym) | Where-Object { $_ } }); verlauf = $verlauf
        }
    } catch { $fehler += "$($a.sym): $($_.Exception.Message)"; Write-Warning $fehler[-1] }
}
if ($zeilen.Count -lt $liste.Count / 2) { throw 'Zu viele Kurse fehlen, Scan abgebrochen.' }
Write-Text 'fundamental.json' (@{ tag = $tag; werte = $fund } | ConvertTo-Json -Depth 5 -Compress)
$laufend = $etf.D[-1] -eq $tag -and $p2 -lt [long]$meta.currentTradingPeriod.regular.end
$erg = [ordered]@{ stand = $etf.D[-1]; tage = @($etf.D[-504..-1]); laufend = $laufend; zeit = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTime]::UtcNow, 'W. Europe Standard Time').ToString('HH:mm'); marktzeit = [long]$meta.regularMarketTime; scan = $p2; oeffnet = [long]$meta.currentTradingPeriod.regular.start; schliesst = [long]$meta.currentTradingPeriod.regular.end; newszeit = $(if ($nr -and $nr.ok) { $nr.zeit }); welt = @(if ($nr) { $nr.welt | Where-Object { $_ } }); eurusd = $eur.C[-1]; fehler = $fehler; aktien = $zeilen }
Write-Text 'ergebnis.json' ($erg | ConvertTo-Json -Depth 8 -Compress)

if ($Test) {
    $dow = 'AXP','BA','CAT','CSCO','CVX','DIS','GE','GS','HD','IBM','INTC','JNJ','JPM','KO','MCD','MMM','MRK','MSFT','NKE','PFE','PG','T','TRV','UNH','RTX','V','VZ','WMT','XOM'
    $gruppen = [ordered]@{ ki = @($liste.sym | Where-Object { $kurs[$_] } | ForEach-Object { $kurs[$_] }); dow = @($dow | ForEach-Object { if ($kurs[$_]) { $kurs[$_] } else { Get-Kurse $_ } }) }
    $aus = [ordered]@{}
    foreach ($n in $gruppen.Keys) {
        $t = New-Object 'Strategie+Test' ([Aktie[]]$gruppen[$n]), $etf, $eur, '2015-01-02'
        $laeufe = @($t.Halten('etf', $etf), $t.AlleHalten('alle'), $t.Lauf('klein', $false, $null, 0), $t.Lauf('gross', $true, $null, 0))
        $aus[$n] = [ordered]@{
            von = $t.T[$t.T0]; bis = $t.T[-1]; signaltage = $t.Signaltage(); zufallKlein = $t.Zufall($false, 200); zufallGross = $t.Zufall($true, 200)
            laeufe = @($laeufe | ForEach-Object { $c = $_.Kurve; [ordered]@{ name = $_.Name; ende = $_.Ende; proJahr = $_.ProJahr; rueckgang = $_.Rueckgang; trades = $_.Trades; treffer = $_.Treffer; tage = $_.SchnittTage; gewinn = $_.SchnittGewinn; verlust = $_.SchnittVerlust; h1 = $_.Haelfte1; h2 = $_.Haelfte2; investiert = $_.Investiert; liste = @($_.Liste); kurve = @(for ($j = 0; $j -lt $c.Length; $j += 10) { [Math]::Round($c[$j]) }) } })
        }
    }
    Write-Text 'trades.json' ($aus | ConvertTo-Json -Depth 6 -Compress)
    # Die Seite braucht keine Einzeltrades
    foreach ($n in @($aus.Keys)) { foreach ($l in $aus[$n].laeufe) { $l.Remove('liste'); $l.Remove('kurve') } }
    Write-Text 'test.json' ($aus | ConvertTo-Json -Depth 6 -Compress)
}

if (Test-Path (Join-Path $dir 'vorlage.html')) {
    $tj = if (Test-Path (Join-Path $dir 'test.json')) { Read-Text 'test.json' } else { 'null' }
    Write-Text 'seite.html' ((Read-Text 'vorlage.html').Replace('/*SCAN*/null', (Read-Text 'ergebnis.json')).Replace('/*TEST*/null', $tj))
}

$treffer = @($zeilen | Where-Object { $_.treffer })
"Stand $($erg.stand): $($treffer.Count) Treffer, $(@($zeilen | Where-Object { $_.fast }).Count) fast, $(@($zeilen | Where-Object { -not $_.sicher }).Count) unsicher, $(@($zeilen | Where-Object { $_.zweit }).Count) doppelt geprueft, $($fehler.Count) Fehler"
