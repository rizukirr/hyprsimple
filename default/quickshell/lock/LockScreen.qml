import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.theme
import qs.components

// One screen of the lock screen: the theme's lock wallpaper blurred, the clock,
// the date and the password field as one centred column, and the hyprsimple
// logo near the bottom. Every colour comes from the theme.
Item {
    id: root

    // The LockState that checks the password, shared by every screen.
    required property var lockState
    property bool capsLock: false

    Rectangle {
        anchors.fill: parent
        color: Theme.bg
    }

    Image {
        id: wallpaper
        anchors.fill: parent
        source: "file://" + Quickshell.env("HOME") + "/.cache/current_lockscreen.png"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        visible: false
    }

    MultiEffect {
        anchors.fill: parent
        source: wallpaper
        visible: wallpaper.status === Image.Ready
        blurEnabled: true
        blur: 1.0
        blurMax: 48
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // Caps Lock is read from Hyprland, which knows every keyboard's state.
    Process {
        id: capsCheck
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: root.capsLock = /"capsLock":\s*true/.test(text)
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: Theme.md

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(clock.date, "HH:mm")
            font.pixelSize: 128
            font.bold: true
        }

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(clock.date, "dddd, d MMMM")
            color: Theme.secondary
            font.pixelSize: Theme.fontSizeLarge
        }

        Item {
            width: 1
            height: Theme.xl
        }

        Rectangle {
            id: field
            anchors.horizontalCenter: parent.horizontalCenter
            width: 360
            height: 48
            radius: 0
            color: Qt.alpha(Theme.surface, 0.8)
            border.width: 2
            border.color: root.lockState.failures > 0 && input.text === "" ? Theme.danger
                : root.capsLock ? Theme.warning
                : Theme.accent

            TextInput {
                id: input
                anchors.fill: parent
                anchors.margins: Theme.md
                verticalAlignment: TextInput.AlignVCenter
                horizontalAlignment: TextInput.AlignHCenter
                echoMode: TextInput.Password
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: 15
                focus: true
                enabled: !root.lockState.checking
                Keys.onPressed: capsCheck.running = true
                onAccepted: root.lockState.submit(text)
                Component.onCompleted: forceActiveFocus()
            }

            StyledText {
                anchors.centerIn: parent
                visible: input.text === ""
                text: root.lockState.checking ? "Checking" : "Enter password"
                color: Theme.muted
                font.pixelSize: 15
            }
        }

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.capsLock ? "Caps Lock is on"
                : root.lockState.failures > 0 ? `Wrong password (${root.lockState.failures})`
                : ""
            color: root.capsLock ? Theme.warning : Theme.danger
            font.pixelSize: Theme.fontSize
        }
    }

    // The hyprsimple logo: the mark from four blocks in the theme's text, accent
    // and secondary colours, then the word in the text colour.
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 56
        spacing: Theme.md

        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 26

            Rectangle { x: 0; y: 0; width: 8; height: 26; radius: 2; color: Theme.fg }
            Rectangle { x: 10; y: 10; width: 6; height: 6; radius: 2; color: Theme.accent }
            Rectangle { x: 18; y: 0; width: 8; height: 12; radius: 2; color: Theme.accent }
            Rectangle { x: 18; y: 14; width: 8; height: 12; radius: 2; color: Theme.secondary }
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: "hyprsimple"
            font.pixelSize: 28
            font.weight: Font.DemiBold
        }
    }

    Connections {
        target: root.lockState
        function onFailed() {
            input.text = ""
            input.forceActiveFocus()
        }
    }

    Component.onCompleted: capsCheck.running = true
}
