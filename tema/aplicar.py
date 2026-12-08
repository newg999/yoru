#!/usr/bin/env python3
# ============================================================================
#  aplicar.py — genera los colores de Yoru y recarga lo que haga falta
# ----------------------------------------------------------------------------
#  Normalmente se usa a través de «yoru tema»:
#    aplicar.py              vuelve a aplicar el modo guardado (blanco si no hay)
#    aplicar.py blanco       la paleta de tema/blanco.json (monocromo)
#    aplicar.py fondo        colores sacados del fondo de pantalla (matugen)
#    aplicar.py fondo-claro  lo mismo, en claro
#    aplicar.py <paleta>     una de tema/paletas/ (nord, catppuccin...)
#    aplicar.py --lista      los temas que hay, en JSON (para el panel de Ajustes)
#    aplicar.py --kde        solo ~/.config/kdeglobals: las claves de
#                            config/kdeglobals (iconos...) y los colores del
#                            tema de ahora. Lo demás que tenga ese archivo (lo
#                            que cambies en Plasma) se queda. La barra lo
#                            ejecuta al arrancar en niri (yoru kdeglobals)
#
#  Escribe en ~/.local/state/yoru/tema/ un archivo por programa. Las configs
#  del repo los incluyen y, si no existen, usan sus colores de siempre:
#    niri.kdl    ← config/niri/config.kdl      (include optional=true)
#    kitty.conf  ← config/kitty/kitty.conf     (include)
#    colores.json ← Quickshell (comun/Tema.qml)
#    fastfetch.zsh ← config/zsh/zshrc (colores del logo de fastfetch)
#    fastfetch.png ← config/zsh/zshrc (en kitty, el logo de verdad: el 夜 de
#                 pincel del color del tema con su sello rojo)
#    Yoru.colors ← esquema de color de KDE (apps Qt y Plasma): se copia en
#                 ~/.local/share/color-schemes/ y sus colores, en
#                 ~/.config/kdeglobals (ver «aplicar.py --kde»)
#    mpv.conf    ← config/mpv/mpv.conf         (include: colores de uosc)
#    swayimg     ← config/swayimg/config       (include: colores del visor)
#  Fuera del repo a propósito: cambiar de fondo no deja cambios en git.
#
#  En modo fondo, rojo y amarillo no cambian: son los avisos y tienen que
#  reconocerse siempre.
# ============================================================================

import hashlib
import json
import re
import os
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
BLANCO = REPO / "tema" / "blanco.json"
PALETAS = REPO / "tema" / "paletas"
ESTADO = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "yoru" / "tema"
FONDO_ACTUAL = Path.home() / ".cache" / "wallpaper-actual"
KDEGLOBALS_BASE = REPO / "config" / "kdeglobals"
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config"))
ESQUEMAS = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "color-schemes"

# Colores de matugen (Material You) → nombres de Yoru
DESDE_MATUGEN = {
    "fondo": "surface",
    "fondo2": "surface_container_high",
    "velo": "surface_container_lowest",
    "texto": "on_surface",
    "gris": "outline",
    "gris2": "outline_variant",
    "acento": "primary",
}


def alfa(color, opacidad):
    """#rrggbb + opacidad (0-1) → #rrggbbaa"""
    return f"{color}{round(opacidad * 255):02x}"


def paleta_blanco():
    p = json.loads(BLANCO.read_text())
    return {k: v for k, v in p.items() if not k.startswith("_")}


def leer_paleta(archivo):
    """Una paleta de tema/paletas/ (sin las claves «_» de nombre y notas)"""
    p = json.loads(archivo.read_text())
    return {k: v for k, v in p.items() if not k.startswith("_")}


