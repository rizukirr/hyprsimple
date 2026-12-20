import QtQuick
import qs.theme
import qs.components

// Hyprsimple logo button at the left edge of the bar. Clicking toggles the app launcher.
Rectangle {
    id: root

    // The launcher panel is open.
    property bool active: false
    signal clicked()

    implicitWidth: Theme.capsule
    implicitHeight: Theme.capsule
    radius: Theme.capsuleRadius
    color: root.active ? Theme.surface : Qt.alpha(Theme.surface, 0)
    Behavior on color { CAnim {} }

    // 16x16 tiled H mark: left master pane, center bridge, top-right active pane,
    // bottom-right stack pane. Follows the active theme's fg, accent, and secondary.
    Item {
        id: mark
        anchors.centerIn: parent
        width: Theme.iconSize
        height: Theme.iconSize

        Rectangle {
            x: 0; y: 0; width: 4; height: 16; radius: 1.5
            color: Theme.fg
            Behavior on color { CAnim {} }
        }

        Rectangle {
            x: 6; y: 6; width: 4; height: 4; radius: 1
            color: Theme.accent
            Behavior on color { CAnim {} }
        }

        Rectangle {
            x: 12; y: 0; width: 4; height: 7; radius: 1.5
            color: Theme.accent
            Behavior on color { CAnim {} }
        }

        Rectangle {
            x: 12; y: 9; width: 4; height: 7; radius: 1.5
            color: Theme.secondary
            Behavior on color { CAnim {} }
        }
    }

    StateLayer {
        id: layer
        onClicked: root.clicked()
    }

    Tooltip {
        target: root
        text: "App launcher"
        hovered: layer.containsMouse && !root.active
    }
}
