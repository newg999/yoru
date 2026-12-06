#!/usr/bin/env python3
# ============================================================================
#  iconos.py — el tema de iconos «Yoru»: Papirus-Dark con las carpetas del
#  color de acento del tema
# ----------------------------------------------------------------------------
#    iconos.py             (re)hace ~/.local/share/icons/Yoru, con las
#                          carpetas del acento del tema (o grises sin tema)
#    iconos.py acento      lo mismo
#    iconos.py '#c2c1ff'   teñidas de ese color
#    iconos.py <color>     con carpetas de otro color de Papirus (grey,
#                          white, black, nordic, adwaita, blue...)
#
#  Teñidas: se parte de las grises de Papirus (solo llevan cinco colores:
#  frente, fondo, el dibujo, el papel y los brillos) y se cambian el frente,
#  el fondo y el dibujo por tonos del acento. El papel y los brillos, igual.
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

import json
import os
import shutil
import sys
from pathlib import Path

BASE = Path("/usr/share/icons/Papirus-Dark")
DESTINO = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "icons" / "Yoru"
DE = "-blue"
COLORES = Path.home() / ".local/state/yoru/tema/colores.json"
# Los grises de las carpetas de Papirus → cuánto del velo lleva cada uno
GRISES = {"#8e8e8e": 0.12, "#727272": 0.38, "#323232": 0.78}


def mezcla(c1, c2, t):
    a = [int(c1[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(c2[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{round(x + (y - x) * t):02x}" for x, y in zip(a, b))


def tema():
    """(acento, velo) del tema de Yoru, o None sin tema"""
    try:
        p = json.loads(COLORES.read_text())
        return p["acento"].lower(), p.get("velo", "#0e0e13").lower()
    except (OSError, ValueError, KeyError):
        return None


def tenir(svg, acento, velo):
    import re
    return re.sub(r"#[0-9a-fA-F]{6}\b",
                  lambda m: mezcla(acento, velo, GRISES[m.group(0).lower()])
                  if m.group(0).lower() in GRISES else m.group(0), svg)


def main():
    pedido = sys.argv[1] if len(sys.argv) > 1 else "acento"
    tinte = None                        # (acento, velo) si se tiñen
    if pedido.startswith("#") and len(pedido) == 7:
        tinte = (pedido.lower(), (tema() or ("", "#0e0e13"))[1])
    elif pedido == "acento":
        tinte = tema()
    color = "-grey" if tinte or pedido == "acento" else "-" + pedido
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

    hechos = {}                         # el original → su texto teñido
    for (relativa, nombre), otro in cambio.items():
        (nuevo / relativa).mkdir(parents=True, exist_ok=True)
        if tinte and otro.suffix == ".svg":
            if otro not in hechos:
                hechos[otro] = tenir(otro.read_text(), *tinte)
            (nuevo / relativa / nombre).write_text(hechos[otro])
        else:
            (nuevo / relativa / nombre).symlink_to(otro)
    cambiados = len(cambio)

    # El índice: el de Papirus-Dark (mismas carpetas) con otro nombre y
    # heredando de él todo lo demás
    lineas = []
    for linea in (BASE / "index.theme").read_text().splitlines():
        if linea.startswith("Name="):
            linea = "Name=Yoru"
        elif linea.startswith("Comment="):
            linea = f"Comment=Papirus-Dark con las carpetas {tinte[0] if tinte else color[1:]} (tema/iconos.py de Yoru)"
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
    print(f"Tema de iconos Yoru: {cambiados} carpetas en {tinte[0] if tinte else color[1:]}")


if __name__ == "__main__":
    main()
