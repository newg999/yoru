#!/usr/bin/env bash
# ============================================================================
#  install.sh — Instalador de Yoru (Fedora + Niri)
# ----------------------------------------------------------------------------
#  Qué hace, en orden:
#    1. Comprueba que estás en Fedora y que no lo ejecutas como root
#       y, si el disco es btrfs, activa las copias del sistema con cada dnf
#    2. Actualiza el sistema, añade el repositorio de Brave e instala los
#       paquetes de packages.txt (y, si hay gráfica NVIDIA, su driver)
#       y las apps de ArtCraft de artcraft.txt (PDF, Word, PowerPoint, Excel)
#    3. Descarga la fuente JetBrainsMono Nerd Font (iconos de la barra)
#    4. Hace copia de seguridad de tus configs actuales
#    5. Enlaza (symlink) las carpetas de config/ en ~/.config/
#       y baja unos fondos de pantalla (6) para empezar
#    6. Activa servicios (bluetooth, energía) y la pantalla de inicio de
#       sesión (greetd + gtkgreet, con el estilo de Yoru); si ya tienes otra,
#       como la de GNOME, la deja (YORU_LOGIN=yoru para cambiarla); y el arranque de Yoru:
#       la pantalla de Plymouth y el tema del menú de GRUB
#    7. Pone tema oscuro, iconos Papirus y cursor Bibata en las apps GTK
#    8. Deja zsh como shell, con Oh My Zsh y sus plugins (config/zsh/)
#    9. Genera los colores del tema (yoru tema) y valida la config de Niri
#
#  Funciona tanto en una Fedora MÍNIMA (sin escritorio) como en una con
#  GNOME. Si ya tienes GNOME, se queda su pantalla de inicio (GDM); con
#  YORU_LOGIN=yoru ./install.sh se usa la de Yoru. GNOME sigue en ambos casos.
#
#  No pregunta nada: solo pide la contraseña (y, con NVIDIA y Secure Boot,
#  inventar una de un solo uso para su driver). Variables para cambiar lo
#  que hace por defecto:
#    YORU_LOGIN=yoru   la pantalla de inicio de Yoru aunque haya otra
#    YORU_NVIDIA=no    no instalar el driver de NVIDIA
#
#  Como usa enlaces simbólicos, cualquier cambio que hagas en ~/.config/niri
#  se está haciendo en realidad dentro de este repositorio → git lo ve.
#
#  Opciones:
#    ./install.sh               instalación completa
#    ./install.sh --sin-paquetes   solo fuente + enlaces (no usa dnf)
#    ./install.sh --deshacer       quita los enlaces y restaura la última copia
#    ./install.sh --ayuda
# ============================================================================

set -Eeuo pipefail   # -E: el aviso de abajo también salta dentro de las funciones

# Si algo falla, el script se para (set -e). Que al menos se sepa dónde y qué hacer
trap 'error "La instalación se ha parado en la línea $LINENO de install.sh (mira el mensaje de arriba)."
      error "Cuando lo arregles, vuelve a ejecutar ./install.sh: lo que ya esté hecho se salta."' ERR

# Carpeta donde está este script (el repositorio), da igual desde dónde lo lances
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
BACKUP_ROOT="$HOME/.local/state/yoru/backups"
BACKUP_DIR="$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)"
FONT_DIR="$HOME/.local/share/fonts/JetBrainsMonoNerd"
# Cursor Bibata Modern Ice (blanco, a juego con el tema): no está en los
# repositorios de Fedora, se baja de su GitHub
CURSOR_TEMA="Bibata-Modern-Ice"
CURSOR_URL="https://github.com/ful1e5/Bibata_Cursor/releases/download/v2.0.7/$CURSOR_TEMA.tar.xz"
CURSOR_DIR="$HOME/.local/share/icons"
FONT_URL="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz"
BRAVE_REPO="https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo"

# ---------------------------------------------------------------- Mensajes
AZUL='\033[1;34m'; VERDE='\033[1;32m'; AMARILLO='\033[1;33m'; ROJO='\033[1;31m'; NC='\033[0m'
paso()  { echo -e "\n${AZUL}==>${NC} $*"; }
ok()    { echo -e "  ${VERDE}✔${NC} $*"; }
aviso() { echo -e "  ${AMARILLO}!${NC} $*"; }
error() { echo -e "  ${ROJO}✘${NC} $*" >&2; }

# ------------------------------------------------------------- Comprobaciones
comprobar_sistema() {
    paso "Comprobando el sistema"
    if [[ $EUID -eq 0 ]]; then
        error "No ejecutes este script como root ni con sudo. Ya pedirá la contraseña cuando haga falta."
        exit 1
    fi
    if [[ ! -f /etc/fedora-release ]]; then
        error "Este script está pensado para Fedora."
        exit 1
    fi
    ok "$(cat /etc/fedora-release)"

    # Si se clonó con "sudo git clone", la carpeta es de root: los enlaces se
    # crean, pero luego nada se puede modificar (ni tú ni el instalador)
    if [[ "$(stat -c %U "$REPO")" != "$USER" ]] || \
            find "$REPO" ! -user "$USER" -print -quit 2>/dev/null | grep -q .; then
        error "La carpeta $REPO no es tuya (¿la clonaste con sudo?). Arréglalo con:"
        error "    sudo chown -R $USER: $REPO"
        error "y vuelve a ejecutar ./install.sh"
        exit 1
    fi

    # La barra mira de vez en cuando si hay actualizaciones (dnf check-update):
    # si justo está en ello, dnf queda ocupado y cada paso se queda esperando
    # («Waiting for a lock...»). Se para: ya volverá a mirar más tarde
    pkill -u "$USER" -f '^dnf5? (check-update|updateinfo)' 2>/dev/null || true
}

# ------------------------------------------------------- Copias del sistema
# Con btrfs (el sistema de archivos que Fedora usa por defecto), snapper guarda
# una "foto" del sistema antes y después de cada dnf install/upgrade/remove.
# Si una actualización rompe algo:  yoru copias  y  yoru volver <número>
# Solo copia el sistema (/), no /home: al volver atrás, tus archivos no se tocan.
# Va antes de actualizar para que esa primera actualización ya tenga copia.
copias_sistema() {
    paso "Copias del sistema antes de cada actualización (snapper)"
    if [[ "$(findmnt -no FSTYPE / 2>/dev/null)" != "btrfs" ]]; then
        aviso "Tu disco no usa btrfs: sin copias automáticas (todo lo demás funciona igual)"
        return
    fi
    if ! rpm -q dnf5 >/dev/null 2>&1; then
        aviso "Esta Fedora no usa dnf5: me salto las copias automáticas"
        return
    fi
    if ! sudo dnf install -y snapper libdnf5-plugin-actions >/dev/null; then
        aviso "No se pudo instalar snapper: sin copias automáticas"
        return
    fi

    if sudo snapper -c root get-config >/dev/null 2>&1; then
        ok "snapper ya estaba configurado para /"
    elif sudo snapper -c root create-config /; then
        ok "snapper configurado para /"
    else
        aviso "No se pudo configurar snapper para /: sin copias automáticas"
        return
    fi

    # Solo las copias de dnf (sin las de cada hora) y como mucho 10: no llenan
    # el disco. ALLOW_USERS: puedes verlas sin sudo (yoru copias)
    sudo snapper -c root set-config TIMELINE_CREATE=no NUMBER_LIMIT=10 \
            NUMBER_LIMIT_IMPORTANT=5 ALLOW_USERS="$USER" SYNC_ACL=yes \
        || aviso "No se pudieron ajustar los límites de snapper"
    sudo systemctl enable --now snapper-cleanup.timer >/dev/null 2>&1 || true

    sudo install -D -m 644 "$REPO/system/snapper/snapper.actions" \
        /etc/dnf/libdnf5-plugins/actions.d/snapper.actions
    ok "Cada cambio con dnf guardará una copia antes y otra después"
}

# ------------------------------------------------------------------ Paquetes
# Primero, el sistema al día. Si no, un paquete nuevo puede necesitar una
# biblioteca más reciente que la instalada y no arrancar (pasó con Okular:
# "undefined symbol ... GLIBCXX" con una libstdc++ antigua).
actualizar_sistema() {
    paso "Actualizando el sistema (puede tardar un rato la primera vez)"
    if sudo dnf upgrade -y --refresh; then
        ok "Sistema al día"
    else
        aviso "No se pudo actualizar. Sigo, pero conviene hacerlo luego: sudo dnf upgrade --refresh"
    fi
}

# Brave no está en los repositorios de Fedora: se añade el suyo oficial
repo_brave() {
    paso "Repositorio de Brave"
    if [[ -f /etc/yum.repos.d/brave-browser.repo ]]; then
        ok "Ya estaba añadido"
        return
    fi
    if sudo curl -fsSL -o /etc/yum.repos.d/brave-browser.repo "$BRAVE_REPO"; then
        ok "Añadido"
    else
        aviso "No se pudo añadir. Brave no se instalará (el resto sí)."
    fi
}

# Quickshell (la barra y los paneles) no está en los repositorios de Fedora:
# viene del COPR de DankLinux, que lo mantiene al día para Fedora
repo_quickshell() {
    paso "Repositorio de Quickshell (COPR)"
    if dnf repolist 2>/dev/null | grep -q "avengemedia:danklinux"; then
        ok "Ya estaba añadido"
        return
    fi
    sudo dnf install -y dnf5-plugins >/dev/null 2>&1 || true
    if sudo dnf copr enable -y avengemedia/danklinux >/dev/null 2>&1; then
        ok "Añadido"
    else
        aviso "No se pudo añadir. Sin Quickshell no habrá barra."
    fi
}

