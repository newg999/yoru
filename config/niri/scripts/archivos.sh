#!/usr/bin/env bash
# ----------------------------------------------------------------------------
#  archivos.sh — Abre el gestor de archivos que esté por defecto
#
#    archivos.sh [carpeta]       abre la carpeta (sin nada: la carpeta personal)
#    archivos.sh --select RUTA   abre la carpeta de RUTA con RUTA marcada
#
#  No se nombra ninguna app: manda la de «Carpetas» en Ajustes › Apps
#  (inode/directory en ~/.config/mimeapps.list). Si se cambia allí, Mod+E,
#  «Mostrar en Archivos» y «Abrir carpeta» de las grabaciones la siguen solos.
#  Marcar un archivo solo lo saben hacer algunas apps; con las demás se abre
#  la carpeta que lo contiene.
# ----------------------------------------------------------------------------

# Strata no tiene «--select»: se le pide por D-Bus, a su propio nombre (el de
# FileManager1 puede tenerlo gestor-archivos-dbus.py). Si está cerrado, se
# arranca como servicio y se espera a que conteste
strata_marcar() {
    local uri
    uri=$(python3 -c 'import pathlib,sys; print(pathlib.Path(sys.argv[1]).absolute().as_uri())' "$1") || return 1
    if ! busctl --user status io.github.lgse.Strata >/dev/null 2>&1; then
        setsid strata --gapplication-service >/dev/null 2>&1 &
    fi
    for _ in {1..30}; do
        busctl --user call io.github.lgse.Strata /org/freedesktop/FileManager1 \
            org.freedesktop.FileManager1 ShowItems ass 1 "$uri" "" >/dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}

app=$(xdg-mime query default inode/directory)

if [ "$1" = "--select" ] && [ -n "$2" ]; then
    ruta=$2
    case "$app" in
        org.gnome.Nautilus.desktop|nautilus.desktop) exec nautilus --select "$ruta" ;;
        org.kde.dolphin.desktop)                    exec dolphin --select "$ruta" ;;
        io.github.lgse.Strata.desktop)              strata_marcar "$ruta" && exit ;;
        nemo.desktop)                               exec nemo "$ruta" ;;
    esac
    [ -d "$ruta" ] || ruta=$(dirname "$ruta")
    set -- "$ruta"
fi

exec gio open "${1:-$HOME}"
