#!/data/data/com.termux/files/usr/bin/bash
# install.sh — bootstrap do LEAKS WALL-REMOTE
# uso: curl -sL URL -o /tmp/w.sh && bash /tmp/w.sh
set -u

# ── verificar stdin interativo ──────────────────────────────────
if [ ! -t 0 ]; then
    echo ""
    echo "  use: curl -sL URL -o /tmp/w.sh && bash /tmp/w.sh"
    echo ""
    exit 1
fi

R='\033[0;31m'  G='\033[0;32m'  Y='\033[0;33m'  C='\033[0;36m'
W='\033[1;37m'  D='\033[0;90m'  N='\033[0m'

INSTALL_DIR="$HOME/.wall"
_H1="NWU1NDhjNWUyMGRkNzJlNDMwZGNjNjEw"
_H2="Y2UwMjAzMjU5OGU4NzE3MTJiYzM4OTUy"
_H3="NmQ1MDNhOGQxYzlmNDE0ZQ=="
HMAC_SECRET="$(printf '%s' "${_H1}${_H2}${_H3}" | base64 -d 2>/dev/null)"
API_URL=""

clear
echo ""
echo -e "  ${D}┌──────────────────────────────────────┐${N}"
echo -e "  ${D}│                                      │${N}"
echo -e "  ${D}│   ${W}  LEAKS WALL-REMOTE${D}                │${N}"
echo -e "  ${D}│   ${D}  instalador${D}                    │${N}"
echo -e "  ${D}│                                      │${N}"
echo -e "  ${D}└──────────────────────────────────────┘${N}"
echo ""

# ── instalar dependencias automaticamente ───────────────────────
PKGS=""
command -v curl >/dev/null 2>&1 || PKGS="$PKGS curl"
command -v openssl >/dev/null 2>&1 || PKGS="$PKGS openssl-tool"
command -v g++ >/dev/null 2>&1 || PKGS="$PKGS clang"
command -v adb >/dev/null 2>&1 || PKGS="$PKGS android-tools"

if [ -n "$PKGS" ]; then
    echo -e "  ${Y}instalando dependencias:${N}$PKGS"
    echo ""
    pkg update -y -q 2>/dev/null
    pkg install -y $PKGS 2>&1 | grep -E 'Setting up|already the newest' || true
    echo ""

    # verificar se tudo instalou
    missing=""
    command -v curl >/dev/null 2>&1 || missing="$missing curl"
    command -v openssl >/dev/null 2>&1 || missing="$missing openssl-tool"
    command -v g++ >/dev/null 2>&1 || missing="$missing clang"
    command -v adb >/dev/null 2>&1 || missing="$missing android-tools"
    if [ -n "$missing" ]; then
        echo -e "  ${R}falha ao instalar:${N}$missing"
        echo -e "  ${D}tente manualmente: pkg install$missing${N}"
        exit 1
    fi
    echo -e "  ${G}● dependencias ok${N}"
    echo ""
fi

# ── pedir URL do tunnel ────────────────────────────────────────
if [ -f "$INSTALL_DIR/.api_url" ]; then
    API_URL="$(cat "$INSTALL_DIR/.api_url" | tr -d '\r\n ')"
