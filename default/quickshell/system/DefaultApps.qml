import QtQuick
import Quickshell
import Quickshell.Io

// The apps that open links, folders, terminals, images and PDFs, and the ones
// installed that could. hyprsimple-default-apps.sh reads and writes both, so a
// choice made here is the same one xdg-open and the bar's keys use.
Item {
    id: root

    readonly property string script: Quickshell.env("HOME") + "/.local/bin/hyprsimple-default-apps.sh"
    readonly property var kinds: [
        { kind: "browser", label: "Browser" },
        { kind: "files", label: "File manager" },
        { kind: "terminal", label: "Terminal" },
        { kind: "images", label: "Image viewer" },
        { kind: "pdf", label: "PDF viewer" }
    ]
    // kind: { current, options: [{ value, label }] }, filled by refresh().
    property var apps: ({})
    // The last choice that could not be set, shown until the next one.
    property string error: ""

    function refresh() {
        list.running = true
    }

    function choose(kind, app) {
        error = ""
        set.command = [script, "--set", kind, app]
        set.running = true
    }

    Process {
        id: list
        command: [root.script, "--list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const next = {}
                for (const line of text.split("\n")) {
                    const [kind, id, name, current] = line.split("\t")
                    if (!kind || !id) continue
                    if (!next[kind]) next[kind] = { current: "", options: [] }
                    next[kind].options.push({ value: id, label: name })
                    if (current === "1") next[kind].current = id
                }
                for (const kind in next) next[kind].options.sort((a, b) => a.label.localeCompare(b.label))
                root.apps = next
            }
        }
    }

    Process {
        id: set
        stderr: StdioCollector { id: setErr }
        onExited: exitCode => {
            if (exitCode !== 0) root.error = setErr.text.trim() || "That app could not be set."
            root.refresh()
        }
    }
}