def lista():
    """Los temas que se pueden elegir, con sus colores (los del fondo no se
    saben hasta generarlos)"""
    temas = [
        {"id": "blanco", "nombre": "Yoru", "claro": False, "colores": paleta_blanco()},
        {"id": "fondo", "nombre": "Del fondo", "claro": False, "colores": None},
        {"id": "fondo-claro", "nombre": "Del fondo (claro)", "claro": True, "colores": None},
    ]
    for archivo in sorted(PALETAS.glob("*.json")):
        datos = json.loads(archivo.read_text())
        temas.append({"id": archivo.stem, "nombre": datos.get("_nombre", archivo.stem),
                      "claro": datos.get("_claro", False), "colores": leer_paleta(archivo)})
    print(json.dumps(temas))


def paleta_fondo(claro=False):
    fondo = Path(FONDO_ACTUAL.read_text().strip()) if FONDO_ACTUAL.exists() else None
    if not fondo or not fondo.is_file():
        sys.exit("No encuentro el fondo actual (~/.cache/wallpaper-actual). Elige uno con Mod+Alt+W")
    salida = subprocess.run(
        ["matugen", "image", str(fondo), "--dry-run", "--json", "hex", "-q",
         "--mode", "light" if claro else "dark", "--prefer", "saturation"],
        capture_output=True, text=True, check=True).stdout
    colores = json.loads(salida)["colors"]
    # Si mientras matugen trabajaba se ha puesto otro fondo (dos cambios
    # seguidos), este resultado ya no vale: lo escribiría encima del bueno si
    # terminara el último. La otra llamada, la del fondo nuevo, se encarga.
    if FONDO_ACTUAL.read_text().strip() != str(fondo):
        sys.exit(0)
    p = paleta_blanco()
    variante = "light" if claro else "dark"
    for nuestro, suyo in DESDE_MATUGEN.items():
        p[nuestro] = colores[suyo][variante]["color"]
    return p


