# Laeuft auf GitHub. -Erste macht einen Scan, ohne Schalter geht es alle 10 Minuten weiter bis Boersenschluss.
param([switch]$Erste)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
$dir = $PSScriptRoot; $utf8 = New-Object Text.UTF8Encoding $false
$api = "https://api.github.com/repos/$env:GITHUB_REPOSITORY"
$kopf = @{ Authorization = "Bearer $env:GH_TOKEN"; Accept = 'application/vnd.github+json'; 'User-Agent' = 'aktien-scanner' }
function Get-Jetzt { [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
function Read-Ergebnis { [IO.File]::ReadAllText((Join-Path $dir 'ergebnis.json'), $utf8) | ConvertFrom-Json }

# Versucht etwas mehrmals. Liefert $true, wenn es geklappt hat.
function Invoke-Mehrmals($name, $was, $mal = 3, $pause = 15) {
    for ($k = 1; $k -le $mal; $k++) {
        try { & $was | Out-Host; return $true } catch { Write-Host "$name, Versuch ${k}: $($_.Exception.Message)"; if ($k -lt $mal) { Start-Sleep -Seconds ($pause * $k) } }
    }
    return $false
}
function Start-Skript($n, $p) {
    $global:LASTEXITCODE = 0
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dir $n) @p
    if ($LASTEXITCODE) { throw "$n endete mit Code $LASTEXITCODE" }
}
function Send-Api($methode, $pfad, $obj) { Invoke-RestMethod -Method $methode -Uri "$api/$pfad" -Headers $kopf -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 5 -Compress))) -TimeoutSec 60 }

# Legt die Kurse im Zweig "daten" ab. Die Seite liest sie von dort, unabhaengig von GitHub Pages.
function Publish-Daten {
    $b = Send-Api 'POST' 'git/blobs' @{ content = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $dir 'ergebnis.json'))); encoding = 'base64' }
    $t = Send-Api 'POST' 'git/trees' @{ tree = @(@{ path = 'daten.json'; mode = '100644'; type = 'blob'; sha = $b.sha }) }
    $c = Send-Api 'POST' 'git/commits' @{ message = 'Kurse'; tree = $t.sha; parents = @() }
    try { $null = Send-Api 'PATCH' 'git/refs/heads/daten' @{ sha = $c.sha; force = $true } }
    catch { $null = Send-Api 'POST' 'git/refs' @{ ref = 'refs/heads/daten'; sha = $c.sha } }
    "Daten veroeffentlicht: $($c.sha.Substring(0, 7))"
}
function Save-Stand {
    $ErrorActionPreference = 'Continue'
    git config user.name 'github-actions[bot]'; git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
    git add gemeldet.json fundamental.json; git diff --cached --quiet
    if ($LASTEXITCODE -ne 0) { git commit -q -m 'Scan-Stand' }
    if (git log 'origin/main..HEAD' --oneline) {
        git pull -q --rebase origin main; if ($LASTEXITCODE) { git rebase --abort; throw 'Abgleich fehlgeschlagen' }
        git push -q origin HEAD:main; if ($LASTEXITCODE) { throw 'Speichern fehlgeschlagen' }
    }
}
function Invoke-Runde {
    if (-not (Invoke-Mehrmals 'Scan' { Start-Skript 'scan.ps1' @('-Live') })) { return $false }
    if (-not (Invoke-Mehrmals 'Daten' { Publish-Daten })) { return $false }
    # Nur einmal versuchen, damit keine Nachricht doppelt kommt
    $null = Invoke-Mehrmals 'Hinweise' { Start-Skript 'senden.ps1' @() } 1
    $null = Invoke-Mehrmals 'Stand' { Save-Stand } 3 5
    return $true
}
function Send-Ausfall {
    $b = @{ topic = "$env:NTFY_THEMA".Trim(); title = 'Scanner macht Pause'; message = 'Drei Scans hintereinander haben nicht geklappt. Die Werte in der App sind gerade alt. Es wird weiter versucht.'; priority = 3 } | ConvertTo-Json
    $null = Invoke-Mehrmals 'Ausfall' { Invoke-RestMethod -Method Post -Uri 'https://ntfy.sh' -ContentType 'application/json' -Body $b | Out-Null }
}

if ($Erste) {
    $null = Invoke-Mehrmals 'Nachrichten' { Start-Skript 'nachrichten.ps1' @() } 2
    if (-not (Invoke-Runde)) { Write-Host '::warning::Erster Scan ohne Erfolg, es geht in der Schleife weiter' }
    exit 0
}

$bis = (Get-Jetzt) + 320 * 60; $fehl = 0; $news = Get-Jetzt
while ((Get-Jetzt) -lt $bis) {
    $e = if (Test-Path (Join-Path $dir 'ergebnis.json')) { Read-Ergebnis } else { $null }; $j = Get-Jetzt; $warte = 600
    if ($e) {
        # Fertig, sobald ein Scan nach Boersenschluss da ist oder die Boerse heute nicht mehr oeffnet
        if ($e.scan -gt $e.schliesst + 60 -or $e.oeffnet - $j -gt 5400) { 'Kein Handel mehr, fertig.'; break }
        $warte = [Math]::Max(0, $e.scan + 600 - $j)
        if ($e.oeffnet -gt $j) { $warte = $e.oeffnet + 90 - $j } elseif ($e.schliesst + 120 -gt $j) { $warte = [Math]::Min($warte, $e.schliesst + 120 - $j) }
    }
    if ($fehl) { $warte = 120 }
    # Wartet schon der naechste Lauf, uebernimmt der sofort
    try {
        $w = foreach ($s in 'pending', 'queued') { (Invoke-RestMethod -Uri "$api/actions/runs?status=$s&per_page=5" -Headers $kopf -TimeoutSec 30).workflow_runs }
        if (@($w | Where-Object { $_ -and $_.name -eq 'Aktien-Scan' }).Count -and -not $fehl -and $warte -le 600) { Start-Sleep -Seconds ([Math]::Max(0, $warte - 60)); 'Der naechste Lauf uebernimmt.'; break }
    } catch { Write-Host "Laufliste: $($_.Exception.Message)" }
    Start-Sleep -Seconds $warte
    if ((Get-Jetzt) - $news -gt 2700) { $null = Invoke-Mehrmals 'Nachrichten' { Start-Skript 'nachrichten.ps1' @() } 1; $news = Get-Jetzt }
    if (Invoke-Runde) { $fehl = 0 } else { $fehl++; if ($fehl -eq 3) { Send-Ausfall } }
}
exit 0
