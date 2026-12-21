#!/usr/bin/env bash
# Pruebas del bootstrap de pywal y del preset ampliado:
#   - seed_pywal: siembra current_theme/current_mode y llama a bootstrap-pywal.sh
#   - bootstrap-pywal.sh: fallbacks sin imagen, con imagen y modo --no-image
#   - apply_lucid_preset: claves de barra isla, glass y OLED
#   - configure_shell: chsh idempotente
set -Eeuo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

FAKE="${WORK_ROOT}/home-bootstrap"
LOG="${WORK_ROOT}/bootstrap.log"

cargar_installer
instalar_stubs

# REAL_USER/REAL_HOME los consume install.sh; ver lib.sh.
# shellcheck disable=SC2034
check_distro()        { :; }
# shellcheck disable=SC2034
detect_aur_helper()   { AUR_HELPER=yay; }
# shellcheck disable=SC2034
resolve_real_user()   { REAL_USER="$(id -un)"; REAL_HOME="${FAKE}"; }
# El resto de pasos no intervienen aquí
# shellcheck disable=SC2034
install_deps()        { :; }
# shellcheck disable=SC2034
configure_lucid()     { :; }
# shellcheck disable=SC2034
apply_dotfiles()      { :; }
# shellcheck disable=SC2034
configure_monitor()   { :; }
# shellcheck disable=SC2034
configure_input()     { :; }
# shellcheck disable=SC2034
configure_dictation() { :; }
# shellcheck disable=SC2034
enable_services()     { :; }
# shellcheck disable=SC2034
configure_sddm_sync() { :; }

# Stubs de las herramientas que los scripts de wal podrían invocar
wal()      { echo "wal-stub" > "${FAKE}/.cache/wal/.stub"; }
matugen()  { :; }
hyprctl()  { :; }
pkill()    { :; }
kitty()    { :; }
pywalfox() { :; }
export -f wal matugen hyprctl pkill kitty pywalfox 2>/dev/null || true

fallas=0
check() {
    local desc="$1" expected="$2" actual="$3"
    if [[ "${expected}" == "${actual}" ]]; then
        echo "  OK    ${desc}"
    else
        echo "  FALLA ${desc} (esperado: ${expected}; actual: ${actual})"
        fallas=$((fallas + 1))
    fi
}
# check_cmd <comando> <desc>: corre el comando y compara su estado de salida
check_cmd() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then
        echo "  OK    ${desc}"
    else
        echo "  FALLA ${desc}"
        fallas=$((fallas + 1))
    fi
}

# ── bootstrap-pywal.sh sin imagen ────────────────────────────────────────────
DOTS_REAL="${DOTS_REAL:-/home/joshua/Downloads/.config}"

preparar_bootstrap_home() {
    local home="$1"
    rm -rf "${home}"
    mkdir -p "${home}/.config" "${home}/.cache" "${home}/Pictures/wallpapers/1440p"
    # árbol mínimo: wal + hypr/scheme/default.lua + configs con include
    [[ -d "${DOTS_REAL}/wal" ]] || die "no se encontró el repo de dotfiles en ${DOTS_REAL}"
    cp -a "${DOTS_REAL}/wal" "${home}/.config/"
}

# El repo de dotfiles real puede no estar junto al instalador; en ese caso
# generamos un scheme/default.lua mínimo en el home falso.
FIXTURE_SCHEME="${FAKE}/.config/hypr/scheme/default.lua"
preparar_scheme() {
    mkdir -p "$(dirname "${FIXTURE_SCHEME}")"
    cat > "${FIXTURE_SCHEME}" <<'LUA'
return {
    background = "131317",
    onSurface = "e5e1e7",
    term0 = "353434",
    term1 = "ac73ff",
    term2 = "44def5",
    term3 = "ffdcf2",
    term4 = "99aad8",
    term5 = "b49fea",
    term6 = "9dceff",
    term7 = "e8d3de",
    term8 = "ac9fa9",
    term9 = "c093ff",
    term10 = "89ecff",
    term11 = "fff0f6",
    term12 = "b5c1dd",
    term13 = "c9b5f4",
    term14 = "bae0ff",
    term15 = "ffffff",
}
LUA
}

