#!/usr/bin/env bash
# =============================================================================
#  install.sh — Hyprland / Lucid + dotfiles personales
#  Compatible con: Arch / CachyOS / Manjaro
#
#  Qué hace este script, en orden:
#    1. Verifica distro y herramientas necesarias (git, curl, yay/paru)
#    2. Instala dependencias del sistema (pacman + AUR)
#    3. Instala Lucid (shell de Quickshell) con su instalador oficial
#    4. Aplica dotfiles personales encima de Lucid con rsync
#    5. Aplica el preset OLED de Lucid (sin dock/widgets/iconos)
#    6. Configura monitor (mode preferred), layout de teclado y sensibilidad
#    7. Configura dictado por voz (Handy): prompt, hook, vocabulario y atajos
#    8. Pregunta si instalar gaming (Wine, Proton CachyOS, Goverlay, MangoHud, Steam, Heroic)
#    9. Deja fish como shell de login (starship, eza, zoxide… del config.fish)
#   10. Crea ~/Pictures/wallpapers/{1440p,1080p} e inicializa pywal con
#       paleta de fallback (bootstrap-pywal.sh) para que nada nazca sin colores
#   11. Habilita servicios del sistema (sddm, bluetooth, NetworkManager, ufw)
#   12. Configura la sincronización automática de SDDM (wallpaper + colores)
#   13. Genera ~/.config/fastfetch/config.jsonc con la paleta actual
#
#  Uso:
#    chmod +x install.sh && ./install.sh
#    ./install.sh --solo-dictado    # solo (re)configura Handy
#
#  Dictado: la API key de OpenRouter se pega en la GUI de Handy, nunca aquí.
#  Guía completa (prompt y hook incluidos): dictado.md junto a este script.
# =============================================================================

set -euo pipefail

# ── Colores ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

# ── Helpers de output ─────────────────────────────────────────────────────────
info()  { echo -e "${CYAN}${BOLD}[INFO]${RESET}  $*"; }
ok()    { echo -e "${GREEN}${BOLD}[ OK ]${RESET}  $*"; }
warn()  { echo -e "${YELLOW}${BOLD}[WARN]${RESET}  $*"; }
error() { echo -e "${RED}${BOLD}[ERR ]${RESET}  $*" >&2; }
die()   { error "$*"; exit 1; }

ask() {
    echo -en "${BOLD}$1 [s/N]: ${RESET}"
    read -r reply
    [[ "${reply,,}" == "s" || "${reply,,}" == "si" || "${reply,,}" == "sí" ]]
}

# ── Limpieza en caso de interrupción ─────────────────────────────────────────
DOTS_TMP=""
BACKUP_DIR=""
cleanup() {
    if [[ -n "${DOTS_TMP}" && -d "${DOTS_TMP}" ]]; then
        warn "Limpiando archivos temporales..."
        rm -rf "${DOTS_TMP}"
    fi
}
trap cleanup EXIT INT TERM

# ── 0. Verificaciones previas ─────────────────────────────────────────────────

check_not_root() {
    if [[ "${EUID}" -eq 0 ]]; then
        die "No corras el script como root. Usa tu usuario normal; el script pedirá sudo cuando sea necesario."
    fi
}

check_distro() {
    info "Verificando distribución..."
    command -v pacman &>/dev/null || die "Este script requiere pacman (Arch / CachyOS / Manjaro)."
    ok "Distribución compatible detectada."
}

detect_aur_helper() {
    info "Detectando AUR helper..."
    if command -v yay &>/dev/null; then
        AUR_HELPER="yay"
    elif command -v paru &>/dev/null; then
        AUR_HELPER="paru"
    else
        die "No se encontró yay ni paru. Instala uno antes de continuar."
    fi
    ok "AUR helper detectado: ${AUR_HELPER}"
}

