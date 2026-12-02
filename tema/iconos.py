#!/usr/bin/env python3
# ============================================================================
#  iconos.py — el tema de iconos «Yoru»: Papirus-Dark con las carpetas grises
# ----------------------------------------------------------------------------
#    iconos.py             (re)hace ~/.local/share/icons/Yoru
#    iconos.py <color>     con carpetas de otro color de Papirus (white,
#                          black, nordic, adwaita, blue...)
#
#  Papirus trae cada carpeta en muchos colores (folder-grey-documents.svg...)
#  y elige el azul con enlaces (folder-documents.svg → folder-blue-...).
#  Aquí se hace un tema que hereda todo de Papirus-Dark y solo pone esos
#  enlaces apuntando al color que se pida: lo mismo que papirus-folders, pero
#  sin sudo ni tocar /usr/share/icons (las actualizaciones no lo deshacen).
#
#  Se elige como cualquier otro: «yoru iconos Yoru». «yoru kdeglobals» (al
#  arrancar la barra) lo rehace, por si Papirus cambia con una actualización.
# ============================================================================

import os
import shutil
import sys
from pathlib import Path

BASE = Path("/usr/share/icons/Papirus-Dark")
DESTINO = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "icons" / "Yoru"
DE = "-blue"


def main():
    color = "-" + (sys.argv[1] if len(sys.argv) > 1 else "grey")
    if not (BASE / "index.theme").exists():
        sys.exit("Falta Papirus: sudo dnf install papirus-icon-theme")

    # Se hace en una carpeta aparte y se cambia de golpe: las apps abiertas
    # nunca ven el tema a medias
    nuevo = DESTINO.with_name("Yoru.nuevo")
    shutil.rmtree(nuevo, ignore_errors=True)
    nuevo.mkdir(parents=True)

    # (carpeta relativa, nombre) → el archivo del color pedido
    cambio = {}
    enlaces = []          # (carpeta relativa, nombre, a dónde apunta)
    for carpeta, _, archivos in os.walk(BASE, followlinks=True):
        relativa = Path(carpeta).relative_to(BASE)
        # (los @2x son enlaces a la misma carpeta: ya salen por su nombre)
        if "@2x" in str(relativa):
            continue
        for nombre in archivos:
            ruta = Path(carpeta) / nombre
            if DE in nombre or not ruta.is_symlink():
                continue
            enlace = os.readlink(ruta)
            enlaces.append((relativa, nombre, enlace))
            if DE not in enlace:
                continue
            otro = (Path(carpeta) / enlace.replace(DE, color)).resolve()
            if otro.exists():
                cambio[(relativa, nombre)] = otro
    # Los que apuntan a uno cambiado (inode-directory.svg → folder.svg): si
    # no, se resolverían dentro de Papirus, al azul. Hasta que no salga ninguno
    # más (hay cadenas)
    while True:
        mas = {(r, n): cambio[(r, e)] for r, n, e in enlaces
               if (r, n) not in cambio and "/" not in e and (r, e) in cambio}
        if not mas:
            break
        cambio.update(mas)

    for (relativa, nombre), otro in cambio.items():
        (nuevo / relativa).mkdir(parents=True, exist_ok=True)
        (nuevo / relativa / nombre).symlink_to(otro)
    cambiados = len(cambio)

    # El índice: el de Papirus-Dark (mismas carpetas) con otro nombre y
    # heredando de él todo lo demás
    lineas = []
    for linea in (BASE / "index.theme").read_text().splitlines():
        if linea.startswith("Name="):
            linea = "Name=Yoru"
        elif linea.startswith("Comment="):
            linea = f"Comment=Papirus-Dark con las carpetas {color[1:]} (tema/iconos.py de Yoru)"
        elif linea.startswith("Inherits="):
            linea = "Inherits=Papirus-Dark," + linea.split("=", 1)[1]
        lineas.append(linea)
    (nuevo / "index.theme").write_text("\n".join(lineas) + "\n")

    viejo = DESTINO.with_name("Yoru.viejo")
    shutil.rmtree(viejo, ignore_errors=True)
    if DESTINO.exists():
        DESTINO.rename(viejo)
    nuevo.rename(DESTINO)
    shutil.rmtree(viejo, ignore_errors=True)
    print(f"Tema de iconos Yoru: {cambiados} carpetas en {color[1:]}")


if __name__ == "__main__":
    main()
