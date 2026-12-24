import QtQuick
import qs.theme
import qs.components
import qs.system

// The apps that open links, folders, terminals, images and PDFs. A kind with no
// installed app to choose from is left out.
PopupPanel {
    id: root

    panelWidth: Theme.panelWidth
    onOpenChanged: if (open) defaults.refresh()

    DefaultApps { id: defaults }

    StyledText {
        leftPadding: Theme.sm
        text: "Default apps"
        font.bold: true
    }

    Repeater {
        model: defaults.kinds.filter(k => (defaults.apps[k.kind]?.options.length ?? 0) > 0)

        Dropdown {
            id: choice

            required property var modelData
            readonly property var entry: defaults.apps[modelData.kind]

            width: parent.width
            label: modelData.label
            options: entry.options
            value: entry.current
            searchable: options.length > 6
            onChanged: app => defaults.choose(modelData.kind, app)
            // One open at a time, so the panel does not grow past the screen.
            onExpandedChanged: if (expanded) root.collapseOthers(choice)
        }
    }

    StyledText {
        visible: defaults.error !== ""
        width: parent.width
        leftPadding: Theme.sm
        text: defaults.error
        color: Theme.danger
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }

    function collapseOthers(keep) {
        for (const child of keep.parent.children)
            if (child !== keep && child.expanded !== undefined) child.expanded = false
    }
}