check_script_deps() {
    info "Verificando dependencias del script (git, curl, patch)..."
    local missing=()
    for cmd in git curl patch; do
        command -v "$cmd" &>/dev/null || missing+=("$cmd")
    done
    if [[ ${#missing[@]} -gt 0 ]]; then
        warn "Faltan: ${missing[*]}"
        ask "¿Instalarlos con pacman ahora?" || die "Abortado por el usuario."
        sudo pacman -S --needed --noconfirm "${missing[@]}"
    fi
    ok "Dependencias del script presentes."
}

# ── Resolución de usuario real ────────────────────────────────────────────────
# Soporta tanto `sudo ./install.sh` (SUDO_USER disponible)
# como `./install.sh` con sudo interno (SUDO_USER vacío, usamos $USER).
resolve_real_user() {
    REAL_USER="${SUDO_USER:-${USER}}"
    if [[ -z "${REAL_USER}" || "${REAL_USER}" == "root" ]]; then
        die "No se pudo determinar el usuario real. Corre el script como tu usuario normal."
    fi
    REAL_HOME="$(getent passwd "${REAL_USER}" | cut -d: -f6)"
    ok "Usuario real detectado: ${REAL_USER}"
}

# Ejecuta un comando como el usuario real con su HOME/XDG reales, incluso si
# install.sh se lanzó con sudo (evita que wal o Lucid escriban en /root).
run_as_real_user() {
    local home="${REAL_HOME:-${HOME}}"
    local config_dir="${CONFIG_DIR:-${home}/.config}"
    if [[ "$(id -un)" == "${REAL_USER}" ]]; then
        env HOME="${home}" XDG_CONFIG_HOME="${config_dir}" \
            XDG_CACHE_HOME="${home}/.cache" \
            XDG_STATE_HOME="${home}/.local/state" "$@"
    else
        sudo -u "${REAL_USER}" env HOME="${home}" \
            XDG_CONFIG_HOME="${config_dir}" \
            XDG_CACHE_HOME="${home}/.cache" \
            XDG_STATE_HOME="${home}/.local/state" "$@"
    fi
}

# ── 1. Dependencias del sistema ───────────────────────────────────────────────
install_deps() {
    info "Instalando dependencias del sistema..."

    local pacman_pkgs=(

        # Quickshell
        quickshell
        
        # Terminal
        kitty
        alacritty

        # Fuentes
        ttf-meslo-nerd
        ttf-opensans
        awesome-terminal-fonts
        noto-fonts
        noto-fonts-emoji
        noto-fonts-cjk
        # Iconos del side-osd (ligaduras de Material Symbols)
        ttf-material-symbols-variable

        # Audio / Media
        cava
        playerctl
        pavucontrol
        pipewire
        pipewire-alsa
        pipewire-pulse
        wireplumber
        ffnvcodec-headers

        # Brillo (side-osd)
        brightnessctl
        ddcutil

        # Wayland / Display
        rofi
        xdg-desktop-portal-hyprland
        xdg-desktop-portal-gtk
        polkit-gnome

        # Utilidades sistema
        duf
        ripgrep
        aria2
        rsync
        neovim
        btop
        socat
        jq
        v4l-utils
        libnotify

        # Multimedia
        ffmpegthumbnailer
        qt6-multimedia

        # Bluetooth
        bluez
        bluez-utils

        # Red
        networkmanager
        ufw

        # Display manager
        sddm

        # Misc
        uwsm
        wl-clipboard
        wtype
        gtk-layer-shell
        qpwgraph

        # Gamemode
        gamemode

        # Requeridos por hypr/modules/auto-start.lua
        gnome-keyring
        geoclue
        trash-cli
        adw-gtk-theme
        papirus-icon-theme
        hyprpicker
        hypridle
        hyprsunset

        # Requeridos por hypr/hyprland.lua (binds)
        firefox
        qt6ct

        # Terminal y shell personal (fish + starship)
        fish
        starship
        fastfetch
        foot
        fuzzel
        micro
        matugen
        ttf-jetbrains-mono-nerd

        # CLI tools del config.fish
        eza
        zoxide
        direnv
        lazygit
        fzf
        fd
        bat
        fisher

        # watcher de colores pywal + imágenes
        inotify-tools
        imagemagick

        flatpak
    )

    local aur_pkgs=(
        awww
        mpvpaper
        cliphist
        bibata-cursor-theme
        grimblast-git
        pixie-sddm-git
        python-pywal16
        python-pywalfox
        handy-bin
        vscodium-bin
        vscodium-bin-marketplace
    )

    info "  [pacman] Instalando paquetes oficiales..."
    sudo pacman -S --needed --noconfirm "${pacman_pkgs[@]}"

    info "  [${AUR_HELPER}] Instalando paquetes AUR..."
    "${AUR_HELPER}" -S --needed --noconfirm "${aur_pkgs[@]}"

    ok "Dependencias instaladas."
}

# ── 2. Lucid ─────────────────────────────────────────────────────────────────
# Instala Lucid con su instalador oficial. Los dotfiles personales van después y
# mandan: --no-hypr preserva este árbol de Hyprland, --no-look evita que Lucid
# pise kitty/starship/fastfetch/VSCode y --no-sddm deja el login a cargo de la
# sección SDDM de este script. La capa de temas (paleta + apps) sí se instala.

configure_quickshell() {
    info "Verificando quickshell (versión oficial)..."

    if pacman -Q quickshell &>/dev/null; then
        ok "  quickshell ya está instalado."

        # Un quickshell de un repo no oficial (un fork con otro nombre) se cambia por el de Arch.
        local qs_repo="core"
        local installer_file="/var/lib/pacman/local/quickshell/INSTALLER"
        if [[ -f "${installer_file}" ]]; then
            qs_repo="$(<"${installer_file}")"
        fi

        local qs_repo_clean="${qs_repo,,}"
        if [[ "${qs_repo_clean}" != "core" && "${qs_repo_clean}" != "extra" && "${qs_repo_clean}" != "multilib" ]]; then
            warn "  quickshell proviene de un repo no oficial ('${qs_repo}')."
            info "  Eliminando quickshell de '${qs_repo}' e instalando la versión oficial..."
            sudo pacman -Rns --noconfirm quickshell
            sudo pacman -S --needed --noconfirm quickshell
        fi
        ok "  Quickshell en versión oficial."

    else
        info "  quickshell no estaba instalado; instalándolo..."
        sudo pacman -S --needed --noconfirm quickshell
    fi
}

# ── Lucid: parche local del wallpaper animado ────────────────────────────────
# Añade la pausa manual de LiveWall (la usa toggle_wallpaper.sh con Win+Shift+W)
# y el corte seco al reanudar LiveShell. Se aplica contra Lucid v1.21.2:
# - idempotente: si el inverso aplica en seco, el parche ya está y se omite;
# - si Lucid cambió upstream, valida en seco y aborta sin tocar los QML;
# - antes de aplicarlo por primera vez respalda los QML originales.
apply_lucid_livewall_patch() {
    local home="${REAL_HOME:-${HOME}}"
    local config_dir="${CONFIG_DIR:-${home}/.config}"
    local shell_dir="${config_dir}/quickshell"
    local patch_file="${SCRIPT_DIR}/patches/lucid-livewall-toggle.patch"

    [[ -f "${patch_file}" ]] || die "No se encontró el parche ${patch_file}. Revisa el directorio patches/ del instalador."
    [[ -d "${shell_dir}" ]] || die "No se encontró Lucid en ${shell_dir}; no se puede aplicar ${patch_file}."

    # Si el parche inverso aplica en seco, ya estaba aplicado: no hacer nada.
    if (cd "${shell_dir}" && patch --dry-run -R -p1 -s < "${patch_file}" >/dev/null 2>&1); then
        ok "  Parche del wallpaper animado ya aplicado; se omite."
        return 0
    fi

    local patch_out=""
    if ! patch_out="$(cd "${shell_dir}" && patch --dry-run -p1 -s < "${patch_file}" 2>&1)"; then
        local detail=""
        detail="$(cd "${shell_dir}" && patch --dry-run -p1 < "${patch_file}" 2>&1 | grep -E 'checking file|patching file|FAILED|can.t find file|malformed patch' || true)"
        die "El parche ${patch_file} (LiveWall.qml y lucidlive/LiveShell.qml) no encaja con Lucid: cambió upstream o faltan archivos. Revisa y actualiza ${patch_file}. ${detail:-${patch_out}}"
    fi

    local rel orig backup
    for rel in "LiveWall.qml" "lucidlive/LiveShell.qml"; do
        orig="${shell_dir}/${rel}"
        backup="${orig}.pre-lucid-livewall-toggle"
        [[ -f "${orig}" ]] || die "No se encontró ${orig}; no se puede aplicar ${patch_file}. Revisa la instalación de Lucid."
        if [[ ! -e "${backup}" ]]; then
            cp -a "${orig}" "${backup}"
        fi
    done

    if ! patch_out="$(cd "${shell_dir}" && patch -p1 -s < "${patch_file}" 2>&1)"; then
        die "Falló al aplicar ${patch_file} en ${shell_dir}: ${patch_out}"
    fi
    ok "  Parche del wallpaper animado aplicado (respaldo: *.pre-lucid-livewall-toggle)."
}

# ── Lucid: matugen escribe colors.lua, no colors.conf ─────────────────────────
# El instalador oficial todavía apunta la plantilla de Hyprland a
# ~/.config/hypr/colors.conf, pero los configs Lua leen colors.lua. Corrige las
# tres copias de la ruta (config de matugen, catálogo de plantillas y caché de
# Lucid), migra el archivo viejo si hace falta y borra el residuo. Idempotente.
fix_lucid_hyprland_output() {
    local home="${REAL_HOME:-${HOME}}"
    local config_dir="${CONFIG_DIR:-${home}/.config}"

    python3 - "${config_dir}/matugen/config.toml" \
              "${config_dir}/lucid/templates.py" \
              "${home}/.cache/lucid/templates.json" \
              "${config_dir}/hypr/colors.conf" \
              "${config_dir}/hypr/colors.lua" <<'PY'
import json
import shutil
import sys
from pathlib import Path

matugen, catalog, cache, stale, fresh = map(Path, sys.argv[1:6])


def rewrite(path):
    """Reemplaza la salida de la plantilla de Hyprland en texto plano."""
    if not path.is_file():
        return
    text = path.read_text()
    fixed = text.replace("hypr/colors.conf", "hypr/colors.lua")
    if fixed != text:
        path.write_text(fixed)


rewrite(matugen)
rewrite(catalog)

if cache.is_file():
    try:
        data = json.loads(cache.read_text())
    except (OSError, ValueError):
        data = None
    if isinstance(data, dict):
        changed = False
        for entry in data.get("templates", []):
            output = str(entry.get("output", ""))
            if entry.get("name") == "hyprland" or output.endswith("hypr/colors.conf"):
                if output != str(fresh):
                    entry["output"] = str(fresh)
                    changed = True
        skip = data.get("skip")
        if isinstance(skip, list):
            seen = set()
            fixed = []
            for value in skip:
                value = str(fresh) if str(value).endswith("hypr/colors.conf") else value
                if value not in seen:
                    seen.add(value)
                    fixed.append(value)
            if fixed != skip:
                data["skip"] = fixed
                changed = True
        if changed:
            cache.write_text(json.dumps(data, indent=1) + "\n")

if stale.is_file():
    if not fresh.exists():
        fresh.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(stale, fresh)
    stale.unlink()
PY
}

configure_lucid() {
    # Upstream instala dependencias y entradas .desktop en ~/.local/share;
    # apply_dotfiles sobreescribe luego quickshell/ y lucid/ con los dotfiles.
    info "Instalando Lucid..."

    local tmp
    tmp="$(mktemp -d /tmp/lucid-install-XXXXXX)"
    info "  Clonando ${LUCID_REPO}..."
    git clone --depth=1 "${LUCID_REPO}" "${tmp}/lucid"
    info "  Ejecutando el instalador de Lucid..."
    "${tmp}/lucid/install.sh" --terminal -y \
        --no-hypr --no-look --no-apps --no-wallpapers --no-sddm
    rm -rf "${tmp}"

    fix_lucid_hyprland_output
    apply_lucid_livewall_patch

    ok "  Lucid instalado correctamente."

    configure_quickshell
    apply_lucid_preset
}

# Preset OLED: píldoras con auto-hide, sin dock, escritorio vacío. Idempotente:
# el instalador siembra prefs.json/widgets.json y aquí sólo se fijan esas claves.
apply_lucid_preset() {
    info "Aplicando preset OLED (sin dock, sin widgets, sin iconos)..."

    local prefs="${CONFIG_DIR:-${HOME}/.config}/quickshell/lucidprefs/prefs.json"
    local widgets="${CONFIG_DIR:-${HOME}/.config}/quickshell/lucidwidgets/widgets.json"
    if [[ ! -f "$prefs" ]]; then
        warn "  No se encontró ${prefs}; omitiendo preset."
        return 0
    fi

    python3 - "$prefs" "$widgets" <<'PY'
import json, sys
from pathlib import Path

prefs_path, widgets_path = Path(sys.argv[1]), Path(sys.argv[2])
prefs = json.loads(prefs_path.read_text())
prefs.update({
    # barra isla con auto-hide y hover
    "barEnabled": True,
    "barAutoHide": True,
    "barHoverOpen": True,
    "barStyle": "island",
    "barPosition": "top",
    "barHeight": 35,
    "barTopMargin": 17,
    "barSideMargin": 28,
    "barSpacing": 8,
    "barZoneGap": 26,
    "barFullCorner": 40,
    "barNotchEdge": True,
    "barContentScale": 1.05,
    "barHoverGrow": 4,
    "barMotionScale": 1.35,
    "barJoinDividers": True,
    "barJoins": ["clock+notifications", "clock+system", "start+apps",
                  "media+clock", "clock+tray"],
    "barLayout": {"left": ["workspaces", "window", "media", "tray"],
                   "center": ["start", "apps", "clock"],
                   "right": ["notifications", "system", "power", "privacy"]},
    # escala y tipografía
    "uiScale": 1.05,
    "fontFamily": "Google Sans",
    "fontScale": 1,
    # glass solo en VSCodium
    "glassApps": "vscodium",
    "glassValues": "vscodium=0.9",
    # sin dock, widgets ni iconos de escritorio
    "dockEnabled": False,
    "widgetsEnabled": False,
    "desktopIcons": False,
    # puntero blanco en vez del cursor recoloreado de Lucid
    "envLegacyCursor": True,
    "envCursorTheme": "Bibata-Modern-Ice",
})
prefs_path.write_text(json.dumps(prefs, indent=4, ensure_ascii=False) + "\n")

if widgets_path.is_file():
    w = json.loads(widgets_path.read_text())
    w["instances"] = []
    widgets_path.write_text(json.dumps(w, indent=2, ensure_ascii=False) + "\n")
PY

    ok "  Preset OLED aplicado."
}

# ── 3. Dotfiles personales ────────────────────────────────────────────────────
LUCID_REPO="${LUCID_REPO:-https://github.com/Sn3akyy1/lucid.git}"
DOTS_REPO="${DOTS_REPO:-https://github.com/JoshuaCidbit/cachyos-hyprland-config.git}"
CONFIG_DIR="${HOME}/.config"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

apply_dotfiles() {
    BACKUP_DIR="${HOME}/.config-backup-$(date +%Y%m%d_%H%M%S)"
    DOTS_TMP="$(mktemp -d /tmp/joshua-dots-XXXXXX)"

    # Respaldo completo previo antes de reemplazar cualquier config
    if [[ -d "${HOME}/.config" && ! -e "${HOME}/.config.bak" ]]; then
        info "Creando backup completo de ~/.config → ~/.config.bak..."
        cp -a "${HOME}/.config" "${HOME}/.config.bak"
        ok "  Backup completo creado en ${HOME}/.config.bak"
    fi

    info "Repo de dotfiles configurables: ${DOTS_REPO}"

    if ! ask "¿Clonar y aplicar el repo de dotfiles '${DOTS_REPO}'?"; then
        info "Aplicación de dotfiles omitida por el usuario."
        return 0
    fi

    info "Clonando dotfiles personales..."
    git clone --depth=1 "${DOTS_REPO}" "${DOTS_TMP}"

    local managed_folders=()
    for d in "${DOTS_TMP}"/*/; do
        [[ -d "${d}" ]] || continue
        managed_folders+=("$(basename "${d}")")
    done

    if [[ ${#managed_folders[@]} -eq 0 ]]; then
        die "No se encontraron carpetas en el repo de dotfiles, abortando."
    fi

    info "Respaldando y vaciando configs existentes antes de sincronizar..."
    mkdir -p "${BACKUP_DIR}"
    for folder in "${managed_folders[@]}"; do
        local dst="${CONFIG_DIR}/${folder}"

        if [[ -L "${dst}" ]]; then
            local real_target
            real_target="$(readlink -f "${dst}")"

            if [[ -d "${real_target}" ]]; then
                local bk="${BACKUP_DIR}/${folder}"
                mkdir -p "$(dirname "${bk}")"
                if cp -a "${real_target}/." "${bk}/" 2>/dev/null; then
                    info "  Backup: ${dst} (→ ${real_target}) → ${bk}"
                else
                    warn "  No se pudo respaldar ${real_target}, continuando."
                fi
                find "${real_target}" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
                ok "  Symlink conservado: ${dst} → ${real_target} (vaciado)"
            else
                warn "  Symlink roto en ${dst}, lo recreo como carpeta normal."
                rm -f "${dst}"
                mkdir -p "${dst}"
            fi

        elif [[ -e "${dst}" ]]; then
            local bk="${BACKUP_DIR}/${folder}"
            mkdir -p "$(dirname "${bk}")"
            if cp -a "${dst}" "${bk}" 2>/dev/null; then
                info "  Backup: ${dst} → ${bk}"
            else
                warn "  No se pudo respaldar ${dst}, continuando."
            fi
            rm -rf "${dst}"
        fi
    done

    info "Aplicando dotfiles (reemplazo total, carpeta por carpeta)..."
    for folder in "${managed_folders[@]}"; do
        mkdir -p "${CONFIG_DIR}/${folder}"
        rsync -a --delete "${DOTS_TMP}/${folder}/" "${CONFIG_DIR}/${folder}/"
        ok "  Reemplazado: ${CONFIG_DIR}/${folder}"
    done

    # Archivos sueltos en la raíz del repo → ~/.config/<archivo>
    info "Aplicando archivos raíz del repo..."
    find "${DOTS_TMP}" -maxdepth 1 -type f | while read -r root_file; do
        local name
        name="$(basename "${root_file}")"
        if [[ -e "${CONFIG_DIR}/${name}" ]]; then
            cp -a "${CONFIG_DIR}/${name}" "${BACKUP_DIR}/${name}" 2>/dev/null || true
        fi
        install -m 644 "${root_file}" "${CONFIG_DIR}/${name}"
        ok "  Aplicado: ${CONFIG_DIR}/${name}"
    done

    info "Aplicando permisos de ejecución a scripts de wal/..."
    chmod +x "${CONFIG_DIR}/wal/bin/"*.sh     2>/dev/null || true
    chmod +x "${CONFIG_DIR}/wal/lib/"*.sh     2>/dev/null || true
    chmod +x "${CONFIG_DIR}/wal/scripts/"*.py 2>/dev/null || true
    chmod +x "${CONFIG_DIR}/hypr/scripts/side-osd/"*.sh 2>/dev/null || true
    if [[ -f "${CONFIG_DIR}/wal/bin/bootstrap-pywal.sh" ]]; then
        chmod +x "${CONFIG_DIR}/wal/bin/bootstrap-pywal.sh"
    fi

    info "Aplicando permisos de ejecución a scripts de lucid/ y hypr/scripts/..."
    local script_dir
    for script_dir in "${CONFIG_DIR}/lucid" "${CONFIG_DIR}/hypr/scripts"; do
        [[ -d "${script_dir}" ]] || continue
        find "${script_dir}" -type f \( -name '*.sh' -o -name '*.py' \) \
            -exec chmod +x {} + 2>/dev/null || true
    done

    # Ajustar dinámicamente el perfil real de Zen en matugen/config.toml
    local matugen_cfg="${CONFIG_DIR}/matugen/config.toml"
    local zen_dir="${CONFIG_DIR}/zen"
    if [[ -f "${matugen_cfg}" && -d "${zen_dir}" ]]; then
        local zen_profile_dir
        zen_profile_dir="$(find "${zen_dir}" -mindepth 1 -maxdepth 1 -type d \
            -name '*.Default (release)' -print -quit 2>/dev/null || true)"
        if [[ -n "${zen_profile_dir}" ]]; then
            local zen_profile
            zen_profile="$(basename "${zen_profile_dir}")"
            info "Ajustando perfil de Zen en matugen/config.toml (${zen_profile})..."
            sed -i -E "s#(output_path[[:space:]]*=[[:space:]]*['\"][^'\"]*/zen/)[^'\"]*/chrome/#\\1${zen_profile}/chrome/#g" "${matugen_cfg}"
            ok "  Ruta de Zen actualizada: ${zen_profile}"
        else
            warn "  No se encontró perfil *.Default (release) en ${zen_dir}; matugen/config.toml sin cambios."
        fi
    fi

    # Si el backup quedó vacío (instalación limpia), no lo dejamos
    if [[ -z "$(ls -A "${BACKUP_DIR}" 2>/dev/null)" ]]; then
        rm -rf "${BACKUP_DIR}"
        BACKUP_DIR=""
    else
        warn "Backups de configs anteriores guardados en: ${BACKUP_DIR}"
    fi

    ok "Dotfiles aplicados."
}

# ── 3b. Lumen como explorador de archivos ────────────────────────────────────
# hypr/variables.lua usa fileExplorer = "lumen" (atajo SUPER + E), y lumen vive
# dentro de quickshell/lucidlumen/lumen, no en el PATH. Un symlink en
# ~/.local/bin (que fish añade al PATH) expone el comando para el keybind y
# para la terminal; el propio script resuelve su ruta real con readlink, así
# que el symlink no le afecta. --default hace a lumen el handler de carpetas
# (entrada .desktop + mimeapps.list) y --portal sus diálogos abrir/guardar.
configure_lumen() {
    local lumen_bin="${CONFIG_DIR}/quickshell/lucidlumen/lumen"
    local lumen_link="${HOME}/.local/bin/lumen"

    info "Configurando lumen (explorador de archivos de Lucid)..."

    if [[ ! -f "${lumen_bin}" ]]; then
        warn "  No se encontró ${lumen_bin}; lumen sin configurar."
        return 0
    fi

    mkdir -p "${HOME}/.local/bin"
    ln -sfn "${lumen_bin}" "${lumen_link}"
    ok "  Symlink: ${lumen_link} → ${lumen_bin}"

    if ! fish -c 'fish_add_path --prepend --universal $HOME/.local/bin' &>/dev/null; then
        warn "  fish no disponible; asegúrate de que ~/.local/bin esté en el PATH."
    fi

    if "${lumen_link}" --default &>/dev/null; then
        ok "  lumen registrado para abrir carpetas (--default)"
    fi
    if "${lumen_link}" --portal &>/dev/null; then
        ok "  lumen como diálogo abrir/guardar de las apps (--portal)"
    fi
}

# ── 4. Configuración del monitor ──────────────────────────────────────────────
configure_monitor() {
    info "Configurando hypr/hyprland.lua (monitor en modo preferred)..."

    local hypr_file="${CONFIG_DIR}/hypr/hyprland.lua"
    if [[ ! -f "${hypr_file}" ]]; then
        warn "No se encontró ${hypr_file}, saltando configuración del monitor."
        return 0
    fi

    if grep -q 'require("lucid.monitors")' "${hypr_file}"; then
        ok "  monitores gestionados por el módulo de Lucid (modo preferred)"
        return 0
    fi

    # Sin el módulo: pone "preferred" en el mode del bloque hl.monitor.
    sed -i -E \
        '/hl\.monitor[[:space:]]*\(/,/^[[:space:]]*\}\)/ s/^([[:space:]]*mode[[:space:]]*=[[:space:]]*)"[^"]*"/\1"preferred"/' \
        "${hypr_file}"

    local monitor_block
    monitor_block="$(sed -n -E '/hl\.monitor[[:space:]]*\(/,/^[[:space:]]*\}\)/p' "${hypr_file}")"
    if grep -qE '^[[:space:]]*mode[[:space:]]*=[[:space:]]*"preferred"' <<< "${monitor_block}"; then
        ok "  monitor mode → preferred"
    else
        warn "  No se encontró ni actualizó mode en el bloque hl.monitor de ${hypr_file}. Revisa el archivo manualmente."
    fi
}

# ── 5. Configuración de input (teclado + sensibilidad) ───────────────────────
configure_input() {
    info "Configurando hypr/hyprland/input.lua..."

    local input_file="${CONFIG_DIR}/hypr/hyprland/input.lua"
    if [[ ! -f "${input_file}" ]]; then
        warn "No se encontró ${input_file}, saltando configuración de input."
        return 0
    fi

    local kb_layout="us"
    echo ""
    echo -e "${BOLD}¿Qué layout de teclado quieres usar?${RESET}"
    echo "  [1] Inglés        (us)"
    echo "  [2] Español/Latam (latam)"
    echo -en "${BOLD}Selecciona [1/2]: ${RESET}"
    read -r layout_choice
    case "${layout_choice}" in
        2) kb_layout="latam" ;;
        *) kb_layout="us" ;;
    esac

    # kb_layout: reemplaza el valor entre comillas
    sed -i -E \
        's/(kb_layout[[:space:]]*=[[:space:]]*)"[^"]*"/\1"'"${kb_layout}"'"/' \
        "${input_file}"

    # sensitivity: reemplaza el valor numérico (positivo, negativo o cero) antes de la coma
    sed -i -E \
        's/(sensitivity[[:space:]]*=[[:space:]]*)-?[0-9]+(\.[0-9]+)?([[:space:]]*,)/\10\3/' \
        "${input_file}"

    if grep -qE "kb_layout[[:space:]]*=[[:space:]]*\"${kb_layout}\"" "${input_file}"; then
        ok "  kb_layout   → ${kb_layout}"
    else
        warn "  No se encontró ni actualizó kb_layout en ${input_file}. Revisa el archivo manualmente."
    fi

    if grep -qE "sensitivity[[:space:]]*=[[:space:]]*-?[0-9]+(\.[0-9]+)?" "${input_file}"; then
        ok "  sensitivity → 0"
    else
        warn "  No se encontró ni actualizó sensitivity en ${input_file}. Revisa el archivo manualmente."
    fi
}

# ── 5. Dictado por voz (Handy) ────────────────────────────────────────────────
# Deja el dictado listo: paquetes, prompt de limpieza, hook, vocabulario ASR,
# ajustes no secretos y atajos. La API key de OpenRouter NUNCA se escribe aquí:
# se pega una sola vez en la GUI de Handy. Guía completa: dictado.md.
configure_dictation() {
    local DICTADO_DIR="${REAL_HOME}/.local/share/com.pais.handy"

    info "Configurando dictado por voz (Handy)..."

    if ! ask "¿Instalar y configurar dictado (Handy + limpieza por LLM)?"; then
        info "  Omitido. Puedes ejecutarlo luego con: ./install.sh --solo-dictado"
        return 0
    fi

    local md_file="${SCRIPT_DIR}/dictado.md"
    if [[ ! -f "${md_file}" ]]; then
        warn "No se encontró ${md_file}: no puedo aplicar prompt ni hook."
        return 0
    fi

    # ── Paquetes ─────────────────────────────────────────────────────────────
    local sys_missing=()
    for pkg in gtk-layer-shell wtype wl-clipboard; do
        pacman -Q "${pkg}" &>/dev/null || sys_missing+=("${pkg}")
    done
    if [[ ${#sys_missing[@]} -gt 0 ]]; then
        info "  Instalando paquetes del sistema: ${sys_missing[*]}"
        sudo pacman -S --needed --noconfirm "${sys_missing[@]}"
    fi
    if ! pacman -Q handy-bin &>/dev/null; then
        info "  Instalando handy-bin (AUR)..."
        "${AUR_HELPER}" -S --needed --noconfirm handy-bin
    fi
    ok "  handy-bin $(pacman -Q handy-bin | awk '{print $2}')"

    # ── Prompt y hook desde dictado.md (fuente única) ────────────────────────
    local tmp_dir tmp_prompt tmp_hook
    tmp_dir="$(mktemp -d)"
    tmp_prompt="${tmp_dir}/prompt.txt"
    tmp_hook="${tmp_dir}/hook.sh"

    if ! python3 - "${md_file}" "${tmp_prompt}" "${tmp_hook}" <<'PY'
import re
import sys

md, out_prompt, out_hook = sys.argv[1:4]
src = open(md, encoding="utf-8").read()


def bloque(tag):
    patron = r"<!-- handy:%s:begin -->\s*```[a-zA-Z]*\n(.*?)\n```\s*<!-- handy:%s:end -->" % (tag, tag)
    m = re.search(patron, src, re.S)
    if not m:
        sys.exit("falta el bloque %s en %s" % (tag, md))
    return m.group(1)


prompt = bloque("prompt")
hook = bloque("hook")
if prompt.count("${output}") != 1:
    sys.exit("el prompt no contiene ${output} exactamente una vez")
if len(prompt) < 6000:
    sys.exit("el prompt parece truncado (%d chars)" % len(prompt))
if not hook.startswith("#!"):
    sys.exit("el hook no empieza por shebang")
open(out_prompt, "w", encoding="utf-8").write(prompt.rstrip("\n") + "\n")
open(out_hook, "w", encoding="utf-8").write(hook.rstrip("\n") + "\n")
PY
    then
        warn "  No se pudo extraer prompt/hook de ${md_file} (¿marcadores rotos?)."
        rm -rf "${tmp_dir}"
        return 0
    fi

    mkdir -p "${DICTADO_DIR}/hooks"
    install -m 0755 "${tmp_hook}" "${DICTADO_DIR}/hooks/transcription"
    ok "  Hook instalado: ${DICTADO_DIR}/hooks/transcription"

    # ── settings_store.json (solo campos no secretos) ───────────────────────
    local settings="${DICTADO_DIR}/settings_store.json"
    if [[ ! -f "${settings}" ]] && command -v handy &>/dev/null && [[ "$(id -un)" == "${REAL_USER}" ]]; then
        info "  Primer arranque de Handy para que cree su configuración..."
        setsid -f env HOME="${REAL_HOME}" XDG_DATA_HOME="${REAL_HOME}/.local/share" XDG_CONFIG_HOME="${REAL_HOME}/.config" XDG_CACHE_HOME="${REAL_HOME}/.cache" handy --start-hidden >/dev/null 2>&1 &
        for _ in {1..60}; do
            [[ -f "${settings}" ]] && break
            sleep 0.5
        done
    fi

    if [[ ! -f "${settings}" ]]; then
        warn "  Handy todavía no ha creado ${settings}."
        warn "  Abre Handy una vez, completa el onboarding y ejecuta: ./install.sh --solo-dictado"
    else
        local handy_estaba=0
        if pgrep -x handy &>/dev/null; then
            handy_estaba=1
            info "  Cerrando Handy para editar su configuración..."
            pkill -x handy || true
            for _ in {1..20}; do
                pgrep -x handy &>/dev/null || break
                sleep 0.5
            done
        fi

        local backup
        backup="${settings}.bak.$(date +%Y%m%dT%H%M%S)"
        cp -p "${settings}" "${backup}"
        ok "  Respaldo: ${backup}"

        python3 - "${settings}" "${tmp_prompt}" <<'PY'
import json
import sys

ruta, prompt_file = sys.argv[1:3]
prompt = open(prompt_file, encoding="utf-8").read()
st = json.load(open(ruta, encoding="utf-8"))
s = st.setdefault("settings", {})

# Prompt de limpieza (mismo id que usan los atajos y history.db)
pid = "es_limpieza_dictado"
prompts = s.setdefault("post_process_prompts", [])
for p in prompts:
    if p.get("id") == pid:
        p["prompt"] = prompt
        break
else:
    prompts.append({"id": pid, "name": "Limpieza de dictado (es)", "prompt": prompt})
s["post_process_selected_prompt_id"] = pid

# Proveedor Custom = camino legacy: Handy reemplaza ${output} en el prompt.
prov = {
    "id": "custom",
    "label": "Custom",
    "base_url": "https://openrouter.ai/api/v1",
    "allow_base_url_edit": True,
    "models_endpoint": "/models",
    "supports_structured_output": False,
    "api_format": "openai",
}
provs = s.setdefault("post_process_providers", [])
for p in provs:
    if p.get("id") == "custom":
        p.update(prov)
        break
else:
    provs.append(prov)
s["post_process_provider_id"] = "custom"
s.setdefault("post_process_models", {})["custom"] = "nvidia/nemotron-3.5-lightning:free"

deseados = {
    "paste_method": "ctrl_v",
    "clipboard_handling": "copy_to_clipboard",
    "paste_delay_after_ms": 150,
    "filler_word_removal_enabled": True,
    "custom_filler_words": None,
    "custom_words": ["Students", "AWS", "CI/CD", "GitHub", "SQLite", "AGENTS", "README"],
    # Preferencias de la configuración de referencia (máquina nueva = defaults)
    "post_process_enabled": True,
    "app_language": "es-ES",
    "selected_language": "auto",
    "spoken_languages": ["es", "en"],
    "autostart_enabled": True,
    "append_trailing_space": True,
    "start_hidden": True,
    "overlay_style": "minimal",
    "onboarding_completed": True,
    "shortcut_activation": "toggle",
    "history_limit": 20,
    "experimental_enabled": True,
}
omitidos = [k for k in deseados if k not in s]
for k, v in deseados.items():
    if k in s:
        s[k] = v

# Atajo interno de Handy (el global lo pone Hyprland): mismo que la referencia
t = s.get("bindings", {}).get("transcribe")
if isinstance(t, dict) and "current_binding" in t:
    t["current_binding"] = "ctrl+shift+d"

json.dump(st, open(ruta, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
print("  prompt: %d chars, ${output}: %d vez/veces" % (len(prompt), prompt.count("${output}")))
print("  modelo: %s" % s["post_process_models"]["custom"])
if omitidos:
    print("  claves ausentes (sin tocar): %s" % ", ".join(omitidos))
PY

        if [[ ${handy_estaba} -eq 1 ]]; then
            if [[ "${REAL_USER}" == "$(id -un)" ]]; then
                info "  Reabriendo Handy..."
                setsid -f env HOME="${REAL_HOME}" XDG_DATA_HOME="${REAL_HOME}/.local/share" XDG_CONFIG_HOME="${REAL_HOME}/.config" XDG_CACHE_HOME="${REAL_HOME}/.cache" handy --start-hidden >/dev/null 2>&1 &
            else
                warn "  Handy se cerró para editar: ábrelo de nuevo desde tu sesión."
            fi
        fi
    fi

    # ── Atajos ───────────────────────────────────────────────────────────────
    local cfg_dir="${REAL_HOME}/.config"
    local vars_file="${cfg_dir}/hypr/variables.lua"
    local binds_file="${cfg_dir}/hypr/hyprland/keybinds.lua"

    if [[ -f "${vars_file}" ]] && ! grep -q "kbDictado" "${vars_file}"; then
        if python3 - "${vars_file}" <<'PY'
import re
import sys

ruta = sys.argv[1]
src = open(ruta, encoding="utf-8").read()
ancla = re.search(r"^(\s*)kbWindowFullscreen\s*=\s*[^\n]*\n", src, re.M)
if not ancla:
    sys.exit("sin ancla kbWindowFullscreen")
ind = ancla.group(1)
nuevas = (ind + 'kbDictado                  = "SUPER + SHIFT + D",\n'
          + ind + 'kbDictadoCrudo             = "SUPER + SHIFT + ALT + D",\n')
open(ruta, "w", encoding="utf-8").write(src[:ancla.end()] + nuevas + src[ancla.end():])
PY
        then
            ok "  Atajos añadidos a variables.lua"
        else
            warn "  No se pudo editar variables.lua; añade kbDictado a mano (dictado.md §9)."
        fi
    else
        ok "  kbDictado ya presente (o variables.lua no existe)"
    fi

    if [[ -f "${binds_file}" ]] && ! grep -q "kbDictado" "${binds_file}"; then
        if python3 - "${binds_file}" <<'PY'
import re
import sys

ruta = sys.argv[1]
src = open(ruta, encoding="utf-8").read()
ancla = re.search(r"^[^\n]*kbWindowFullscreen[^\n]*\n", src, re.M)
if not ancla:
    sys.exit("sin ancla kbWindowFullscreen")
nuevas = ('hl.bind(vars.kbDictado, hl.dsp.exec_cmd("handy --toggle-post-process"))\n'
          + 'hl.bind(vars.kbDictadoCrudo, hl.dsp.exec_cmd("handy --toggle-transcription"))\n')
open(ruta, "w", encoding="utf-8").write(src[:ancla.end()] + nuevas + src[ancla.end():])
PY
        then
            ok "  Atajos añadidos a keybinds.lua"
        else
            warn "  No se pudo editar keybinds.lua; añade los binds a mano (dictado.md §9)."
        fi
    else
        ok "  binds de dictado ya presentes (o keybinds.lua no existe)"
    fi

    if command -v hyprctl &>/dev/null && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
        if hyprctl reload &>/dev/null; then
            ok "  Hyprland recargado"
        else
            warn "  hyprctl reload falló; recarga a mano"
        fi
    else
        warn "  Sesión de Hyprland no detectada: los atajos aplican al reiniciar."
    fi

    # ── Comprobación determinista del hook ──────────────────────────────────
    local ruido legit
    ruido="$(printf 'eh mm este' | "${DICTADO_DIR}/hooks/transcription")"
    legit="$(printf 'Hola buenas tardes.' | "${DICTADO_DIR}/hooks/transcription")"
    if [[ -z "${ruido}" && "${legit}" == "Hola buenas tardes." ]]; then
        ok "  Hook: ruido→vacío y texto legítimo intacto (2/2)"
    else
        warn "  Hook con resultado inesperado: ruido='${ruido}' legit='${legit}'"
    fi

    # ── GPU/CPU ─────────────────────────────────────────────────────────────
    if command -v lspci &>/dev/null && grep -qi "nvidia" <<< "$(lspci 2>/dev/null || true)"; then
        ok "  GPU NVIDIA detectada: usa Whisper Large v3 Turbo (Vulkan)"
    else
        ok "  Sin GPU NVIDIA detectada: usa Parakeet Ultra o Canary 180M (CPU)"
    fi
    warn "  La descarga del modelo ASR se hace en la GUI de Handy (dictado.md §3)."

    rm -rf "${tmp_dir}"
    echo ""
    echo -e "  ${YELLOW}Pendiente (solo tú): pegar la API key en Handy.${RESET}"
    echo "     Handy → Ajustes → Post-Processing → proveedor Custom → API key."
    echo "     Modelo sugerido: nvidia/nemotron-3.5-lightning:free"
    echo "     La key no va al repo, ni a dotfiles, ni a la consola."
    echo ""
}

# ── 6a. Gaming (opcional) ─────────────────────────────────────────────────────
configure_gaming() {
    info "Configuración de gaming..."

    if ! ask "¿Instalar paquetes de gaming (Wine, Proton CachyOS, Goverlay, MangoHud, Steam y Heroic) y hdr?"; then
        info "  Gaming omitido."
        return 0
    fi

    local pacman_pkgs=(
        wine
        proton-cachyos-native
        goverlay
        mangohud
        lib32-mangohud
        steam
    )
    local aur_pkgs=(
        heroic-games-launcher-bin
    )

    info "  [pacman] Instalando paquetes de gaming..."
    if ! sudo pacman -S --needed --noconfirm "${pacman_pkgs[@]}"; then
        warn "  Falló la instalación de paquetes de gaming (revisa que multilib y el repo de CachyOS estén habilitados)."
        return 0
    fi

    # Recordatorio HDR (~/Games/hdr.md §2.1): solo las builds con
    # winewayland (proton-cachyos-*, GE-Proton) hacen HDR real.
    info "  Recordatorio: usa Proton-CachyOS para disfrutar del HDR en juegos."

    info "  [${AUR_HELPER}] Instalando Heroic Games Launcher..."
    if ! "${AUR_HELPER}" -S --needed --noconfirm "${aur_pkgs[@]}"; then
        warn "  Falló la instalación de Heroic Games Launcher."
        return 0
    fi

    info "  Instalando hdr en ~/.local/bin para lanzar juegos con HDR..."
    local hdr_src="${SCRIPT_DIR}/scripts/hdr"
    local real_home="${REAL_HOME:-${HOME}}"
    if [[ -f "${hdr_src}" ]]; then
        if run_as_real_user install -Dm755 "${hdr_src}" "${real_home}/.local/bin/hdr"; then
            ok "  hdr instalado en ${real_home}/.local/bin/hdr (755)."
            if run_as_real_user ln -sfn hdr "${real_home}/.local/bin/hdr-game"; then
                ok "  Enlace de compatibilidad ${real_home}/.local/bin/hdr-game -> hdr creado."
            else
                warn "  No se pudo crear el enlace ${real_home}/.local/bin/hdr-game -> hdr."
            fi
        else
            warn "  No se pudo instalar hdr en ${real_home}/.local/bin/hdr."
        fi
    else
        warn "  No se encontró ${hdr_src}; hdr no instalado."
    fi

    ok "  Gaming instalado: Wine, Proton CachyOS, Goverlay, MangoHud, Steam, Heroic y hdr."
}

# ── 6. Shell de login ─────────────────────────────────────────────────────────
# El config.fish del repo (starship, eza, zoxide…) solo sirve con fish.
configure_shell() {
    info "Configurando fish como shell de login de ${REAL_USER}..."

    command -v fish >/dev/null 2>&1 || { warn "  fish no está instalado; saltando."; return 0; }

    local fish_path
    fish_path="$(readlink -f "$(command -v fish)")"

    if ! grep -qx "${fish_path}" /etc/shells 2>/dev/null; then
        info "  Añadiendo ${fish_path} a /etc/shells..."
        echo "${fish_path}" | sudo tee -a /etc/shells >/dev/null
    fi

    local current_shell
    current_shell="$(getent passwd "${REAL_USER}" | cut -d: -f7)"
    if [[ "${current_shell}" == "${fish_path}" ]]; then
        ok "  Shell ya es ${fish_path}."
    else
        if sudo chsh -s "${fish_path}" "${REAL_USER}" 2>/dev/null; then
            ok "  Shell de login → ${fish_path}"
        else
            warn "  No se pudo cambiar la shell. Manualmente: chsh -s ${fish_path}"
        fi
    fi
}

# ── 6b. Bootstrap de pywal ───────────────────────────────────────────────────
# Tema pywal con paleta de fallback (hypr/scheme/default.lua) y, si ya hay
# imágenes en el directorio de wallpapers, la paleta real de la primera.
seed_pywal() {
    info "Inicializando pywal (tema + paleta de fallback)..."

    local bootstrap="${CONFIG_DIR}/wal/bin/bootstrap-pywal.sh"
    if [[ ! -f "${bootstrap}" ]]; then
        warn "  No se encontró ${bootstrap}; saltando."
        return 0
    fi

    local wallpaper_dir="${REAL_HOME}/Pictures/wallpapers/1440p"
    local first_img=""
    if [[ -d "${wallpaper_dir}" ]]; then
        first_img="$(find "${wallpaper_dir}" -maxdepth 1 -type f \
            \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) \
            2>/dev/null | sort | head -1 || true)"
    fi

    local args=()
    if [[ -n "${first_img}" ]]; then
        args=("${first_img}")
        info "  Wallpaper detectado: ${first_img}"
    fi

    if [[ "$(id -un)" == "${REAL_USER}" ]]; then
        env HOME="${REAL_HOME}" bash "${bootstrap}" ${args+"${args[@]}"} \
            || warn "  bootstrap-pywal.sh falló (revisa el aviso de arriba)."
    else
        sudo -u "${REAL_USER}" env HOME="${REAL_HOME}" \
            XDG_CONFIG_HOME="${REAL_HOME}/.config" \
            XDG_CACHE_HOME="${REAL_HOME}/.cache" \
            bash "${bootstrap}" ${args+"${args[@]}"} \
            || warn "  bootstrap-pywal.sh falló (revisa el aviso de arriba)."
    fi
}

# ── 6c. Paleta inicial (Lucid/Quickshell + foot) ──────────────────────────────
# Si falta la paleta de Quickshell, la genera a partir del primer wallpaper
# disponible; garantiza además colors-pywal.ini para que foot pueda abrir.
init_theme() {
    info "Inicializando paleta de Lucid/Quickshell y colores de foot..."

    local home="${REAL_HOME:-${HOME}}"
    local config_dir="${CONFIG_DIR:-${home}/.config}"
    run_as_real_user mkdir -p "${home}/.cache/quickshell" "${config_dir}/foot"

    local palette_file="${home}/.cache/quickshell/matugen.json"
    local foot_colors="${config_dir}/foot/colors-pywal.ini"
    local theme_file="${home}/.cache/current_theme"
    local mode_file="${home}/.cache/current_mode"
    local applied_theme=""
    local wall_root="${home}/Pictures/wallpapers"
    local wall_dir_1440="${wall_root}/1440p"
    local wall_dir_1080="${wall_root}/1080p"

    mkdir -p "${wall_dir_1440}"
    if [[ -L "${wall_dir_1080}" ]]; then
        ln -sfn 1440p "${wall_dir_1080}"
    elif [[ ! -e "${wall_dir_1080}" ]]; then
        ln -s 1440p "${wall_dir_1080}"
    fi

    if [[ -f "${palette_file}" ]]; then
        ok "  Paleta existente detectada: ${palette_file}"
    else
        local wallpaper=""
        local candidate
        for candidate in "${wall_dir_1440}"/*.{jpg,jpeg,png,webp}; do
            [[ -f "${candidate}" ]] || continue
            wallpaper="${candidate}"
            break
        done

        if [[ -n "${wallpaper}" ]]; then
            info "  Wallpaper por defecto: ${wallpaper}"
            if command -v wal &>/dev/null; then
                if run_as_real_user wal -i "${wallpaper}" -n -s -t -e -q; then
                    if [[ -x "${config_dir}/lucid/gen-pywal-palette.py" && -f "${home}/.cache/wal/colors.json" ]]; then
                        run_as_real_user "${config_dir}/lucid/gen-pywal-palette.py" dark \
                            || warn "  No se pudo generar la paleta M3 desde pywal."
                    fi
                    if [[ -f "${home}/.cache/wal/colors-foot-dark.ini" ]]; then
                        run_as_real_user install -Dm644 \
                            "${home}/.cache/wal/colors-foot-dark.ini" "${foot_colors}"
                    fi
                else
                    warn "  wal falló al generar la paleta inicial."
                fi
            else
                warn "  wal no está instalado; no se pudo generar la paleta pywal."
            fi
        else
            warn "  No hay imágenes en ${wall_dir_1440}; se usará un tema estático si está disponible."
        fi

        if [[ -x "${config_dir}/lucid/apply-theme.sh" ]]; then
            local theme_id="catppuccin-mocha"
            if [[ -n "${wallpaper}" && -f "${config_dir}/lucid/themes/pywal/quickshell.json" ]]; then
                theme_id="pywal"
            fi
            if run_as_real_user "${config_dir}/lucid/apply-theme.sh" "${theme_id}" dark; then
                applied_theme="${theme_id}"
            else
                warn "  apply-theme.sh falló al aplicar el tema '${theme_id}'."
            fi
        else
            warn "  No se encontró ${config_dir}/lucid/apply-theme.sh; saltando tema de Lucid."
        fi
    fi

    # Tras wal, generar la paleta que leen Hyprland (bordes) y Lucid/Neovim
    # antes del primer login; sin estos archivos los bordes no cambian solos.
    if [[ -f "${home}/.cache/wal/colors.lua" ]]; then
        info "  Generando paleta de Hyprland y Lucid desde pywal..."
        run_as_real_user python3 "${config_dir}/wal/scripts/wal-to-hyprland.py" \
            || warn "  wal-to-hyprland.py falló; Hyprland usará scheme/default.lua."
    else
        warn "  No hay ${home}/.cache/wal/colors.lua; no se pudo generar hypr/scheme/current.lua."
    fi

    # El watcher (wal-colors-watcher.sh) y apply_wal_extras() solo actúan si el
    # tema activo es pywal; dejarlo escrito evita que ignoren los cambios de wal.
    if [[ -z "${applied_theme}" ]]; then
        if [[ -s "${theme_file}" ]]; then
            applied_theme="$(<"${theme_file}")"
        elif [[ -f "${home}/.cache/wal/colors.json" ]]; then
            applied_theme="pywal"
        else
            applied_theme="catppuccin-mocha"
        fi
    fi
    printf '%s\n' "${applied_theme}" > "${theme_file}"
    printf 'dark\n' > "${mode_file}"

    # Garantizar que foot.ini pueda incluir colors-pywal.ini sin fallar al abrir
    if [[ ! -f "${foot_colors}" ]]; then
        if [[ -f "${home}/.cache/wal/colors-foot-dark.ini" ]]; then
            install -Dm644 "${home}/.cache/wal/colors-foot-dark.ini" "${foot_colors}"
        else
            warn "  Generando paleta oscura de respaldo para foot..."
            cat > "${foot_colors}" <<'EOF'
[colors-dark]
background=1e1e2e
foreground=cdd6f4
regular0=45475a
regular1=f38ba8
regular2=a6e3a1
regular3=f9e2af
regular4=89b4fa
regular5=f5c2e7
regular6=94e2d5
regular7=bac2de
bright0=585b70
bright1=f38ba8
bright2=a6e3a1
bright3=f9e2af
bright4=89b4fa
bright5=f5c2e7
bright6=94e2d5
bright7=a6adc8
alpha=0.78
alpha-mode=matching
blur=yes
EOF
        fi
    fi

    # Firefox / Pywalfox: registrar host nativo y actualizar colores
    if command -v pywalfox &>/dev/null; then
        info "  Registrando host nativo de Pywalfox para Firefox..."
        if run_as_real_user pywalfox install; then
            ok "  Host nativo de Pywalfox registrado."
        else
            warn "  pywalfox install falló; Firefox podría no recibir el tema dinámico."
        fi
        if [[ -f "${home}/.cache/wal/colors.json" ]]; then
            run_as_real_user pywalfox update >/dev/null 2>&1 || true
        fi
    fi

    # Sincronizar tema SDDM con la paleta actual
    if [[ -x "${config_dir}/lucid/sync-sddm.sh" && -d "/usr/share/sddm/themes/${SDDM_THEME_NAME}" ]]; then
        info "  Sincronizando tema SDDM (${SDDM_THEME_NAME}) con la paleta actual..."
        run_as_real_user "${config_dir}/lucid/sync-sddm.sh" \
            || warn "  sync-sddm.sh no pudo pintar el tema SDDM; se reintentará al iniciar sesión."
    fi

    # Si install.sh se ejecutó con sudo, dejar todo lo creado a nombre del
    # usuario real para que wal y el watcher puedan escribir sin problemas.
    if [[ "$(id -un)" != "${REAL_USER}" ]]; then
        chown -R "${REAL_USER}:" \
            "${home}/.cache/wal" \
            "${home}/.cache/quickshell" \
            "${config_dir}/foot" \
            "${config_dir}/hypr/scheme" \
            "${home}/.local/state/lucid" 2>/dev/null || true
        chown "${REAL_USER}:" "${theme_file}" "${mode_file}" 2>/dev/null || true
    fi

    if [[ -f "${palette_file}" ]]; then
        ok "  Paleta de Lucid/Quickshell lista: ${palette_file}"
    else
        warn "  No se pudo generar ${palette_file}; el shell usará su paleta por defecto."
    fi
    ok "  Colores de foot listos: ${foot_colors}"
    ok "  Tema activo: $(<"${theme_file}") · modo: $(<"${mode_file}")"
}

# ── 6d. fastfetch ─────────────────────────────────────────────────────────────
# El generador escribe config.jsonc con los índices de color base 0-15; se
# ejecuta siempre al final para que la config exista aunque el tema ya
# estuviera inicializado antes de instalar.
configure_fastfetch() {
    info "Generando configuración de fastfetch con la paleta actual..."
    local home="${REAL_HOME:-${HOME}}"
    local config_dir="${CONFIG_DIR:-${home}/.config}"
    local gen="${config_dir}/fastfetch/gen_fastfetch.sh"

    if [[ ! -x "${gen}" ]]; then
        warn "  No se encontró ${gen}; saltando fastfetch."
        return 0
    fi
    if run_as_real_user "${gen}"; then
        ok "  fastfetch configurado: ${home}/.config/fastfetch/config.jsonc"
    else
        warn "  gen_fastfetch.sh falló."
    fi
}

# ── 7. Carpeta de wallpapers ──────────────────────────────────────────────────
# 1440p es el directorio que lee wal/lib/config.sh; 1080p queda como symlink
# por compatibilidad.
ensure_wallpaper_dir() {
    info "Creando carpeta de wallpapers (si no existe)..."
    local wall_root="${HOME}/Pictures/wallpapers"
    local wall_dir_1440="${wall_root}/1440p"
    local wall_dir_1080="${wall_root}/1080p"
    mkdir -p "${wall_dir_1440}"
    if [[ -L "${wall_dir_1080}" ]]; then
        ln -sfn 1440p "${wall_dir_1080}"
        ok "  ${wall_dir_1080} -> 1440p (symlink actualizado)."
    elif [[ -e "${wall_dir_1080}" ]]; then
        warn "  ${wall_dir_1080} existe como directorio real; se conserva sin tocar."
    else
        ln -s 1440p "${wall_dir_1080}"
        ok "  ${wall_dir_1080} -> 1440p (symlink creado)."
    fi
    ok "  ${wall_dir_1440} lista."
}

# ── 7. Servicios del sistema ──────────────────────────────────────────────────
enable_services() {
    info "Habilitando servicios del sistema..."

    local system_services=(
        bluetooth
        NetworkManager
        ufw
    )

    # Advertencia visible y confirmación separada antes de tocar red / firewall
    echo ""
    echo -e "${YELLOW}${BOLD}╔══════════════════════════════════════════════╗${RESET}"
    echo -e "${YELLOW}${BOLD}║        ADVERTENCIA: RED / SSH / FIREWALL     ║${RESET}"
    echo -e "${YELLOW}${BOLD}╚══════════════════════════════════════════════╝${RESET}"
    echo -e "  - Se habilitará NetworkManager."
    echo -e "  - Se configurará UFW con política default DENY incoming."
    echo -e "  - Si estás conectado por SSH, el firewall podría cortarte el acceso."
    echo ""
    local red_ok=false
    if ask "¿Continuar con la configuración de red / firewall (NetworkManager / UFW / SSH)?"; then
        red_ok=true
    fi

    for svc in "${system_services[@]}"; do
        # NetworkManager: solo habilitar, sin reiniciar (evita cortar la conexión activa, p.ej. SSH)
        if [[ "${svc}" == "NetworkManager" && "${red_ok}" != "true" ]]; then
            warn "  Saltando NetworkManager (no fue confirmado)."
            continue
        fi
        if sudo systemctl enable --now "${svc}" 2>/dev/null; then
            sudo systemctl restart "${svc}" 2>/dev/null || true
            ok "  Habilitado y (re)iniciado: ${svc}"
        else
            warn "  No se pudo habilitar/iniciar ${svc}."
        fi
    done

    if command -v ufw &>/dev/null; then
        if [[ "${red_ok}" == "true" ]]; then
            info "Configurando UFW..."
            sudo ufw default deny incoming
            sudo ufw default allow outgoing
            sudo ufw allow ssh
            sudo ufw --force enable
            ok "  UFW configurado."
        else
            warn "  Saltando configuración de UFW (no fue confirmado)."
        fi
    fi

    local user_services=(
        pipewire
        pipewire-pulse
        wireplumber
    )

    # Obtener UID del usuario real para construir XDG_RUNTIME_DIR
    local real_uid
    real_uid="$(id -u "${REAL_USER}")"
    local runtime_dir="/run/user/${real_uid}"

    info "Habilitando servicios de usuario para ${REAL_USER}..."
    for svc in "${user_services[@]}"; do
        # Usar machinectl si está disponible (más limpio con D-Bus completo)
        if command -v machinectl &>/dev/null && sudo machinectl shell \
            "${REAL_USER}@" /bin/systemctl --user enable "${svc}" &>/dev/null; then
            ok "  Habilitado (user, machinectl): ${svc}"

        # Fallback: exportar XDG_RUNTIME_DIR manualmente
        elif sudo -u "${REAL_USER}" \
            XDG_RUNTIME_DIR="${runtime_dir}" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=${runtime_dir}/bus" \
            systemctl --user enable "${svc}" 2>/dev/null; then
            ok "  Habilitado (user, sudo): ${svc}"

        # Último recurso: habilitar vía systemctl system-level preset
        else
            warn "  No se pudo habilitar ${svc} en vivo."
            warn "  Forzando enable con symlink directo..."
            local unit_path
            unit_path="$(sudo -u "${REAL_USER}" systemctl --user show -p FragmentPath "${svc}" \
                2>/dev/null | cut -d= -f2)"
            if [[ -n "${unit_path}" ]]; then
                local wants_dir="${REAL_HOME}/.config/systemd/user/default.target.wants"
                sudo -u "${REAL_USER}" mkdir -p "${wants_dir}"
                if sudo -u "${REAL_USER}" ln -sf "${unit_path}" "${wants_dir}/${svc}.service" 2>/dev/null; then
                    ok "  Symlink creado: ${wants_dir}/${svc}.service"
                else
                    warn "  Falló el symlink también — habilita ${svc} manualmente tras login."
                fi
            else
                warn "  No se encontró unit ${svc} — revisa manualmente tras login."
            fi
        fi
    done

    loginctl enable-linger "${REAL_USER}"
    ok "  Linger habilitado para ${REAL_USER}."
    
    # SDDM
    info "Configurando SDDM como display manager..."
    
    # Deshabilitar cualquier otro DM que pudiera estar activo
    for dm in gdm lightdm ly greetd lxdm; do
        if systemctl is-enabled "$dm" &>/dev/null; then
            warn "  Deshabilitando $dm (conflicto con SDDM)..."
            sudo systemctl disable --now "$dm" 2>/dev/null || true
        fi
    done
    
    # Habilitar
    if sudo systemctl enable sddm 2>/dev/null; then
        ok "  SDDM habilitado (arrancará en el próximo boot)."
    else
        warn "  No se pudo habilitar SDDM."
    fi
    
    # Iniciar ahora (sesión actual)
    if sudo systemctl start sddm.service 2>/dev/null; then
        ok "  SDDM iniciado."
    else
        warn "  No se pudo iniciar SDDM ahora — pero quedó habilitado para el próximo boot."
        warn "  Si estás en TTY puedes correr: sudo systemctl start sddm"
    fi
}

# ── 8. Sincronización de wallpaper/colores con SDDM (theme pixie) ────────────
SDDM_THEME_NAME="pixie"

configure_sddm_sync() {
    info "Configurando sincronización automática de SDDM (theme: ${SDDM_THEME_NAME})..."

    local theme_path="/usr/share/sddm/themes/${SDDM_THEME_NAME}"
    local sync_bin="/usr/local/bin/sddm-${SDDM_THEME_NAME}-sync.sh"
    local sudoers_file="/etc/sudoers.d/sddm-${SDDM_THEME_NAME}-sync"
    local theme_conf_dir="/etc/sddm.conf.d"
    local theme_conf_file="${theme_conf_dir}/theme.conf"

    if [[ ! -d "${theme_path}" ]]; then
        warn "  No se encontró ${theme_path}. ¿Está instalado el theme '${SDDM_THEME_NAME}'? Saltando."
        return 0
    fi

    info "  Estableciendo '${SDDM_THEME_NAME}' como theme activo de SDDM..."
    sudo mkdir -p "${theme_conf_dir}"
    sudo tee "${theme_conf_file}" > /dev/null <<EOF
[Theme]
Current=${SDDM_THEME_NAME}
EOF
    ok "  Theme activo configurado en ${theme_conf_file}."

    info "  Instalando wrapper en ${sync_bin}..."
    sudo tee "${sync_bin}" > /dev/null <<EOF
#!/usr/bin/env bash
set -euo pipefail
SRC="${REAL_HOME}/.cache/wal"
DEST="${theme_path}"

[[ -f "\$SRC/sddm_background.jpg" && -f "\$SRC/sddm_theme.conf" ]] || exit 0
cp -f "\$SRC/sddm_background.jpg" "\$DEST/assets/background.jpg"
cp -f "\$SRC/sddm_theme.conf" "\$DEST/theme.conf"
EOF
    sudo chmod 755 "${sync_bin}"
    ok "  Wrapper instalado."

    info "  Configurando sudoers (NOPASSWD restringido a ese script exacto)..."
    local sudoers_tmp
    sudoers_tmp="$(mktemp)"
    printf '%s ALL=(root) NOPASSWD: %s\n' "${REAL_USER}" "${sync_bin}" > "${sudoers_tmp}"
    chmod 440 "${sudoers_tmp}"
    if sudo visudo -cf "${sudoers_tmp}" &>/dev/null; then
        sudo install -m 440 -o root -g root "${sudoers_tmp}" "${sudoers_file}"
        rm -f "${sudoers_tmp}"
        ok "  Sudoers válido y aplicado (0440)."
    else
        rm -f "${sudoers_tmp}"
        error "  El archivo sudoers generado es inválido; no se aplicó."
        return 1
    fi

    local tpl_file="${CONFIG_DIR}/wal/templates/sddm_theme.conf.tpl"
    if [[ ! -f "${tpl_file}" ]]; then
        warn "  No se encontró ${tpl_file} en los dotfiles. Generándolo desde el theme.conf actual..."
        mkdir -p "$(dirname "${tpl_file}")"
        cp "${theme_path}/theme.conf" "${tpl_file}"
        warn "  ⚠ Edita ${tpl_file} y reemplaza colores con %PRIMARY% %ACCENT% %BACKGROUND% %TEXT%"
    fi

    ok "  Sincronización SDDM lista (sin password) para el theme '${SDDM_THEME_NAME}'."
}

# ── Pantalla de bienvenida ────────────────────────────────────────────────────
print_summary() {
    local aur_label="${AUR_HELPER:-yay/paru}"
    echo ""
    echo -e "${BOLD}${CYAN}╔══════════════════════════════════════════════╗${RESET}"
    echo -e "${BOLD}${CYAN}║     Hyprland · Lucid · Dotfiles              ║${RESET}"
    echo -e "${BOLD}${CYAN}║     Instalador personal — CachyOS / Arch     ║${RESET}"
    echo -e "${BOLD}${CYAN}╚══════════════════════════════════════════════╝${RESET}"
    echo ""
    echo -e "  AUR helper : ${BOLD}${aur_label}${RESET}"
    echo -e "  Usuario    : ${BOLD}${USER}${RESET}"
    echo -e "  Config dir : ${BOLD}${HOME}/.config${RESET}"
    echo ""
    echo "  Pasos que se ejecutarán:"
    echo "    1. Instalar dependencias (pacman + ${aur_label})"
    echo "    2. Instalar Lucid (instalador oficial) y verificar quickshell"
    echo "    3. Aplicar dotfiles personales (reemplazo total, conservando symlinks)"
    echo "    4. Aplicar el preset OLED de Lucid (sin dock, widgets ni iconos)"
    echo "    5. Configurar monitor (mode preferred), layout de teclado y sensibilidad del mouse"
    echo "    6. Configurar dictado por voz (Handy + prompt, hook y atajos)"
    echo "    7. Preguntar si instalar gaming (Wine, Proton CachyOS, Goverlay, MangoHud, Steam, Heroic y hdr)"
    echo "    8. Dejar fish como shell de login"
    echo "    9. Inicializar pywal (tema + paleta de fallback, con o sin wallpaper)"
    echo "   10. Crear ~/Pictures/wallpapers/{1440p,1080p}"
    echo "   11. Habilitar/(re)iniciar servicios del sistema"
    echo "   12. Configurar sincronización automática SDDM (wallpaper + colores)"
    echo "   13. Generar configuración de fastfetch"
    echo ""
    echo -e "${YELLOW}  AVISO: Se instalarán paquetes y se modificará ~/.config${RESET}"
    echo -e "  Lucid se instala desde ${LUCID_REPO}"
    echo ""
}

# ── Mensaje de cierre ─────────────────────────────────────────────────────────
print_done() {
    echo ""
    echo -e "${BOLD}${GREEN}╔══════════════════════════════════════════════╗${RESET}"
    echo -e "${BOLD}${GREEN}║          ¡Instalación completada!            ║${RESET}"
    echo -e "${BOLD}${GREEN}╚══════════════════════════════════════════════╝${RESET}"
    echo ""
    echo "  Pasos recomendados antes de reiniciar:"
    echo ""
    echo -e "  ${BOLD}1. Agregar wallpapers${RESET} para el selector de Lucid (SUPER + B):"
    echo "     ~/Pictures/wallpapers/1440p/"
    echo "     (Si añadiste alguno, el bootstrap ya derivó la paleta del primero.)"
    echo "     Para recalibrar colores tras copiar imágenes nuevas:"
    echo "     ~/.config/wal/bin/bootstrap-pywal.sh <imagen>"
    echo ""
    echo -e "  ${BOLD}2. Terminar de configurar el dictado (Handy)${RESET}:"
    echo "     a) Abre Handy (icono de bandeja) → Ajustes → Modelos y descarga el ASR:"
    echo "        Whisper Large v3 Turbo si hay GPU NVIDIA; Parakeet Ultra o"
    echo "        Canary 180M Flash en CPU."
    echo "     b) Pega una API key de OpenRouter (o de un proveedor aceptado) en"
    echo "        Ajustes → Post-Processing → proveedor Custom."
    echo -e "        Modelo de limpieza sugerido: ${BOLD}nvidia/nemotron-3.5-lightning:free${RESET}"
    echo "     - Sin key sigue funcionando el dictado crudo (SUPER+SHIFT+ALT+D)."
    echo "     - Si algo no se aplicó: ./install.sh --solo-dictado"
    echo "     - Guía completa: dictado.md (junto a este script)."
    echo ""
    echo -e "  ${BOLD}3. Instalar el complemento Pywalfox en Firefox${RESET}:"
    echo "     Ábrelo desde about:addons (o addons.mozilla.org) y tenlo activo para"
    echo "     que Firefox siga los colores dinámicos de pywal."
    echo ""
    echo -e "  ${BOLD}4. Reiniciar sesión${RESET} (logout o reboot) para cargar Hyprland con SDDM."
    echo ""
    if [[ -n "${BACKUP_DIR}" && -d "${BACKUP_DIR}" ]]; then
        echo -e "  ${YELLOW}Tus configs anteriores están en: ${BACKUP_DIR}${RESET}"
        echo ""
    fi
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
    check_not_root
    check_distro
    detect_aur_helper
    resolve_real_user

    if [[ "${1:-}" == "--solo-dictado" ]]; then
        info "Modo --solo-dictado: configura solo Handy (prompt, hook, ajustes y atajos)."
        configure_dictation
        exit 0
    fi

    print_summary
    ask "¿Deseas continuar con la instalación?" || { info "Instalación cancelada."; exit 0; }
    echo ""

    check_script_deps

    install_deps
    configure_lucid
    apply_dotfiles
    configure_lumen
    configure_monitor
    configure_input
    configure_dictation
    configure_gaming
    configure_shell
    ensure_wallpaper_dir
    seed_pywal
    enable_services
    configure_sddm_sync
    init_theme
    configure_fastfetch

    print_done
}

main "$@"
