// ============================================================================
//  Ficha — botón redondo dentro de una píldora (BarraIslas.qml)
//  Gris oscuro normal, del color del tema con activa: true (wifi conectado,
//  bluetooth encendido...). Con carga (0 a 1), se llena de color solo hasta
//  ahí, como una batería; con ola: true, ese relleno ondea como agua
//  (la batería mientras carga).
//
//    Ficha {
//        icono: "󰖩"; texto: "Casa"; activa: true
//        onClic: boton => ...      // Qt.LeftButton, Qt.RightButton, Qt.MiddleButton
//        onRueda: pasos => ...     // +1 arriba, -1 abajo
//    }
//
//  Con los iconos del dock (Ajustes.iconosDock), como los botones de
//  el antiguo estilo Dock: sin ficha de fondo, el icono suelto y más grande, del color
//  del tema si está encendida o con el ratón encima, y al pasar el ratón
//  crece con un muelle. La batería, el volumen (volumen: 0..1) y el cable
//  (cable: true) se dibujan como allí (IconoBateria, IconoVolumen, IconoCable).
// ============================================================================
import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs.comun

// ClippingRectangle: lo de dentro (el agua) sigue las esquinas redondas
ClippingRectangle {
    id: ficha

    property string icono: ""
    property string texto: ""
    property bool activa: false
    property real carga: -1             // 0..1: llena hasta ahí (-1 = no)
    property bool ola: false            // el relleno ondea
    property color colorCarga: Tema.blanco  // el del relleno (la batería, por colores)
    property bool pulsable: true
    property bool apagada: false        // gris (sin reproductor...)
    // Su panel está abierto (la isla convertida en panel): un fondo claro
    // detrás, como una pestaña elegida
    property bool elegida: false
    property color colorIcono: tinta
    property int tamIcono: Tema.letra + 2
    property int anchoTexto: 0          // > 0 = recorta el texto con "…"
    readonly property alias hover: raton.containsMouse
    // Iconos del dock
    readonly property bool comoDock: Ajustes.iconosDock
    property real volumen: -1           // 0..1: el altavoz dibujado (-1 = no)
    property bool mudo: false
    property bool cable: false          // el ethernet dibujado
    property bool cargando: false       // el rayo en la pila dibujada
    property bool insignia: false       // un candadito en la esquina del icono (VPN)
    readonly property string dibujo: !comoDock ? ""
        : cable ? "cable" : carga >= 0 ? "bateria" : volumen >= 0 ? "volumen" : ""
    readonly property int tamDock: tamIcono + 5

    signal clic(int boton)
    signal rueda(int pasos)

    readonly property color tinta: comoDock
        ? (apagada ? Tema.tenue : (hover && pulsable) || activa ? Tema.blanco : Tema.texto)
        : apagada ? Tema.tenue : activa && !elegida ? Tema.oscuro : (elegida || (hover && pulsable) ? Tema.blanco : Tema.texto)
    // Con los del dock el texto no cambia al encenderse, solo con el ratón
    readonly property color tintaTexto: comoDock
        ? (apagada ? Tema.tenue : hover && pulsable ? Tema.blanco : Tema.texto)
        : tinta

    implicitHeight: comoDock ? 26 : 22
    implicitWidth: comoDock
        ? (texto === "" ? Math.max(implicitHeight, fila.implicitWidth + 8) : fila.implicitWidth + 2 * 6)
        : texto === "" ? implicitHeight : fila.implicitWidth + 2 * (icono === "" ? 10 : 9)
    radius: Tema.pildora(height / 2)
    color: elegida ? Tema.claro(0.16)
        : comoDock ? "transparent"
        : activa ? (hover && pulsable ? Qt.lighter(Tema.blanco, 1.1) : Tema.blanco)
        : hover && pulsable ? Tema.claro(0.14) : Tema.claro(0.07)
    Behavior on color { ColorAnimation { duration: Tema.hover; easing.type: Easing.OutCubic } }

    // Como en el dock: al pulsar se encoge y vuelve con rebote; con el ratón
    // encima, crece un poco. Y al aparecer (wifi que se conecta, bluetooth
    // que se enciende...), sale con un «pop» en vez de de golpe
    // Con los del dock, igual que allí: con el ratón encima crece en su sitio
    // con un muelle, y al pulsar no se encoge
    property real aparecer: 1
    scale: aparecer * (!pulsable ? 1
        : comoDock ? (raton.pressed ? 1.02 : hover ? 1.1 : 1)
        : raton.pressed ? 0.94 : hover ? 1.04 : 1)
    Behavior on scale {
        enabled: !entrada.running
        NumberAnimation {
            // Al pulsar, rápido; al soltar o con el ratón encima, un muelle
            // suave (sin botes marcados)
            duration: raton.pressed ? Tema.rapida : Tema.muelle
            easing.type: raton.pressed ? Easing.OutCubic : Easing.OutBack
            easing.overshoot: 1.3
        }
    }
    onVisibleChanged: if (visible && Tema.rebote > 0) entrada.restart()
    ParallelAnimation {
        id: entrada
        NumberAnimation { target: ficha; property: "aparecer"; from: 0.7; to: 1; duration: Tema.rebote; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
        NumberAnimation { target: ficha; property: "opacity"; from: 0; to: 1; duration: Tema.normal; easing.type: Easing.OutCubic }
    }

    // Lo cargado: de «colorCarga», de la izquierda hasta «carga»
    Agua {
        visible: ficha.carga >= 0 && !ficha.activa && !ficha.comoDock
        anchors.fill: parent
        horizontal: true
        nivel: ficha.carga
        color: ficha.colorCarga
        inclinacion: 1.5
        vaiven: 1600
        moviendo: ficha.ola
    }

    // El candadito de la esquina de abajo a la derecha (VPN), pequeño y
    // metido dentro del icono, como las insignias del móvil: el icono lleva
    // un hueco recortado alrededor (ver «hueco» abajo), así se lee sin
    // círculo de fondo (el de la isla es translúcido y nunca casaba).
    // Dibujado, no un glifo: a 7 px un glifo es una mancha
    //
    //      ╭─╮      el arco
    //     ▐███▌     el cuerpo
    component Insignia: Item {
        property color tinta
        visible: ficha.insignia
        readonly property int an: ficha.comoDock ? 7 : 6
        width: an
        height: an + 1
        x: parent.width - width
        y: Math.round(parent.height / 2 + 7 - height)
        // El arco: un aro recortado por abajo (lo tapa el cuerpo)
        Item {
            x: 1; y: 0
            width: parent.width - 2
            height: Math.ceil(parent.height / 2) + 1
            clip: true
            Rectangle {
                width: parent.width
                height: width + 2
                radius: width / 2
                color: "transparent"
                border.color: parent.parent.tinta
                border.width: 1.5
            }
        }
        // El cuerpo
        Rectangle {
            y: Math.floor(parent.height / 2)
            width: parent.width
            height: parent.height - y
            radius: 1
            color: parent.tinta
        }
    }

    // Icono y texto
    component Contenido: Row {
        id: contenido
        property color tintaIcono
        property color tintaTexto
        spacing: ficha.comoDock ? 5 : 6
        Item {
            visible: ficha.icono !== "" && ficha.dibujo === ""
            anchors.verticalCenter: parent.verticalCenter
            width: glifo.implicitWidth
            height: glifo.implicitHeight
            Text {
                id: glifo
                text: ficha.icono
                color: contenido.tintaIcono
                font.family: Tema.mono
                font.pixelSize: ficha.comoDock ? ficha.tamDock : ficha.tamIcono
                Behavior on color { enabled: ficha.comoDock; ColorAnimation { duration: Tema.normal * 0.8 } }
                // Con candadito, el hueco alrededor de él, recortado del icono
                layer.enabled: ficha.insignia
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskInverted: true
                    maskSource: hueco
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1
                }
            }
            Item {
                id: hueco
                anchors.fill: parent
                visible: false
                layer.enabled: ficha.insignia
                Rectangle {
                    x: candado.x - 1.5
                    y: candado.y - 1.5
                    width: candado.width + 3
                    height: candado.height + 3
                    radius: 2.5
                    color: "black"
                }
            }
            Insignia { id: candado; tinta: contenido.tintaIcono }
        }
        IconoBateria {
            visible: ficha.dibujo === "bateria"
            anchors.verticalCenter: parent.verticalCenter
            carga: ficha.carga
            cargando: ficha.cargando
            color: contenido.tintaIcono
        }
        IconoVolumen {
            visible: ficha.dibujo === "volumen"
            anchors.verticalCenter: parent.verticalCenter
            tam: ficha.tamDock
            volumen: ficha.volumen
            mudo: ficha.mudo
            color: contenido.tintaIcono
        }
        IconoCable {
            visible: ficha.dibujo === "cable"
            anchors.verticalCenter: parent.verticalCenter
            tam: ficha.tamDock - 2
            color: contenido.tintaIcono
            Insignia { tinta: contenido.tintaIcono }
        }
        Text {
            visible: ficha.texto !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: ficha.texto
            color: parent.tintaTexto
            font.family: Tema.mono
            font.pixelSize: Tema.letra
            font.bold: true
            elide: Text.ElideRight
            width: ficha.anchoTexto > 0 ? Math.min(implicitWidth, ficha.anchoTexto) : implicitWidth
        }
    }

    Contenido {
        id: fila
        anchors.centerIn: parent
        tintaIcono: ficha.colorIcono
        tintaTexto: ficha.tintaTexto
    }
    // Con carga: encima de lo lleno, el mismo texto en oscuro (claro sobre lo
    // vacío y oscuro sobre el color: se lee entero a cualquier carga)
    Item {
        visible: ficha.carga >= 0 && !ficha.activa && !ficha.comoDock
        width: ficha.width * Math.max(0, Math.min(1, ficha.carga))
        height: ficha.height
        clip: true
        Contenido {
            x: fila.x
            y: fila.y
            tintaIcono: Tema.oscuro
            tintaTexto: Tema.oscuro
        }
    }

    MouseArea {
        id: raton
        anchors.fill: parent
        enabled: ficha.pulsable
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: e => ficha.clic(e.button)
        onWheel: e => {
            if (e.angleDelta.y !== 0)
                ficha.rueda(e.angleDelta.y > 0 ? 1 : -1);
        }
    }
}
