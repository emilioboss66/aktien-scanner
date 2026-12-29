# Holt Schlagzeilen, Weltlage und Quartalstermine. Schreibt nachrichten.json.
# Nur bekannte Redaktionen, nur Schlagzeilen mit Datum und Link. Es wird nie behauptet, ob etwas gut oder schlecht fuer den Kurs ist.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
$dir = $PSScriptRoot; $utf8 = New-Object Text.UTF8Encoding $false; $ua = 'Mozilla/5.0'
$liste = [IO.File]::ReadAllText((Join-Path $dir 'aktien.json'), $utf8) | ConvertFrom-Json
$jetzt = [DateTimeOffset]::UtcNow

$gut = '(^|\.)(tagesschau|handelsblatt|zeit|faz|sueddeutsche|sz|spiegel|n-tv|zdfheute|zdf|dw|deutschlandfunk|manager-magazin|wiwo|heise|golem|nzz|ndr|rnd|fr|tagesspiegel|derstandard|welt|reuters|cnbc|bloomberg|apnews)\.(de|net|ch|at|com)$'
$muell = 'Optionsschein|Zertifikat|Turbo|Stock Price|Latest News|Stock Analysis|in real time|Professional Services|hätten Anleger|hätte ein Investment|Liveticker|Live-Ticker|TOP PRO NEWS|Podcast|Anzeige'

# Reihenfolge zaehlt: Die erste passende Art gewinnt
$arten = @(
    @('Export und Zölle', 'Chipsanktion|Chipkontroll|Chip-Export|Chip Curbs|chip bill|Schmuggel|smuggl|Exportkontroll|Exportbeschr|Exportverbot|Ausfuhr|Zöll|Zoll\b|Sanktion|export (control|curb|ban|rule)|tariff|sanction', 'Kann Verkäufe in ganze Länder erschweren oder erleichtern.'),
    @('Zahlen und Ausblick', 'Quartal|Umsatz|Gewinnwarn|Prognose|Bilanz|Geschäftszahlen|Ausblick|earnings|revenue|profit|forecast|guidance|outlook|quarter', 'Zahlen und Ausblick bewegen einen Kurs oft am stärksten.'),
    @('Übernahme', 'Übernahme|übernimmt|Fusion|kauft .{0,40}(Firma|Start-up|Unternehmen)|acqui|merger|takeover|buyout', 'Kostet Geld und kann das Geschäft verändern.'),
    @('Recht und Behörden', 'Kartell|Klage|verklagt|Gericht|Strafe|Bußgeld|Ermittl|Regulier|EU-Kommission|antitrust|lawsuit|sues|sued|court|probe|fine[sd]?\b|regulator|judge', 'Kann Strafen oder neue Auflagen bedeuten.'),
    @('Störung oder Sicherheitslücke', 'Sicherheitslücke|Hacker|Cyberangriff|Ausfall|Störung|Rückruf|breach|hack|outage|recall|vulnerab', 'Kann Vertrauen und Kunden kosten.'),
    @('Auftrag oder Partner', 'Auftrag|Großauftrag|Partnerschaft|Kooperation|Vertrag|contract|partner|\bdeal\b|commitments', 'Kann künftige Umsätze oder Kosten verändern.'),
    @('Führung und Stellen', 'Stellenabbau|entlässt|Entlassung|tritt zurück|Rücktritt|neuer Chef|layoff|job cuts|steps down|resign|new CEO|names .{0,30}(CEO|CFO)', 'Kann auf einen Kurswechsel der Firma hindeuten.'),
    @('Kursbewegung', 'Aktie.{0,40}(fällt|steigt|bricht|stürzt|springt|verliert|gewinnt)|(shares|stock).{0,40}(fall|drop|slump|jump|surge|rise|slide|tumble)', 'Der Kurs hat stark reagiert. Der Grund steht im Artikel.'),
    @('Produkt und Technik', 'KI-Modell|stellt .{0,40} vor|launch|unveil|Nachfrage|demand|supply|Lieferengp', 'Kann Nachfrage und Wettbewerb verändern.')
)
$such = @{ TSM = 'TSMC'; ARM = 'Arm Holdings'; META = 'Meta'; GOOGL = 'Google'; ANET = 'Arista Networks'; ISRG = 'Intuitive Surgical'; CDNS = 'Cadence Design' }
$im = @{ TSM = 'TSMC'; ARM = 'Arm Holdings|Chipdesigner Arm|Arm-Aktie|\bArm (shares|stock|says|to)\b'; META = '\bMeta\b'; GOOGL = 'Google|Alphabet'; ANET = 'Arista'; CDNS = 'Cadence'; NVDA = 'N(vidia|VIDIA)'; AMD = '\bAMD\b'; KLAC = '\bKLA\b'; INTC = '(?<!Cyber )\bIntel\b'; SAP = '\bSAP\b'; IBM = '\bIBM\b' }

