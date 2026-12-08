// ============================================================================
//  Ajustes — personalizar Yoru sin tocar archivos
//  Es el contenido de la ventana de Ajustes (VentanaAjustes.qml): ella pone
//  la barra lateral con las secciones y aquí se ve la elegida (pestana)
//
//  Secciones: Tema · Fondo · Aspecto · Barra y dock · Pantallas · Sonido ·
//             Ratón · Teclado · Atajos · Notificaciones · Energía ·
//             Fecha y hora · Apps · Acerca de
//
//    Tema:    paletas de colores (las de «yoru tema»: Yoru, del fondo, Nord...)
//    Fondo:   el fondo actual, elegir otro o pasar al siguiente, y Descubrir
//             fondos nuevos en wallhaven.cc (Descubrir.qml)
//    Barra:   arriba o a la izquierda, qué islas se ven y cuándo sale el dock
//    Aspecto: esquinas, transparencias, letra (tamaño y tipo), desenfoque, animaciones
//             y luz nocturna
//    Pantallas: colocar los monitores arrastrándolos, resolución y escala
//             (PestanaPantallas.qml; se guarda en niri/local.kdl)
//    Sonido:  salida, micrófono y volumen de cada app (PestanaSonido.qml)
//    Ratón:   velocidad, rueda, touchpad y tamaño del cursor
//             (PestanaRaton.qml; en niri/raton.kdl)
//    Teclado: distribuciones, repetición, Bloq Mayús y Bloq Num
//             (PestanaTeclado.qml; también en niri/raton.kdl)
//    Atajos:  todos los de niri/binds.kdl, con buscador (PestanaAtajos.qml)
//    Notificaciones: no molestar, duración, posición, sonido y apps
//             silenciadas (PestanaNotificaciones.qml)
//    Apps:    con qué app se abre cada cosa (PestanaApps.qml)
//    Energía: perfil, cuándo bloquear, apagar la pantalla y suspender (PestanaEnergia.qml)
//    Fecha y hora: zona horaria, hora automática y el reloj de la barra (PestanaFecha.qml)
//    Acerca de: el equipo y la versión de Yoru, buscar novedades y actualizar
//             (PestanaAcerca.qml)
//
//  Lo de Barra y Aspecto se guarda en comun/Ajustes.qml; los colores, con
//  «yoru tema» (tema/aplicar.py), que es quien los genera para todo.
// ============================================================================
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.comun

