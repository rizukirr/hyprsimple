import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.lock

// The lock screen. hyprsimple-lock.sh runs it on its own, apart from the bar, so
// a bar restart or crash cannot end it. With HYPRSIMPLE_LOCK_PREVIEW=1 it shows
// the same screen in a window and locks nothing.
ShellRoot {
    id: root

    readonly property bool preview: Quickshell.env("HYPRSIMPLE_LOCK_PREVIEW") === "1"
    // hyprsimple-lock.sh waits for this file to know the session is locked.
    readonly property string marker: Quickshell.env("XDG_RUNTIME_DIR") + "/hyprsimple-lock.locked"

    LockState {
        id: pam
        onUnlocked: {
            if (root.preview) {
                Qt.quit()
                return
            }
            lock.locked = false
            Quickshell.execDetached(["rm", "-f", root.marker])
            quitTimer.start()
        }
    }

    // Lets the compositor see the unlock before the process goes away.
    Timer {
        id: quitTimer
        interval: 200
        onTriggered: Qt.quit()
    }

    WlSessionLock {
        id: lock
        locked: !root.preview
        onSecureChanged: if (secure) Quickshell.execDetached(["touch", root.marker])

        WlSessionLockSurface {
            color: "black"

            LockScreen {
                anchors.fill: parent
                lockState: pam
            }
        }
    }

    LazyLoader {
        active: root.preview

        FloatingWindow {
            implicitWidth: 1280
            implicitHeight: 720
            color: "black"

            LockScreen {
                anchors.fill: parent
                lockState: pam
            }
        }
    }

    Component.onCompleted: console.log("hyprsimple lock screen loaded")
}
