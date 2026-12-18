# Nilufar InDesign - installazione su Windows con una riga (nessun permesso di amministratore).
#
#   Win+R:  powershell -NoProfile -ExecutionPolicy Bypass -c "[Net.ServicePointManager]::SecurityProtocol='Tls12'; irm https://raw.githubusercontent.com/DigitalWebNIL/tool-installer/main/indesign-win.ps1 | iex"
#
# Chiede la chiave (github_pat_, sola lettura), scarica l'ultima versione di nilufar-indesign-script, ne
# controlla l'impronta sha256 e lancia l'installatore della versione (installa\installa-windows.ps1)
# passandogli la chiave. Vale per la prima installazione, per aggiornare o riparare e per cambiare la chiave.
# Solo per le prove: NID_CHIAVE = chiave senza chiederla; NID_SOLO_SCARICA='1' = scarica e controlla, non installa.

function Install-NilufarInDesign {
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'

$Owner = if ($env:NID_OWNER) { $env:NID_OWNER } else { 'DigitalWebNIL' }
$Repo = if ($env:NID_REPO) { $env:NID_REPO } else { 'nilufar-indesign-script' }
$Api = 'https://api.github.com'
$Ua = 'NilufarInDesign-installer'
$Tmp = Join-Path $env:TEMP ('NilufarInDesign-' + [guid]::NewGuid().ToString('N').Substring(0, 8))

function Get-Api([string]$token, [string]$url) {
    # ritorna @(codice, oggetto JSON); codice 0 = nessuna connessione
    try {
        $r = Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 30 -UserAgent $Ua -Headers @{
            Authorization = "Bearer $token"; Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28' }
        return @([int]$r.StatusCode, ($r.Content | ConvertFrom-Json))
    } catch {
        if ($_.Exception.Response) { return @([int]$_.Exception.Response.StatusCode, $null) }
        return @(0, $null)
    }
}

function Get-Asset([string]$token, [string]$url, [string]$dest) {
    # GitHub rimanda a un altro indirizzo per il file: la chiave va solo all'API, il file si scarica senza
    $req = [Net.HttpWebRequest]::Create($url)
    $req.AllowAutoRedirect = $false
    $req.Accept = 'application/octet-stream'
    $req.UserAgent = $Ua
    $req.Timeout = 30000
    $req.Headers.Add('Authorization', "Bearer $token")
    $req.Headers.Add('X-GitHub-Api-Version', '2022-11-28')
    $resp = $req.GetResponse()
    try {
        $code = [int]$resp.StatusCode
        if ($code -eq 200) {
            $fs = [IO.File]::Create($dest)
            try { $resp.GetResponseStream().CopyTo($fs) } finally { $fs.Close() }
            return
        }
        if ($code -lt 300 -or $code -ge 400 -or -not $resp.Headers['Location']) { throw "GitHub ha risposto $code" }
        $loc = $resp.Headers['Location']
    } finally { $resp.Close() }
    Invoke-WebRequest -UseBasicParsing -Uri $loc -OutFile $dest -TimeoutSec 900 -UserAgent $Ua
}

Write-Host ''
Write-Host '  NILUFAR INDESIGN - installazione su Windows'
Write-Host '  -------------------------------------------------------------'

# ---------------------------------------------------------------- 1. chiave
$Token = if ($env:NID_CHIAVE) { ($env:NID_CHIAVE -replace '\s', '') } else { $null }
if ($Token) {
    if ((Get-Api $Token "$Api/repos/$Owner/$Repo")[0] -ne 200) { throw 'la chiave in NID_CHIAVE non vede il repository' }
} else {
    Write-Host "  [1/4] Chiave per l'installazione e gli aggiornamenti (inizia con github_pat_)"
    for ($i = 0; $i -lt 3 -and -not $Token; $i++) {
        $sec = Read-Host "        Incolla la chiave (tasto destro del mouse) e premi Invio" -AsSecureString
        $t = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
        $t = $t -replace '\s', ''
        if (-not $t) { continue }
        $code = (Get-Api $t "$Api/repos/$Owner/$Repo")[0]
        if ($code -eq 200) { $Token = $t; Write-Host '        chiave valida' }
        elseif ($code -eq 0) { throw 'nessuna connessione a GitHub: controlla internet e riprova' }
        else { Write-Host "        chiave non valida o senza accesso al repository (codice $code), riprova" }
    }
    if (-not $Token) { throw 'chiave non valida' }
}

# ---------------------------------------------------------------- 2. ultima versione
Write-Host "  [2/4] cerco l'ultima versione..."
$r = Get-Api $Token "$Api/repos/$Owner/$Repo/releases/latest"
if ($r[0] -ne 200) { throw "ultima versione non trovata su GitHub (codice $($r[0]))" }
$rel = $r[1]
$ver = ([string]$rel.tag_name) -replace '^v', ''
$zipA = $rel.assets | Where-Object { $_.name -eq "NilufarInDesign-$ver.zip" } | Select-Object -First 1
$shaA = $rel.assets | Where-Object { $_.name -eq "NilufarInDesign-$ver.zip.sha256" } | Select-Object -First 1
if ($ver -notmatch '^\d+\.\d+\.\d+$' -or -not $zipA -or -not $shaA -or $rel.draft -or $rel.prerelease) {
    throw "l'ultima versione su GitHub non ha i file attesi"
}
Write-Host "        versione $ver"

# ---------------------------------------------------------------- 3. download e impronta
Write-Host "  [3/4] scarico la versione $ver..."
New-Item -ItemType Directory -Force -Path $Tmp | Out-Null
$zip = Join-Path $Tmp "NilufarInDesign-$ver.zip"
try { Get-Asset $Token $zipA.url $zip } catch { throw "download della versione non riuscito: $($_.Exception.Message)" }
try { Get-Asset $Token $shaA.url "$zip.sha256" } catch { throw "download dell'impronta non riuscito: $($_.Exception.Message)" }
$atteso = ((Get-Content -LiteralPath "$zip.sha256" -TotalCount 1) -split '\s+')[0].ToLower()
$vero = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower()
if (-not $atteso -or $atteso -ne $vero) { throw 'impronta del file scaricato sbagliata: download corrotto, riprova' }
Write-Host '        impronta verificata'
Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $Tmp 'x') -Force
$inst = Join-Path $Tmp 'x\script-indesign\installa\installa-windows.ps1'
if (-not (Test-Path -LiteralPath $inst)) { throw "nello zip manca l'installatore" }
if ($env:NID_SOLO_SCARICA -eq '1') { Write-Host "        (prova: non installo) installatore pronto in $inst"; return }

# ---------------------------------------------------------------- 4. installatore della versione
Write-Host '  [4/4] installo (la prima volta qualche minuto)...'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$env:NID_CHIAVE = $Token
try { & $ps -NoProfile -ExecutionPolicy Bypass -File $inst } finally { Remove-Item Env:NID_CHIAVE -ErrorAction SilentlyContinue }
$Token = $null
if ($LASTEXITCODE -ne 0) { throw "l'installazione non e' andata a buon fine (vedi i messaggi sopra)" }
}

try { Install-NilufarInDesign }
catch {
    Write-Host ''
    Write-Host "  ERRORE: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host '  Puoi rilanciare la stessa riga per riprovare.'
}
finally {
    Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter 'NilufarInDesign-*' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^NilufarInDesign-[0-9a-f]{8}$' } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    if ($env:NID_SOLO_SCARICA -ne '1') { try { Read-Host '  Premi Invio per chiudere questa finestra' | Out-Null } catch {} }
}