fi
if [ -z "$API_URL" ]; then
    echo -e "  ${W}COLE A URL DO SERVIDOR${N}"
    echo -e "  ${D}(URL do tunnel cloudflare que o bot gerou)${N}"
    echo ""
    echo -ne "  ${C}URL: ${N}"
    read -r API_URL || { echo -e "\n  ${R}erro: stdin fechado${N}"; exit 1; }
    API_URL="$(echo "$API_URL" | sed 's|/$||' | tr -d '\r\n ')"
    if [ -z "$API_URL" ]; then
        echo -e "  ${R}URL vazia — saindo${N}"
        exit 1
    fi
    mkdir -p "$INSTALL_DIR"
    echo "$API_URL" > "$INSTALL_DIR/.api_url"
    echo ""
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
validate_key() {
    local key="$1" device_id="$2"
    local ts body sig resp ok msg

    ts="$(date +%s)000"
    body="{\"key\":\"${key}\",\"device_id\":\"${device_id}\",\"profile_name\":\"\"}"
    sig="$(printf '%s' "${ts}|${body}" | openssl dgst -sha256 -hmac "$HMAC_SECRET" 2>/dev/null | sed 's/^.* //')"

    local attempt=0 resp=""
    while [ $attempt -lt 3 ]; do
        attempt=$((attempt + 1))
        resp="$(curl -sS --max-time 10 -X POST "${API_URL}/api/validate" \
            -H "Content-Type: application/json" \
            -H "X-Signature: $sig" \
            -H "X-Timestamp: $ts" \
            -d "$body" 2>&1)" || true
        if [ -n "$resp" ]; then
            if echo "$resp" | grep -q '<html' 2>/dev/null; then
                resp=""; [ $attempt -lt 3 ] && sleep 2; continue
            fi
            break
        fi
        [ $attempt -lt 3 ] && sleep 2
    done

    if [ -z "$resp" ]; then
        echo "ERRO"
        return 1
    fi

    ok="$(echo "$resp" | grep -o '"ok":[a-z]*' | head -1 | cut -d: -f2)"
    msg="$(echo "$resp" | grep -o '"message":"[^"]*"' | head -1 | sed 's/"message":"//;s/"//')"

    if [ "$ok" = "true" ]; then
        echo "OK"
        return 0
    else
        echo "FALHA:${msg:-key invalida}"
        return 1
    fi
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
    _tries=0
    while true; do
        echo ""
        echo -e "  ${W}INSIRA SUA KEY${N}"
        echo ""
        echo -ne "  ${C}KEY: ${N}"
        read -r INPUT_KEY || { echo -e "\n  ${R}erro: stdin fechado${N}"; exit 1; }

        if [ -z "$INPUT_KEY" ]; then
            _tries=$((_tries + 1))
            if [ "$_tries" -ge 3 ]; then
                echo -e "  ${R}saindo — nenhuma key inserida${N}"
                exit 1
            fi
            continue
        fi
        _tries=0
        INPUT_KEY="$(echo "$INPUT_KEY" | tr -d ' ')"

        echo -e "  ${D}validando...${N}"
        result="$(validate_key "$INPUT_KEY" "$HWID")"
        if echo "$result" | grep -q "^OK$"; then
            echo -e "  ${G}● KEY ATIVADA${N}"
            mkdir -p "$INSTALL_DIR"
            echo "$INPUT_KEY" > "$INSTALL_DIR/.key_cache"
            break
        else
            msg="$(echo "$result" | grep '^FALHA:' | cut -d: -f2-)"
            echo -e "  ${R}✕ ${msg:-key invalida}${N}"
        fi
    done
fi

# ── baixar projeto ──────────────────────────────────────────────
echo ""
echo -e "  ${D}baixando...${N}"

TMP_TAR="$(mktemp)"
_dl_ok=0
for _dl_try in 1 2 3 4 5; do
    dl_ts="$(date +%s)000"
    dl_body="{\"key\":\"${INPUT_KEY}\",\"device_id\":\"${HWID}\"}"
    dl_sig="$(printf '%s' "${dl_ts}|${dl_body}" | openssl dgst -sha256 -hmac "$HMAC_SECRET" 2>/dev/null | sed 's/^.* //')"

    HTTP_CODE="$(curl -sS -w '%{http_code}' --max-time 300 -o "$TMP_TAR" \
        -X POST "${API_URL}/api/download" \
        -H "Content-Type: application/json" \
        -H "X-Signature: $dl_sig" \
        -H "X-Timestamp: $dl_ts" \
        -d "$dl_body" 2>/dev/null)"

    TAR_SIZE="$(wc -c < "$TMP_TAR" 2>/dev/null || echo 0)"

    if [ "$HTTP_CODE" = "200" ] && [ "$TAR_SIZE" -gt 50000 ]; then
        _dl_ok=1
        break
    fi

    # 503 = cache sendo baixado no servidor, esperar e tentar de novo
    if [ "$HTTP_CODE" = "503" ] && [ "$_dl_try" -lt 5 ]; then
        echo -e "  ${Y}servidor preparando cache... aguarde (tentativa $_dl_try/5)${N}"
        sleep 30
        continue
    fi

    # outro erro — sair
    break
done

if [ "$_dl_ok" != "1" ]; then
    echo -e "  ${R}erro ao baixar (HTTP $HTTP_CODE, ${TAR_SIZE} bytes)${N}"
    if [ "$TAR_SIZE" -lt 1000 ] && [ -f "$TMP_TAR" ]; then
        echo -e "  ${D}resposta: $(head -c 200 "$TMP_TAR")${N}"
    fi
    rm -f "$TMP_TAR"
    exit 1
fi

echo -e "  ${G}● download ok ($(( TAR_SIZE / 1024 / 1024 )) MB)${N}"

# ── extrair ─────────────────────────────────────────────────────
echo -e "  ${D}instalando...${N}"

rm -rf "$INSTALL_DIR/painel" "$INSTALL_DIR/tools" "$INSTALL_DIR/storage" \
       "$INSTALL_DIR/replace.sh" "$INSTALL_DIR/launcher.sh"

mkdir -p "$INSTALL_DIR"

# extrair direto em INSTALL_DIR
if ! tar -xzf "$TMP_TAR" -C "$INSTALL_DIR" 2>/dev/null; then
    echo -e "  ${R}erro ao extrair tar${N}"
    rm -f "$TMP_TAR"
    exit 1
fi
rm -f "$TMP_TAR"

# GitHub tar tem pasta raiz (wall-remote-main/) — mover pra cima
INNER="$(ls -d "$INSTALL_DIR"/wall-remote-* 2>/dev/null | head -1)"
if [ -n "$INNER" ] && [ -d "$INNER" ]; then
    mv "$INNER"/* "$INSTALL_DIR/" 2>/dev/null
    mv "$INNER"/.[!.]* "$INSTALL_DIR/" 2>/dev/null
    rmdir "$INNER" 2>/dev/null
fi

# verificar se launcher.sh existe
if [ ! -f "$INSTALL_DIR/launcher.sh" ]; then
    echo -e "  ${R}erro: launcher.sh nao encontrado${N}"
    echo -e "  ${D}conteudo:${N}"
    ls -la "$INSTALL_DIR/" 2>/dev/null
    exit 1
fi

# remover lixo do repo
rm -f "$INSTALL_DIR/install.sh"
rm -f "$INSTALL_DIR/README.md"
rm -f "$INSTALL_DIR/.gitignore"
rm -rf "$INSTALL_DIR/.git" 2>/dev/null
rm -f "$INSTALL_DIR/mover.sh" "$INSTALL_DIR/desmover.sh" 2>/dev/null

# salvar URL da API para o launcher usar
echo "$API_URL" > "$INSTALL_DIR/.api_url"

# compilar painel para ARM no device
if [ -f "$INSTALL_DIR/painel/painel_adb.cpp" ]; then
    echo -e "  ${D}compilando para ARM...${N}"
    if g++ -std=c++17 -O2 -pthread \
        "$INSTALL_DIR/painel/painel_adb.cpp" \
        -o "$INSTALL_DIR/painel/painel_adb" 2>/dev/null; then
        echo -e "  ${G}● compilado${N}"
    else
        echo -e "  ${R}erro ao compilar — verifique g++${N}"
        rm -f "$TMP_TAR"
        exit 1
    fi
fi

# deletar toda source (protecao — so binarios ficam)
rm -f "$INSTALL_DIR/painel/painel_adb.cpp"
rm -f "$INSTALL_DIR/tools/ts_sync.c"

# permissoes restritivas
chmod 700 "$INSTALL_DIR"
chmod 700 "$INSTALL_DIR/painel" "$INSTALL_DIR/tools" 2>/dev/null
chmod 500 "$INSTALL_DIR/replace.sh" "$INSTALL_DIR/launcher.sh" 2>/dev/null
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