# Strata (el gestor de archivos) viene del COPR de sus autores
repo_strata() {
    paso "Repositorio de Strata (COPR)"
    if dnf repolist 2>/dev/null | grep -q "lgse:strata"; then
        ok "Ya estaba añadido"
        return
    fi
    if sudo dnf copr enable -y @lgse/strata >/dev/null 2>&1; then
        ok "Añadido"
    else
        aviso "No se pudo añadir. Las carpetas se abrirán con Dolphin."
    fi
}

# Flathub completo: Fedora trae una versión filtrada con solo unas pocas apps
repo_flathub() {
    paso "Flathub (apps para la tienda)"
    if ! command -v flatpak >/dev/null; then
        aviso "flatpak no está instalado. La tienda solo mostrará paquetes de Fedora."
        return
    fi
    if sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo \
            && sudo flatpak remote-modify --no-filter --enable flathub; then
        ok "Listo (sin filtro)"
        # Tema oscuro también para las apps GTK3 instaladas como Flatpak
        sudo flatpak install -y --noninteractive flathub org.gtk.Gtk3theme.adw-gtk3-dark >/dev/null 2>&1 \
            && ok "Tema oscuro para apps Flatpak"
    else
        aviso "No se pudo configurar Flathub"
    fi
}

instalar_paquetes() {
    paso "Instalando paquetes (packages.txt)"
    # Lee el archivo quitando comentarios y líneas vacías
    mapfile -t PAQUETES < <(sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$REPO/packages.txt" | grep -v '^[[:space:]]*$' | awk '{print $1}')

    # Todos de golpe (rápido). --skip-unavailable: si alguno no existe en esta
    # versión de Fedora (p. ej. cliphist en Fedora 43), se instala el resto.
    # --exclude: plasma-integration «recomienda» el escritorio Plasma entero
    # (96 paquetes: su sesión, Centro de bienvenida...) y no hace falta: solo
    # se quiere el tema de las apps Qt
    if sudo dnf install -y --skip-unavailable --exclude=plasma-workspace,plasma-desktop,plasma-welcome \
        "${PAQUETES[@]}"; then
        local faltan=()
        for p in "${PAQUETES[@]}"; do
            rpm -q --whatprovides "$p" >/dev/null 2>&1 || faltan+=("$p")
        done
        if (( ${#faltan[@]} )); then
            aviso "No están en los repositorios de tu Fedora: ${faltan[*]}"
        else
            ok "Todos los paquetes instalados"
        fi
        return
    fi

    # Si aun así falla (un conflicto, un repositorio caído...), uno a uno
    # para saber cuál es el problemático

    aviso "Algo falló. Instalando uno a uno..."
    local fallidos=()
    for p in "${PAQUETES[@]}"; do
        if sudo dnf install -y "$p" >/dev/null 2>&1; then
            ok "$p"
        else
            error "$p"
            fallidos+=("$p")
        fi
    done
    if (( ${#fallidos[@]} )); then
        aviso "No se pudieron instalar: ${fallidos[*]}"
        aviso "El resto de la instalación sigue. Revísalos luego a mano."
    fi
}

# xwayland-satellite 0.8.2 (Fedora 43-45) cierra los menús de Steam en cuanto
# se abren: avisa de que el ratón ha salido de ellos ~35 ms después. Está
# arreglado en la 0.8.3 (github.com/Supreeeme/xwayland-satellite/pull/494).
# Mientras Fedora no la tenga, se vuelve a la 0.8.1 y se excluye SOLO la
# 0.8.2: la 0.8.3 llegará con las actualizaciones normales
satellite_sin_082() {
    rpm -q xwayland-satellite >/dev/null 2>&1 || return 0
    sudo dnf versionlock exclude 'xwayland-satellite-0.8.2*' >/dev/null 2>&1 || true
    if [[ "$(rpm -q --qf '%{VERSION}' xwayland-satellite)" == 0.8.2 ]]; then
        if sudo dnf downgrade -y 'xwayland-satellite-0.8.1*' >/dev/null 2>&1; then
            ok "xwayland-satellite 0.8.1 (la 0.8.2 cierra los menús de Steam)"
        else
            aviso "No se pudo volver a xwayland-satellite 0.8.1: los menús de Steam se cerrarán solos"
        fi
    fi
}

# Códecs completos: el ffmpeg de Fedora (ffmpeg-free) no trae H.265/HEVC,
# ni H.264 completo, ni E-AC3, y mpv (y los navegadores, Nautilus...) no
# pueden con muchos vídeos, sobre todo los .mkv. Se cambia por el de RPM
# Fusion, que los tiene todos
codecs_completos() {
    paso "Códecs de vídeo completos (ffmpeg de RPM Fusion)"
    if ! rpm -q rpmfusion-free-release >/dev/null 2>&1; then
        local fedora
        fedora="$(rpm -E %fedora)"
        sudo dnf install -y "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$fedora.noarch.rpm" >/dev/null \
            || { aviso "No se pudo activar RPM Fusion: los .mkv con H.265 no se verán"; return 0; }
    fi
    if rpm -q ffmpeg-free >/dev/null 2>&1; then
        if sudo dnf swap -y ffmpeg-free ffmpeg --allowerasing >/dev/null; then
            ok "ffmpeg completo (H.264, H.265, E-AC3...)"
        else
            aviso "No se pudo cambiar ffmpeg-free por ffmpeg: prueba «sudo dnf swap ffmpeg-free ffmpeg --allowerasing»"
        fi
    else
        ok "ffmpeg completo (ya estaba)"
    fi
}

# uosc, la interfaz de mpv: una versión fija de GitHub (comprobando su suma),
# dentro de config/mpv (que va enlazado en ~/.config/mpv). Sus archivos
# (scripts/uosc y fonts/) no se suben al repo (.gitignore); se rehacen en
# cada ./install.sh. Para actualizarlo: sube UOSC_VERSION y UOSC_SHA256
# (sale en la página de la versión, junto a uosc.zip).
UOSC_VERSION="5.13.0"
UOSC_SHA256="4be9da3289285300fa374496c3f1bfd7bb20ac08e890d25bd5a06b28eebe4882"
uosc_bajar() {
    paso "uosc $UOSC_VERSION (la interfaz de mpv)"
    local tmp
    tmp="$(mktemp -d)"
    if curl -fsSL -o "$tmp/uosc.zip" \
            "https://github.com/tomasklaen/uosc/releases/download/$UOSC_VERSION/uosc.zip" \
            && echo "$UOSC_SHA256  $tmp/uosc.zip" | sha256sum -c --quiet - \
            && unzip -qo "$tmp/uosc.zip" -d "$REPO/config/mpv"; then
        ok "uosc $UOSC_VERSION"
    else
        aviso "No se pudo bajar uosc (o no coincide su suma): mpv usará su interfaz de siempre"
    fi
    rm -rf "$tmp"
}

# Apps de ArtCraft (artcraft.txt): no están en Fedora ni en Flathub, se
# publican como .flatpak en GitHub. De cada una se baja la última versión
# para este equipo, se comprueba con el SHA256SUMS.txt de su versión y se
# instala para tu usuario (como hace su Launcher). Las que ya tienes no se
# tocan: las actualiza el ArtCraft Launcher.
apps_artcraft() {
    paso "Apps de ArtCraft (artcraft.txt)"
    if ! command -v flatpak >/dev/null; then
        aviso "flatpak no está instalado: me lo salto"
        return 0
    fi
    # Sus runtimes (org.freedesktop.Platform) salen de Flathub
    flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo 2>/dev/null
    local arq tmp repo datos paquete sumas nombre id
    arq="$(uname -m)"
    tmp="$(mktemp -d)"
    mapfile -t APPS < <(sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$REPO/artcraft.txt" | grep -v '^[[:space:]]*$' | awk '{print $1}')
    for repo in "${APPS[@]}"; do
        # Enlaces del .flatpak de este equipo y de las sumas, de la última versión
        datos="$(curl -fsSL "https://api.github.com/repos/storytold/$repo/releases/latest" 2>/dev/null \
            | python3 -c '
import json, sys
assets = json.load(sys.stdin).get("assets", [])
url = lambda f: next((a["browser_download_url"] for a in assets if f(a["name"])), "-")
print(url(lambda n: n.endswith("-linux-" + sys.argv[1] + ".flatpak")), url(lambda n: n == "SHA256SUMS.txt"))
' "$arq" 2>/dev/null)"
        read -r paquete sumas <<< "$datos"
        if [[ -z "$paquete" || "$paquete" == "-" || "$sumas" == "-" ]]; then
            aviso "$repo: no encuentro su paquete para $arq (¿sin conexión?)"
            continue
        fi
        nombre="${paquete##*/}"                       # pdfcraft-0.8.0-linux-x86_64.flatpak
        id="ai.storyteller.${nombre%%-[0-9]*}"         # ai.storyteller.pdfcraft
        if flatpak info "$id" >/dev/null 2>&1; then
            ok "$repo ya estaba"
            continue
        fi
        if curl -fsSL -o "$tmp/$nombre" "$paquete" && curl -fsSL -o "$tmp/SHA256SUMS.txt" "$sumas" \
                && grep -q "  $nombre\$" "$tmp/SHA256SUMS.txt" \
                && (cd "$tmp" && grep "  $nombre\$" SHA256SUMS.txt | sha256sum -c --status) \
                && flatpak install --user -y --noninteractive --bundle "$tmp/$nombre" >/dev/null 2>&1; then
            ok "$repo"
        else
            error "$repo: no se pudo bajar, comprobar o instalar"
        fi
        rm -f "$tmp/$nombre" "$tmp/SHA256SUMS.txt"
    done
    rm -rf "$tmp"
}

# cliphist (historial del portapapeles) no está en los repositorios de
# Fedora 43: en ese caso se baja el programa oficial de su GitHub
# (comprobando su suma). Para actualizarlo: sube CLIPHIST_VERSION y
# CLIPHIST_SHA256 (sale en la página de la versión, junto a -linux-amd64).
CLIPHIST_VERSION="v0.7.0"
CLIPHIST_SHA256="d21ca6846bd25f7bd2dabb157912e2e07226db76be32885bc53d7f27db98d08a"
cliphist_si_falta() {
    command -v cliphist >/dev/null && return 0
    if [[ "$(uname -m)" != "x86_64" ]]; then
        aviso "cliphist no está disponible para $(uname -m): sin historial del portapapeles"
        return 0
    fi
    paso "cliphist (historial del portapapeles) desde GitHub"
    local tmp
    tmp="$(mktemp)"
    if curl -fsSL -o "$tmp" \
            "https://github.com/sentriz/cliphist/releases/download/$CLIPHIST_VERSION/$CLIPHIST_VERSION-linux-amd64" \
            && echo "$CLIPHIST_SHA256  $tmp" | sha256sum -c --quiet - \
            && sudo install -m 755 "$tmp" /usr/local/bin/cliphist; then
        ok "cliphist $CLIPHIST_VERSION en /usr/local/bin"
    else
        aviso "No se pudo descargar cliphist (o no coincide su suma): el portapapeles funciona, pero sin historial"
    fi
    rm -f "$tmp"
}

# Yazi (gestor de archivos en la terminal): no está en los repos de Fedora,
# se baja la versión oficial de GitHub a ~/.local/bin (comprobando su suma).
# Para actualizarlo: sube YAZI_VERSION y YAZI_SHA256 (sale en la página de
# la versión) y vuelve a ejecutar el instalador o «yoru update».
YAZI_VERSION="v26.9.1"
YAZI_SHA256="a02fe91d3304294048c681f010f1100856872a4e98ecf6927328e888d40a6ad2"
instalar_yazi() {
    local actual=""
    command -v yazi >/dev/null && actual="v$(yazi --version 2>/dev/null | awk '/Version:/ {print $2; exit}')"
    [[ "$actual" == "$YAZI_VERSION" ]] && return 0
    if [[ "$(uname -m)" != "x86_64" ]]; then
        aviso "Yazi no se instala solo en $(uname -m): mira https://yazi-rs.github.io"
        return 0
    fi
    paso "Yazi $YAZI_VERSION (archivos en la terminal) desde GitHub"
    local tmp
    tmp="$(mktemp -d)"
    if curl -fsSL -o "$tmp/yazi.zip" \
            "https://github.com/sxyazi/yazi/releases/download/$YAZI_VERSION/yazi-x86_64-unknown-linux-gnu.zip" \
            && echo "$YAZI_SHA256  $tmp/yazi.zip" | sha256sum -c --quiet - \
            && unzip -q "$tmp/yazi.zip" -d "$tmp"; then
        local d="$tmp/yazi-x86_64-unknown-linux-gnu"
        mkdir -p "$HOME/.local/bin" "$HOME/.local/share/zsh/site-functions"
        install -m 755 "$d/yazi" "$d/ya" "$HOME/.local/bin/"
        install -m 644 "$d/completions/_yazi" "$d/completions/_ya" "$HOME/.local/share/zsh/site-functions/" 2>/dev/null
        ok "Yazi $YAZI_VERSION en ~/.local/bin (ábrelo con «y» en la terminal)"
    else
        aviso "No se pudo descargar Yazi (o no coincide su suma): me lo salto"
    fi
    rm -rf "$tmp"
}

# -------------------------------------------------------------------- NVIDIA
# Si hay una gráfica NVIDIA se instala su driver oficial (RPM Fusion).
# Con Secure Boot activado, el driver hay que firmarlo con una clave propia
# que la BIOS debe aceptar: se prepara aquí y se registra al reiniciar.
NVIDIA_CLAVE_PENDIENTE=0
CLAVE_AKMODS="/etc/pki/akmods/certs/public_key.der"

tiene_nvidia() {
    local d
    for d in /sys/bus/pci/devices/*; do
        [[ "$(cat "$d/vendor" 2>/dev/null)" == "0x10de" ]] || continue   # 0x10de = NVIDIA
        # Clase 0x03... = tarjeta gráfica (así no cuenta el audio HDMI de la tarjeta)
        [[ "$(cat "$d/class" 2>/dev/null)" == 0x03* ]] && return 0
    done
    return 1
}

drivers_nvidia() {
    tiene_nvidia || return 0
    paso "Tarjeta gráfica NVIDIA detectada"
    if rpm -q akmod-nvidia >/dev/null 2>&1; then
        ok "El driver de NVIDIA ya estaba instalado"
        ajustes_nvidia
        return
    fi
    # Sin preguntar: sin su driver oficial va lenta y sin aceleración.
    # Para no instalarlo: YORU_NVIDIA=no ./install.sh
    if [[ "${YORU_NVIDIA:-}" == no ]]; then
        aviso "No se instala (YORU_NVIDIA=no): la gráfica irá con el driver libre (nouveau), más lento."
        return
    fi
    echo "  Su driver oficial se instala desde RPM Fusion (el repositorio de Fedora"
    echo "  para software no libre)."

    # 1. RPM Fusion (libre y no libre)
    if ! rpm -q rpmfusion-nonfree-release >/dev/null 2>&1; then
        local fedora
        fedora="$(rpm -E %fedora)"
        if ! sudo dnf install -y \
                "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$fedora.noarch.rpm" \
                "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$fedora.noarch.rpm"; then
            aviso "No se pudo añadir RPM Fusion. Sin él no hay driver de NVIDIA."
            return
        fi
    fi
    ok "RPM Fusion"

    # 2. Secure Boot: la clave tiene que existir ANTES de compilar el driver,
    #    para que salga firmado
    sudo dnf install -y akmods mokutil >/dev/null
    if mokutil --sb-state 2>/dev/null | grep -qi "enabled"; then
        paso "Secure Boot está activado: hay que registrar una clave"
        sudo kmodgenca -a >/dev/null 2>&1 || true
        if mokutil --test-key "$CLAVE_AKMODS" 2>/dev/null | grep -qi "already enrolled"; then
            ok "La clave ya estaba registrada"
        else
            echo
            echo "  El driver de NVIDIA se compila en tu equipo, y con Secure Boot la BIOS"
            echo "  solo carga lo que esté firmado con una clave que ella conozca. Vamos a"
            echo "  darle la nuestra en dos pasos:"
            echo "    · Ahora: inventa una contraseña de UN SOLO USO (se usa una vez al"
            echo "      reiniciar y ya). Consejo: solo números, p. ej. 12345678, porque en"
            echo "      esa pantalla el teclado es inglés y los símbolos cambian de sitio."
            echo "    · Al reiniciar: una pantalla azul te pedirá confirmarla (te lo"
            echo "      recuerdo al final)."
            echo
            if sudo mokutil --import "$CLAVE_AKMODS"; then
                NVIDIA_CLAVE_PENDIENTE=1
                ok "Clave preparada: se registra al reiniciar"
            else
                aviso "No se pudo preparar la clave. Repite luego: sudo mokutil --import $CLAVE_AKMODS"
            fi
        fi
    else
        ok "Secure Boot desactivado: no hace falta registrar ninguna clave"
    fi

    # 3. El driver (akmod: se recompila solo con cada kernel nuevo)
    #    + nvidia-smi y la aceleración de vídeo
    if ! sudo dnf install -y akmod-nvidia xorg-x11-drv-nvidia-cuda; then
        aviso "No se pudo instalar el driver de NVIDIA"
        return
    fi
    echo "  Compilando el driver (unos minutos; si no da tiempo, se termina solo al arrancar)..."
    sudo akmods --force >/dev/null 2>&1 || true
    ok "Driver de NVIDIA instalado"

    ajustes_nvidia
}

# Lo que necesita niri con el driver de NVIDIA (también si ya estaba instalado)
ajustes_nvidia() {
    # Ajuste de la documentación de niri: sin él, niri puede acaparar ~1 GB de VRAM
    sudo install -D -m 644 "$REPO/system/nvidia/50-niri-vram.json" \
        /etc/nvidia/nvidia-application-profiles-rc.d/50-niri-vram.json
    ok "Perfil de NVIDIA para niri (memoria de vídeo)"
    # El driver de pantalla, antes que la pantalla de inicio (si llega tarde,
    # el login se queda congelado o en negro)
    sudo install -D -m 644 "$REPO/system/nvidia/nvidia-drm.conf" /etc/modules-load.d/nvidia-drm.conf
    ok "Driver de pantalla de NVIDIA al principio del arranque"
}

# -------------------------------------------------------------------- Fuente
instalar_fuente() {
    paso "Fuente JetBrainsMono Nerd Font"
    if fc-list 2>/dev/null | grep -i "JetBrainsMono Nerd Font" >/dev/null; then
        ok "Ya estaba instalada"
        return
    fi
    mkdir -p "$FONT_DIR"
    if curl -fL --progress-bar "$FONT_URL" | tar -xJ -C "$FONT_DIR"; then
        fc-cache -f >/dev/null
        ok "Instalada en $FONT_DIR"
    else
        aviso "No se pudo descargar. Los iconos de la barra saldrán como cuadrados."
        aviso "Descárgala a mano desde https://www.nerdfonts.com/font-downloads"
    fi
}

# ------------------------------------------------------------------- Cursor
instalar_cursor() {
    paso "Cursor $CURSOR_TEMA"
    if [[ -d "$CURSOR_DIR/$CURSOR_TEMA/cursors" ]]; then
        ok "Ya estaba instalado"
        return
    fi
    mkdir -p "$CURSOR_DIR"
    if curl -fL --progress-bar "$CURSOR_URL" | tar -xJ -C "$CURSOR_DIR"; then
        ok "Instalado en $CURSOR_DIR"
    else
        aviso "No se pudo descargar: se queda el cursor de siempre"
    fi
}

# ------------------------------------------------------------------- Enlaces
# enlazar <origen en el repo> <destino en el sistema>
enlazar() {
    local origen="$1" destino="$2"

    # Ya está enlazado a este repo: nada que hacer
    if [[ -L "$destino" && "$(readlink -f "$destino")" == "$(readlink -f "$origen")" ]]; then
        ok "$(basename "$destino") (ya enlazado)"
        return
    fi

    # Existe algo: se guarda en la copia de seguridad
    if [[ -e "$destino" || -L "$destino" ]]; then
        mkdir -p "$BACKUP_DIR"
        mv "$destino" "$BACKUP_DIR/"
        aviso "$(basename "$destino") existente → copia en $BACKUP_DIR"
    fi

    mkdir -p "$(dirname "$destino")"
    ln -s "$origen" "$destino"
    ok "$destino → $origen"
}

enlazar_todo() {
    paso "Enlazando configuraciones en $CONFIG_DIR"
    for carpeta in "$REPO"/config/*/; do
        carpeta="${carpeta%/}"
        # zsh no lee ~/.config/zsh: su archivo se enlaza en ~/.zshrc (shell_zsh)
        # quickshell va aparte (abajo)
        case "$(basename "$carpeta")" in zsh|quickshell) continue ;; esac
        enlazar "$carpeta" "$CONFIG_DIR/$(basename "$carpeta")"
    done
    # Quickshell: ~/.config/quickshell es una carpeta de verdad con un enlace
    # por shell (yoru). Si fuera un enlace al repo, otros shells
    # (el de NextKDE en la sesión de KDE) se instalarían dentro del repo
    if [[ -L "$CONFIG_DIR/quickshell" && "$(readlink -f "$CONFIG_DIR/quickshell")" == "$REPO/config/quickshell" ]]; then
        rm "$CONFIG_DIR/quickshell"
    fi
    for carpeta in "$REPO"/config/quickshell/*/; do
        carpeta="${carpeta%/}"
        enlazar "$carpeta" "$CONFIG_DIR/quickshell/$(basename "$carpeta")"
    done
    # Enlaces a carpetas que ya no están en el repo (waybar, rofi...): se quitan
    local enlace
    for enlace in "$CONFIG_DIR"/* "$CONFIG_DIR"/quickshell/*; do
        if [[ -L "$enlace" && ! -e "$enlace" && "$(readlink "$enlace")" == "$REPO"/config/* ]]; then
            rm "$enlace" && ok "Quitado $enlace (ya no se usa)"
        fi
    done

    # Colores para las apps Qt y KDE. No se enlaza: Plasma (en una sesión de
    # KDE) reescribe ~/.config/kdeglobals, y con un enlace cambiaba el del
    # repo. Se le ponen las claves de config/kdeglobals y los colores del tema
    # (tema/aplicar.py --kde) y lo demás se queda
    if [[ -L "$CONFIG_DIR/kdeglobals" ]]; then
        rm "$CONFIG_DIR/kdeglobals"
    elif [[ -e "$CONFIG_DIR/kdeglobals" ]] && ! grep -q '^ColorScheme=Yoru$' "$CONFIG_DIR/kdeglobals"; then
        # La primera vez: se guarda el que había
        mkdir -p "$BACKUP_DIR"
        cp "$CONFIG_DIR/kdeglobals" "$BACKUP_DIR/"
    fi
    python3 "$REPO/tema/aplicar.py" --kde && ok "kdeglobals (iconos y colores de Yoru)"
    # Lo que hace gamemode al jugar (y el modo juego de Yoru): también un archivo
    enlazar "$REPO/config/gamemode.ini" "$CONFIG_DIR/gamemode.ini"
    # Variables de la sesión (las apps Qt usan esos colores). Al volver a entrar
    enlazar "$REPO/system/environment.d/yoru.conf" "$CONFIG_DIR/environment.d/yoru.conf"

    paso "Enlazando fondos de pantalla"
    enlazar "$REPO/wallpapers" "$HOME/.local/share/wallpapers"

    # Apps propias de Yoru (test de velocidad...): salen en el lanzador
    paso "Apps de Yoru en el lanzador"
    local app
    for app in "$REPO"/system/applications/*.desktop; do
        enlazar "$app" "$HOME/.local/share/applications/$(basename "$app")"
    done
    # Y sus iconos (Nocturno)
    for app in "$REPO"/system/icons/*.svg; do
        enlazar "$app" "$HOME/.local/share/icons/hicolor/scalable/apps/$(basename "$app")"
    done

    paso "Comando yoru (mantenimiento)"
    enlazar "$REPO/bin/yoru" "$HOME/.local/bin/yoru"
    enlazar "$REPO/bin/nocturno" "$HOME/.local/bin/nocturno"   # Nocturno (música)
    # Antes se llamaba «yoru-musica»: fuera los enlaces viejos, si quedaban
    if [ -L "$HOME/.local/bin/yoru-musica" ]; then rm -f "$HOME/.local/bin/yoru-musica"; fi
    if [ -L "$HOME/.local/share/applications/yoru-musica.desktop" ]; then
        rm -f "$HOME/.local/share/applications/yoru-musica.desktop"
    fi
    # Meteosat ya no es un comando de terminal: es una ventana de Yoru
    # (paneles/Meteosat.qml). Fuera el enlace viejo, si quedaba
    if [ -L "$HOME/.local/bin/meteosat" ]; then rm -f "$HOME/.local/bin/meteosat"; fi

    # Git ya guarda que son ejecutables; esto es solo por si vino en un .zip
    chmod +x "$REPO"/config/niri/scripts/*.sh "$REPO"/config/quickshell/yoru/scripts/* \
        "$REPO"/wallpapers/descargar.sh "$REPO"/bin/yoru "$REPO"/bin/nocturno 2>/dev/null || true
    mkdir -p "$HOME/Pictures/Screenshots"
}

# ------------------------------------------------------------------- Fondos
# Los fondos no están en el repo (son de sus autores): se descargan de
# wallhaven.cc. Son bastantes MB, así que se pregunta antes.
bajar_fondos() {
    paso "Fondos de pantalla"
    # Sin preguntar: unos pocos de la lista (wallpapers/wallhaven.txt), para
    # empezar. Más, en Ajustes › Fondo › Descubrir o con wallpapers/descargar.sh
    local quiero=6 hay
    hay=$(find "$REPO/wallpapers" -maxdepth 1 -type f \( -iname '*.jpg' -o -iname '*.jpeg' \
        -o -iname '*.png' -o -iname '*.webp' \) | wc -l)
    if (( hay >= quiero )); then
        ok "Ya hay $hay"
        return
    fi
    if "$REPO/wallpapers/descargar.sh" "$quiero" >/dev/null; then
        ok "Fondos descargados (más en Ajustes › Fondo › Descubrir)"
    else
        aviso "No se pudieron bajar algunos (¿sin internet?). Reintenta con wallpapers/descargar.sh"
    fi
}

# ------------------------------------------------------------------ Sistema
configurar_sistema() {
    paso "Servicios del sistema"
    # --now: los arranca ya, sin esperar a reiniciar. Si ya estaban, no pasa nada.
    for servicio in bluetooth tuned-ppd; do
        if sudo systemctl enable --now "$servicio" >/dev/null 2>&1; then
            ok "$servicio"
        else
            aviso "$servicio no se pudo activar (¿no está instalado?)"
        fi
    done

    # Carpetas personales (Descargas, Imágenes...), según el idioma del sistema
    xdg-user-dirs-update 2>/dev/null && ok "Carpetas personales"

    brave_nvidia
    steam_niri
    hyprfm_ventanas
    ajustes_juegos
    apps_predeterminadas
    raton_clics

    pantalla_login
    pantalla_arranque
    menu_grub
}

# Los paneles se cierran al pulsar fuera sin tragarse ese clic: hay que poder
# leer los clics del ratón (solo los ratones, no los teclados)
raton_clics() {
    if sudo install -D -m 644 "$REPO/system/udev/70-yoru-raton.rules" \
            /etc/udev/rules.d/70-yoru-raton.rules; then
        sudo udevadm control --reload >/dev/null 2>&1 || true
        sudo udevadm trigger --subsystem-match=input --action=change >/dev/null 2>&1 || true
        ok "Los paneles ven los clics de fuera"
    else
        aviso "No se pudo instalar la regla del ratón: los paneles tapan la pantalla para cerrarse al pulsar fuera"
    fi
}

# Pantalla de arranque (Plymouth): el 夜 sobre fondo oscuro mientras arranca
# Linux, en vez de la pantalla gris de una Fedora mínima.
# Los archivos son de root: se copian. Rehacer el initramfs tarda un rato,
# así que solo se hace si el tema es nuevo o ha cambiado
pantalla_arranque() {
    paso "Pantalla de arranque (Plymouth)"
    if ! command -v plymouth-set-default-theme >/dev/null || ! rpm -q plymouth-plugin-script >/dev/null 2>&1; then
        aviso "Falta plymouth o plymouth-plugin-script, me lo salto"
        return
    fi
    local dir=/usr/share/plymouth/themes/yoru cambiado=0 f
    sudo install -d "$dir"
    for f in "$REPO"/system/plymouth/yoru/*; do
        if ! cmp -s "$f" "$dir/$(basename "$f")"; then
            sudo install -m 644 "$f" "$dir/"
            cambiado=1
        fi
    done
    if [[ "$(plymouth-set-default-theme)" != yoru ]] || (( cambiado )); then
        echo "  Rehaciendo el initramfs (tarda un minuto)..."
        if sudo plymouth-set-default-theme -R yoru >/dev/null 2>&1; then
            ok "Tema Yoru puesto: se verá al reiniciar"
        else
            aviso "No se pudo poner. Prueba: sudo plymouth-set-default-theme -R yoru"
        fi
    else
        ok "Ya estaba puesto"
    fi
    # Sin «rhgb quiet» en la línea del kernel no se ve (Fedora ya los pone)
    if ! grep -qw rhgb /proc/cmdline; then
        sudo grubby --update-kernel=ALL --args="rhgb quiet" && ok "Añadido rhgb quiet al kernel"
    fi
}

# Menú de arranque (GRUB) con el estilo de Yoru. Lo que se cambia de
# /etc/default/grub se guarda antes en /etc/default/grub.original
GRUB_TEMA=/boot/grub2/themes/yoru
menu_grub() {
    paso "Menú de arranque (GRUB)"
    if [[ ! -f /etc/default/grub ]] || ! command -v grub2-mkconfig >/dev/null; then
        aviso "Este equipo no arranca con GRUB, me lo salto"
        return
    fi
    sudo install -d "$GRUB_TEMA"
    sudo cp -r "$REPO"/system/grub/yoru/. "$GRUB_TEMA/"

    # Las fuentes que pide theme.txt, en el formato de GRUB (.pf2):
    # <archivo .pf2>:<tamaño>:<fuente>[:negrita]. Adwaita Sans es una sola
    # fuente variable: la negrita la hace grub2-mkfont (-b)
    local adw=/usr/share/fonts/adwaita-sans-fonts/AdwaitaSans-Regular.ttf
    local jb=/usr/share/fonts/jetbrains-mono-fonts/JetBrainsMono-Regular.otf
    local fuente pf2 tam ttf negrita
    sudo rm -f "$GRUB_TEMA"/jetbrains-{Regular-18,Bold-18}.pf2   # las de antes de Adwaita
    for fuente in "jetbrains-16:16:$jb" "adwaita-16:16:$adw" "adwaita-22:22:$adw" "adwaita-negrita-22:22:$adw:-b"; do
        IFS=: read -r pf2 tam ttf negrita <<< "$fuente"
        [[ -f "$GRUB_TEMA/$pf2.pf2" ]] && continue
        if [[ -f "$ttf" ]] && command -v grub2-mkfont >/dev/null; then
            sudo grub2-mkfont $negrita -s "$tam" -o "$GRUB_TEMA/$pf2.pf2" "$ttf" 2>/dev/null
        else
            aviso "Sin grub2-mkfont o sin $(basename "$ttf"): GRUB usará su letra"
        fi
    done

    [[ -f /etc/default/grub.original ]] || sudo cp /etc/default/grub /etc/default/grub.original
    _grub_opcion() {   # _grub_opcion <variable> <valor>: la cambia o la añade
        if grep -q "^$1=" /etc/default/grub; then
            sudo sed -i "s|^$1=.*|$1=\"$2\"|" /etc/default/grub
        else
            echo "$1=\"$2\"" | sudo tee -a /etc/default/grub >/dev/null
        fi
    }
    _grub_opcion GRUB_TERMINAL_OUTPUT gfxterm   # modo gráfico (Fedora trae «console»)
    # La resolución de tu pantalla (la de niri, si está abierto): con «auto»
    # a secas, la UEFI suele dar 1920x1080 y en pantallas mayores se ve
    # estirado y borroso. Si la UEFI no la tiene, GRUB pasa a «auto»
    local resolucion
    resolucion="$(niri msg outputs 2>/dev/null | grep -m1 'Current mode' | grep -oE '[0-9]+x[0-9]+' || true)"
    _grub_opcion GRUB_GFXMODE "${resolucion:+$resolucion,}auto"
    _grub_opcion GRUB_THEME "$GRUB_TEMA/theme.txt"
    # Linux sigue con la pantalla de GRUB hasta que sale Plymouth (sin esto,
    # unos segundos en negro al elegir)
    _grub_opcion GRUB_GFXPAYLOAD_LINUX keep

    if sudo grub2-mkconfig -o /boot/grub2/grub.cfg >/dev/null 2>&1; then
        ok "Tema Yoru puesto: se verá al reiniciar (para quitarlo: sudo cp /etc/default/grub.original /etc/default/grub)"
    else
        aviso "grub2-mkconfig ha fallado. Prueba a mano: sudo grub2-mkconfig -o /boot/grub2/grub.cfg"
    fi
}

# Para jugar: el kernel sin la mitigación de split locks, que da tirones en
# algunos juegos (system/sysctl/99-yoru-juegos.conf), y tu usuario en el
# grupo gamemode: sin él, gamemode no puede poner la CPU a tope ni dar más
# prioridad al juego (vale al volver a entrar en la sesión). Y el firewall,
# abierto para jugar en línea
ajustes_juegos() {
    if getent group gamemode >/dev/null && ! id -nG "$USER" | grep -qw gamemode; then
        sudo usermod -aG gamemode "$USER" && ok "Tu usuario, en el grupo gamemode"
    fi
    sudo install -D -m 644 "$REPO/system/sysctl/99-yoru-juegos.conf" /etc/sysctl.d/99-yoru-juegos.conf
    sudo sysctl -q -p /etc/sysctl.d/99-yoru-juegos.conf >/dev/null 2>&1 || true
    ok "Kernel ajustado para jugar (split locks)"

    # NTSync: Proton sincroniza los hilos del juego en el kernel (/dev/ntsync)
    # en vez de imitarlo. Fedora trae el módulo pero no lo carga solo: se
    # carga ahora y en cada arranque (system/modules-load/yoru-ntsync.conf)
    if modinfo ntsync >/dev/null 2>&1; then
        sudo install -D -m 644 "$REPO/system/modules-load/yoru-ntsync.conf" /etc/modules-load.d/yoru-ntsync.conf
        sudo modprobe ntsync 2>/dev/null || true
        if [[ -r /dev/ntsync && -w /dev/ntsync ]]; then
            ok "NTSync activado (Proton, más fluido)"
        else
            aviso "NTSync se cargará al reiniciar"
        fi
    fi

    # El firewall: la zona public de una Fedora mínima solo deja entrar ssh,
    # y así las partidas P2P (Call of Duty...) no conectan. Se abren los
    # puertos de los juegos (system/firewalld/yoru-juegos.xml) y las
    # respuestas de UPnP del router (los juegos piden con él que les abra
    # sus puertos; sin esto, el NAT se queda en «estricto»)
    if systemctl is-active -q firewalld; then
        sudo install -D -m 644 "$REPO/system/firewalld/yoru-juegos.xml" /etc/firewalld/services/yoru-juegos.xml
        sudo firewall-cmd -q --reload
        local zona
        zona="$(firewall-cmd --get-default-zone)"
        sudo firewall-cmd -q --permanent --zone="$zona" --add-service=yoru-juegos --add-service=upnp-client
        sudo firewall-cmd -q --reload
        ok "Firewall abierto para jugar en línea (zona $zona)"
    fi
}

# Steam con -system-composer (lo recomienda la guía de niri): sin él, con
# xwayland-satellite el clic en sus menús se pierde (Steam › Ajustes no abre
# nada) y en algunos equipos la ventana sale negra. Como Brave, se copia su
# .desktop a ~/.local/share/applications con la opción en cada Exec; se
# rehace en cada ./install.sh por si Steam cambia el suyo. Y los sombreadores
# de Vulkan, con menos hilos (ver abajo)
steam_niri() {
    local origen=/usr/share/applications/steam.desktop
    local destino="$HOME/.local/share/applications/steam.desktop"
    [[ -f "$origen" ]] || return 0
    mkdir -p "$(dirname "$destino")"
    sed -E 's|^(Exec=[^ ]+)|\1 -system-composer|' "$origen" > "$destino"
    ok "Steam con -system-composer (sus menús funcionan con niri)"

    # Sombreadores de Vulkan (los que precompila antes de jugar): con 4 hilos
    # en vez de todos. Tarda algo más, pero la CPU no se pone a 95 °C
    local dev="$HOME/.local/share/Steam/steam_dev.cfg"
    if [[ -d "$(dirname "$dev")" ]] && ! grep -q unShaderBackgroundProcessingThreads "$dev" 2>/dev/null; then
        echo "unShaderBackgroundProcessingThreads 4" >> "$dev"
        ok "Steam compila los sombreadores con 4 hilos (menos calor)"
    fi
}

# HyprFM, una ventana nueva cada vez que se abre una carpeta. Por su cuenta,
# si ya hay una abierta y se le pasa una carpeta (Mod+E, «Abrir en Archivos»,
# xdg-open...), la añade como pestaña en esa ventana; con --new-window abre
# otra independiente. Como Steam y Brave, se copia su .desktop a
# ~/.local/share/applications con la opción en el Exec que recibe carpetas
# (manda sobre el del Flatpak) y se rehace en cada ./install.sh
hyprfm_ventanas() {
    local id=io.github.soyeb_jim285.HyprFM
    local destino="$HOME/.local/share/applications/$id.desktop"
    local origen
    for origen in "$HOME/.local/share/flatpak/exports/share/applications/$id.desktop" \
                  "/var/lib/flatpak/exports/share/applications/$id.desktop" ""; do
        [[ -f "$origen" ]] && break
    done
    [[ -n "$origen" ]] || return 0
    mkdir -p "$(dirname "$destino")"
    sed -E "/^Exec=.*%[fFuU]/ s| $id | $id --new-window |" "$origen" > "$destino"
    ok "HyprFM abre cada carpeta en una ventana propia"
}

# Brave con NVIDIA: en Wayland parpadea y hace cosas raras al hacer scroll
# (sobre todo en YouTube), incluso con sincronización explícita. Por XWayland
# va bien. Brave no lee un archivo de opciones, así que se copia su .desktop
# a ~/.local/share/applications con la opción en cada Exec (manda sobre el
# del sistema; Mod+B lo abre con gtk-launch, así que también la lleva). Se
# rehace en cada ./install.sh por si Brave cambia el suyo. Sin NVIDIA, el de
# siempre: en Wayland va bien
brave_nvidia() {
    local origen=/usr/share/applications/brave-browser.desktop
    local destino="$HOME/.local/share/applications/brave-browser.desktop"
    [[ -f "$origen" ]] || return 0
    if ! tiene_nvidia; then
        rm -f "$destino"
        return 0
    fi
    mkdir -p "$(dirname "$destino")"
    sed -E 's|^(Exec=[^ ]+)|\1 --ozone-platform=x11|' "$origen" > "$destino"
    ok "Brave por XWayland (con NVIDIA, en Wayland parpadea)"
}

# OnlyOffice, con el tema oscuro (como el resto de Yoru). Lo demás de su
# configuración (la ventana, los recientes...) se queda
onlyoffice_oscuro() {
    local cfg="$HOME/.var/app/org.onlyoffice.desktopeditors/config/onlyoffice/DesktopEditors.conf"
    mkdir -p "$(dirname "$cfg")"
    python3 - "$cfg" <<'PY'
import configparser, sys
ruta = sys.argv[1]
c = configparser.ConfigParser(interpolation=None)
c.optionxform = str
c.read(ruta)
if not c.has_section("General"):
    c.add_section("General")
c["General"]["UITheme"] = "theme-dark"
with open(ruta, "w") as f:
    c.write(f, space_around_delimiters=False)
PY
}

# El audio nunca al navegador: Zen Browser dice que abre .flac, .ogg y
# .webm, y era la siguiente opción si el sistema no usaba la predeterminada
# (se abrían canciones en el navegador). Se le quita en mimeapps.list
# ([Removed Associations]); lo demás del archivo se queda
audio_sin_navegador() {
    python3 - "$HOME/.config/mimeapps.list" <<'PY'
import os, sys
ruta = sys.argv[1]
try:
    lineas = open(ruta, encoding="utf-8").read().rstrip("\n").split("\n")
except FileNotFoundError:
    lineas = []
if "[Removed Associations]" not in lineas:
    lineas += ["", "[Removed Associations]"]
i = lineas.index("[Removed Associations]")
fin = next((j for j in range(i + 1, len(lineas)) if lineas[j].startswith("[")), len(lineas))
seccion = lineas[i + 1:fin]
for tipo in ("audio/flac", "audio/ogg", "audio/webm"):
    app = "app.zen_browser.zen.desktop"
    k = next((n for n, l in enumerate(seccion) if l.startswith(tipo + "=")), None)
    if k is None:
        seccion.append(f"{tipo}={app};")
    elif app not in seccion[k]:
        seccion[k] = seccion[k].rstrip(";") + f";{app};"
lineas[i + 1:fin] = seccion
os.makedirs(os.path.dirname(ruta), exist_ok=True)
open(ruta + ".tmp", "w", encoding="utf-8").write("\n".join(lineas) + "\n")
os.replace(ruta + ".tmp", ruta)
PY
    ok "El audio nunca se abre en el navegador"
}

# La configuración de Elisa (~/.var/app/org.kde.elisa/config/elisarc): la
# biblioteca, solo la carpeta Música de casa (no el NAS) y sin repasarla al
# arrancar. Lo demás que tenga el archivo se queda
elisa_config() {
    local cfg="$HOME/.var/app/org.kde.elisa/config/elisarc"
    local musica
    musica="$(xdg-user-dir MUSIC 2>/dev/null)"
    [[ -n "$musica" && "$musica" != "$HOME" ]] || musica="$HOME/Música"
    mkdir -p "$(dirname "$cfg")"
    python3 - "$cfg" "$musica" <<'PY'
import configparser, sys
ruta, musica = sys.argv[1], sys.argv[2]
c = configparser.ConfigParser(interpolation=None)
c.optionxform = str                     # Elisa distingue mayúsculas
c.read(ruta)
if not c.has_section("ElisaFileIndexer"):
    c.add_section("ElisaFileIndexer")
c["ElisaFileIndexer"]["RootPath"] = musica
c["ElisaFileIndexer"]["ScanAtStartup"] = "false"
with open(ruta, "w") as f:
    c.write(f, space_around_delimiters=False)
PY
    ok "Elisa: biblioteca solo en $musica, sin repasarla al arrancar"
}

# Apps para abrir documentos. Los PDF con Okular (paquete del sistema: ve las
# impresoras de CUPS; PdfCraft se quitó porque desde su Flatpak no las veía).
# Documentos, hojas de cálculo y presentaciones de Office, con OnlyOffice
# (Flathub). Los .txt, .md y .html van a un editor de texto o al navegador
apps_predeterminadas() {
    local apps="$HOME/.local/share/flatpak/exports/share/applications"
    _app() {   # _app <id de flatpak> <nombre> <tipos...>
        local id="$1" nombre="$2"; shift 2
        [[ -f "$apps/$id.desktop" ]] || return 1
        xdg-mime default "$id.desktop" "$@" 2>/dev/null && ok "$nombre"
    }
    [[ -f /usr/share/applications/org.kde.okular.desktop ]] \
        && xdg-mime default org.kde.okular.desktop application/pdf 2>/dev/null \
        && ok "PDF → Okular"
    # Documentos y hojas de cálculo → OnlyOffice (de Flathub; antes WordCraft
    # y GridCraft)
    [[ -f "$apps/org.onlyoffice.desktopeditors.desktop" ]] \
        || flatpak install --user -y --noninteractive flathub org.onlyoffice.desktopeditors >/dev/null 2>&1
    onlyoffice_oscuro
    _app org.onlyoffice.desktopeditors "Documentos de texto → OnlyOffice" \
        application/vnd.openxmlformats-officedocument.wordprocessingml.document \
        application/vnd.ms-word.document.macroEnabled.12 \
        application/vnd.openxmlformats-officedocument.wordprocessingml.template \
        application/vnd.ms-word.template.macroEnabled.12 \
        application/msword application/msword-template \
        application/vnd.oasis.opendocument.text application/rtf text/rtf
    _app org.onlyoffice.desktopeditors "Presentaciones → OnlyOffice" \
        application/vnd.openxmlformats-officedocument.presentationml.presentation \
        application/vnd.openxmlformats-officedocument.presentationml.template \
        application/vnd.openxmlformats-officedocument.presentationml.slideshow \
        application/vnd.ms-powerpoint application/vnd.oasis.opendocument.presentation
    # (las presentaciones propias de DeckCraft, con DeckCraft)
    _app ai.storyteller.deckcraft "Presentaciones .deckcraft → DeckCraft" application/x-deckcraft
    _app org.onlyoffice.desktopeditors "Hojas de cálculo → OnlyOffice" \
        application/vnd.openxmlformats-officedocument.spreadsheetml.sheet \
        application/vnd.ms-excel.sheet.macroEnabled.12 \
        application/vnd.ms-excel.sheet.binary.macroEnabled.12 \
        application/vnd.oasis.opendocument.spreadsheet text/csv text/tab-separated-values
    # Carpetas → Strata (su tema «Yoru» lo hace tema/aplicar.py); si no está,
    # Dolphin. Mod+E, «Mostrar en la carpeta» y lo demás siguen a este (archivos.sh)
    if [[ -f /usr/share/applications/io.github.lgse.Strata.desktop ]]; then
        xdg-mime default io.github.lgse.Strata.desktop inode/directory 2>/dev/null \
            && ok "Carpetas → Strata"
    elif [[ -f /usr/share/applications/org.kde.dolphin.desktop ]]; then
        xdg-mime default org.kde.dolphin.desktop inode/directory 2>/dev/null \
            && ok "Carpetas → Dolphin"
    fi
    # Imágenes → swayimg y vídeos → mpv (con uosc), los dos con los colores
    # de Yoru y en una sola ventana: a través de «yoru abrir»
    # (system/applications/yoru-imagenes.desktop y yoru-videos.desktop)
    [[ -f /usr/share/applications/swayimg.desktop ]] \
        && xdg-mime default yoru-imagenes.desktop image/jpeg image/png image/gif image/webp image/avif \
            image/heif image/heic image/bmp image/tiff image/svg+xml image/x-icon image/jxl 2>/dev/null \
        && ok "Imágenes → swayimg"
    [[ -f /usr/share/applications/mpv.desktop ]] \
        && xdg-mime default yoru-videos.desktop video/mp4 video/x-matroska video/webm video/quicktime \
            video/x-msvideo video/mpeg video/ogg video/x-flv video/3gpp video/mp2t 2>/dev/null \
        && ok "Vídeos → mpv"
    # Música → Elisa (de Flathub: así no trae medio KDE al sistema; coge los
    # colores de Yoru por config/kdeglobals). Al abrir una canción salta a
    # ella. Puede abrir la música del NAS, pero NO la tiene en su biblioteca:
    # con las 3.000 canciones del NAS, al arrancar se ponía a leerlas todas
    # cada vez. Su biblioteca: solo ~/Música, y sin repasarla al arrancar
    [[ -f "$apps/org.kde.elisa.desktop" ]] \
        || flatpak install --user -y --noninteractive flathub org.kde.elisa >/dev/null 2>&1
    [[ -d /mnt/synology/Musica ]] \
        && flatpak override --user --filesystem=/mnt/synology/Musica:ro org.kde.elisa 2>/dev/null
    elisa_config
    _app org.kde.elisa "Música → Elisa" audio/mpeg audio/flac audio/x-flac audio/ogg \
        audio/x-vorbis+ogg audio/opus audio/x-opus+ogg audio/mp4 audio/x-m4a audio/aac \
        audio/wav audio/x-wav audio/x-aiff audio/x-ape audio/x-wavpack audio/x-mpegurl
    # …pero el audio lo abre Nocturno, el de Yoru (bin/nocturno); Elisa se
    # queda instalada por si acaso. La lista de playlists (.m3u) sigue en Elisa
    xdg-mime default nocturno.desktop audio/mpeg audio/flac audio/x-flac audio/ogg \
        audio/x-vorbis+ogg audio/opus audio/x-opus+ogg audio/mp4 audio/x-m4a audio/aac \
        audio/wav audio/x-wav audio/x-aiff audio/x-ape audio/x-wavpack 2>/dev/null \
        && ok "Música → Nocturno"
    audio_sin_navegador
    # Texto plano: el editor de texto (si no, una app de documentos se los queda)
    [[ -f /usr/share/applications/org.gnome.TextEditor.desktop ]] \
        && xdg-mime default org.gnome.TextEditor.desktop text/plain text/markdown text/x-log 2>/dev/null \
        && ok "Texto plano → Editor de texto"
    return 0
}

# Pantalla de inicio de sesión. Si el sistema ya tiene otra (GDM en una
# Fedora con GNOME), se queda esa, sin preguntar; para cambiarla por la de
# Yoru: YORU_LOGIN=yoru ./install.sh (GNOME sigue en su desplegable)
pantalla_login() {
    paso "Pantalla de inicio de sesión"
    if ! command -v greetd >/dev/null; then
        aviso "greetd no está instalado, me lo salto"
        return
    fi
    local actual=""
    [[ -e /etc/systemd/system/display-manager.service ]] \
        && actual="$(basename "$(readlink -f /etc/systemd/system/display-manager.service)" .service)"
    if [[ -n "$actual" && "$actual" != "greetd" ]]; then
        if [[ "${YORU_LOGIN:-}" != yoru ]]; then
            ok "Sigues con la tuya ($actual). Para la de Yoru: YORU_LOGIN=yoru ./install.sh"
            return
        fi
        sudo systemctl disable "$actual" >/dev/null 2>&1
        ok "Cambiada $actual por la de Yoru. Para volver: sudo systemctl disable greetd && sudo systemctl enable $actual"
    fi

    # Todo esto es de root (lo usa el usuario "greetd", no tú): se copia.
    # La config original de greetd se guarda una vez, por si quieres volver
    if [[ -f /etc/greetd/config.toml && ! -f /etc/greetd/config.toml.original ]]; then
        sudo cp /etc/greetd/config.toml /etc/greetd/config.toml.original
    fi
    local f
    for f in config.toml niri-greeter.kdl gtkgreet.css; do
        sudo install -m 644 "$REPO/system/greetd/$f" "/etc/greetd/$f"
    done
    # La pantalla de inicio de Yoru (Quickshell): la misma que la de bloqueo
    sudo install -D -m 644 "$REPO/system/greetd/yoru/shell.qml" /etc/greetd/yoru/shell.qml
    sudo install -D -m 644 "$REPO/config/quickshell/yoru/bloqueo/Cerradura.qml" /etc/greetd/yoru/Cerradura.qml
    # Tus colores y tu letra: los escribe tu sesión (bloqueo/Bloqueo.qml), así que es tuyo
    [[ -f /usr/share/backgrounds/yoru/inicio.json ]] \
        || sudo install -D -m 644 -o "$USER" /dev/null /usr/share/backgrounds/yoru/inicio.json

    # Monitores y ratón como en tu sesión, y tu cursor (tu ~/.local no lo ve)
    [[ -f "$HOME/.config/niri/local.kdl" ]] \
        && sudo install -m 644 "$HOME/.config/niri/local.kdl" /etc/greetd/local.kdl
    [[ -f "$HOME/.config/niri/raton.kdl" ]] \
        && sudo install -m 644 "$HOME/.config/niri/raton.kdl" /etc/greetd/raton.kdl
    [[ -d "$CURSOR_DIR/$CURSOR_TEMA/cursors" && ! -d "/usr/share/icons/$CURSOR_TEMA" ]] \
        && sudo cp -r "$CURSOR_DIR/$CURSOR_TEMA" /usr/share/icons/

    # Fondo: el que tengas puesto ahora; si no, el primero de la lista
    local fondo=""
    [[ -f "$HOME/.cache/wallpaper-actual" ]] && fondo="$(readlink -f "$(cat "$HOME/.cache/wallpaper-actual")" 2>/dev/null || true)"
    if [[ ! -f "$fondo" ]]; then
        fondo="$(ls "$REPO"/wallpapers/{anime,wallhaven}-* 2>/dev/null | head -n1 || true)"
    fi
    # Es tuyo (no de root) para que wallpaper.sh lo cambie al elegir fondo.
    # Desenfocado (wallpaper.sh hace lo mismo al cambiar de fondo).
    # Sin ningún fondo bajado, uno de color liso: al elegir fondo, wallpaper.sh lo cambia
    if [[ -f "$fondo" ]]; then
        sudo install -D -m 644 -o "$USER" "$fondo" /usr/share/backgrounds/yoru/inicio
        command -v magick >/dev/null \
            && magick "$fondo" -resize 1920x1080^ -blur 0x24 -modulate 70,80 "jpg:/usr/share/backgrounds/yoru/inicio" \
            && echo "$fondo" > "$HOME/.cache/fondo-inicio-origen"
    else
        sudo install -D -m 644 -o "$USER" /dev/null /usr/share/backgrounds/yoru/inicio
        command -v magick >/dev/null \
            && magick -size 1920x1080 "xc:#2e3440" "png:/usr/share/backgrounds/yoru/inicio"
        aviso "Sin fondos bajados: la pantalla de inicio será de color liso hasta que elijas uno"
    fi

    # Lista de sesiones para el desplegable (Niri, y GNOME si lo tienes)
    [[ -x /usr/libexec/gtkgreet-update-environments ]] \
        && sudo /usr/libexec/gtkgreet-update-environments --write >/dev/null 2>&1 || true

    sudo systemctl enable greetd >/dev/null 2>&1
    sudo systemctl set-default graphical.target >/dev/null 2>&1
    ok "Pantalla de inicio gráfica (greetd + gtkgreet) activada: se verá al reiniciar"
}

# -------------------------------------------------------------------- Barra
# La barra y los paneles (Quickshell) arrancan como servicio de usuario:
# si se caen, systemd los levanta. Solo arrancan con niri, no en GNOME.
activar_barra() {
    paso "Barra y paneles (Quickshell)"
    enlazar "$REPO/system/systemd/yoru-shell.service" "$CONFIG_DIR/systemd/user/yoru-shell.service"
    # Las notificaciones también son cosa de la barra (antes, mako)
    enlazar "$REPO/system/dbus/org.freedesktop.Notifications.service" \
        "$HOME/.local/share/dbus-1/services/org.freedesktop.Notifications.service"
    # «Mostrar en la carpeta» de los navegadores: al gestor predeterminado
    # (archivos.sh), no siempre a Nautilus
    enlazar "$REPO/system/dbus/org.freedesktop.FileManager1.service" \
        "$HOME/.local/share/dbus-1/services/org.freedesktop.FileManager1.service"
    pkill -x mako 2>/dev/null || true
    systemctl --user daemon-reload >/dev/null 2>&1 || true
    # Otras barras ya no hacen falta: si estaban activas, se apagan (no se
    # desinstalan). Para volver a DMS:  systemctl --user enable dms
    systemctl --user disable waybar.service >/dev/null 2>&1 || true
    if systemctl --user is-enabled dms.service >/dev/null 2>&1; then
        systemctl --user disable dms.service >/dev/null 2>&1 \
            && ok "DankMaterialShell desactivado (sigue instalado)"
    fi
    if systemctl --user enable yoru-shell.service >/dev/null 2>&1; then
        ok "Servicio yoru-shell activado"
    else
        aviso "No se pudo activar yoru-shell.service (¿está instalado quickshell?)"
    fi
}

# --------------------------------------------------------------- Apps GTK
# Tema oscuro e iconos para Nautilus, Calendario, etc.
# (son ajustes del sistema: también se notan si vuelves a GNOME)
# Los iconos, los de config/kdeglobals (Papirus-Dark de serie; se cambian
# con «yoru iconos»): así todo usa el mismo tema
ajustes_gtk() {
    paso "Tema oscuro para las apps GTK"
    local iconos
    iconos="$(awk -F= '/^\[Icons\]/ {e = 1; next} /^\[/ {e = 0} e && $1 == "Theme" {print $2; exit}' "$REPO/config/kdeglobals")"
    iconos="${iconos:-Papirus-Dark}"
    if ! command -v gsettings >/dev/null; then
        aviso "gsettings no está disponible, me lo salto"
        return
    fi
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'   # GTK4 / libadwaita
    # GTK3: "Adwaita-dark" ya no existe en GTK 3.24.5x (vuelve en silencio al
    # tema claro). adw-gtk3-dark además se ve igual que las apps GTK4.
    gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3-dark'
    gsettings set org.gnome.desktop.interface icon-theme "$iconos"
    # El cursor, también en las apps (niri lo pone en config.kdl → cursor)
    gsettings set org.gnome.desktop.interface cursor-theme "$CURSOR_TEMA"
    gsettings set org.gnome.desktop.interface cursor-size 24
    # Sin botón de minimizar: niri no minimiza y Brave/Chrome (que dibujan sus
    # botones según esto) se quedaban congelados creyéndose minimizados
    gsettings set org.gnome.desktop.wm.preferences button-layout 'appmenu:maximize,close'
    # Lo mismo para las apps GTK3 que van por Xwayland (leen este archivo)
    mkdir -p "$HOME/.config/gtk-3.0"
    cat > "$HOME/.config/gtk-3.0/settings.ini" <<INI
[Settings]
gtk-theme-name=adw-gtk3-dark
gtk-application-prefer-dark-theme=true
gtk-icon-theme-name=$iconos
gtk-cursor-theme-name=$CURSOR_TEMA
gtk-cursor-theme-size=24
gtk-decoration-layout=appmenu:maximize,close
INI
    # Apps X11 antiguas (Xwayland): leen el cursor «default»
    mkdir -p "$HOME/.icons/default"
    printf '[Icon Theme]\nInherits=%s\n' "$CURSOR_TEMA" > "$HOME/.icons/default/index.theme"
    ok "Tema oscuro (adw-gtk3-dark), iconos $iconos y cursor $CURSOR_TEMA"

    # Blueman sin icono en la bandeja (la barra ya tiene su módulo).
    # El agente que muestra el PIN al emparejar sigue funcionando.
    gsettings set org.blueman.general plugin-list "['!StatusNotifierItem']" 2>/dev/null \
        && ok "Blueman sin icono en la bandeja"
}

# ---------------------------------------------------------------------- zsh
# Oh My Zsh y sus dos plugins se bajan de GitHub (no se usan los paquetes de
# Fedora: Oh My Zsh los busca en su carpeta custom/plugins)
OMZ_DIR="$HOME/.oh-my-zsh"
OMZ_PLUGINS=(
    "zsh-autosuggestions https://github.com/zsh-users/zsh-autosuggestions"
    "zsh-syntax-highlighting https://github.com/zsh-users/zsh-syntax-highlighting"
)

shell_zsh() {
    paso "Terminal: zsh con Oh My Zsh"
    if ! command -v zsh >/dev/null; then
        aviso "zsh no está instalado, me lo salto"
        return
    fi

    if [[ -d "$OMZ_DIR" ]]; then
        ok "Oh My Zsh (ya estaba)"
    elif git clone -q --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$OMZ_DIR"; then
        ok "Oh My Zsh en $OMZ_DIR"
    else
        aviso "No se pudo bajar Oh My Zsh: la terminal funcionará, pero sin tema ni plugins"
    fi

    local linea nombre url
    for linea in "${OMZ_PLUGINS[@]}"; do
        read -r nombre url <<<"$linea"
        # Puede que ya lo tengas en plugins/ en vez de en custom/plugins/
        if [[ -d "$OMZ_DIR/custom/plugins/$nombre" || -d "$OMZ_DIR/plugins/$nombre" ]]; then
            ok "$nombre (ya estaba)"
        elif [[ -d "$OMZ_DIR" ]] && git clone -q --depth 1 "$url" "$OMZ_DIR/custom/plugins/$nombre"; then
            ok "$nombre"
        else
            aviso "No se pudo bajar $nombre"
        fi
    done

    enlazar "$REPO/config/zsh/zshrc" "$HOME/.zshrc"
    enlazar "$REPO/config/zsh/zshenv" "$HOME/.zshenv"
    # Claves de API y demás cosas tuyas: aquí, fuera del repo
    [[ -e "$HOME/.zshrc.local" ]] || install -m 600 /dev/null "$HOME/.zshrc.local"

    local zsh_ruta
    zsh_ruta="$(command -v zsh)"
    if [[ "$(getent passwd "$USER" | cut -d: -f7)" == "$zsh_ruta" ]]; then
        ok "zsh ya es tu shell"
    elif sudo usermod -s "$zsh_ruta" "$USER"; then
        ok "zsh es ahora tu shell (se nota al volver a entrar)"
    else
        aviso "No se pudo cambiar la shell. Hazlo a mano con:  chsh -s $zsh_ruta"
    fi
}

# Strata con el tema «Yoru» (los colores los escribe tema/aplicar.py, que
# necesita la carpeta ya hecha) y sin la vista previa que salta al seleccionar
# un archivo. Solo si sigue con su tema de fábrica: lo elegido a mano se respeta
strata_ajustes() {
    command -v strata >/dev/null || return 0
    paso "Strata (gestor de archivos)"
    local archivo="$CONFIG_DIR/strata/settings.toml" linea
    mkdir -p "$CONFIG_DIR/strata"
    [[ -e "$archivo" ]] || install -m 600 /dev/null "$archivo"
    if grep -q '^theme = ' "$archivo" && ! grep -q '^theme = "tokyo-night"$' "$archivo"; then
        ok "Ya estaba configurado"
        return 0
    fi
    for linea in 'mode = "theme"' 'single_click_previews = false' 'theme = "yoru"'; do
        if grep -q "^${linea%% *} = " "$archivo"; then
            sed -i "s/^${linea%% *} = .*/$linea/" "$archivo"
        else
            # (arriba: al final podría caer dentro de una [sección])
            printf '%s\n%s\n' "$linea" "$(cat "$archivo")" > "$archivo.tmp"
            cat "$archivo.tmp" > "$archivo" && rm "$archivo.tmp"
        fi
    done
    ok "Tema Yoru y sin vista previa al seleccionar (si está abierto, reinícialo)"
}

# -------------------------------------------------------------------- Tema
# Genera los archivos de colores (~/.local/state/yoru/tema/) que incluyen
# niri, kitty y la barra. Respeta el modo que ya tuvieras.
tema_colores() {
    paso "Colores del tema (yoru tema)"
    if python3 "$REPO/tema/aplicar.py" >/dev/null; then
        ok "Tema $(cat "$HOME/.local/state/yoru/tema/modo")"
    else
        aviso "No se pudieron generar: se usan los colores de cada config. Prueba: yoru tema blanco"
    fi
}

# ------------------------------------------------------------------ Validar
validar() {
    paso "Validando la configuración de Niri"
    if ! command -v niri >/dev/null; then
        aviso "niri no está instalado, me salto la validación"
        return
    fi
    if niri validate -c "$CONFIG_DIR/niri/config.kdl"; then
        ok "config.kdl correcta"
    else
        error "La config de Niri tiene errores (mira el mensaje de arriba)"
    fi
}

# ------------------------------------------------------------------ Deshacer
deshacer() {
    paso "Quitando enlaces que apuntan a $REPO"
    systemctl --user disable yoru-shell.service >/dev/null 2>&1 || true
    local destinos=("$HOME/.local/share/wallpapers" "$CONFIG_DIR/kdeglobals" "$HOME/.zshrc" "$HOME/.zshenv"
                    "$CONFIG_DIR/environment.d/yoru.conf"
                    "$CONFIG_DIR/systemd/user/yoru-shell.service" "$HOME/.local/bin/yoru"
                    "$HOME/.local/share/dbus-1/services/org.freedesktop.Notifications.service")
    for carpeta in "$REPO"/config/*/ "$REPO"/config/quickshell/*/; do
        carpeta="${carpeta%/}"
        destinos+=("$CONFIG_DIR/${carpeta#"$REPO"/config/}")
    done
    for d in "${destinos[@]}"; do
        if [[ -L "$d" && "$(readlink -f "$d")" == "$REPO"/* ]]; then
            rm "$d"
            ok "Quitado $d"
        fi
    done

    local ultima
    ultima="$(ls -1d "$BACKUP_ROOT"/*/ 2>/dev/null | tail -n1 || true)"
    if [[ -z "$ultima" ]]; then
        aviso "No hay copias de seguridad que restaurar"
        return
    fi
    paso "Restaurando copia $ultima"
    for item in "$ultima"* "$ultima".zshrc; do
        [[ -e "$item" ]] || continue
        local nombre destino
        nombre="$(basename "$item")"
        if [[ "$nombre" == "wallpapers" ]]; then
            destino="$HOME/.local/share/wallpapers"
        elif [[ "$nombre" == ".zshrc" ]]; then
            destino="$HOME/.zshrc"
        else
            destino="$CONFIG_DIR/$nombre"
        fi
        if [[ -e "$destino" ]]; then
            aviso "$destino ya existe, no lo sobrescribo"
        else
            mv "$item" "$destino"
            ok "Restaurado $destino"
        fi
    done
}

# ---------------------------------------------------------------------- Main
case "${1:-}" in
    --ayuda|-h|--help)
        # Muestra la cabecera de comentarios de este archivo
        awk 'NR > 1 && !/^#/ { exit } NR > 1' "$0" | sed 's/^# \{0,1\}//'
        exit 0 ;;
    --deshacer)
        deshacer
        exit 0 ;;
    --sin-paquetes)
        comprobar_sistema
        instalar_fuente
        instalar_cursor
        enlazar_todo
        bajar_fondos
        uosc_bajar
        activar_barra
        ajustes_gtk
        shell_zsh
        strata_ajustes
        tema_colores
        validar ;;
    "")
        comprobar_sistema
        copias_sistema
        actualizar_sistema
        repo_brave
        repo_quickshell
        repo_strata
        instalar_paquetes
        codecs_completos
        satellite_sin_082
        cliphist_si_falta
        instalar_yazi
        repo_flathub
        apps_artcraft
        drivers_nvidia
        instalar_fuente
        instalar_cursor
        enlazar_todo
        bajar_fondos
        uosc_bajar
        configurar_sistema
        activar_barra
        ajustes_gtk
        shell_zsh
        strata_ajustes
        tema_colores
        validar ;;
    *)
        error "Opción desconocida: $1  (usa --ayuda)"
        exit 1 ;;
esac

echo -e "\n${VERDE}¡Listo!${NC}"
if (( NVIDIA_CLAVE_PENDIENTE )); then
    echo -e "\n${AMARILLO}IMPORTANTE (NVIDIA + Secure Boot): al reiniciar saldrá una pantalla azul${NC}"
    echo "  (MOK Manager). Tienes 10 segundos para pulsar una tecla; si no, se la salta."
    echo "    1. «Enroll MOK»  →  «Continue»  →  «Yes»"
    echo "    2. Escribe la contraseña de un solo uso que pusiste"
    echo "    3. «Reboot»"
    echo "  Si se te pasa, el driver de NVIDIA no cargará. Se repite con:"
    echo "    sudo mokutil --import $CLAVE_AKMODS   y reiniciando otra vez."
    echo "  Para comprobar después que funciona:  nvidia-smi"
    echo
fi
if [[ "$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null)" == */greetd.service ]]; then
    echo "  1. Reinicia el equipo:  sudo reboot"
    echo "  2. En la pantalla de inicio, escribe tu usuario y contraseña: entrarás en Niri."
    echo "     (Ctrl+Alt+Supr reinicia y Ctrl+Alt+Fin apaga, sin entrar)"
    echo "  3. Pulsa Super+F1 para ver los atajos."
else
    echo "  1. Cierra la sesión actual."
    echo "  2. En la pantalla de inicio, pulsa el engranaje ⚙ (abajo a la derecha) y elige «Niri»."
    echo "  3. Entra. Pulsa Super+F1 para ver los atajos."
    echo "  Para volver a GNOME, repite el paso 2 eligiendo «GNOME»."
fi
