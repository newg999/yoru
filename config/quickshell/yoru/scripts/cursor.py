#!/usr/bin/env python3
# ============================================================================
#  cursor.py — los clics del ratón, también los que caen sobre las ventanas
#
#  Wayland no le cuenta a la barra los clics que no caen en ella. Este
#  script los lee de /dev/input y avisa al momento:
#
#    pulsa / suelta          el primer botón que se aprieta, el último
#                            que se suelta
#    estado RATONES TÁCTIL   cuántos ratones lee y si hay un panel táctil
#                            (sus toques no se ven aquí)
#
#  Así un panel abierto se cierra al pulsar fuera sin tragarse ese clic
#  (comun/Raton.qml, paneles/Panel.qml).
#
#  Permisos: system/udev/70-yoru-raton.rules deja leer SOLO los ratones (no
#  los teclados) a quien está sentado delante (install.sh lo instala). Sin
#  ella no lee nada y los paneles se cierran como antes.
# ============================================================================
import os
import re
import select
import struct
import sys
import time

EVENTO = struct.Struct("llHHi")      # timeval, tipo, código, valor
EV_KEY = 1
BOTONES = (0x110, 0x111, 0x112)      # izquierdo, derecho, central


def ratones():
    """Los /dev/input/eventN que son ratones (se mueven en X e Y) y no
    teclados, y si hay algún panel táctil (va por coordenadas, no por
    movimiento: sus toques no se leen aquí)"""
    try:
        bloques = open("/proc/bus/input/devices").read().split("\n\n")
    except OSError:
        return set(), False
    hay = set()
    tactil = False
    for b in bloques:
        h = re.search(r"^H: Handlers=(.*)$", b, re.M)
        rel = re.search(r"^B: REL=([0-9a-f ]+)$", b, re.M)
        if not h:
            continue
        manejadores = h.group(1).split()
        if "kbd" in manejadores or not any(m.startswith("mouse") for m in manejadores):
            continue
        if not rel or int(rel.group(1).split()[-1], 16) & 3 != 3:
            tactil = tactil or re.search(r"^B: ABS=", b, re.M) is not None
            continue
        hay.update("/dev/input/" + m for m in manejadores if m.startswith("event"))
    return hay, tactil


def main():
    abiertos = {}                       # ruta → descriptor
    revisado = 0.0
    estado = None
    pulsados = set()                    # botones apretados ahora (de todos)

    while True:
        # Ratones que se enchufan o se van
        ahora = time.monotonic()
        if ahora - revisado > 2:
            revisado = ahora
            hay, tactil = ratones()
            for r in list(abiertos):
                if r not in hay:
                    fd = abiertos.pop(r)
                    pulsados = {p for p in pulsados if p[0] != fd}
                    os.close(fd)
            for r in hay - abiertos.keys():
                try:
                    abiertos[r] = os.open(r, os.O_RDONLY | os.O_NONBLOCK)
                except OSError:
                    pass
            nuevo = f"estado {len(abiertos)} {int(tactil)}"
            if nuevo != estado:
                estado = nuevo
                print(estado, flush=True)

        listos, _, _ = select.select(list(abiertos.values()), [], [], 2)
        for fd in listos:
            try:
                datos = os.read(fd, EVENTO.size * 256)
            except OSError:
                continue
            for i in range(0, len(datos) - EVENTO.size + 1, EVENTO.size):
                _, _, tipo, cod, val = EVENTO.unpack_from(datos, i)
                if tipo == EV_KEY and cod in BOTONES and val in (0, 1):
                    # Solo el primero que se aprieta y el último que se suelta
                    antes = bool(pulsados)
                    (pulsados.add if val else pulsados.discard)((fd, cod))
                    if bool(pulsados) != antes:
                        print("pulsa" if pulsados else "suelta", flush=True)


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        sys.exit(0)