# ── 1. Sin imagen: fallbacks + estado ────────────────────────────────────────
preparar_bootstrap_home "${FAKE}"
preparar_scheme
mkdir -p "${FAKE}/.config/fastfetch" "${FAKE}/.config/kitty"
# gen_fastfetch falso: solo escribe config.jsonc
cat > "${FAKE}/.config/fastfetch/gen_fastfetch.sh" <<'SH'
#!/usr/bin/env bash
echo '{}' > "${FASTFETCH_CONFIG:-$HOME/.config/fastfetch/config.jsonc}"
SH
chmod +x "${FAKE}/.config/fastfetch/gen_fastfetch.sh"
printf 'include ~/.cache/wal/colors-kitty.conf\ninclude ./lucid-glass.conf\n' \
    > "${FAKE}/.config/kitty/kitty.conf"

env -i HOME="${FAKE}" PATH="${PATH}" bash \
    "${FAKE}/.config/wal/bin/bootstrap-pywal.sh" >"${LOG}" 2>&1
check "bootstrap sin imagen termina sin error" 0 "$?"

check_cmd "siembra current_theme=pywal" grep -q "pywal" "${FAKE}/.cache/current_theme"
check "siembra current_mode=dark" "dark" "$(cat "${FAKE}/.cache/current_mode")"

check_cmd "fallback de kitty escrito" test -s "${FAKE}/.cache/wal/colors-kitty.conf"
check_cmd "fallback de foot con sección colors-dark" grep -q "colors-dark" "${FAKE}/.config/foot/colors-pywal.ini"
check_cmd "fallback de fuzzel escrito" test -s "${FAKE}/.config/fuzzel/colors-pywal.ini"
check_cmd "fallback de cava escrito" test -s "${FAKE}/.config/cava/config"
check_cmd "fallback de btop escrito" test -s "${FAKE}/.config/btop/themes/pywal.theme"
check_cmd "fallback de kitty/lucid-glass.conf escrito" test -s "${FAKE}/.config/kitty/lucid-glass.conf"
check_cmd "fallback de qt6ct colors escrito" test -s "${FAKE}/.config/qt6ct/colors/lucid.conf"
check_cmd "fallback de gtk-3.0 colors.css escrito" test -s "${FAKE}/.config/gtk-3.0/colors.css"
check_cmd "fallback de gtk-4.0 colors.css escrito" test -s "${FAKE}/.config/gtk-4.0/colors.css"
check_cmd "fastfetch config.jsonc generado" test -s "${FAKE}/.config/fastfetch/config.jsonc"
check_cmd "fallback usa los colores de scheme/default.lua" grep -q "background=131317" "${FAKE}/.config/fuzzel/colors-pywal.ini"

# Idempotente: segunda pasada no borra ni rompe
env -i HOME="${FAKE}" PATH="${PATH}" bash \
    "${FAKE}/.config/wal/bin/bootstrap-pywal.sh" >"${LOG}" 2>&1
check "bootstrap es idempotente (2ª pasada sin error)" 0 "$?"

check_cmd "2ª pasada conserva el fallback de fuzzel" grep -q "background=131317" "${FAKE}/.config/fuzzel/colors-pywal.ini"

# ── 2. Con imagen: wal + estado de wallpaper ────────────────────────────────
if command -v magick >/dev/null 2>&1 || command -v convert >/dev/null 2>&1; then
    if command -v magick >/dev/null 2>&1; then
        magick -size 8x8 gradient:red-blue "${FAKE}/Pictures/wallpapers/1440p/test.png"
    else
        convert -size 8x8 gradient:red-blue "${FAKE}/Pictures/wallpapers/1440p/test.png"
    fi
    # wal stub ya exportado arriba; el bootstrap lo encuentra en PATH del test
    env -i HOME="${FAKE}" PATH="${PATH}" bash \
        "${FAKE}/.config/wal/bin/bootstrap-pywal.sh" >"${LOG}" 2>&1
    check "bootstrap con imagen termina sin error" 0 "$?"

    check_cmd "guarda current_wallpaper" grep -q "wallpapers/1440p/test.png" "${FAKE}/.cache/current_wallpaper"
    check_cmd "guarda last-media para --restore" grep -q "wallpapers/1440p/test.png" "${FAKE}/.cache/wal/last-media"
    check_cmd "no deja current_live_wallpaper con imagen estática" test ! -e "${FAKE}/.cache/current_live_wallpaper"
