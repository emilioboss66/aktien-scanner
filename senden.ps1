# Schickt Hinweise aus ergebnis.json ueber ntfy aufs Handy.
# -Probe zeigt die Nachrichten nur an und sendet nichts.
param([switch]$Probe)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
$dir = $PSScriptRoot; $utf8 = New-Object Text.UTF8Encoding $false
$de = [Globalization.CultureInfo]::GetCultureInfo('de-DE')
function Read-Json($n) { [IO.File]::ReadAllText((Join-Path $dir $n), $utf8) | ConvertFrom-Json }
function Format-Zahl($v, $d = 2) { ([double]$v).ToString("N$d", $de) }

function Send-Handy($titel, $text, $prio, $link) {
    if ($Probe) { "[$prio] $titel`n$text`n"; return }
    $b = @{ topic = $(if ($env:NTFY_THEMA) { $env:NTFY_THEMA } else { [IO.File]::ReadAllText((Join-Path $dir 'ntfy-thema.txt')) }).Trim(); title = $titel; message = $text; priority = $prio }
    if ($link) { $b.click = $link }
    Invoke-RestMethod -Method Post -Uri 'https://ntfy.sh' -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes(($b | ConvertTo-Json))) -TimeoutSec 30 | Out-Null
}

# Welche Chart-Regel fehlt, in Worten
function Get-Fehlt($a) {
    $i = [array]::IndexOf([bool[]]$a.regeln, $false)
    switch ($i) {
        0 { 'Kurs liegt unter dem Stand von vor zwei Jahren' }
        1 { if ($a.vomHoch -gt -0.1) { 'noch zu nah am Jahreshoch' } else { 'das Hoch ist noch zu frisch' } }
        2 { 'das neue Tief liegt unter dem alten' }
        3 { if ($a.tageSeitTief -lt 10) { "Boden erst $($a.tageSeitTief) von 10 Handelstagen alt" } else { 'Kurs schon mehr als 12 % über dem Tief' } }
        4 { 'keine klare Unterstützung am Tief' }
        5 { if ($a.rsi -ge 50) { "RSI schon bei $(Format-Zahl $a.rsi 0)" } else { 'RSI war nicht unter 40' } }
        6 { 'dreht noch nicht nach oben' }
    }
}

$e = Read-Json 'ergebnis.json'
$merk = Join-Path $dir 'gemeldet.json'
$alt = if (Test-Path $merk) { Read-Json 'gemeldet.json' } else { $null }
$gesendet = @{}; if ($alt) { foreach ($p in $alt.gesendet.PSObject.Properties) { $gesendet[$p.Name] = [string]$p.Value } }
$heute = [DateTime]::Now
$vorl = if ($e.laufend) { "`nLaufender Handel: kann sich bis Börsenschluss ändern." } else { "`nDie US-Börse ist gerade zu, der Spread ist oft größer. Kaufzeiten stehen in der App." }

foreach ($a in $e.aktien) {
    $art = if ($a.treffer) { 'treffer' } elseif ($a.fast) { 'bald' } else { continue }
    # Je Aktie und Stufe hoechstens eine Nachricht in 7 Tagen
    $key = "$($a.sym)-$art"
    if ($gesendet[$key] -and ($heute - [DateTime]::ParseExact($gesendet[$key], 'yyyy-MM-dd', $null)).TotalDays -lt 7) { continue }
    $titel = if ($a.treffer) { "$($a.name): alle deine Regeln passen" } else { "$($a.name): bald möglich, eine Regel fehlt" }
    $text = "Kurs $(Format-Zahl $a.kurs) `$ (ca. $(Format-Zahl ($a.kurs / $e.eurusd)) €), $(Format-Zahl (-100 * $a.vomHoch) 0) % unter dem Jahreshoch, RSI $(Format-Zahl $a.rsi 0)."
    if (-not $a.treffer) { $text += "`nEs fehlt: $(Get-Fehlt $a)." }
    $text += "`nBoden $(Format-Zahl $a.tief) `$, nächster Widerstand $(Format-Zahl $a.zielKlein) `$.$vorl`nZum Prüfen, keine Kaufempfehlung."
    if ($a.termin) { $bis = ([DateTimeOffset]::FromUnixTimeSeconds([long]$a.termin.z) - [DateTimeOffset]::UtcNow).TotalDays; if ($bis -le 10) { $text += "`nAchtung: Quartalszahlen in etwa $([Math]::Ceiling($bis)) Tagen." } }
    $neu = @($a.news | Where-Object { $_ })[0]; if ($neu) { $text += "`nAktuell: $($neu.t) ($($neu.q))" }
    Send-Handy $titel $text $(if ($a.treffer) { 5 } else { 4 }) "https://finance.yahoo.com/quote/$($a.sym)"
    $gesendet[$key] = $heute.ToString('yyyy-MM-dd')
}

# Uebersicht ohne Ton: im Handel hoechstens einmal pro Stunde, dazu einmal nach Boersenschluss
$uhr = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); $letzte = if ($alt) { [long]$alt.uebersicht } else { 0 }; $schluss = if ($alt) { [string]$alt.schluss } else { '' }; $mz = if ($alt) { [string]$alt.marktzeit } else { '' }
if ($(if ($e.laufend) { $mz -ne [string]$e.marktzeit -and $uhr - $letzte -ge 3300 } else { $schluss -ne [string]$e.stand })) {
    $t = @($e.aktien | Where-Object { $_.treffer } | ForEach-Object { $_.name }); $f = @($e.aktien | Where-Object { $_.fast } | ForEach-Object { "$($_.name) ($(Get-Fehlt $_))" })
    $text = "Alle Regeln: $(if ($t) { $t -join ', ' } else { 'keine Aktie' })`nBald: $(if ($f) { $f -join ', ' } else { 'keine Aktie' })"
    if ($e.fehler.Count) { $text += "`nOhne Daten: $($e.fehler.Count) Aktien" }
    Send-Handy "Stand $($e.zeit) Uhr" $text 2 $null
    $letzte = $uhr; $mz = [string]$e.marktzeit; if (-not $e.laufend) { $schluss = [string]$e.stand }
}
if (-not $Probe) { [IO.File]::WriteAllText($merk, (@{ gesendet = $gesendet; marktzeit = $mz; uebersicht = $letzte; schluss = $schluss } | ConvertTo-Json), $utf8) }
