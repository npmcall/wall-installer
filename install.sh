#!/data/data/com.termux/files/usr/bin/bash
# install.sh — bootstrap do LEAKS WALL-REMOTE
# O usuario roda: curl -sL URL | bash
set -u

R='\033[0;31m'  G='\033[0;32m'  Y='\033[0;33m'  C='\033[0;36m'
W='\033[1;37m'  D='\033[0;90m'  N='\033[0m'  P='\033[0;90m'  PB='\033[1;37m'
PD='\033[38;2;88;28;135m'  PG='\033[38;2;192;132;252m'

INSTALL_DIR="$HOME/.wall"
API_URL="https://engaging-eye-bufing-savings.trycloudflare.com"

clear
echo ""
echo -e "  ${P}┌──────────────────────────────────────┐${N}"
echo -e "  ${P}│                                      │${N}"
echo -e "  ${P}│   ${PB}  LEAKS WALL-REMOTE${P}                 │${N}"
echo -e "  ${P}│   ${D}  instalador${P}                    │${N}"
echo -e "  ${P}│                                      │${N}"
echo -e "  ${P}└──────────────────────────────────────┘${N}"
echo ""

# ── check dependencias — auto-instala o que faltar ──────────────
missing=""
for cmd in curl g++ gcc adb perl openssl; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        missing="$missing $cmd"
    fi
done
if [ -n "$missing" ]; then
    echo -e "  ${D}instalando dependencias:${missing}${N}"
    # mapeia ferramenta -> pacote termux
    pkgs=""
    for c in $missing; do
        case "$c" in
            g++|gcc) pkgs="$pkgs clang" ;;
            adb)     pkgs="$pkgs android-tools" ;;
            openssl) pkgs="$pkgs openssl-tool" ;;
            *)       pkgs="$pkgs $c" ;;
        esac
    done
    # deduplica (g++ e gcc ambos mapeiam pra clang)
    pkgs="$(printf '%s\n' $pkgs | awk '!seen[$0]++' | tr '\n' ' ')"
    # atualiza repos antes de instalar (senao pkg install falha com 404 em repos velhos)
    pkg update -y >/dev/null 2>&1 || true
    INSTALL_LOG="$(mktemp)"
    if ! pkg install -y $pkgs >"$INSTALL_LOG" 2>&1; then
        echo -e "  ${R}erro ao instalar:${N}"
        tail -10 "$INSTALL_LOG"
        echo ""
        echo -e "  ${D}rode manualmente:${N}"
        echo -e "  ${D}  pkg update && pkg install -y $pkgs${N}"
        rm -f "$INSTALL_LOG"
        exit 1
    fi
    rm -f "$INSTALL_LOG"
    for cmd in $missing; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            echo -e "  ${R}dependencia ainda faltando: $cmd${N}"; exit 1
        fi
    done
    echo -e "  ${G}deps ok${N}"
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
    hwid="$(printf '%s' "$raw" | md5sum 2>/dev/null | awk '{print $1}' | head -c 32)"
    [ -z "$hwid" ] && hwid="$(printf '%s' "$raw" | sha256sum 2>/dev/null | awk '{print $1}' | head -c 32)"
    mkdir -p "$INSTALL_DIR"
    echo "$hwid" > "$INSTALL_DIR/.hwid"
    echo "$hwid"
}

# ── validar key ─────────────────────────────────────────────────
_do_validate() {
    local url="$1" key="$2" device_id="$3"
    local resp ok msg

    local body="{\"key\":\"${key}\",\"device_id\":\"${device_id}\",\"profile_name\":\"\"}"

    resp="$(curl -s --max-time 12 -X POST "${url}/api/validate" \
        -H "Content-Type: application/json" \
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

    result="$(_do_validate "http://localhost:3000" "$key" "$device_id")"
    [ "$result" = "OK" ] && { echo "OK"; return 0; }
    [ "$result" != "SKIP" ] && { echo "$result"; return 1; }

    result="$(_do_validate "http://127.0.0.1:3000" "$key" "$device_id")"
    [ "$result" = "OK" ] && { echo "OK"; return 0; }
    [ "$result" != "SKIP" ] && { echo "$result"; return 1; }

    result="$(_do_validate "$API_URL" "$key" "$device_id")"
    [ "$result" = "OK" ] && { echo "OK"; return 0; }
    [ "$result" = "SKIP" ] && { echo "FALHA:servidor offline"; return 1; }
    echo "$result"; return 1
}

# ── pedir key ───────────────────────────────────────────────────
HWID="$(get_hwid)"
echo ""

# check key em cache
if [ -f "$INSTALL_DIR/.key_cache" ]; then
    CACHED_KEY="$(cat "$INSTALL_DIR/.key_cache")"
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
            msg="$(echo "$result" | grep '^FALHA:' | cut -d: -f2-)"
            echo -e "  ${R}✕ ${msg:-key invalida}${N}"
        fi
    done
fi

# ── progress bar helper ─────────────────────────────────────────
TOTAL_STEPS=8
CURRENT_STEP=0
draw_progress() {
    CURRENT_STEP=$((CURRENT_STEP + 1))
    local pct=$((CURRENT_STEP * 100 / TOTAL_STEPS))
    local filled=$((pct / 5))
    local empty=$((20 - filled))
    local bar=""
    local i=0
    while [ $i -lt $filled ]; do bar="${bar}█"; i=$((i+1)); done
    i=0
    while [ $i -lt $empty ]; do bar="${bar}░"; i=$((i+1)); done
    printf "\r  ${PB}terminando install...${N} ${PD}[${PG}%s${PD}]${N} ${PB}%3d%%${N}" "$bar" "$pct"
}

# ── baixar projeto ──────────────────────────────────────────────
echo ""
draw_progress  # 1/8 — 12%