else
    echo "  OMIT  bootstrap con imagen (no hay magick/convert)"
fi

# ── 3. seed_pywal del instalador llama al bootstrap ─────────────────────────
rm -f "${FAKE}/.cache/current_theme"
# shellcheck disable=SC2034
CONFIG_DIR="${FAKE}/.config"
# las consume seed_pywal (set -u del instalador las exige definidas)
# shellcheck disable=SC2034
REAL_USER="$(id -un)"
# shellcheck disable=SC2034
REAL_HOME="${FAKE}"
seed_pywal >"${LOG}" 2>&1
check "seed_pywal termina sin error" 0 "$?"

check_cmd "seed_pywal siembra el tema pywal" grep -q "pywal" "${FAKE}/.cache/current_theme"

# ── 4. configure_shell ──────────────────────────────────────────────────────
# chsh real no se puede en tests; sudo está stubbeado en lib.sh
configure_shell >"${LOG}" 2>&1
check "configure_shell termina sin error" 0 "$?"

check_cmd "configure_shell menciona fish" grep -q "fish" "${LOG}"

# Segunda pasada: idempotente
configure_shell >"${LOG}" 2>&1
check "configure_shell idempotente" 0 "$?"

# ── 5. Preset Lucid ampliado ────────────────────────────────────────────────
mkdir -p "${FAKE}/.config/quickshell/lucidprefs" "${FAKE}/.config/quickshell/lucidwidgets"
echo '{}' > "${FAKE}/.config/quickshell/lucidprefs/prefs.json"
echo '{"instances": ["x"]}' > "${FAKE}/.config/quickshell/lucidwidgets/widgets.json"
# shellcheck disable=SC2034
CONFIG_DIR="${FAKE}/.config"
apply_lucid_preset >"${LOG}" 2>&1
check "apply_lucid_preset termina sin error" 0 "$?"

python3 - "${FAKE}/.config/quickshell/lucidprefs/prefs.json" <<'PY'
import json, sys
p = json.load(open(sys.argv[1]))
esperadas = {
    "barEnabled": True, "barAutoHide": True, "barHoverOpen": True,
    "barStyle": "island", "barPosition": "top", "barHeight": 35,
    "barTopMargin": 17, "barSideMargin": 28, "barSpacing": 8,
    "barZoneGap": 26, "barFullCorner": 40, "barNotchEdge": True,
    "barContentScale": 1.05, "barHoverGrow": 4, "barMotionScale": 1.35,
    "barJoinDividers": True, "uiScale": 1.05, "fontFamily": "Google Sans",
    "glassApps": "vscodium", "glassValues": "vscodium=0.9",
    "dockEnabled": False, "widgetsEnabled": False, "desktopIcons": False,
    "envLegacyCursor": True, "envCursorTheme": "Bibata-Modern-Ice",
}
malas = [k for k, v in esperadas.items() if p.get(k) != v]
if malas:
    print("claves incorrectas:", malas)
    sys.exit(1)
# el preset no debe fijar monitor ni ubicación (eso es trabajo de configure_monitor)
prohibidas = [k for k in p if "monitor" in k.lower() or "location" in k.lower()]
if prohibidas:
    print("claves de monitor/ubicación no deben fijarse:", prohibidas)
    sys.exit(1)
PY
check "preset OLED con claves de barra isla, glass, fuentes y cursor" 0 "$?"

python3 -c "
import json
w = json.load(open('${FAKE}/.config/quickshell/lucidwidgets/widgets.json'))
assert w['instances'] == [], 'widgets no vaciados'
"
check "widgets.json vaciado por el preset" 0 "$?"

echo ""
echo "BOOTSTRAP: ${fallas} fallas"
[[ ${fallas} -eq 0 ]]
