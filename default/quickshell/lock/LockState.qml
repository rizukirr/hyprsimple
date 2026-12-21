import QtQuick
import Quickshell
import Quickshell.Services.Pam

// Checks a typed password with PAM, through the system's login rules, the same
// ones hyprlock uses. Shared by every screen of the lock screen.
Scope {
    id: root

    // Wrong passwords since the lock screen opened.
    property int failures: 0
    // A password is being checked, so another one is not taken yet.
    property bool checking: false
    property string pending
    signal unlocked()
    signal failed()

    function submit(password) {
        if (checking || password === "") return
        pending = password
        checking = true
        pam.start()
    }

    function reject() {
        checking = false
        pending = ""
        failures++
        failed()
    }

    PamContext {
        id: pam
        onResponseRequiredChanged: {
            if (!responseRequired) return
            respond(root.pending)
            root.pending = ""
        }
        onCompleted: result => {
            if (result === PamResult.Success) {
                root.checking = false
                root.unlocked()
            } else {
                root.reject()
            }
        }
        onError: root.reject()
    }
}
