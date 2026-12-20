import QtQuick
import Quickshell.Io
import qs.theme

// Whether a screen recording is running.
//
// screen-record.sh says so over ipc when one starts and after it has stopped.
// A bar that starts during a recording was never told, so it looks once itself.
// What it was told can also be wrong or never taken back, so while it is lit it
// keeps looking for a recorder and clears itself when there is none.
Item {
    id: root

    property bool active: false

    Timer {
        interval: Theme.recordingPollMs
        running: root.active
        repeat: true
        onTriggered: check.running = true
    }

    Process {
        id: check
        // Only the first look may light it. A later one can still see a recorder
        // that was stopped while the look was under way.
        property bool first: true
        command: ["sh", "-c", "pgrep -x wf-recorder >/dev/null || pgrep -x wl-screenrec >/dev/null"]
        running: true
        onExited: exitCode => {
            if (exitCode !== 0) root.active = false
            else if (first) root.active = true
            first = false
        }
    }
}
