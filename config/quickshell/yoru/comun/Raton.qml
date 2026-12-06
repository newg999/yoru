// ============================================================================
//  Raton — los clics de cualquier sitio, también sobre las ventanas
//
//  Wayland no le cuenta a la barra los clics que no caen en ella. Los lee
//  scripts/cursor.py de /dev/input (solo los ratones, nunca el teclado:
//  system/udev/70-yoru-raton.rules). Sin ese permiso, «clics» se queda en
//  false y los paneles se cierran como antes (paneles/Panel.qml).
// ============================================================================
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: raton

    // «clics» dice si se ven todos: hay ratón que leer y ningún panel táctil
    // (sus toques no pasan por aquí). Los paneles lo usan para cerrarse al
    // pulsar fuera sin tragarse ese clic
    signal pulsa()
    signal suelta()
    property bool clics: false

    Process {
        id: lector
        running: true
        command: ["python3", Quickshell.shellDir + "/scripts/cursor.py"]
        stdout: SplitParser {
            onRead: linea => {
                const d = linea.split(" ");
                if (d[0] === "pulsa")
                    raton.pulsa();
                else if (d[0] === "suelta")
                    raton.suelta();
                else if (d[0] === "estado")
                    raton.clics = Number(d[1]) > 0 && d[2] === "0";
            }
        }
        // Si se cae, vuelve a empezar (y mientras, los paneles como antes)
        onExited: {
            raton.clics = false;
            reintentar.start();
        }
    }
    Timer {
        id: reintentar
        interval: 5000
        onTriggered: lector.running = true
    }
}