# Weltlage. "direkt" nur bei Firmen mit nachvollziehbarem Bezug, "markt" gilt fuer alle.
$chips = 'NVDA', 'AMD', 'AVGO', 'TSM', 'ASML', 'QCOM', 'MU', 'MRVL', 'ARM', 'INTC', 'AMAT', 'LRCX', 'KLAC', 'CDNS', 'SNPS'
$themen = @(
    @{ name = 'USA und Kuba'; q = 'USA Kuba Angriff'; m = 'Kuba|Havanna'; direkt = @('PLTR'); warum = 'Palantir verdient viel Geld mit dem US-Militär.'; markt = 'Kein direkter Bezug zu dieser Firma. Ein Krieg macht Anleger aber oft vorsichtig, dann kann die ganze Börse schwanken.' },
    @{ name = 'Naher Osten und Öl'; q = 'Straße von Hormus Öl'; m = 'Hormus|Ölpreis|Tanker|Iran'; direkt = @('TSLA'); warum = 'Der Ölpreis beeinflusst, wie attraktiv E-Autos sind.'; markt = 'Teures Öl kann die Inflation erhöhen. Das belastet oft die ganze Börse.' },
    @{ name = 'China und Taiwan'; q = 'Taiwan China'; m = 'Taiwan'; direkt = @('TSM', 'NVDA', 'AMD', 'AAPL', 'AVGO', 'QCOM', 'MRVL', 'ARM', 'ASML', 'AMAT', 'LRCX', 'KLAC'); warum = 'Moderne Chips werden zum großen Teil in Taiwan gefertigt. Firma oder Kunden hängen davon ab.'; markt = 'Bei einer Eskalation könnten weltweit Chips fehlen. Das würde fast alle Technikfirmen treffen.' },
    @{ name = 'Exportregeln für Chips'; q = 'Exportkontrollen Chips'; m = 'Export.{0,60}(Chip|China|KI)|(Chip|KI).{0,60}Export'; direkt = $chips; warum = 'Die Firma verkauft Chips oder Technik dafür. Exportregeln können Verkäufe nach China begrenzen.'; markt = $null },
    @{ name = 'Zölle und Handelsstreit'; q = 'Zölle USA China'; m = 'Zöll|Zollstreit|Handelsstreit|Handelsfrieden'; direkt = @('AAPL', 'AMZN', 'TSLA', 'DELL') + $chips; warum = 'Produkte oder Bauteile gehen über Grenzen. Zölle können sie teurer machen.'; markt = $null },
    @{ name = 'Russland und Ukraine'; q = 'Ukraine Russland Krieg'; m = 'Ukraine|Russland|Kiew|Moskau'; direkt = @('PLTR'); warum = 'Palantir arbeitet für westliche Armeen und Behörden.'; markt = $null },
    @{ name = 'US-Zinsen'; q = 'Fed Leitzins'; m = '\bFed\b|Notenbank|Leitzins'; direkt = @(); warum = $null; markt = 'Höhere Zinsen drücken oft auf Technikaktien, niedrigere helfen ihnen oft.' },
    @{ name = 'EU-Regeln für Tech-Konzerne'; q = 'EU-Kommission Google Meta Apple Amazon Microsoft Strafe'; m = '(EU|Brüssel).{0,80}(Google|Meta|Apple|Amazon|Microsoft|Tech|Digital)|(Google|Meta|Apple|Amazon|Microsoft).{0,80}(EU|Brüssel)'; direkt = @('GOOGL', 'META', 'AAPL', 'AMZN', 'MSFT'); warum = 'Für große Plattformen gelten in der EU strenge Regeln, Strafen können hoch sein.'; markt = $null }
)

