#!/data/data/com.termux/files/usr/bin/bash
# install.sh — bootstrap do KAZE WALL-REMOTE
# O usuario roda: curl -sL URL | bash
set -u

R='\033[0;31m'  G='\033[0;32m'  Y='\033[0;33m'  C='\033[0;36m'
W='\033[1;37m'  D='\033[0;90m'  N='\033[0m'  P='\033[0;35m'  PB='\033[1;35m'

INSTALL_DIR="$HOME/.wall"
HMAC_SECRET="5e548c5e20dd72e430dcc610ce02032598e871712bc389526d503a8d1c9f414e"
API_URL="https://elephant-collectables-proceedings-tags.trycloudflare.com"

clear
echo ""
echo -e "  ${P}┌──────────────────────────────────────┐${N}"
echo -e "  ${P}│                                      │${N}"
echo -e "  ${P}│   ${PB}  KAZE WALL-REMOTE${P}                 │${N}"
echo -e "  ${P}│   ${D}  instalador${P}                    │${N}"
echo -e "  ${P}│                                      │${N}"
echo -e "  ${P}└──────────────────────────────────────┘${N}"
echo ""

# ── check dependencias ──────────────────────────────────────────
missing=""
for cmd in curl openssl g++ adb; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        missing="$missing $cmd"
    fi
done
if [ -n "$missing" ]; then
    echo -e "  ${R}dependencias faltando:${N}$missing"
    echo -e "  ${D}instale com: pkg install${missing}${N}"
    exit 1
fi

# ── HWID ────────────────────────────────────────────────────────
get_hwid() {
    if [ -f "$INSTALL_DIR/.hwid" ]; then
        cat "$INSTALL_DIR/.hwid"
        return
    fi
    local raw=""
    raw="$(getprop ro.serialno 2>/dev/null || true)"
    [ -z "$raw" ] && raw="$(getprop ro.boot.serialno 2>/dev/null || true)"
    [ -z "$raw" ] && raw="$(settings get secure android_id 2>/dev/null || true)"
    [ -z "$raw" ] && raw="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null | tr -d '-' || true)"
    [ -z "$raw" ] && raw="termux_$(date +%s)_$$"
    local hwid
    hwid="$(printf '%s' "$raw" | openssl dgst -sha256 2>/dev/null | awk '{print $NF}' | head -c 32)"
    [ -z "$hwid" ] && hwid="$(printf '%s' "$raw" | md5sum 2>/dev/null | awk '{print $1}' | head -c 32)"
    mkdir -p "$INSTALL_DIR"
    echo "$hwid" > "$INSTALL_DIR/.hwid"
    echo "$hwid"
}