def mezcla(c1, c2, t):
    """Del color c1 (t=0) al c2 (t=1)"""
    a = [int(c1[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(c2[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{round(x + (y - x) * t):02x}" for x, y in zip(a, b))


def rgb(color):
    """#rrggbb → «r,g,b», como lo quieren los archivos de KDE"""
    return ",".join(str(int(color[i:i + 2], 16)) for i in (1, 3, 5))


def luminancia(color):
    r, g, b = (int(color[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


# ------------------------------------------------------------------- KDE
# Un archivo de KDE (kdeglobals, .colors): [grupos] con clave=valor. Se lee
# y se escribe a mano, conservando el orden y las mayúsculas de las claves
def leer_ini(texto):
    grupos, actual = {}, None
    for linea in texto.splitlines():
        linea = linea.strip()
        if not linea or linea.startswith("#"):
            continue
        if linea.startswith("["):
            actual = grupos.setdefault(linea, {})
        elif "=" in linea and actual is not None:
            clave, valor = linea.split("=", 1)
            actual[clave] = valor
    return grupos


def escribir_ini(grupos):
    return "\n".join(g + "\n" + "".join(f"{k}={v}\n" for k, v in claves.items())
                     for g, claves in grupos.items())


def esquema_kde(p):
    """El esquema de color «Yoru» con los mismos papeles que Breeze Dark:
    velo en las vistas (lo más oscuro), fondo en las ventanas, fondo2 en
    botones y cabeceras, y el acento en la selección y el foco"""
    a, texto, gris = p["acento"], p["texto"], p["gris"]
    # Sobre el acento, el texto que mejor se lea
    sobre_acento = p["fondo"] if luminancia(a) > luminancia(p["fondo"]) else p["texto"]
    if abs(luminancia(sobre_acento) - luminancia(a)) < 0.3:
        sobre_acento = p["velo"] if luminancia(a) > 0.5 else p["texto"]
    # No hay verde en la paleta: el de Nord, más o menos apagado según el tema
    verde = mezcla("#a3be8c", texto, 0.15)

    def grupo(fondo, alterno, primero=texto, inactivo=gris):
        return {
            "BackgroundAlternate": rgb(alterno),
            "BackgroundNormal": rgb(fondo),
            "DecorationFocus": rgb(a),
            "DecorationHover": rgb(mezcla(a, fondo, 0.4)),
            "ForegroundActive": rgb(a),
            "ForegroundInactive": rgb(inactivo),
            "ForegroundLink": rgb(a),
            "ForegroundNegative": rgb(p["rojo"]),
            "ForegroundNeutral": rgb(p["amarillo"]),
            "ForegroundNormal": rgb(primero),
            "ForegroundPositive": rgb(verde),
            "ForegroundVisited": rgb(mezcla(a, gris, 0.5)),
        }

    seleccion = grupo(a, mezcla(a, p["fondo"], 0.5), primero=sobre_acento,
                      inactivo=mezcla(sobre_acento, a, 0.4))
    seleccion["ForegroundActive"] = rgb(sobre_acento)
    seleccion["ForegroundLink"] = rgb(sobre_acento)
    return {
        "[ColorEffects:Disabled]": {
            "Color": "56,56,56", "ColorAmount": "0", "ColorEffect": "0",
            "ContrastAmount": "0.65", "ContrastEffect": "1",
            "IntensityAmount": "0.1", "IntensityEffect": "2",
        },
        "[ColorEffects:Inactive]": {
            "ChangeSelectionColor": "true", "Color": "112,111,110", "ColorAmount": "0.025",
            "ColorEffect": "2", "ContrastAmount": "0.1", "ContrastEffect": "2", "Enable": "false",
            "IntensityAmount": "0", "IntensityEffect": "0",
        },
        "[Colors:Button]": grupo(p["fondo2"], mezcla(p["fondo2"], a, 0.15)),
        "[Colors:Complementary]": grupo(p["velo"], p["fondo"]),
        "[Colors:Header]": grupo(p["fondo2"], p["fondo"]),
        "[Colors:Header][Inactive]": grupo(p["fondo"], p["fondo2"]),
        "[Colors:Selection]": seleccion,
        "[Colors:Tooltip]": grupo(p["fondo2"], p["fondo"]),
        "[Colors:View]": grupo(p["velo"], mezcla(p["velo"], p["fondo"], 0.5)),
        "[Colors:Window]": grupo(p["fondo"], p["fondo2"]),
        "[General]": {"ColorScheme": "Yoru", "Name": "Yoru", "shadeSortColumn": "true"},
        "[KDE]": {"contrast": "4"},
        "[WM]": {
            "activeBackground": rgb(p["fondo"]),
            "activeBlend": rgb(texto),
            "activeForeground": rgb(texto),
            "inactiveBackground": rgb(p["velo"]),
            "inactiveBlend": rgb(gris),
            "inactiveForeground": rgb(gris),
        },
    }


def aplicar_kde(p):
    """Escribe el esquema Yoru.colors y lo pone en ~/.config/kdeglobals junto
    con las claves de config/kdeglobals. Avisa a las apps de KDE abiertas"""
    esquema = esquema_kde(p)
    texto_esquema = escribir_ini(esquema)
    ESQUEMAS.mkdir(parents=True, exist_ok=True)
    (ESQUEMAS / "Yoru.colors").write_text(texto_esquema)

    destino = CONFIG / "kdeglobals"
    actual = {}
    if destino.is_symlink():      # de cuando era un enlace al repo
        destino.unlink()
    elif destino.exists():
        actual = leer_ini(destino.read_text())
    for nombre, claves in esquema.items():
        if nombre.startswith("[Colors:") or nombre.startswith("[ColorEffects:"):
            actual[nombre] = dict(claves)          # los colores, enteros
        else:
            actual.setdefault(nombre, {}).update(claves)
    for nombre, claves in leer_ini(KDEGLOBALS_BASE.read_text()).items():
        actual.setdefault(nombre, {}).update(claves)
    actual["[General]"].update(fuentes_kde())
    # El estilo de los controles: Kvantum (con el tema Yoru) si está; si no, Breeze
    hay_kvantum = Path("/usr/lib64/qt6/plugins/styles/libkvantum.so").exists() and KVANTUM_BASE.exists()
    actual.setdefault("[KDE]", {})["widgetStyle"] = "kvantum" if hay_kvantum else "Breeze"
    # Plasma compara esta huella con la del esquema: si no coincide, cree que
    # el esquema ha cambiado y vuelve a aplicar el suyo
    actual["[General]"]["ColorSchemeHash"] = hashlib.sha1(texto_esquema.encode()).hexdigest()
    temporal = destino.with_suffix(".tmp")
    temporal.write_text(escribir_ini(actual))
    temporal.replace(destino)
    mezclar_base(REPO / "config" / "dolphinrc", CONFIG / "dolphinrc")
    lugares_kde()
    aplicar_kvantum(p)
    iconos_acento(p)
    tema_strata(p)
    # Las apps de KDE abiertas cambian al momento (0 = la paleta, 1 = la letra)
    for cambio in ("0", "1"):
        subprocess.run(["dbus-send", "--session", "--type=signal", "/KGlobalSettings",
                        "org.kde.KGlobalSettings.notifyChange", f"int32:{cambio}", "int32:0"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ---------------------------------------------------------------- Kvantum
# El estilo de las apps Qt (botones, campos, pestañas...): un tema de Kvantum
# hecho a partir de KvSimplicityDark (plano y redondeado, en grises) con los
# colores del tema. Dos: «Yoru», opaco, para todas, y «YoruCristal»,
# translúcido, solo para las que niri desenfoca por detrás (config/niri/
# rules.kdl). Sin Kvantum instalado no se hace nada (Breeze, como siempre)
KVANTUM_BASE = Path("/usr/share/Kvantum/KvSimplicityDark")
KVANTUM = CONFIG / "Kvantum"
# Las apps con el tema translúcido (el nombre de su ejecutable)
KVANTUM_CRISTAL = ["dolphin"]
CRISTAL_OPACIDAD = 22          # lo que se transparenta el fondo (%)


def svg_kvantum(svg, p):
    """Los colores del SVG de KvSimplicityDark, a los del tema: los grises
    van del velo (negro) al fondo (su gris de ventana, #3e3e3e) y de ahí al
    texto (blanco); los azules, al acento"""
    import re

    def cambiar(m):
        c = m.group(0).lower()
        r, g, b = (int(c[i:i + 2], 16) for i in (1, 3, 5))
        if max(r, g, b) - min(r, g, b) < 12:          # gris
            gris = (r + g + b) / 3
            if gris <= 0x3e:
                return mezcla(p["velo"], p["fondo"], gris / 0x3e)
            return mezcla(p["fondo"], p["texto"], (gris - 0x3e) / (255 - 0x3e))
        # Color: el acento, más o menos oscuro según lo era el azul
        return mezcla(p["velo"], p["acento"], min(1, luminancia(c) / 0.45))
    return re.sub(r"#[0-9a-fA-F]{6}\b", cambiar, svg)


def kvconfig_kvantum(texto, p, cristal):
    import re
    colores = {
        "window.color": p["fondo"],
        "base.color": p["velo"],
        # (en el translúcido, un velo casi invisible: opaco taparía el cristal)
        "alt.base.color": alfa(p["texto"], 0.03) if cristal else mezcla(p["velo"], p["fondo"], 0.5),
        "button.color": p["fondo2"],
        "light.color": mezcla(p["fondo2"], p["texto"], 0.25),
        "mid.light.color": mezcla(p["fondo2"], p["texto"], 0.15),
        "dark.color": p["velo"],
        "mid.color": mezcla(p["fondo"], p["fondo2"], 0.5),
        "highlight.color": p["acento"],
        "inactive.highlight.color": p["gris2"],
        "tooltip.base.color": p["fondo2"],
        "text.color": p["texto"],
        "window.text.color": p["texto"],
        "button.text.color": p["texto"],
        "disabled.text.color": p["gris"],
        "tooltip.text.color": p["texto"],
        "highlight.text.color": p["fondo"] if luminancia(p["acento"]) > 0.5 else p["texto"],
        "link.color": p["acento"],
        "link.visited.color": mezcla(p["acento"], p["gris"], 0.5),
    }
    generales = {
        "comment": "Yoru: KvSimplicityDark con los colores del tema (tema/aplicar.py)",
        "translucent_windows": "true" if cristal else "false",
        "reduce_window_opacity": str(CRISTAL_OPACIDAD if cristal else 0),
        "blurring": "false",            # (solo en KWin: aquí desenfoca niri)
        "popup_blurring": "false",
        "menu_shadow_depth": "0",
        "tooltip_shadow_depth": "0",
        "no_window_pattern": "true",    # sin la textura de cristal rugoso
    }
    trucos = {"transparent_dolphin_view": "true" if cristal else "false"}
    # Sin el recuadro punteado alrededor del elemento con el foco (en
    # Dolphin salía en el primer archivo nada más abrir)
    foco = {"frame": "false"}
    # El asa entre paneles (el lateral de Dolphin), invisible: se sigue
    # pudiendo arrastrar, pero no queda una barrita suelta a media altura
    separador = {"indicator.size": "0"}
    propias = {"[GeneralColors]": colores, "[%General]": generales, "[Hacks]": trucos,
               "[Focus]": foco, "[Splitter]": separador}
    seccion, salida, puestas = "", [], set()

    def cerrar():
        # Las de Yoru que esa sección no traía, al final de ella
        for clave, valor in propias.get(seccion, {}).items():
            if (seccion, clave) not in puestas:
                salida.append(f"{clave}={valor}")

    for linea in texto.splitlines():
        if linea.startswith("["):
            cerrar()
            seccion = linea
        elif "=" in linea:
            clave, valor = linea.split("=", 1)
            if clave in propias.get(seccion, {}):
                linea = f"{clave}={propias[seccion][clave]}"
                puestas.add((seccion, clave))
            elif re.fullmatch(r"text\.[a-z.]*color", clave):
                # Los textos de cada pieza: blanco → texto, azul → acento
                linea = f"{clave}={p['acento'] if valor.lower() == '#9bccff' else p['texto']}"
        salida.append(linea)
    cerrar()
    # Las secciones de Yoru que el tema base no trae, enteras al final
    vistas = {l for l in texto.splitlines() if l.startswith("[")}
    for nombre, claves in propias.items():
        if nombre not in vistas:
            salida.append(nombre)
            salida.extend(f"{clave}={valor}" for clave, valor in claves.items())
    return "\n".join(salida) + "\n"


def aplicar_kvantum(p):
    if not KVANTUM_BASE.exists():
        return
    svg = svg_kvantum((KVANTUM_BASE / "KvSimplicityDark.svg").read_text(), p)
    kvconfig = (KVANTUM_BASE / "KvSimplicityDark.kvconfig").read_text()
    for nombre, cristal in (("Yoru", False), ("YoruCristal", True)):
        carpeta = KVANTUM / nombre
        carpeta.mkdir(parents=True, exist_ok=True)
        (carpeta / f"{nombre}.svg").write_text(svg)
        (carpeta / f"{nombre}.kvconfig").write_text(kvconfig_kvantum(kvconfig, p, cristal))
    # El tema de cada app (lo demás de ese archivo, lo de Kvantum Manager, se queda)
    elegido = KVANTUM / "kvantum.kvconfig"
    actual = leer_ini(elegido.read_text()) if elegido.exists() else {}
    actual.setdefault("[General]", {})["theme"] = "Yoru"
    actual.setdefault("[Applications]", {})["YoruCristal"] = ", ".join(KVANTUM_CRISTAL)
    elegido.write_text(escribir_ini(actual))


def lugares_kde():
    """El panel de lugares de Dolphin (y de los diálogos de KDE), sin las
    secciones «Remotos» y «Recientes»: solo Lugares y Dispositivos. KDE lo
    guarda en user-places.xbel (lo crea al abrir Dolphin por primera vez)"""
    import re
    xbel = Path.home() / ".local/share/user-places.xbel"
    if not xbel.exists():
        return
    texto = xbel.read_text()
    nuevo = texto
    for grupo in ("Remote", "RecentlySaved", "SearchFor", "Tags"):
        nuevo = re.sub(rf"<GroupState-{grupo}-IsHidden>false<", f"<GroupState-{grupo}-IsHidden>true<", nuevo)
    if nuevo != texto:
        xbel.write_text(nuevo)


def tema_strata(p):
    """El tema «Yoru» de Strata (gestor de archivos). Lo elige install.sh (o en
    sus ajustes › Apariencia); vigila el archivo y cambia en vivo con el tema"""
    carpeta = CONFIG / "strata" / "themes"
    if not carpeta.parent.exists():     # (sin Strata, nada)
        return
    carpeta.mkdir(exist_ok=True)
    colores = {
        "name": "Yoru",
        "background": p["velo"],
        "surface": p["fondo"],
        "text": p["texto"],
        "accent": p["acento"],
        "danger": p["rojo"],
        "muted": p["fondo2"],
        "highlight": mezcla(p["fondo"], p["acento"], 0.3),
        "border": p["fondo2"],
        "dim_text": p["gris"],
    }
    temporal = carpeta / "yoru.tmp"
    temporal.write_text("".join(f'{clave} = "{valor}"\n' for clave, valor in colores.items()))
    temporal.replace(carpeta / "yoru.toml")
    letra_strata(carpeta.parent / "settings.toml")


def letra_strata(archivo):
    """La letra de Yoru en Strata, si usa el tema «Yoru», y sus esquinas: rectas
    con la barra minimalista; al dejarla, las de serie (60 %). Solo lee sus
    ajustes al arrancar: abierto, se nota al volver a abrirlo"""
    try:
        texto = archivo.read_text()
    except OSError:
        return
    if not re.search(r'^theme = "yoru"$', texto, re.M):
        return
    fuente, px = letra_yoru()
    nuevo = texto
    cambios = [("interface_font", json.dumps(fuente, ensure_ascii=False)), ("text_size", px)]
    if barra_yoru() == "minimalista":
        cambios.append(("corner_roundness", 0))
    elif re.search(r"^corner_roundness = 0$", texto, re.M):     # (otra elegida a mano se respeta)
        cambios.append(("corner_roundness", 60))
    for clave, valor in cambios:
        linea = f"{clave} = {valor}"
        nuevo, veces = re.subn(rf"^{clave} = .*$", lambda _: linea, nuevo, flags=re.M)
        if not veces:       # (arriba: al final podría caer dentro de una [sección])
            nuevo = f"{linea}\n{nuevo}"
    if nuevo != texto:
        temporal = archivo.with_suffix(".tmp")
        temporal.touch(mode=0o600)
        temporal.write_text(nuevo)
        temporal.replace(archivo)


def iconos_acento(p):
    """Las carpetas del tema de iconos Yoru van del acento (tema/iconos.py):
    si el acento ha cambiado, se tiñen de nuevo"""
    indice = Path.home() / ".local/share/icons/Yoru/index.theme"
    if not indice.exists() or p["acento"].lower() in indice.read_text().lower():
        return
    subprocess.run(["python3", str(REPO / "tema" / "iconos.py"), p["acento"].lower()],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def letra_yoru():
    """La letra de Yoru y su tamaño en px (Ajustes › Aspecto:
    ~/.local/state/yoru/ajustes.json)"""
    fuente, px = "Noto Sans", 13
    try:
        ajustes = json.loads((ESTADO.parent / "ajustes.json").read_text())
        fuente = ajustes.get("fuente") or fuente
        px = int(ajustes.get("letra") or px)
    except (OSError, ValueError):
        pass
    return fuente, px


def barra_yoru():
    """El estilo de la barra («arriba», «minimalista»...: ajustes.json)"""
    try:
        return json.loads((ESTADO.parent / "ajustes.json").read_text()).get("barra") or "arriba"
    except (OSError, ValueError):
        return "arriba"


def fuentes_kde():
    """La letra de Yoru para las apps Qt, en puntos: la barra la mide en px
    (13 px ≈ 10 pt)"""
    fuente, px = letra_yoru()
    pt = max(8, round(px * 0.75))
    qt = lambda nombre, tam: f"{nombre},{tam},-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
    return {
        "font": qt(fuente, pt),
        "menuFont": qt(fuente, pt),
        "toolBarFont": qt(fuente, pt),
        "smallestReadableFont": qt(fuente, max(7, pt - 2)),
        "fixed": qt("JetBrainsMono Nerd Font", pt),
    }


def mezclar_base(base, destino):
    """Pone en «destino» (la config de una app de KDE) las claves de «base»
    (la del repo), sin tocar lo demás: la app sigue guardando ahí lo suyo
    (tamaño de ventana, últimas carpetas...) y git no se entera"""
    if not base.exists():
        return
    actual = leer_ini(destino.read_text()) if destino.exists() else {}
    for nombre, claves in leer_ini(base.read_text()).items():
        actual.setdefault(nombre, {}).update(claves)
    temporal = destino.with_suffix(".tmp")
    temporal.write_text(escribir_ini(actual))
    temporal.replace(destino)


def ansi(color):
    """#rrggbb → código de color de terminal (38;2;r;g;b), como lo pide fastfetch"""
    r, g, b = (int(color[i:i + 2], 16) for i in (1, 3, 5))
    return f"38;2;{r};{g};{b}"


def escribir(nombre, texto):
    destino = ESTADO / nombre
    temporal = destino.with_suffix(destino.suffix + ".tmp")
    temporal.write_text(texto)
    temporal.replace(destino)   # de golpe: nadie lee un archivo a medias


def logo_fastfetch(acento):
    """El 夜 de pincel (config/fastfetch/yoru-pincel.png, en blanco) teñido del
    acento y con el sello rojo encima, para fastfetch en kitty. Sin
    ImageMagick no pasa nada: zshrc usa el logo de bloques"""
    carpeta = REPO / "config" / "fastfetch"
    destino = ESTADO / "fastfetch.png"
    temporal = ESTADO / "fastfetch.tmp.png"
    try:
        subprocess.run(["magick", carpeta / "yoru-pincel.png", "-fill", acento, "-colorize", "100%",
                        carpeta / "yoru-sello.png", "-gravity", "southeast", "-geometry", "+4+8",
                        "-compose", "over", "-composite", f"PNG32:{temporal}"],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        temporal.replace(destino)
    except (OSError, subprocess.CalledProcessError):
        pass


def generar(p, modo):
    a = p["acento"]
    escribir("colores.json", json.dumps({**p, "modo": modo}, indent=4) + "\n")
    aplicar_kde(p)

    escribir("niri.kdl", f"""// Generado por tema/aplicar.py ({modo}). No lo edites: se sobrescribe.
layout {{
    focus-ring {{
        active-color "{alfa(a, 0.8)}"
        inactive-color "{alfa(a, 0.15)}"
    }}
    border {{
        active-color "{alfa(a, 0.8)}"
        inactive-color "{alfa(a, 0.15)}"
        urgent-color "{p['rojo']}"
    }}
}}
overview {{
    backdrop-color "{p['velo']}"
}}
""")

    escribir("fastfetch.zsh", f"""# Generado por tema/aplicar.py ({modo}). No lo edites: se sobrescribe.
# Colores del logo de fastfetch (los usa config/zsh/zshrc)
ff_colores=(
    --logo-color-1 '{ansi(a)}'
    --logo-color-2 '{ansi(p['gris'])}'
    --color-keys '{ansi(a)}'
    --bar-color-elapsed '{ansi(a)}'
)
""")

    logo_fastfetch(a)

    # uosc (la interfaz de mpv): sus colores van sin «#»
    h = lambda c: c.lstrip("#")
    escribir("mpv.conf", f"""# Generado por tema/aplicar.py ({modo}). No lo edites: se sobrescribe.
script-opts-append=uosc-color=foreground={h(a)},foreground_text={h(p['fondo'])},background={h(p['fondo'])},background_text={h(p['texto'])},curtain={h(p['velo'])},success={h(a)},error={h(p['rojo'])}
background-color="{p['velo']}"
""")

    # swayimg (visor de imágenes): colores ARGB, 0xAARRGGBB
    argb = lambda c, alfa="ff": "0x" + alfa + c.lstrip("#")
    escribir("swayimg.lua", f"""-- Generado por tema/aplicar.py ({modo}). No lo edites: se sobrescribe.
swayimg.viewer.set_window_background({argb(p['velo'])})
swayimg.slideshow.set_window_background({argb(p['velo'])})
swayimg.viewer.mark_color = {argb(a)}
swayimg.gallery.window_color = {argb(p['velo'])}
swayimg.gallery.unselected_color = {argb(p['fondo2'])}
swayimg.gallery.selected_color = {argb(p['fondo2'])}
swayimg.gallery.border_color = {argb(a)}
swayimg.text.color = {argb(p['texto'])}
swayimg.text.background = {argb(p['fondo'], 'cc')}
""")

    escribir("kitty.conf", f"""# Generado por tema/aplicar.py ({modo}). No lo edites: se sobrescribe.
foreground              {p['texto']}
background              {p['fondo']}
selection_foreground    {p['fondo']}
selection_background    {p['texto']}
cursor                  {a}
cursor_text_color       {p['fondo']}
url_color               {a}
active_tab_foreground   {p['fondo']}
active_tab_background   {p['texto']}
inactive_tab_foreground {p['gris']}
inactive_tab_background {p['fondo2']}
tab_bar_background      {p['fondo']}
""")


def recargar(primera_vez):
    """Niri y Quickshell vigilan sus archivos solos. El resto, con un aviso."""
    def callado(*cmd):
        subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    # La barra solo vigila colores.json si ya existía al arrancar
    if primera_vez:
        callado("systemctl", "--user", "try-restart", "yoru-shell.service")
    callado("pkill", "-USR1", "-x", "kitty")   # kitty relee su config
    # Por si niri aún no vigilaba niri.kdl (la primera vez que se crea)
    callado("niri", "msg", "action", "load-config-file")


def main():
    if sys.argv[1:] == ["--lista"]:
        lista()
        return
    if sys.argv[1:] == ["--kde"]:
        # Los colores del tema de ahora (o los de Yoru, si aún no hay)
        colores = ESTADO / "colores.json"
        try:
            p = json.loads(colores.read_text())
            p.pop("modo", None)
        except (OSError, ValueError):
            p = paleta_blanco()
        aplicar_kde(p)
        return
    ESTADO.mkdir(parents=True, exist_ok=True)
    archivo_modo = ESTADO / "modo"
    if len(sys.argv) > 1:
        modo = sys.argv[1]
    elif archivo_modo.exists():
        modo = archivo_modo.read_text().strip()
    else:
        modo = "blanco"

    if modo == "blanco":
        p = paleta_blanco()
    elif modo in ("fondo", "fondo-claro"):
        try:
            p = paleta_fondo(claro=modo == "fondo-claro")
        except FileNotFoundError:
            sys.exit("Falta matugen: sudo dnf install matugen  (o ./install.sh)")
        except subprocess.CalledProcessError as e:
            sys.exit(f"matugen falló: {e.stderr.strip()}")
    elif (PALETAS / f"{modo}.json").is_file():
        p = leer_paleta(PALETAS / f"{modo}.json")
    else:
        otras = " · ".join(a.stem for a in sorted(PALETAS.glob("*.json")))
        sys.exit(f"Tema desconocido: {modo}  (usa blanco, fondo, fondo-claro o {otras})")

    primera_vez = not (ESTADO / "colores.json").exists()
    generar(p, modo)
    archivo_modo.write_text(modo + "\n")
    recargar(primera_vez)
    print(f"Tema {modo}: acento {p['acento']}, fondo {p['fondo']}")


if __name__ == "__main__":
    main()
