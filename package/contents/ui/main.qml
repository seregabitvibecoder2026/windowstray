import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.windowstray.private as WT

PlasmoidItem {
    id: root

    readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
    readonly property int count: trayModel.count

    // Rotation that makes "^" point away from the panel.
    readonly property real baseRotation: {
        switch (Plasmoid.location) {
        case PlasmaCore.Types.TopEdge: return 180;
        case PlasmaCore.Types.LeftEdge: return 90;
        case PlasmaCore.Types.RightEdge: return -90;
        default: return 0;
        }
    }

    preferredRepresentation: compactRepresentation

    toolTipMainText: i18n("Show hidden icons")
    toolTipSubText: count > 0 ? i18np("%1 icon", "%1 icons", count) : i18n("No icons")

    Plasmoid.icon: "arrow-up"
    Plasmoid.status: PlasmaCore.Types.ActiveStatus

    WT.TrayModel {
        id: trayModel
    }

    function collapse() {
        if (Plasmoid.configuration.closeOnActivate) {
            root.expanded = false;
        }
    }

    // ------------------------------------------------------------------ panel
    compactRepresentation: MouseArea {
        id: compact

        // Windows-sized button: narrow along the panel, full panel thickness across it.
        readonly property int buttonLength: Math.round(Kirigami.Units.gridUnit * 1.2)
                                           + (countLabel.visible ? countLabel.implicitWidth + Kirigami.Units.smallSpacing : 0)

        Layout.minimumWidth: root.vertical ? 0 : buttonLength
        Layout.preferredWidth: root.vertical ? -1 : buttonLength
        Layout.maximumWidth: root.vertical ? Infinity : buttonLength
        Layout.minimumHeight: root.vertical ? buttonLength : 0
        Layout.preferredHeight: root.vertical ? buttonLength : -1
        Layout.maximumHeight: root.vertical ? buttonLength : Infinity

        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        property bool wasExpanded: false
        onPressed: wasExpanded = root.expanded
        onClicked: root.expanded = !wasExpanded

        Rectangle {
            anchors.centerIn: parent
            width: root.vertical ? parent.width - Kirigami.Units.smallSpacing : parent.width
            height: root.vertical ? parent.height : parent.height - Kirigami.Units.smallSpacing
            radius: Kirigami.Units.cornerRadius
            color: compact.pressed || root.expanded ? Qt.alpha(Kirigami.Theme.textColor, 0.12)
                 : compact.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.07)
                 : "transparent"
            Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
        }

        Row {
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing

            Chevron {
                id: chevron
                width: Math.round(Kirigami.Units.gridUnit * 0.55)
                height: width
                anchors.verticalCenter: parent.verticalCenter
                opacity: compact.containsMouse || root.expanded ? 1 : 0.85
                rotation: root.baseRotation + (root.expanded ? 180 : 0)
                Behavior on rotation {
                    RotationAnimation {
                        duration: Kirigami.Units.longDuration
                        easing.type: Easing.OutCubic
                        direction: RotationAnimation.Shortest
                    }
                }
            }

            PlasmaComponents.Label {
                id: countLabel
                visible: Plasmoid.configuration.showCount && root.count > 0 && !root.vertical
                text: root.count
                anchors.verticalCenter: parent.verticalCenter
                font: Kirigami.Theme.smallFont
                opacity: 0.8
            }
        }
    }

    // ------------------------------------------------------------------ popup
    fullRepresentation: Item {
        id: full

        readonly property int iconSize: Plasmoid.configuration.iconSize
        readonly property int cell: iconSize + Kirigami.Units.largeSpacing * 2
        readonly property int cols: Math.max(1, Math.min(Plasmoid.configuration.columns, root.count))
        readonly property int rows: Math.max(1, Math.ceil(root.count / cols))

        readonly property int gridWidth: cols * cell
        readonly property int gridHeight: rows * cell

        Layout.minimumWidth: root.count > 0 ? gridWidth : Kirigami.Units.gridUnit * 10
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.minimumHeight: root.count > 0 ? gridHeight : Kirigami.Units.gridUnit * 5
        Layout.preferredHeight: Layout.minimumHeight
        Layout.maximumHeight: Layout.minimumHeight

        GridView {
            id: grid
            anchors.centerIn: parent
            width: full.gridWidth
            height: full.gridHeight
            cellWidth: full.cell
            cellHeight: full.cell
            interactive: false
            focus: true
            keyNavigationEnabled: true
            keyNavigationWraps: true
            currentIndex: -1
            model: trayModel

            delegate: TrayTile {
                width: full.cell
                height: full.cell
                iconSize: full.iconSize
                highlighted: GridView.isCurrentItem && grid.activeFocus

                onActivateRequested: anchor => {
                    trayModel.activate(index, anchor);
                    root.collapse();
                }
                onSecondaryActivateRequested: anchor => trayModel.secondaryActivate(index, anchor)
                onContextMenuRequested: anchor => trayModel.showContextMenu(index, anchor)
                onScrollRequested: (delta, horizontal) => trayModel.scroll(index, delta, horizontal)
            }

            Keys.onReturnPressed: if (currentItem) currentItem.activateRequested(currentItem)
            Keys.onEnterPressed: if (currentItem) currentItem.activateRequested(currentItem)
            Keys.onSpacePressed: if (currentItem) currentItem.activateRequested(currentItem)
            Keys.onMenuPressed: if (currentItem) currentItem.contextMenuRequested(currentItem)

            add: Transition {
                NumberAnimation { properties: "opacity,scale"; from: 0; to: 1; duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
            }
            remove: Transition {
                NumberAnimation { properties: "opacity,scale"; to: 0; duration: Kirigami.Units.shortDuration }
            }
            displaced: Transition {
                NumberAnimation { properties: "x,y"; duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
            }
        }

        PlasmaExtras.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.largeSpacing * 2
            visible: root.count === 0
            iconName: "edit-none"
            text: i18n("Nothing here yet")
        }
    }
}