# ── validar key ─────────────────────────────────────────────────
_do_validate() {
    local url="$1" key="$2" device_id="$3"
    local ts body sig resp ok msg

    ts="$(date +%s)000"
    body="{\"key\":\"${key}\",\"device_id\":\"${device_id}\",\"profile_name\":\"\"}"
    sig="$(printf '%s' "${ts}|${body}" | openssl dgst -sha256 -hmac "$HMAC_SECRET" 2>/dev/null | sed 's/^.* //')"

    resp="$(curl -sS --max-time 8 -X POST "${url}/api/validate" \
        -H "Content-Type: application/json" \
        -H "X-Signature: $sig" \
        -H "X-Timestamp: $ts" \
        -d "$body" 2>/dev/null)" || true

    [ -z "$resp" ] && { echo "SKIP"; return 1; }
    echo "$resp" | grep -q '<html\|<!DOCTYPE' 2>/dev/null && { echo "SKIP"; return 1; }

    ok="$(echo "$resp" | grep -o '"ok":[a-z]*' | head -1 | cut -d: -f2)"
    msg="$(echo "$resp" | grep -o '"message":"[^"]*"' | head -1 | sed 's/"message":"//;s/"//')"

    if [ "$ok" = "true" ]; then
        echo "OK"; return 0
    else
        echo "FALHA:${msg:-key invalida}"; return 1
    fi
}

validate_key() {
    local key="$1" device_id="$2" result=""

    # Tenta localhost primeiro (bot roda no mesmo celular)
    result="$(_do_validate "http://localhost:3000" "$key" "$device_id")"
    [ "$result" = "OK" ] && { echo "OK"; return 0; }
    [ "$result" != "SKIP" ] && { echo "$result"; return 1; }

    # Fallback: tunnel cloudflare
    result="$(_do_validate "$API_URL" "$key" "$device_id")"
    [ "$result" = "OK" ] && { echo "OK"; return 0; }
    [ "$result" = "SKIP" ] && { echo "FALHA:servidor offline"; return 1; }
    echo "$result"; return 1
}

# ── pedir key ───────────────────────────────────────────────────
HWID="$(get_hwid)"
echo -e "  ${D}HWID: ${HWID:0:16}...${N}"
echo ""

# check key em cache
if [ -f "$INSTALL_DIR/.key_cache" ]; then
    CACHED_KEY="$(cat "$INSTALL_DIR/.key_cache")"
    echo -e "  ${D}key salva: ${C}${CACHED_KEY}${N}"
    echo -e "  ${D}validando...${N}"
    result="$(validate_key "$CACHED_KEY" "$HWID")"
    if echo "$result" | grep -q "^OK$"; then
        echo -e "  ${G}● key valida${N}"
        INPUT_KEY="$CACHED_KEY"
    else
        echo -e "  ${R}● key expirada ou invalida${N}"
        rm -f "$INSTALL_DIR/.key_cache"
        INPUT_KEY=""
    fi
else
    INPUT_KEY=""
fi

if [ -z "${INPUT_KEY:-}" ]; then
    while true; do
        echo ""
        echo -e "  ${W}INSIRA SUA KEY${N}"
        echo ""
        echo -ne "  ${C}KEY: ${N}"
        read -r INPUT_KEY

        [ -z "$INPUT_KEY" ] && continue
        INPUT_KEY="$(echo "$INPUT_KEY" | tr -d ' ')"

        echo -e "  ${D}validando...${N}"
        result="$(validate_key "$INPUT_KEY" "$HWID")"
        if echo "$result" | grep -q "^OK$"; then
            echo -e "  ${G}● KEY ATIVADA${N}"
            mkdir -p "$INSTALL_DIR"
            echo "$INPUT_KEY" > "$INSTALL_DIR/.key_cache"
            break
        else
            msg="$(echo "$result" | sed 's/^FALHA://;s/^ERRO://')"
            echo -e "  ${R}✕ ${msg:-key invalida}${N}"
        fi
    done
fi

# ── baixar projeto ──────────────────────────────────────────────
echo ""
echo -e "  ${D}baixando...${N}"

TMP_TAR="$(mktemp)"
_do_download() {
    local url="$1"
    local dl_ts dl_body dl_sig http_code
    dl_ts="$(date +%s)000"
    dl_body="{\"key\":\"${INPUT_KEY}\",\"device_id\":\"${HWID}\"}"
    dl_sig="$(printf '%s' "${dl_ts}|${dl_body}" | openssl dgst -sha256 -hmac "$HMAC_SECRET" 2>/dev/null | sed 's/^.* //')"
    http_code="$(curl -sS -w '%{http_code}' -L -o "$TMP_TAR" \
        -X POST "${url}/api/download" \
        -H "Content-Type: application/json" \
        -H "X-Signature: $dl_sig" \
        -H "X-Timestamp: $dl_ts" \
        -d "$dl_body" 2>/dev/null)"
    [ "$http_code" = "200" ] && [ -s "$TMP_TAR" ]
}

# Tenta localhost primeiro, fallback tunnel
if ! _do_download "http://localhost:3000"; then
    if ! _do_download "$API_URL"; then
        echo -e "  ${R}erro ao baixar${N}"
        rm -f "$TMP_TAR"
        exit 1
    fi
fi

echo -e "  ${G}● download ok${N}"

# ── extrair ─────────────────────────────────────────────────────
echo -e "  ${D}instalando...${N}"

rm -rf "$INSTALL_DIR/painel" "$INSTALL_DIR/tools" "$INSTALL_DIR/storage" \
       "$INSTALL_DIR/replace.sh" "$INSTALL_DIR/mover.sh" "$INSTALL_DIR/desmover.sh"

mkdir -p "$INSTALL_DIR"
tar -xzf "$TMP_TAR" -C "$INSTALL_DIR" 2>/dev/null

# apagar tar imediatamente
rm -f "$TMP_TAR"

# ── compilar C++ no ARM (Termux) ───────────────────────────────
if [ -f "$INSTALL_DIR/painel/painel_adb.cpp" ]; then
    echo -e "  ${D}compilando para ARM...${N}"
    if g++ -std=c++17 -O2 -pthread \
        "$INSTALL_DIR/painel/painel_adb.cpp" \
        -o "$INSTALL_DIR/painel/painel_adb" 2>&1; then
        echo -e "  ${G}● compilado${N}"
    else
        echo -e "  ${R}erro na compilacao — instale: pkg install clang${N}"
        exit 1
    fi
fi

# remover source code (protecao)
rm -f "$INSTALL_DIR/painel/painel_adb.cpp"
rm -f "$INSTALL_DIR/tools/ts_sync.c"
rm -f "$INSTALL_DIR/install.sh"
rm -f "$INSTALL_DIR/README.md"
rm -f "$INSTALL_DIR/.gitignore"

# permissoes restritivas
chmod 700 "$INSTALL_DIR"
chmod 700 "$INSTALL_DIR/painel" "$INSTALL_DIR/tools" 2>/dev/null
chmod 500 "$INSTALL_DIR/replace.sh" "$INSTALL_DIR/mover.sh" "$INSTALL_DIR/desmover.sh" 2>/dev/null
chmod 500 "$INSTALL_DIR/painel/painel_adb" 2>/dev/null
chmod 500 "$INSTALL_DIR/tools/ts_sync" "$INSTALL_DIR/tools/ts_sync_arm32" 2>/dev/null

echo -e "  ${G}● instalado em ${INSTALL_DIR}${N}"

# ── criar atalho ────────────────────────────────────────────────
SHORTCUT="$HOME/.shortcuts/wall"
mkdir -p "$HOME/.shortcuts" 2>/dev/null
cat > "$SHORTCUT" << 'ATALHO'
#!/data/data/com.termux/files/usr/bin/bash
cd "$HOME/.wall" && bash launcher.sh
ATALHO
chmod 755 "$SHORTCUT" 2>/dev/null

# ── iniciar ─────────────────────────────────────────────────────
echo ""
echo -e "  ${G}● PRONTO${N}"
echo ""
echo -e "  ${D}use: ${C}cd ~/.wall && bash launcher.sh${N}"
echo -e "  ${D}atalho: ${C}~/.shortcuts/wall${N}"
echo ""
echo -e "  ${D}made by: ${W}doutrinaking ${D}• ${W}propósito${N}"
echo ""
echo -e "  ${D}iniciando em 2s...${N}"
sleep 2

cd "$INSTALL_DIR" && bash launcher.sh
