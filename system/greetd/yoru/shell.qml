// ============================================================================
//  Pantalla de inicio de sesión de Yoru (Quickshell, como usuario greetd)
//
//  niri-greeter.kdl la arranca:  qs -p /etc/greetd/yoru
//  Se ve igual que la pantalla de bloqueo: usa el mismo Cerradura.qml
//  (install.sh lo copia aquí desde config/quickshell/yoru/bloqueo/).
//
//  Lo que no puede leer de tu carpeta personal (el usuario greetd no entra
//  en ella) lo deja tu sesión en /usr/share/backgrounds/yoru/:
//    inicio        tu fondo, ya desenfocado (niri/scripts/wallpaper.sh)
//    inicio.json   colores, letra y esquinas (bloqueo/Bloqueo.qml, al cambiarlos)
//
//  Si hay varios usuarios, ‹ › (junto al nombre) pasa al siguiente.
//  Abajo a la derecha: la sesión (Niri, Plasma...); abajo a la izquierda, ⏻
//  para suspender, reiniciar y apagar.
//  Si esto falla, niri-greeter.kdl abre gtkgreet en su lugar.
// ============================================================================
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Greetd

ShellRoot {
    id: raiz

    readonly property string carpeta: "/usr/share/backgrounds/yoru/"

    // ------------------------------------------- Colores y letra (o los de serie)
    property var estilo: ({texto: "#e5e9f0", gris: "#8a8f98", blanco: "#ffffff",
                           fondo: "#1a1b1e", rojo: "#bf616a", fuente: "Noto Sans"})
    FileView {
        path: raiz.carpeta + "inicio.json"
        printErrors: false
        onLoaded: {
            try {
                raiz.estilo = Object.assign({}, raiz.estilo, JSON.parse(text()));
            } catch (e) {}
        }
    }

    // ------------------------------------------------------- Usuarios
    // Los de verdad: UID de 1000 en adelante y con un shell para entrar
    property var usuarios: []
    property int elegido: 0
    readonly property var usuario: usuarios[elegido] ?? {nombre: "", visible: ""}
    FileView {
        path: "/etc/passwd"
        onLoaded: {
            raiz.usuarios = text().split("\n").map(l => l.split(":")).filter(c =>
                c.length >= 7 && Number(c[2]) >= 1000 && Number(c[2]) < 60000 && !/nologin|false$/.test(c[6])
            ).map(c => ({nombre: c[0], visible: c[4].split(",")[0] || c[0]}));
        }
    }

    // -------------------------------------------------------- Sesiones
    // Las de /etc/greetd/environments (una orden por línea, la primera es la
    // de siempre); el botón «Sesión» de abajo pasa a la siguiente
    property var sesiones: [["niri-session"]]
    property int sesion: 0
    function nombreSesion(orden) {
        const s = orden.join(" ");
        return /niri/.test(s) ? "Niri" : /plasma/.test(s) ? "Plasma" : /gnome/.test(s) ? "GNOME"
            : /sway/.test(s) ? "Sway" : orden[0].split("/").pop();
    }
    FileView {
        path: "/etc/greetd/environments"
        printErrors: false
        onLoaded: {
            const lista = text().split("\n").map(l => l.trim()).filter(l => l && !l.startsWith("#")).map(l => l.split(/\s+/));
            if (lista.length)
                raiz.sesiones = lista;
        }
    }

    // --------------------------------------------------- Iniciar sesión
    property string escrito: ""
    property string mensaje: ""
    property bool error: false
    property bool entrando: false
    property string pendiente: ""
    signal fallo()

    function entrar(contrasena) {
        if (entrando || usuario.nombre === "")
            return;
        pendiente = contrasena;
        mensaje = "";
        error = false;      // fuera el rojo del intento anterior
        entrando = true;
        Greetd.createSession(usuario.nombre);
    }

    function fallar(texto) {
        Greetd.cancelSession();
        escrito = "";
        entrando = false;
        error = true;
        mensaje = texto;
        fallo();
    }

    Connections {
        target: Greetd
        function onAuthMessage(texto, esError, hayQueResponder, verRespuesta) {
            if (hayQueResponder) {
                Greetd.respond(raiz.pendiente);
                raiz.pendiente = "";
            } else if (esError) {
                raiz.mensaje = texto;
            }
        }
        function onAuthFailure(texto) {
            raiz.fallar("Contraseña incorrecta");
        }
        function onError(texto) {
            raiz.fallar("No se pudo entrar: " + texto);
        }
        function onReadyToLaunch() {
            raiz.mensaje = "Entrando…";
            Greetd.launch(raiz.sesiones[raiz.sesion]);
        }
    }

    // ------------------------------------------------------- Pantallas
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: ventana
            required property ShellScreen modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            color: raiz.estilo.fondo

            Cerradura {
                id: cerradura
                anchors.fill: parent
                fondo: "file://" + raiz.carpeta + "inicio"
                // Igual que el bloqueo (bloqueo/Bloqueo.qml): en reposo solo
                // la hora; la contraseña sale al escribir o con un clic
                soloAlEscribir: true
                // Con varios usuarios, el selector a la vista desde el principio
                conEncima: raiz.usuarios.length > 1
                colorTexto: raiz.estilo.texto
                colorGris: raiz.estilo.gris
                colorAcento: raiz.estilo.blanco
                colorOscuro: raiz.estilo.fondo
                colorRojo: raiz.estilo.rojo
                fuente: raiz.estilo.fuente
                recto: raiz.estilo.recto ?? false
                nombre: raiz.usuario.visible
                mensaje: raiz.mensaje
                error: raiz.error
                ocupada: raiz.entrando
                texto: raiz.escrito
                onTextoChanged: raiz.escrito = texto
                onEnviar: t => raiz.entrar(t)
                Component.onCompleted: campo.forceActiveFocus()

                Connections {
                    target: raiz
                    function onFallo() {
                        cerradura.sacudir();
                        cerradura.campo.forceActiveFocus();
                    }
                }

                fotos: raiz.usuario.nombre ? ["file:///var/lib/AccountsService/icons/" + raiz.usuario.nombre] : []
                onEnergia: accion => Quickshell.execDetached(["systemctl", accion])
                onCambiarTeclado: Quickshell.execDetached(["niri", "msg", "action", "switch-layout", "next"])

                // Quién entra, solo con varios usuarios (‹ › pasa al
                // siguiente). Con uno, nada: como en el bloqueo
                encima: Row {
                    visible: raiz.usuarios.length > 1
                    spacing: 14
                    Text {
                        visible: raiz.usuarios.length > 1
                        text: "‹"
                        color: raiz.estilo.gris
                        font.family: raiz.estilo.fuente
                        font.pixelSize: 18
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -8
                            cursorShape: Qt.PointingHandCursor
                            onClicked: raiz.elegido = (raiz.elegido + raiz.usuarios.length - 1) % raiz.usuarios.length
                        }
                    }
                    Text {
                        text: raiz.usuario.visible
                        color: raiz.estilo.texto
                        font.family: raiz.estilo.fuente
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }
                    Text {
                        visible: raiz.usuarios.length > 1
                        text: "›"
                        color: raiz.estilo.gris
                        font.family: raiz.estilo.fuente
                        font.pixelSize: 18
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -8
                            cursorShape: Qt.PointingHandCursor
                            onClicked: raiz.elegido = (raiz.elegido + 1) % raiz.usuarios.length
                        }
                    }
                }

                // Abajo a la derecha: qué sesión arranca (si hay más de una),
                // al estilo de la contraseña: «SESIÓN  Niri ›» sobre una raya
                // que se enciende al pasar el ratón; clic = la siguiente
                Item {
                    id: sesion
                    visible: raiz.sesiones.length > 1
                    width: filaSesion.width
                    height: 20          // centrado con ⏻, en la otra esquina
                    readonly property color acento: raiz.estilo.blanco

                    Row {
                        id: filaSesion
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "SESIÓN"
                            color: raiz.estilo.gris
                            font.family: raiz.estilo.fuente
                            font.pixelSize: 10
                            font.weight: Font.Medium
                            font.letterSpacing: 2.5
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: raiz.nombreSesion(raiz.sesiones[raiz.sesion])
                            color: zona.containsMouse ? sesion.acento : raiz.estilo.texto
                            Behavior on color { ColorAnimation { duration: 160 } }
                            font.family: raiz.estilo.fuente
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "›"
                            color: zona.containsMouse ? sesion.acento : raiz.estilo.gris
                            font.family: raiz.estilo.fuente
                            font.pixelSize: 16
                            transform: Translate { x: zona.containsMouse ? 2 : 0; Behavior on x { NumberAnimation { duration: 180 } } }
                        }
                    }
                    // La raya: tenue siempre; la luz crece desde el centro al
                    // pasar el ratón
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; top: parent.bottom; topMargin: 5 }
                        height: 1
                        color: Qt.rgba(sesion.acento.r, sesion.acento.g, sesion.acento.b, 0.2)
                    }
                    Rectangle {
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.bottom; topMargin: 4.5 }
                        width: zona.containsMouse ? parent.width : 0
                        Behavior on width { NumberAnimation { duration: 380; easing.type: Easing.OutQuint } }
                        height: 2
                        radius: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.rgba(sesion.acento.r, sesion.acento.g, sesion.acento.b, 0) }
                            GradientStop { position: 0.25; color: sesion.acento }
                            GradientStop { position: 0.75; color: sesion.acento }
                            GradientStop { position: 1; color: Qt.rgba(sesion.acento.r, sesion.acento.g, sesion.acento.b, 0) }
                        }
                    }
                    MouseArea {
                        id: zona
                        anchors.fill: parent
                        anchors.margins: -8
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: raiz.sesion = (raiz.sesion + 1) % raiz.sesiones.length
                    }
                }
            }
        }
    }
}
