import QtQuick
import qs.theme
import qs.components

// A group of bar items, sitting straight on the bar with no background.
Item {
    default property alias items: row.data

    implicitWidth: row.width + 2 * Theme.xs
    implicitHeight: Theme.capsule

    Row {
        id: row
        anchors.centerIn: parent
    }
}
