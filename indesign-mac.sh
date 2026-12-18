#!/bin/bash
# Nilufar InDesign - installazione su Mac con una riga (nessuna password di amministratore).
#
#   curl -fsSL https://raw.githubusercontent.com/DigitalWebNIL/tool-installer/main/indesign-mac.sh | bash
#
# Chiede la chiave (github_pat_, sola lettura), scarica l'ultima versione di nilufar-indesign-script, ne
# controlla l'impronta sha256 e lancia l'installatore della versione (installa/installa-mac.sh) passandogli
# la chiave. Vale per la prima installazione, per aggiornare o riparare e per cambiare la chiave.
# NID_CHIAVE (solo per le prove) = chiave senza chiederla.
#
# Tutto il codice e' dentro main(): bash legge l'intero script prima di eseguirlo (arriva da una pipe).
# Ogni comando che potrebbe leggere lo standard input ha </dev/null o un input esplicito.

main() {
set -euo pipefail

OWNER="${NID_OWNER:-DigitalWebNIL}"
REPO="${NID_REPO:-nilufar-indesign-script}"
API="https://api.github.com"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/nilufar-indesign.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

fail() { printf '\n  ERRORE: %s\n  Puoi rilanciare la stessa riga per riprovare.\n\n' "$*"; exit 1; }

# GET sull'API con la chiave. La chiave arriva a curl da stdin (-K -): non compare nella lista dei processi.
# $1 url, $2 Accept, $3 file di uscita -> stampa "codice redirect" (codice 000 = nessuna connessione)
api() {
    local out
    out="$(printf 'header = "Authorization: Bearer %s"\n' "$TOKEN" | \
        curl -s -o "$3" -w '%{http_code} %{redirect_url}' -K - -A "NilufarInDesign-installer" \
             -H "Accept: $2" -H "X-GitHub-Api-Version: 2022-11-28" --max-time 30 "$1" 2>/dev/null)" || true
    printf '%s' "${out:-000}"
}

# File di una release: GitHub rimanda a un altro indirizzo, che si scarica SENZA chiave
scarica() {   # $1 url dell'asset (API), $2 destinazione
    local r
    r="$(api "$1" "application/octet-stream" "$2")"
    case "${r%% *}" in
        200) return 0 ;;
        301|302|303|307|308)
            [ -n "${r#* }" ] && [ "${r#* }" != "$r" ] || return 1
            curl -fsSL --max-time 900 -o "$2" "${r#* }" </dev/null ;;
        *) return 1 ;;
    esac
}

echo
echo "  NILUFAR INDESIGN - installazione su Mac"
echo "  -------------------------------------------------------------"

# ---------------------------------------------------------------- 1. chiave
TOKEN="$(printf '%s' "${NID_CHIAVE:-}" | tr -d '[:space:]')"
if [ -n "$TOKEN" ]; then
    code="$(api "$API/repos/$OWNER/$REPO" "application/vnd.github+json" /dev/null)"
    [ "${code%% *}" = "200" ] || fail "la chiave in NID_CHIAVE non vede il repository (codice ${code%% *})"
else
    echo "  [1/4] Chiave per l'installazione e gli aggiornamenti (inizia con github_pat_)"
    for tentativo in 1 2 3; do
        printf '        Incolla la chiave e premi Invio (mentre la incolli non si vede: e'"'"' normale): ' > /dev/tty
        IFS= read -rs TOKEN < /dev/tty || TOKEN=""
        printf '\n' > /dev/tty
        TOKEN="$(printf '%s' "$TOKEN" | tr -d '[:space:]')"
        [ -z "$TOKEN" ] && continue
        code="$(api "$API/repos/$OWNER/$REPO" "application/vnd.github+json" /dev/null)"
        case "${code%% *}" in
            200) echo "        chiave valida"; break ;;
            000) fail "nessuna connessione a GitHub: controlla internet e riprova" ;;
            *) echo "        chiave non valida o senza accesso al repository (codice ${code%% *}), riprova" ;;
        esac
        TOKEN=""
    done
    [ -n "$TOKEN" ] || fail "chiave non valida"
fi

# ---------------------------------------------------------------- 2. ultima versione
echo "  [2/4] cerco l'ultima versione..."
code="$(api "$API/repos/$OWNER/$REPO/releases/latest" "application/vnd.github+json" "$TMP/release.json")"
[ "${code%% *}" = "200" ] || fail "ultima versione non trovata su GitHub (codice ${code%% *})"
# JSON letto con JavaScript di macOS (osascript): nessun Python o jq necessario
info="$(osascript -l JavaScript -e '
function run(a) {
    var r = JSON.parse(a[0]), v = String(r.tag_name || "").replace(/^v/, ""), z = null, s = null;
    (r.assets || []).forEach(function (x) {
        if (x.name === "NilufarInDesign-" + v + ".zip") z = x;
        if (x.name === "NilufarInDesign-" + v + ".zip.sha256") s = x;
    });
    if (!/^\d+\.\d+\.\d+$/.test(v) || !z || !s || r.draft || r.prerelease) return "";
    return [v, z.url, s.url].join(" ");
}' "$(cat "$TMP/release.json")" </dev/null 2>/dev/null || true)"
[ -n "$info" ] || fail "l'ultima versione su GitHub non ha i file attesi"
read -r VER ZIPURL SHAURL <<< "$info"
echo "        versione $VER"

# ---------------------------------------------------------------- 3. download e impronta
echo "  [3/4] scarico la versione $VER..."
ZIP="$TMP/NilufarInDesign-$VER.zip"
scarica "$ZIPURL" "$ZIP" || fail "download della versione non riuscito"
scarica "$SHAURL" "$ZIP.sha256" || fail "download dell'impronta non riuscito"
atteso="$(awk '{print tolower($1); exit}' "$ZIP.sha256")"
vero="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
[ -n "$atteso" ] && [ "$atteso" = "$vero" ] || fail "impronta del file scaricato sbagliata: download corrotto, riprova"
echo "        impronta verificata"
/usr/bin/ditto -x -k "$ZIP" "$TMP/x" </dev/null || fail "zip illeggibile"
INST="$TMP/x/script-indesign/installa/installa-mac.sh"
[ -f "$INST" ] || fail "nello zip manca l'installatore"

# ---------------------------------------------------------------- 4. installatore della versione
echo "  [4/4] installo (la prima volta 2-4 minuti)..."
NID_CHIAVE="$TOKEN" bash "$INST" </dev/null
TOKEN=""
}

main "$@"
