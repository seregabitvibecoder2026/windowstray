import QtQuick
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami

// One icon in the overflow grid, styled like a Breeze/Win11 hover tile.
PlasmaCore.ToolTipArea {
    id: tile

    required property int index
    required property var model
    property int iconSize: Kirigami.Units.iconSizes.smallMedium
    property bool highlighted: false

    signal activateRequested(Item anchor)
    signal secondaryActivateRequested(Item anchor)
    signal contextMenuRequested(Item anchor)
    signal scrollRequested(int delta, bool horizontal)

    readonly property bool needsAttention: model.status === "NeedsAttention"

    mainText: model.toolTipTitle || model.title || ""
    subText: model.toolTipText || ""
    textFormat: Text.RichText
    location: PlasmaCore.Types.Floating

    Rectangle {
        id: bg
        anchors.fill: parent
        anchors.margins: 1
        radius: Kirigami.Units.cornerRadius
        color: mouse.pressed ? Qt.alpha(Kirigami.Theme.textColor, 0.16)
             : (mouse.containsMouse || tile.highlighted) ? Qt.alpha(Kirigami.Theme.textColor, 0.09)
             : "transparent"
        border.width: tile.highlighted && tile.activeFocus ? 1 : 0
        border.color: Kirigami.Theme.highlightColor

        Behavior on color {
            ColorAnimation { duration: Kirigami.Units.shortDuration }
        }
    }

    Kirigami.Icon {
        id: icon
        anchors.centerIn: parent
        width: tile.iconSize
        height: tile.iconSize
        source: tile.model.icon
        active: mouse.containsMouse
        scale: mouse.pressed ? 0.88 : 1.0

        Behavior on scale {
            NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
        }
    }

    // small dot under items that want attention
    Rectangle {
        visible: tile.needsAttention
        width: Math.round(Kirigami.Units.smallSpacing * 1.5)
        height: width
        radius: width / 2
        color: Kirigami.Theme.negativeTextColor
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Kirigami.Units.smallSpacing / 2
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton

        onClicked: mouseEvent => {
            if (mouseEvent.button === Qt.LeftButton) {
                if (tile.model.itemIsMenu && tile.model.hasMenu) {
                    tile.contextMenuRequested(tile);
                } else {
                    tile.activateRequested(tile);
                }
            } else if (mouseEvent.button === Qt.MiddleButton) {
                tile.secondaryActivateRequested(tile);
            } else {
                tile.contextMenuRequested(tile);
            }
        }

        property int wheelDelta: 0
        onWheel: wheel => {
            const horizontal = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y);
            const d = horizontal ? wheel.angleDelta.x : wheel.angleDelta.y;
            wheelDelta += d;
            while (Math.abs(wheelDelta) >= 120) {
                const step = wheelDelta > 0 ? 120 : -120;
                tile.scrollRequested(step, horizontal);
                wheelDelta -= step;
            }
        }
    }
}
