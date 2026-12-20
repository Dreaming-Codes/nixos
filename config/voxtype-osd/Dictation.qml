import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io

Item {
    id: root

    // Supplied by Voxtype's Quickshell style loader.
    property string daemonState: "idle"
    property var audio: null
    readonly property bool recording: daemonState === "recording" || daemonState === "streaming"
    visible: recording || daemonState === "transcribing"

    property var colors: ({})
    readonly property color surface: colors.surface_container || "#1e1f25"
    readonly property color ink: colors.on_surface || "#e2e2e9"
    readonly property color accent: colors.primary || "#adc6ff"
    readonly property color live: colors.error || "#ffb4ab"

    FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache")
            + "/DankMaterialShell/dms-colors.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const theme = JSON.parse(text())
                root.colors = theme.colors[theme.mode] || {}
            } catch (error) {
                // Keep the last good palette while DMS rewrites the file.
            }
        }
    }

    property double startedAt: 0
    property int seconds: 0
    property real peak: 0
    property var levels: []
    onRecordingChanged: {
        if (recording) {
            startedAt = Date.now()
            seconds = 0
            peak = 0
            levels = []
        }
    }

    Connections {
        target: root.audio
        enabled: root.recording
        function onFrameReceived(peak, rms, vad, tsMs) {
            root.peak = Math.max(root.peak, peak)
        }
    }

    // Collect short peaks so soft syllables don't vanish between updates.
    Timer {
        running: root.recording
        interval: 50
        repeat: true
        onTriggered: {
            const level = Math.min(1, Math.sqrt(Math.max(0, root.peak - 0.005) * 3))
            root.levels = [level].concat(root.levels.slice(0, bars.count - 1))
            root.peak = 0
            root.seconds = Math.floor((Date.now() - root.startedAt) / 1000)
        }
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 56
        width: content.width + 36
        height: 46
        radius: height / 2
        color: root.surface
        border.color: Qt.alpha(root.ink, 0.14)

        RectangularShadow {
            visible: GraphicsInfo.api !== GraphicsInfo.Software
            anchors.fill: parent
            z: -1
            radius: parent.radius
            offset: Qt.vector2d(0, 3)
            blur: 14
            color: "#50000000"
        }

        Row {
            id: content
            anchors.centerIn: parent
            spacing: 14

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                radius: 9
                color: Qt.alpha(root.recording ? root.live : root.accent, 0.16)

                Rectangle {
                    visible: root.recording
                    anchors.centerIn: parent
                    width: 10
                    height: 10
                    radius: 5
                    color: root.live
                }

                Shape {
                    visible: !root.recording
                    anchors.fill: parent
                    ShapePath {
                        strokeColor: root.accent
                        strokeWidth: 2
                        capStyle: ShapePath.RoundCap
                        fillColor: "transparent"
                        PathAngleArc { centerX: 9; centerY: 9; radiusX: 7; radiusY: 7; sweepAngle: 240 }
                    }
                    RotationAnimator on rotation {
                        running: root.daemonState === "transcribing"
                        from: 0
                        to: 360
                        duration: 900
                        loops: Animation.Infinite
                    }
                }
            }

            Item {
                width: bars.count * 5 - 2
                height: 26
                Repeater {
                    id: bars
                    model: 25
                    Rectangle {
                        required property int index
                        visible: root.recording
                        anchors.verticalCenter: parent.verticalCenter
                        x: (bars.count - 1 - index) * 5
                        width: 3
                        height: 3 + 23 * (root.levels[index] || 0)
                        radius: 1.5
                        color: root.accent
                        opacity: 1 - 0.65 * index / bars.count
                        Behavior on height { NumberAnimation { duration: 50 } }
                    }
                }
                Text {
                    visible: !root.recording
                    anchors.centerIn: parent
                    text: "Transcribing…"
                    font.family: "Inter Variable"
                    font.pixelSize: 14
                    font.weight: Font.Medium
                    color: root.accent
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Math.floor(root.seconds / 60) + ":" + String(root.seconds % 60).padStart(2, "0")
                font.family: "Inter Variable"
                font.features: ({ "tnum": 1 })
                font.pixelSize: 14
                font.weight: Font.DemiBold
                color: root.ink
            }
        }
    }
}