# Alle Abfragen mit hoechstens 5 gleichzeitig
$fragen = @()
foreach ($a in $liste) {
    $s = if ($such[$a.sym]) { $such[$a.sym] } else { $a.name }
    $fragen += , @("de|$($a.sym)", "`"$s`" when:7d", 'hl=de&gl=DE&ceid=DE:de')
    $fragen += , @("en|$($a.sym)", "`"$s`" when:7d (site:reuters.com OR site:cnbc.com OR site:bloomberg.com OR site:apnews.com)", 'hl=en-US&gl=US&ceid=US:en')
}
for ($i = 0; $i -lt $themen.Count; $i++) { $fragen += , @("welt|$i", "$($themen[$i].q) when:3d", 'hl=de&gl=DE&ceid=DE:de') }
$pool = [RunspaceFactory]::CreateRunspacePool(1, 5); $pool.Open()
$holen = {
    param($u)
    for ($k = 1; $k -le 2; $k++) {
        try {
            $r = [Net.HttpWebRequest]::Create($u); $r.UserAgent = 'Mozilla/5.0'; $r.Timeout = 15000; $r.ReadWriteTimeout = 15000
            $p = $r.GetResponse(); try { $l = New-Object IO.StreamReader $p.GetResponseStream(), ([Text.Encoding]::UTF8); return $l.ReadToEnd() } finally { $p.Close() }
        } catch { Start-Sleep -Seconds 2 }
    }
}
$jobs = foreach ($f in $fragen) {
    $ps = [PowerShell]::Create(); $ps.RunspacePool = $pool
    $null = $ps.AddScript($holen).AddArgument("https://news.google.com/rss/search?q=$([uri]::EscapeDataString($f[1]))&$($f[2])")
    @{ id = $f[0]; ps = $ps; h = $ps.BeginInvoke() }
}
$roh = @{}; $aus = 0
foreach ($j in $jobs) {
    $t = @($j.ps.EndInvoke($j.h))[0]; $j.ps.Dispose(); $roh[$j.id] = @()
    if (-not $t) { $aus++; continue }
    try {
        $roh[$j.id] = @(foreach ($i in ([xml]$t).rss.channel.item) {
                if (-not $i -or -not $i.source) { continue }
                $q = [string]$i.source.'#text'; $titel = [string]$i.title
                if ($titel.EndsWith(" - $q")) { $titel = $titel.Substring(0, $titel.Length - $q.Length - 3) }
                if (([uri]$i.source.url).Host -notmatch $gut -or $titel -match $muell) { continue }
                [pscustomobject]@{ t = $titel; q = $q; u = [string]$i.link; z = [DateTimeOffset]::Parse($i.pubDate, [Globalization.CultureInfo]::InvariantCulture).ToUnixTimeSeconds() }
            })
    } catch { $aus++ }
}
$pool.Close()
$grenze7 = $jetzt.AddDays(-7).ToUnixTimeSeconds(); $grenze3 = $jetzt.AddDays(-3).ToUnixTimeSeconds()

$firmen = [ordered]@{}
foreach ($a in $liste) {
    $muster = if ($im[$a.sym]) { $im[$a.sym] } else { [regex]::Escape($a.name) }
    $alle = foreach ($sp in 'de', 'en') {
        foreach ($i in $roh["$sp|$($a.sym)"]) {
            if ($i.z -lt $grenze7 -or $i.t -cnotmatch $muster) { continue }
            $art = $arten | Where-Object { $i.t -match $_[1] } | Select-Object -First 1
            if ($art) { [ordered]@{ t = $i.t; q = $i.q; u = $i.u; z = $i.z; art = $art[0]; warum = $art[2]; en = ($sp -eq 'en') } }
        }
    }
    $gesehen = @{}
    # Je Art hoechstens zwei, sonst fuellt ein einziges Ereignis die Liste. Deutsche Meldungen zuerst.
    $firmen[$a.sym] = @($alle | Sort-Object { $_.en }, { - $_.z } | Where-Object { $gesehen[$_.t] += 1; $gesehen["art|$($_.art)"] += 1; $gesehen[$_.t] -eq 1 -and $gesehen["art|$($_.art)"] -le 2 } | Select-Object -First 4 | Sort-Object { - $_.z })
}

$welt = @(for ($i = 0; $i -lt $themen.Count; $i++) {
        $th = $themen[$i]
        $p = @($roh["welt|$i"] | Where-Object { $_.z -ge $grenze3 -and $_.t -match $th.m } | Sort-Object { - $_.z })
        # Erst zeigen, wenn mindestens drei verschiedene Redaktionen berichten
        if (@($p | Select-Object -ExpandProperty q -Unique).Count -lt 3) { continue }
        [ordered]@{ name = $th.name; direkt = @($th.direkt); warum = $th.warum; markt = $th.markt; meldungen = @($p | Select-Object -First 2) }
    })

# Quartalstermine
$termine = @{}
try {
    try { $null = Invoke-WebRequest -UseBasicParsing -UserAgent $ua 'https://fc.yahoo.com' -SessionVariable ses -TimeoutSec 15 } catch { }
    $cr = Invoke-RestMethod -UserAgent $ua -WebSession $ses 'https://query1.finance.yahoo.com/v1/test/getcrumb' -TimeoutSec 15
    $q = Invoke-RestMethod -UserAgent $ua -WebSession $ses "https://query1.finance.yahoo.com/v7/finance/quote?symbols=$($liste.sym -join ',')&crumb=$([uri]::EscapeDataString($cr))" -TimeoutSec 20
    foreach ($x in $q.quoteResponse.result) { if ([long]$x.earningsTimestampStart -gt $jetzt.ToUnixTimeSeconds()) { $termine[$x.symbol] = @{ z = [long]$x.earningsTimestampStart; geschaetzt = [bool]$x.isEarningsDateEstimate } } }
} catch { Write-Warning "Termine: $($_.Exception.Message)" }

$ok = $aus -lt $fragen.Count / 2
[IO.File]::WriteAllText((Join-Path $dir 'nachrichten.json'), ([ordered]@{ zeit = $jetzt.ToUnixTimeSeconds(); ok = $ok; firmen = $firmen; welt = $welt; termine = $termine } | ConvertTo-Json -Depth 6 -Compress), $utf8)
"Nachrichten: $(@($firmen.Values | Where-Object { $_.Count }).Count) Firmen mit Meldungen, $($welt.Count) Weltthemen, $($termine.Count) Termine, $aus von $($fragen.Count) Abfragen ohne Antwort"