Item {
    id: panel

    property bool abierto: false      // a la vista (la ventana de Ajustes abierta)
    property var pantalla: null       // donde abrir el selector de fondos
    property string pestana: "tema"   // la sección que se ve (una de Paneles.seccionesAjustes)
    implicitHeight: contenido.height

    readonly property string casa: Quickshell.env("HOME")
    readonly property string yoru: casa + "/.local/bin/yoru"

    property var temas: []            // [{id, nombre, claro, colores}] de «yoru tema --lista»
    property string aplicando: ""     // tema que se está generando
    property string error: ""

    onAbiertoChanged: {
        if (abierto) {
            error = "";
            leerTemas.running = true;
        }
    }

    function ponerTema(id) {
        if (aplicando !== "" || id === Tema.modo)
            return;
        error = "";
        aplicando = id;
        aplicar.command = [yoru, "tema", id];
        aplicar.running = true;
    }

    Process {
        id: leerTemas
        command: [panel.yoru, "tema", "--lista"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    panel.temas = JSON.parse(text);
                } catch (e) {
                    console.warn("yoru tema --lista:", e);
                }
            }
        }
    }

    Process {
        id: aplicar
        stderr: StdioCollector { id: errores }
        onExited: codigo => {
            if (codigo !== 0)
                panel.error = errores.text.trim() || "No se pudo poner el tema";
            panel.aplicando = "";
        }
    }

    // Fondo actual (lo escribe niri/scripts/wallpaper.sh)
    property string fondo: ""
    FileView {
        path: panel.casa + "/.cache/wallpaper-actual"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: panel.fondo = text().trim()
    }

    Column {
        id: contenido
        width: parent.width
        spacing: 16

        // ---------------------------------------------------------- Tema
        Column {
            visible: panel.pestana === "tema"
            width: parent.width
            spacing: 10

            Grid {
                id: rejilla
                width: parent.width
                columns: 3
                spacing: 10

                Repeater {
                    model: panel.temas

                    Rectangle {
                        id: tarjeta
                        required property var modelData
                        readonly property bool elegido: Tema.modo === modelData.id
                        readonly property bool ocupado: panel.aplicando === modelData.id
                        readonly property var c: modelData.colores
                        width: (rejilla.width - 2 * rejilla.spacing) / 3
                        height: 72
                        radius: Tema.esquina(12)
                        color: tarjetaRaton.containsMouse ? Tema.cajaHover : Tema.caja
                        border.width: elegido ? 2 : 1
                        border.color: elegido ? Tema.blanco : Tema.claro(0.10)
                        Behavior on color { ColorAnimation { duration: Tema.hover } }

                        Column {
                            anchors { left: parent.left; leftMargin: 14; right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                            spacing: 8

                            Row {
                                width: parent.width
                                spacing: 6
                                Texto {
                                    text: tarjeta.modelData.nombre
                                    font.pixelSize: 13
                                    width: Math.min(implicitWidth, parent.width - 40)
                                    elide: Text.ElideRight
                                }
                                Texto {
                                    visible: tarjeta.modelData.claro
                                    text: "󰖨"
                                    font.pixelSize: 13
                                    color: Tema.gris
                                }
                            }

                            // Muestra de sus colores (fondo, texto, acento y avisos); los
                            // del fondo de pantalla no se saben hasta generarlos
                            Row {
                                spacing: 6
                                visible: tarjeta.c !== null
                                Repeater {
                                    model: tarjeta.c ? [tarjeta.c.fondo, tarjeta.c.fondo2, tarjeta.c.texto, tarjeta.c.acento, tarjeta.c.rojo, tarjeta.c.amarillo] : []
                                    Rectangle {
                                        required property string modelData
                                        width: 18; height: 18; radius: 9
                                        color: modelData
                                        border.width: 1
                                        border.color: Tema.claro(0.20)
                                    }
                                }
                            }
                            Texto {
                                visible: tarjeta.c === null
                                width: parent.width
                                elide: Text.ElideRight
                                text: "Sacados del fondo de pantalla"
                                font.pixelSize: 11
                                font.bold: false
                                color: Tema.gris
                            }
                        }

                        // Elegido o generándose
                        Texto {
                            anchors { right: parent.right; top: parent.top; margins: 10 }
                            visible: tarjeta.elegido || tarjeta.ocupado
                            text: tarjeta.ocupado ? "󰔟" : "󰄬"
                            font.pixelSize: 14
                            color: Tema.blanco
                            RotationAnimation on rotation {
                                running: tarjeta.ocupado
                                loops: Animation.Infinite
                                from: 0; to: 360; duration: 1200
                            }
                        }

                        MouseArea {
                            id: tarjetaRaton
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.ponerTema(tarjeta.modelData.id)
                        }
                    }
                }
            }

            Texto {
                width: parent.width
                visible: panel.error !== ""
                text: panel.error
                color: Tema.rojo
                font.pixelSize: 12
                font.bold: false
                wrapMode: Text.Wrap
            }
            Texto {
                width: parent.width
                text: "Cambia la barra, los paneles, los bordes de niri y kitty. «Del fondo» se recalcula cada vez que cambias de fondo."
                color: Tema.gris
                font.pixelSize: 11
                font.bold: false
                wrapMode: Text.Wrap
            }
        }

        // --------------------------------------------------------- Fondo
        Column {
            visible: panel.pestana === "fondo"
            width: parent.width
            spacing: 12

            ClippingRectangle {
                width: parent.width
                height: Math.round(width * 9 / 16 * 0.62)
                radius: Tema.esquina(12)
                color: Tema.caja

                Image {
                    anchors.fill: parent
                    source: panel.fondo !== "" ? "file://" + panel.fondo : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 1200
                }
                Texto {
                    anchors.centerIn: parent
                    visible: panel.fondo === ""
                    text: "Sin fondo elegido"
                    color: Tema.gris
                }
            }

            Texto {
                width: parent.width
                text: panel.fondo.split("/").pop()
                color: Tema.gris
                font.pixelSize: 11
                font.bold: false
                elide: Text.ElideMiddle
            }

            Opciones {
                width: parent.width
                opciones: [
                    {id: "elegir", icono: "󰸉", texto: "Elegir fondo  (Mod+Alt+W)"},
                    {id: "siguiente", icono: "󰒭", texto: "Siguiente"}
                ]
                onElegir: id => {
                    if (id === "elegir")
                        Paneles.alternar("fondos", panel.pantalla, "");
                    else
                        Niri.lanzar([panel.casa + "/.config/niri/scripts/wallpaper.sh", "next"]);
                }
            }

            Interruptor {
                width: parent.width
                titulo: "Colores del fondo"
                detalle: "El tema sigue los colores de cada fondo que pongas"
                activo: Tema.modo === "fondo" || Tema.modo === "fondo-claro"
                onCambiar: v => panel.ponerTema(v ? "fondo" : "blanco")
            }

            Item { width: 1; height: 10 }
            Titular { texto: "Descubrir fondos nuevos"; width: parent.width }
            Descubrir {
                width: parent.width
                activa: panel.abierto && panel.pestana === "fondo"
            }
        }

        // ---------------------------------------------------- Barra y dock
        Column {
            visible: panel.pestana === "barra"
            width: parent.width
            spacing: 8

            // (La barra a la izquierda sigue funcionando si se pone a mano en
            // ajustes.json: «"barra": "izquierda"», pero ya no se ofrece)
            Titular { texto: "Estilo de la barra"; width: parent.width }
            Opciones {
                width: parent.width
                opciones: [
                    {id: "arriba", icono: "󰕮", texto: "Islas"},
                    {id: "minimalista", icono: "󰖯", texto: "Minimalista"},
                    {id: "windows", icono: "󰖳", texto: "Windows"},
                    {id: "isla", icono: "󰽥", texto: "Isla"}
                ]
                valor: Ajustes.barra
                onElegir: id => Ajustes.barra = id
            }
            Texto {
                visible: Ajustes.centrada
                width: parent.width
                leftPadding: 12
                wrapMode: Text.WordWrap
                text: Ajustes.isla
                    ? "Una sola isla, una píldora arriba en el centro: en reposo, la hora. Clic, Mod+X o deslizar hacia abajo: su menú (buscar, volumen, brillo y accesos rápidos). Deslizar a la derecha: la música, en grande; a la izquierda: las apps en segundo plano. Rueda: cambiar de escritorio. Y cambia de forma un momento para enseñarte avisos, volumen, la canción que empieza o el cargador."
                    : Ajustes.windows
                    ? "Una barra de tareas abajo, como la de Windows 11: 夜 (Inicio), buscar y tus apps en el centro; el tiempo a la izquierda; la bandeja, la conexión y la hora a la derecha. Los paneles suben encima de ella."
                    : "Una barra fina de lado a lado: escritorios y ventana a la izquierda, la hora en el centro y la bandeja a la derecha. Al pulsarla, el centro de control se abre debajo."
                font.bold: false
                font.pixelSize: 12
                color: Tema.gris
            }

            Item { width: 1; height: 6; visible: Ajustes.isla }
            Titular { texto: "Tamaño de la isla"; width: parent.width; visible: Ajustes.isla }
            Opciones {
                visible: Ajustes.isla
                width: parent.width
                opciones: [
                    {id: "1", icono: "󰘖", texto: "Normal"},
                    {id: "1.2", icono: "󰊓", texto: "Grande"},
                    {id: "1.4", icono: "󰊓", texto: "Muy grande"}
                ]
                valor: String(Ajustes.tamIsla)
                onElegir: id => Ajustes.tamIsla = Number(id)
            }

            Item { width: 1; height: 6; visible: !Ajustes.centrada }
            Titular { texto: "Qué se ve en la barra"; width: parent.width; visible: !Ajustes.centrada }
            Interruptor {
                width: parent.width
                visible: !Ajustes.centrada
                titulo: "Ventanas"
                detalle: Ajustes.ventanas === "abiertas" ? "Un icono por cada app abierta"
                    : Ajustes.vertical ? "La activa: a la izquierda, solo su icono" : "La activa: icono y título"
                activo: Ajustes.islaTitulo
                onCambiar: v => Ajustes.islaTitulo = v
            }
            Opciones {
                width: parent.width
                visible: Ajustes.islaTitulo && !Ajustes.centrada
                opciones: [
                    {id: "activa", icono: "󰖯", texto: "Ventana activa"},
                    {id: "abiertas", icono: "󰕰", texto: "Apps abiertas"}
                ]
                valor: Ajustes.ventanas
                onElegir: id => Ajustes.ventanas = id
            }
            Interruptor {
                width: parent.width
                visible: !Ajustes.centrada
                titulo: "Música"
                detalle: "Lo que suena y sus botones"
                activo: Ajustes.islaMusica
                onCambiar: v => Ajustes.islaMusica = v
            }
            Interruptor {
                width: parent.width
                visible: !Ajustes.centrada
                titulo: "Clima"
                activo: Ajustes.islaClima
                onCambiar: v => Ajustes.islaClima = v
            }
            Interruptor {
                width: parent.width
                visible: !Ajustes.centrada
                titulo: "CPU, memoria y batería"
                activo: Ajustes.islaRecursos
                onCambiar: v => Ajustes.islaRecursos = v
            }
            Interruptor {
                width: parent.width
                visible: !Ajustes.centrada
                titulo: "Bandeja del sistema"
                detalle: "Apps en segundo plano (Discord, Telegram...)"
                activo: Ajustes.islaBandeja
                onCambiar: v => Ajustes.islaBandeja = v
            }
            Interruptor {
                width: parent.width
                visible: Ajustes.conPildoras
                titulo: "Iconos como los del dock"
                detalle: "Sueltos, sin ficha de fondo, y crecen con un muelle al pasar el ratón"
                activo: Ajustes.iconosDock
                onCambiar: v => Ajustes.iconosDock = v
            }

            Item { width: 1; height: 6 }
            Titular { texto: "Dock"; width: parent.width }
            Opciones {
                width: parent.width
                opciones: [
                    {id: "overview", icono: "󰕰", texto: "Con el overview"},
                    {id: "siempre", icono: "󰍹", texto: "Siempre"},
                    {id: "nunca", icono: "󰜺", texto: "Nunca"}
                ]
                valor: Ajustes.dock
                onElegir: id => Ajustes.dock = id
            }
        }

        // ------------------------------------------------------- Aspecto
        Column {
            visible: panel.pestana === "aspecto"
            width: parent.width
            spacing: 4

            component Regulador: Item {
                id: regulador
                property string titulo: ""
                property real valor: 0          // 0-1 en la barra
                property string mostrado: ""
                signal movido(real nuevo)
                width: parent.width
                height: 40
                Texto {
                    id: etiqueta
                    anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    width: 200
                    text: regulador.titulo
                    font.pixelSize: 13
                }
                Deslizador {
                    anchors {
                        left: etiqueta.right; leftMargin: 8
                        right: cifra.left; rightMargin: 12
                        verticalCenter: parent.verticalCenter
                    }
                    valor: regulador.valor
                    onMovido: nuevo => regulador.movido(nuevo)
                }
                Texto {
                    id: cifra
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    width: 50
                    horizontalAlignment: Text.AlignRight
                    text: regulador.mostrado
                    font.pixelSize: 12
                    color: Tema.gris
                }
            }

            // Esquinas: 0-20 px. Con la minimalista no se tocan: todo recto
            Texto {
                visible: Ajustes.minimalista
                width: parent.width
                leftPadding: 12
                topPadding: 4
                bottomPadding: 4
                wrapMode: Text.WordWrap
                text: "Con la barra minimalista, las esquinas de la barra, los paneles y las ventanas son siempre rectas."
                font.bold: false
                font.pixelSize: 12
                color: Tema.gris
            }
            Regulador {
                visible: !Ajustes.recto
                titulo: "Esquinas"
                // Las de la barra, los paneles y las ventanas, todas a juego
                valor: Ajustes.radio / 20
                mostrado: Ajustes.radio + " px"
                onMovido: nuevo => Ajustes.radio = Math.round(nuevo * 20)
            }
            Interruptor {
                width: parent.width
                titulo: "Ventanas a pares"
                detalle: "Con dos ventanas que llenan la pantalla, al agrandar una la otra se encoge (como en Windows)"
                activo: Ajustes.ventanasAPares
                onCambiar: v => Ajustes.ventanasAPares = v
            }
            // Transparencias: de 0 (invisible) a 1 (sólido)
            Regulador {
                titulo: "Opacidad de las islas"
                valor: Ajustes.opacidadIslas
                mostrado: Math.round(Ajustes.opacidadIslas * 100) + "%"
                onMovido: nuevo => Ajustes.opacidadIslas = Math.round(nuevo * 20) / 20
            }
            // Los paneles, de 40 a 100 %: menos no se lee
            Regulador {
                titulo: "Opacidad de los paneles"
                valor: (Ajustes.opacidadPaneles - 0.4) / 0.6
                mostrado: Math.round(Ajustes.opacidadPaneles * 100) + "%"
                onMovido: nuevo => Ajustes.opacidadPaneles = Math.round((0.4 + nuevo * 0.6) * 20) / 20
            }
            // Letra de la barra: 11-16 px
            Regulador {
                titulo: "Letra de la barra"
                valor: (Ajustes.letra - 11) / 5
                mostrado: Ajustes.letra + " px"
                onMovido: nuevo => Ajustes.letra = 11 + Math.round(nuevo * 5)
            }
            // Tipo de letra: cada botón sale escrito en la suya. Solo las
            // que estén instaladas (en otro equipo puede faltar alguna)
            Item {
                width: parent.width
                height: 40
                Texto {
                    id: etiquetaLetra
                    anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    width: 200
                    text: "Tipo de letra"
                    font.pixelSize: 13
                }
                Opciones {
                    anchors {
                        left: etiquetaLetra.right; leftMargin: 8
                        right: parent.right; rightMargin: 12
                        verticalCenter: parent.verticalCenter
                    }
                    opciones: [
                        {id: "JetBrainsMono Nerd Font", texto: "JetBrains"},
                        {id: "Adwaita Sans", texto: "Adwaita"},
                        {id: "Noto Sans", texto: "Noto"},
                        {id: "Cantarell", texto: "Cantarell"},
                        {id: "Montserrat", texto: "Montserrat"}
                    ].filter(f => Qt.fontFamilies().includes(f.id)).map(f => Object.assign(f, {fuente: f.id}))
                    valor: Ajustes.fuente
                    onElegir: id => Ajustes.fuente = id
                }
            }

            Interruptor {
                width: parent.width
                titulo: "Desenfoque"
                detalle: "El fondo se ve borroso detrás de las islas de la barra"
                activo: Ajustes.desenfoque
                onCambiar: v => Ajustes.desenfoque = v
            }
            Interruptor {
                width: parent.width
                titulo: "Bordes"
                detalle: "Línea alrededor de las islas de la barra, los paneles y el dock"
                activo: Ajustes.bordes
                onCambiar: v => Ajustes.bordes = v
            }
            Interruptor {
                width: parent.width
                titulo: "Animaciones"
                detalle: "Paneles, islas y botones se mueven con suavidad"
                activo: Ajustes.animaciones
                onCambiar: v => Ajustes.animaciones = v
            }
            // Cómo se abren los paneles de las islas (paneles/Panel.qml)
            Column {
                width: parent.width
                visible: Ajustes.animaciones
                spacing: 0
                Item { width: 1; height: 8 }
                Texto {
                    leftPadding: 12
                    bottomPadding: 6
                    text: "Cómo se abren los paneles"
                    font.pixelSize: 13
                }
                Opciones {
                    width: parent.width
                    opciones: [
                        {id: "isla", icono: "󰹑", texto: "La isla se convierte"},
                        {id: "gota", icono: "󰖌", texto: "Gotean de su isla"},
                        {id: "persiana", icono: "󰁅", texto: "Aparecen sueltos"}
                    ]
                    valor: Ajustes.panelesGota ? "gota" : Ajustes.panelesDesdeIsla ? "isla" : "persiana"
                    onElegir: id => {
                        Ajustes.panelesGota = id === "gota";
                        Ajustes.panelesDesdeIsla = id === "isla";
                    }
                }
                Texto {
                    width: parent.width
                    leftPadding: 12
                    rightPadding: 12
                    topPadding: 4
                    bottomPadding: 6
                    text: Ajustes.panelesGota
                        ? "Como los avisos: bajo la isla nace una gota que se suelta y se ensancha hasta ser el panel; al cerrarlo, la isla se la traga"
                        : Ajustes.panelesDesdeIsla
                        ? "La isla se ensancha y el panel baja pegado a ella, con sus iconos arriba para cambiar de página; al cerrarlo, vuelve a ser isla"
                        : "El panel aparece suelto bajo su isla, creciendo desde el icono que pulsas"
                    font.pixelSize: 11
                    font.bold: false
                    color: Tema.gris
                    wrapMode: Text.Wrap
                }
            }

            // Luz nocturna (comun/LuzNocturna.qml, con wlsunset)
            Item {
                width: parent.width
                height: 40
                Texto {
                    id: etiquetaLuz
                    anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    width: 200
                    text: "Luz nocturna"
                    font.pixelSize: 13
                }
                Opciones {
                    anchors {
                        left: etiquetaLuz.right; leftMargin: 8
                        right: parent.right; rightMargin: 12
                        verticalCenter: parent.verticalCenter
                    }
                    opciones: [
                        {id: "apagada", icono: "󰖨", texto: "Apagada"},
                        {id: "auto", icono: "󰖚", texto: "Al anochecer"},
                        {id: "siempre", icono: "󰖔", texto: "Siempre"}
                    ]
                    valor: Ajustes.luzNocturna
                    onElegir: id => Ajustes.luzNocturna = id
                }
            }
            // Calidez: de 5500 K (poco) a 2500 K (muy anaranjada)
            Regulador {
                visible: Ajustes.luzNocturna !== "apagada"
                titulo: "Calidez"
                valor: (5500 - Ajustes.calidez) / 3000
                mostrado: Ajustes.calidez + " K"
                onMovido: nuevo => Ajustes.calidez = 5500 - Math.round(nuevo * 30) * 100
            }
            Texto {
                visible: !LuzNocturna.instalada && Ajustes.luzNocturna !== "apagada"
                width: parent.width
                leftPadding: 12
                text: "Falta wlsunset: instálalo con «sudo dnf install wlsunset»"
                font.pixelSize: 11
                font.bold: false
                color: Tema.amarillo
            }

            Item { width: 1; height: 6 }
            Opciones {
                width: parent.width
                opciones: [{id: "restablecer", icono: "󰑓", texto: "Restablecer el aspecto"}]
                onElegir: Ajustes.restablecerAspecto()
            }
        }

        // ---------------------------------------------------- Escritorio
        PestanaEscritorio {
            visible: panel.pestana === "escritorio"
            width: parent.width
        }

        // ----------------------------------------------------- Pantallas
        PestanaPantallas {
            visible: panel.pestana === "pantallas"
            activa: panel.abierto && visible
            width: parent.width
        }

        // -------------------------------------------------------- Sonido
        PestanaSonido {
            visible: panel.pestana === "sonido"
            activa: panel.abierto && visible
            width: parent.width
        }

        // --------------------------------------------------------- Ratón
        PestanaRaton {
            visible: panel.pestana === "raton"
            activa: panel.abierto && visible
            width: parent.width
        }

        // ------------------------------------------------------- Teclado
        PestanaTeclado {
            visible: panel.pestana === "teclado"
            activa: panel.abierto && visible
            width: parent.width
        }

        // ---------------------------------------------- Apps predeterminadas
        PestanaApps {
            visible: panel.pestana === "apps"
            activa: panel.abierto && visible
            width: parent.width
        }

        // -------------------------------------------------------- Atajos
        PestanaAtajos {
            visible: panel.pestana === "atajos"
            activa: panel.abierto && visible
            width: parent.width
        }

        // ------------------------------------------------ Notificaciones
        PestanaNotificaciones {
            visible: panel.pestana === "notificaciones"
            width: parent.width
        }

        // ------------------------------------------------------- Energía
        PestanaEnergia {
            visible: panel.pestana === "energia"
            width: parent.width
        }

        // -------------------------------------------------- Fecha y hora
        PestanaFecha {
            visible: panel.pestana === "fecha"
            activa: panel.abierto && visible
            width: parent.width
        }

        // ------------------------------------------------------ Acerca de
        PestanaAcerca {
            visible: panel.pestana === "acerca"
            activa: panel.abierto && visible
            width: parent.width
        }
    }
}
