#!/data/data/com.termux/files/usr/bin/bash
# install.sh — bootstrap minimo
# baixa o loader do servidor e executa
set -u

if [ ! -t 0 ]; then
    echo "  use: curl -sL URL -o ~/w.sh && bash ~/w.sh"
    exit 1
fi

R='\033[0;31m' G='\033[0;32m' Y='\033[0;33m' C='\033[0;36m'
W='\033[1;37m' D='\033[0;90m' N='\033[0m'

clear
echo ""
echo -e "  ${D}┌──────────────────────────────────────┐${N}"
echo -e "  ${D}│                                      │${N}"
echo -e "  ${D}│   ${W}  LEAKS WALL-REMOTE${D}                │${N}"
echo -e "  ${D}│   ${D}  instalador${D}                    │${N}"
echo -e "  ${D}│                                      │${N}"
echo -e "  ${D}└──────────────────────────────────────┘${N}"
echo ""

# deps minimas
command -v curl >/dev/null 2>&1 || { pkg install -y curl 2>/dev/null; }

# pegar URL do servidor
API_URL=""
if [ -f "$HOME/.wall/.api_url" ]; then
    API_URL="$(cat "$HOME/.wall/.api_url" | tr -d '\r\n ')"
fi
if [ -z "$API_URL" ]; then
    echo -e "  ${W}COLE A URL DO SERVIDOR${N}"
    echo -e "  ${D}(URL do tunnel cloudflare)${N}"
    echo ""
    echo -ne "  ${C}URL: ${N}"
    read -r API_URL || exit 1
    API_URL="$(echo "$API_URL" | sed 's|/$||' | tr -d '\r\n ')"
    [ -z "$API_URL" ] && { echo -e "  ${R}URL vazia${N}"; exit 1; }
    mkdir -p "$HOME/.wall"
    echo "$API_URL" > "$HOME/.wall/.api_url"
fi

# baixar loader do servidor
echo ""
echo -e "  ${D}conectando...${N}"
LOADER="$HOME/.wall_loader_$$.sh"
HTTP_CODE="$(curl -sS -w '%{http_code}' --max-time 15 -o "$LOADER" "${API_URL}/api/loader" 2>/dev/null)"

if [ "$HTTP_CODE" != "200" ] || [ ! -s "$LOADER" ]; then
    echo -e "  ${R}erro ao conectar (HTTP $HTTP_CODE)${N}"
    echo -e "  ${D}verifique se o bot esta online e a URL esta correta${N}"
    echo ""
    echo -e "  ${Y}[U] trocar URL${N}"
    echo -ne "  ${C}> ${N}"
    read -r _r || true
    if [ "$_r" = "U" ] || [ "$_r" = "u" ]; then
        rm -f "$HOME/.wall/.api_url"
        rm -f "$LOADER"
        exec bash "$0"
    fi
    rm -f "$LOADER"
    exit 1
fi

# executar loader e auto-deletar
chmod 700 "$LOADER"
bash "$LOADER" "$API_URL"
_exit=$?
rm -f "$LOADER"
exit $_exit
