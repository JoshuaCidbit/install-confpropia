#!/usr/bin/env bash
# Apartado gaming opcional: pregunta, instala los paquetes de pacman y Heroic
# desde el helper de AUR, y no toca nada si el usuario responde que no.
set -Eeuo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

LOG="${WORK_ROOT}/gaming.log"
cargar_installer
instalar_stubs

ask() { [[ "${GAMING_ANSWER:-n}" == "s" ]]; }
sudo() { printf 'sudo %s\n' "$*" >>"${LOG}"; }
yay() { printf 'yay %s\n' "$*" >>"${LOG}"; }
# shellcheck disable=SC2034
AUR_HELPER="yay"
# REAL_USER lo consume configure_gaming() vía run_as_real_user; ver lib.sh.
# shellcheck disable=SC2034
REAL_USER="$(id -un)"
REAL_HOME="${WORK_ROOT}/gaming-home"
rm -rf "${REAL_HOME}"
run_as_real_user() {
    { printf 'run_as_real_user'; printf ' %s' "$@"; printf '\n'; } >>"${LOG}"
    "$@"
}

fallas=0
chk() {
    local rc="$1" desc="$2"
    if [[ "${rc}" == "0" ]]; then
        echo "  OK    ${desc}"
    else
        echo "  FALLA ${desc}"
        fallas=$((fallas + 1))
    fi
}

rm -f "${LOG}"
if GAMING_ANSWER=n configure_gaming >/dev/null 2>&1; then rc=0; else rc=$?; fi
chk "${rc}" "responde no sin error"
[[ ! -s "${LOG}" ]]
chk "$?" "no llama a pacman ni al helper AUR si dice no"

if GAMING_ANSWER=s configure_gaming >/dev/null 2>&1; then rc=0; else rc=$?; fi
chk "${rc}" "responde sí sin error"
grep -qx 'sudo pacman -S --needed --noconfirm wine proton-cachyos-native goverlay mangohud lib32-mangohud steam' "${LOG}"
chk "$?" "instala Wine, Proton CachyOS, Goverlay, MangoHud, lib32-mangohud y Steam"
grep -qx 'yay -S --needed --noconfirm heroic-games-launcher-bin' "${LOG}"
chk "$?" "instala Heroic Games Launcher desde AUR"
grep -qx "run_as_real_user install -Dm755 ${SRC_DIR}/scripts/hdr ${REAL_HOME}/.local/bin/hdr" "${LOG}"
chk "$?" "instala hdr con run_as_real_user"
grep -qx "run_as_real_user ln -sfn hdr ${REAL_HOME}/.local/bin/hdr-game" "${LOG}"
chk "$?" "crea symlink hdr-game -> hdr con run_as_real_user"
[[ -x "${REAL_HOME}/.local/bin/hdr" ]]
chk "$?" "hdr queda ejecutable en ~/.local/bin"
[[ "$(stat -c '%a' "${REAL_HOME}/.local/bin/hdr" 2>/dev/null)" == "755" ]]
chk "$?" "hdr queda con permisos 755"
cmp -s "${SRC_DIR}/scripts/hdr" "${REAL_HOME}/.local/bin/hdr"
chk "$?" "hdr instalado coincide con scripts/hdr"
[[ -L "${REAL_HOME}/.local/bin/hdr-game" ]]
chk "$?" "hdr-game queda como symlink de compatibilidad"
[[ "$(readlink "${REAL_HOME}/.local/bin/hdr-game")" == "hdr" ]]
chk "$?" "hdr-game apunta a hdr"

echo ""
echo "GAMING: ${fallas} fallas"
[[ ${fallas} -eq 0 ]]
