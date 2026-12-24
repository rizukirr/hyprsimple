import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.plugins
import qs.theme
import qs.components
import qs.panels
import qs.system
import qs.notifications
import "updateSchedule.js" as UpdateSchedule

// Bar flush to the top edge, a plain rectangle with groups of items on it.
PanelWindow {
    id: bar

    required property var pluginRegistry
    required property var modelData
    // Open panel: "", "notifications", "launcher", "clipboard", "themes", "wallpapers", "record", "keybinds", "calendar", "system", "mic", "volume", "network", "bluetooth" or "power".
    property string openPanel: ""
    // The bar with a panel open, on any monitor, or null. Opening one here closes it there.
    required property var panelOwner
    signal opened(var opener)
    onOpenPanelChanged: if (openPanel !== "") opened(bar)

    // A screen recording is running. See Recorder.qml.
    required property bool recording

    function toggle(name) {
        openPanel = openPanel === name ? "" : name
    }

    screen: modelData
    anchors { top: true; left: true; right: true }
    exclusionMode: ExclusionMode.Auto
    implicitHeight: Theme.barHeight
    color: Theme.bg
    Behavior on color { CAnim {} }

    // One of each for every bar, made in shell.qml.
    required property Stats stats
    required property Idle idle

    // What hyprsimple-update --check last found newer, or "" when it found
    // nothing. Left as it was when origin could not be asked.
    property string updateAvailable: ""

    // Checks in a row that got no answer from origin, which sets how soon the
    // next one runs. See updateSchedule.js.
    property int updateCheckFailures: 0

    Process {
        id: updateCheck
        command: [Quickshell.env("HOME") + "/.local/bin/hyprsimple-update.sh", "--check"]
        stdout: StdioCollector { id: updateCheckOut }
        onExited: exitCode => {
            if (exitCode === 0) bar.updateAvailable = updateCheckOut.text.trim()
            else if (exitCode === 1) bar.updateAvailable = ""
            bar.updateCheckFailures = (exitCode === 0 || exitCode === 1) ? 0 : bar.updateCheckFailures + 1
            updateTimer.interval = UpdateSchedule.nextCheckMs(bar.updateCheckFailures)
            updateTimer.restart()
        }
    }

    // Asks again now. hyprsimple-update calls it through shell.qml once it has
    // run, so the icon does not outlive the update it offered.
    function checkUpdate() {
        updateCheck.running = true
    }

    // A minute after the bar starts. Each check then sets when the next one runs:
    // six hours after an answer, sooner after a check that got none.
    Timer {
        id: updateTimer
        interval: 60 * 1000
        running: true
        onTriggered: updateCheck.running = true
    }

    Row {
        id: leftGroup
        anchors { left: parent.left; leftMargin: Theme.barInset; verticalCenter: parent.verticalCenter }
        spacing: Theme.sm

        LauncherButton {
            active: bar.openPanel === "launcher"
            onClicked: bar.toggle("launcher")
        }

        Workspaces {
            monitor: Hyprland.monitorFor(bar.screen)
        }

        // Shown while recording. Clicking it stops the recording.
        Capsule {
            visible: bar.recording

            StatusButton {
                icon: Theme.icon.recording
                label: "REC"
                alert: true
                tooltip: "Recording. Click to stop"
                onClicked: Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/screen-record.sh", "stop"])
            }
        }


    }

    Clock {
        id: clock
        anchors.centerIn: parent
        active: bar.openPanel === "calendar"
        onClicked: bar.toggle("calendar")
    }

    // Slots sit beside the built-in groups, keeping their anchors intact.
    PluginSlot {
        registry: bar.pluginRegistry
        bar: bar
        placement: "left"
        anchors { left: leftGroup.right; leftMargin: Theme.sm; verticalCenter: parent.verticalCenter }
    }
    PluginSlot {
        registry: bar.pluginRegistry
        bar: bar
        placement: "center"
        anchors { left: clock.right; leftMargin: Theme.sm; verticalCenter: parent.verticalCenter }
    }
    PluginSlot {
        registry: bar.pluginRegistry
        bar: bar
        placement: "right"
        anchors { right: rightGroup.left; rightMargin: Theme.sm; verticalCenter: parent.verticalCenter }
    }

    // Status items: awake, battery, system, mic, volume, network, power, notifications.
    Row {
        id: rightGroup
        anchors { right: parent.right; rightMargin: Theme.barInset; verticalCenter: parent.verticalCenter }
        spacing: 0

        // Shown once a check has found something newer on this channel.
        Capsule {
            visible: bar.updateAvailable !== ""

            StatusButton {
                icon: Theme.icon.update
                highlighted: true
                tooltip: `Update available: ${bar.updateAvailable}. Click to update`
                onClicked: Quickshell.execDetached(["xdg-terminal-exec", "bash", "-lc",
                    "~/.local/bin/hyprsimple-update.sh; echo; read -rp 'Press enter to close '"])
            }
        }

        Capsule {
            AwakeButton { idle: bar.idle }
        }

        Capsule {
            BatteryButton {}
        }

        Capsule {
            StatusButton {
                id: systemButton
                icon: Theme.icon.ram
                label: `${Math.round(stats.memory * 100)}%`
                tooltip: `CPU ${Math.round(stats.cpu * 100)}%, memory ${stats.memoryUsedGiB.toFixed(1)} of ${stats.memoryTotalGiB.toFixed(1)} GiB`
                active: bar.openPanel === "system"
                onClicked: bar.toggle("system")
            }
        }

        Capsule {
            AudioButton {
                id: micButton
                node: Pipewire.defaultAudioSource
                levels: Theme.icon.mic
                mutedIcon: Theme.icon.micMuted
                name: "Microphone"
                active: bar.openPanel === "mic"
                onClicked: bar.toggle("mic")
            }
        }

        Capsule {
            AudioButton {
                id: volumeButton
                node: Pipewire.defaultAudioSink
                levels: Theme.icon.volume
                mutedIcon: Theme.icon.volumeMuted
                name: "Volume"
                active: bar.openPanel === "volume"
                onClicked: bar.toggle("volume")
            }
        }

        Capsule {
            BluetoothButton {
                id: bluetoothButton
                active: bar.openPanel === "bluetooth"
                onClicked: bar.toggle("bluetooth")
            }

            NetworkButton {
                id: networkButton
                active: bar.openPanel === "network"
                onClicked: bar.toggle("network")
            }
        }

        Capsule {
            StatusButton {
                id: powerButton
                icon: Theme.icon.power
                tooltip: "Power menu"
                active: bar.openPanel === "power"
                onClicked: bar.toggle("power")
            }
        }

        Capsule {
            // Lit while there are notifications not yet looked at.
            StatusButton {
                icon: Notifications.silent ? Theme.icon.bellOff : Theme.icon.bell
                label: Notifications.unread > 0 ? String(Notifications.unread) : ""
                tooltip: Notifications.silent ? "Notifications, do not disturb is on" : "Notifications"
                active: bar.openPanel === "notifications"
                highlighted: Notifications.unread > 0
                dim: Notifications.silent
                onClicked: bar.toggle("notifications")
            }
        }
    }

    LauncherPanel {
        bar: bar
    }

    NotificationSidebar {
        bar: bar
    }

    // Anchored to the clock, which is what puts it at the top centre.
    ClipboardPanel {
        bar: bar
        name: "clipboard"
        anchorItem: clock
    }

    OtherScreenCatcher { bar: bar }

    // The theme and wallpaper pickers list their choices and apply the picked one
    // through hyprsimple's own scripts.
    ImagePickerPanel {
        bar: bar
        name: "themes"
        anchorItem: clock
        title: "Theme"
        listCommand: ["sh", "-c", '"$HOME/.local/bin/hyprsimple-theme-picker.sh" | "$HOME/.local/bin/hyprsimple-thumbnails.sh"']
        currentCommand: ["sh", "-c", 'basename "$(dirname "$(dirname "$(readlink "$HOME/.config/hypr/theme-active.lua")")")"']
        applyCommand: [Quickshell.env("HOME") + "/.local/bin/theme-switcher.sh"]
    }

    ImagePickerPanel {
        bar: bar
        name: "wallpapers"
        anchorItem: clock
        title: "Wallpaper"
        listCommand: ["sh", "-c", '"$HOME/.local/bin/hyprsimple-wallpaper-picker.sh" | "$HOME/.local/bin/hyprsimple-thumbnails.sh"']
        currentCommand: ["cat", Quickshell.env("HOME") + "/.cache/current_wallpaper_path"]
        applyCommand: [Quickshell.env("HOME") + "/.local/bin/wallpaper-switcher.sh", "apply"]
        // The last tile asks for image files and copies them into the theme.
        addCommand: [Quickshell.env("HOME") + "/.local/bin/wallpaper-switcher.sh", "add"]
        addLabel: "Add wallpapers"
        // Asked about first, in the panel, and never the theme's last one.
        deleteCommand: [Quickshell.env("HOME") + "/.local/bin/wallpaper-switcher.sh", "delete"]
        // Live wallpaper, which the flag file records.
        switchLabel: "Cycle through these every 30 seconds"
        switchStateCommand: ["test", "-f", Quickshell.env("HOME") + "/.cache/live_wallpaper_enabled"]
        switchCommand: [Quickshell.env("HOME") + "/.local/bin/toggle-live-wallpaper.sh"]
    }

    // Recordings are made by hyprsimple's own script. The panel only chooses what
    // to record. Screenshots have no panel: Print goes straight to picking an area.
    CapturePanel {
        bar: bar
        name: "record"
        anchorItem: clock
        title: bar.recording ? "Recording" : "Record"
        actionLabel: "Start recording"
        running: bar.recording
        stopLabel: "Stop recording"
        stopCommand: [Quickshell.env("HOME") + "/.local/bin/screen-record.sh", "stop"]
        groups: [
            { name: "Area", options: [{ value: "region", label: "Region" }, { value: "window", label: "Window" }, { value: "output", label: "Screen" }] },
            { name: "Audio", options: [{ value: "mic", label: "Microphone" }, { value: "internal", label: "System" }, { value: "none", label: "None" }] }
        ]
        windowValue: "window"
        // The window's place, when one was chosen, goes last. Without it the recorder asks on screen.
        commandFor: (values, geometry) => [Quickshell.env("HOME") + "/.local/bin/screen-record.sh", ...values, ...(geometry !== "" ? [geometry] : [])]
    }

    // The list comes from hyprsimple's own script, which reads it from Hyprland.
    KeybindsPanel {
        bar: bar
        name: "keybinds"
        anchorItem: clock
        listCommand: [Quickshell.env("HOME") + "/.local/bin/show-keybindings.sh", "--list"]
    }

    CalendarPanel {
        bar: bar
        name: "calendar"
        anchorItem: clock
    }

    SystemPanel {
        bar: bar
        name: "system"
        anchorItem: systemButton
        stats: bar.stats
    }

    // Under the clock, in the middle, like the other panels that are not about
    // one bar button.
    DefaultAppsPanel {
        bar: bar
        name: "defaults"
        anchorItem: clock
    }

    AudioPanel {
        bar: bar
        name: "mic"
        anchorItem: micButton
        output: false
        title: "Microphone"
        levels: Theme.icon.mic
        mutedIcon: Theme.icon.micMuted
    }

    AudioPanel {
        bar: bar
        name: "volume"
        anchorItem: volumeButton
        output: true
        title: "Volume"
        levels: Theme.icon.volume
        mutedIcon: Theme.icon.volumeMuted
    }

    NetworkPanel {
        bar: bar
        name: "network"
        anchorItem: networkButton
    }

    BluetoothPanel {
        bar: bar
        name: "bluetooth"
        anchorItem: bluetoothButton
    }

    PowerPanel {
        bar: bar
        name: "power"
        anchorItem: powerButton
    }
}
