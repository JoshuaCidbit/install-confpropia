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
grep -qx 'sudo pacman -S --needed --noconfirm wine goverlay mangohud lib32-mangohud gamescope steam' "${LOG}"
chk "$?" "instala Wine, Goverlay, MangoHud, lib32-mangohud, gamescope y Steam"
grep -qx 'yay -S --needed --noconfirm heroic-games-launcher-bin' "${LOG}"
chk "$?" "instala Heroic Games Launcher desde AUR"

echo ""
echo "GAMING: ${fallas} fallas"
[[ ${fallas} -eq 0 ]]
