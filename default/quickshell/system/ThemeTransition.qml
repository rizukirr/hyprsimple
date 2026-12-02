import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland

// The theme switch animation. theme-switcher.sh calls begin() before it
// changes anything, which freezes every screen as it is, and end() once the
// new theme is in place, which opens the new screen through a circle growing
// from the pointer. The overlay is loaded only while a switch runs, so it
// costs nothing the rest of the time.
Scope {
    id: root

    // idle, capturing, frozen or revealing.
    property string phase: "idle"
    // Where the circle grows from, in Hyprland's layout coordinates. Without
    // one it grows from the centre of each screen.
    property bool hasOrigin: false
    property real originX: 0
    property real originY: 0
    // 0 is all frozen, 1 is all new.
    property real reveal: 0
    property int captured: 0

    function begin(x, y, withOrigin) {
        if (phase !== "idle") return
        hasOrigin = withOrigin
        originX = x
        originY = y
        reveal = 0
        captured = 0
        phase = "capturing"
        captureTimeout.restart()
    }

    function end() {
        // Nothing was frozen in time, so there is nothing to reveal.
        if (phase === "capturing") {
            captureTimeout.stop()
            phase = "idle"
            return
        }
        if (phase !== "frozen") return
        switchTimeout.stop()
        settle.restart()
    }

    function frameCaptured() {
        captured += 1
        if (phase === "capturing" && captured >= Quickshell.screens.length) {
            captureTimeout.stop()
            phase = "frozen"
            switchTimeout.restart()
        }
    }

    // A screen that never hands over a frame leaves the switch unanimated
    // rather than half frozen.
    Timer {
        id: captureTimeout
        interval: 1000
        onTriggered: if (root.phase === "capturing") root.phase = "idle"
    }

    // A switcher that died between begin and end would leave the old theme
    // frozen on screen. After this long the new one is revealed regardless.
    Timer {
        id: switchTimeout
        interval: 5000
        onTriggered: root.end()
    }

    // The last files land a moment after the switcher returns: hyprpaper
    // decoding the wallpaper, terminals re-reading their colours.
    // vibekit: a fixed wait, ask hyprpaper and the bar for readiness if a slow machine shows the old wallpaper inside the circle
    Timer {
        id: settle
        interval: 250
        onTriggered: {
            root.phase = "revealing"
            revealAnimation.restart()
        }
    }

    NumberAnimation {
        id: revealAnimation
        target: root
        property: "reveal"
        from: 0
        to: 1
        duration: 840
        easing.type: Easing.OutCubic
        onFinished: root.phase = "idle"
    }

    LazyLoader {
        active: root.phase !== "idle"

        Scope {
            Variants {
                model: Quickshell.screens

                PanelWindow {
                    id: win
                    required property var modelData
                    screen: modelData

                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.namespace: "hyprsimple-theme-transition"
                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                    exclusionMode: ExclusionMode.Ignore
                    anchors {
                        top: true
                        bottom: true
                        left: true
                        right: true
                    }
                    color: "transparent"
                    // Every click goes through to the desktop underneath.
                    mask: Region {}

                    // The circle's centre and reach in this screen's own coordinates.
                    readonly property real cx: root.hasOrigin ? root.originX - modelData.x : width / 2
                    readonly property real cy: root.hasOrigin ? root.originY - modelData.y : height / 2
                    readonly property real reach: Math.max(
                        Math.hypot(cx, cy), Math.hypot(width - cx, cy),
                        Math.hypot(cx, height - cy), Math.hypot(width - cx, height - cy))

                    // The screen as it was. Outside the circle it hides the
                    // switch going on underneath, inside it the new theme shows.
                    Item {
                        anchors.fill: parent
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskInverted: true
                            maskSource: holeTexture
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 0.2
                        }

                        ScreencopyView {
                            anchors.fill: parent
                            captureSource: win.screen
                            live: false
                            onHasContentChanged: if (hasContent) root.frameCaptured()
                            Component.onCompleted: captureFrame()
                        }
                    }

                    // The circle as a texture for the mask. An item with
                    // visible: false and layer.enabled drew nothing into its
                    // layer here, so the mask was empty and the frozen frame
                    // stayed whole until it vanished. hideSource keeps the
                    // circle itself off screen while it is still drawn.
                    ShaderEffectSource {
                        id: holeTexture
                        anchors.fill: parent
                        sourceItem: hole
                        hideSource: true
                        visible: false
                    }

                    Item {
                        id: hole
                        anchors.fill: parent

                        Rectangle {
                            readonly property real r: win.reach * root.reveal
                            x: win.cx - r
                            y: win.cy - r
                            width: r * 2
                            height: r * 2
                            radius: r
                            color: "white"
                        }
                    }
                }
            }
        }
    }
}