TMP_TAR="$(mktemp)"
DL_BODY="{\"key\":\"${INPUT_KEY}\",\"device_id\":\"${HWID}\"}"

HTTP_CODE=""
for DL_URL in "http://localhost:3000" "http://127.0.0.1:3000" "$API_URL"; do
    HTTP_CODE="$(curl -sS -w '%{http_code}' -L --max-time 60 -o "$TMP_TAR" \
        -X POST "${DL_URL}/api/download" \
        -H "Content-Type: application/json" \
        -d "$DL_BODY" 2>/dev/null)" || true
    [ "$HTTP_CODE" = "200" ] && [ -s "$TMP_TAR" ] && break
done

if [ "$HTTP_CODE" != "200" ] || [ ! -s "$TMP_TAR" ]; then
    echo ""
    echo -e "  ${R}erro na instalacao${N}"
    rm -f "$TMP_TAR"
    exit 1
fi

draw_progress  # 2/8 — 25%

# ── extrair ─────────────────────────────────────────────────────
rm -rf "$INSTALL_DIR/painel" "$INSTALL_DIR/tools" "$INSTALL_DIR/storage" \
       "$INSTALL_DIR/replace.sh" "$INSTALL_DIR/mover.sh" "$INSTALL_DIR/desmover.sh"

mkdir -p "$INSTALL_DIR"
tar -xzf "$TMP_TAR" -C "$INSTALL_DIR" 2>/dev/null
rm -f "$TMP_TAR"

# ── flatten: se veio dentro de uma subpasta wall-remote-*/ move pra fora
INNER="$(find "$INSTALL_DIR" -maxdepth 1 -type d -name 'wall-remote-*' | head -1)"
if [ -n "$INNER" ] && [ -d "$INNER" ]; then
    # shellcheck disable=SC2010
    for item in "$INNER"/* "$INNER"/.[!.]*; do
        [ -e "$item" ] || continue
        mv -f "$item" "$INSTALL_DIR/" 2>/dev/null || true
    done
    rmdir "$INNER" 2>/dev/null || rm -rf "$INNER"
fi

draw_progress  # 3/8 — 37%

# ── limpar desnecessarios ──────────────────────────────────────
rm -f "$INSTALL_DIR/install.sh"
rm -f "$INSTALL_DIR/README.md"
rm -f "$INSTALL_DIR/.gitignore"
rm -f "$INSTALL_DIR/painel/painel_adb"

draw_progress  # 4/8 — 50%

# ── permissoes ─────────────────────────────────────────────────
chmod 700 "$INSTALL_DIR"
chmod 700 "$INSTALL_DIR/painel" "$INSTALL_DIR/tools" 2>/dev/null
chmod 500 "$INSTALL_DIR/replace.sh" "$INSTALL_DIR/mover.sh" "$INSTALL_DIR/desmover.sh" 2>/dev/null
chmod 500 "$INSTALL_DIR/painel/painel_adb" 2>/dev/null
chmod 500 "$INSTALL_DIR/tools/ts_sync" "$INSTALL_DIR/tools/ts_sync_arm32" 2>/dev/null

draw_progress  # 5/8 — 62%

# ── compilar ───────────────────────────────────────────────────
BUILD_LOG="$INSTALL_DIR/.build.log"
if ! g++ -std=c++17 -O2 -pthread \
    "$INSTALL_DIR/painel/painel_adb.cpp" \
    -o "$INSTALL_DIR/painel/painel_adb" 2>"$BUILD_LOG"; then
    echo ""
    echo -e "  ${R}erro na compilacao${N}"
    echo -e "  ${D}detalhes:${N}"
    tail -20 "$BUILD_LOG" 2>/dev/null
    echo ""
    echo -e "  ${D}rode manualmente pra ver: g++ -std=c++17 -O2 -pthread $INSTALL_DIR/painel/painel_adb.cpp -o /tmp/test${N}"
    exit 1
fi
rm -f "$INSTALL_DIR/painel/painel_adb.cpp" "$BUILD_LOG"

draw_progress  # 6/8 — 75%

if [ -f "$INSTALL_DIR/tools/ts_sync.c" ]; then
    if gcc -O2 -o "$INSTALL_DIR/tools/ts_sync" "$INSTALL_DIR/tools/ts_sync.c" 2>/dev/null; then
        rm -f "$INSTALL_DIR/tools/ts_sync.c"
    fi
    rm -f "$INSTALL_DIR/tools/ts_sync_arm32"
fi

for bin in tcp_reset prop_clean log_nuke verify_clean; do
    src="$INSTALL_DIR/tools/${bin}.c"
    if [ -f "$src" ]; then
        if gcc -O2 -o "$INSTALL_DIR/tools/$bin" "$src" 2>/dev/null; then
            rm -f "$src"
            chmod 500 "$INSTALL_DIR/tools/$bin" 2>/dev/null
        fi
    fi
done

draw_progress  # 7/8 — 87%

# ── atalho ─────────────────────────────────────────────────────
SHORTCUT="$HOME/.shortcuts/wall"
mkdir -p "$HOME/.shortcuts" 2>/dev/null
cat > "$SHORTCUT" << 'ATALHO'
#!/data/data/com.termux/files/usr/bin/bash
cd "$HOME/.wall" && bash launcher.sh
ATALHO
chmod 755 "$SHORTCUT" 2>/dev/null

draw_progress  # 8/8 — 100%

# ── iniciar ─────────────────────────────────────────────────────
echo ""
echo ""
echo -e "  ${G}● PRONTO${N}"
echo ""
echo -e "  ${D}discord.gg/leaksclient${N}"
echo ""
sleep 1

cd "$INSTALL_DIR" && bash launcher.sh
