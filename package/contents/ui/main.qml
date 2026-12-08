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

    // Which way "away from the panel" points, in degrees for an up-arrow.
    readonly property real baseRotation: {
        switch (Plasmoid.location) {
        case PlasmaCore.Types.TopEdge: return 180;
        case PlasmaCore.Types.LeftEdge: return 90;
        case PlasmaCore.Types.RightEdge: return -90;
        default: return 0;
        }
    }

    preferredRepresentation: compactRepresentation
    switchWidth: Kirigami.Units.gridUnit * 6
    switchHeight: Kirigami.Units.gridUnit * 4

    toolTipMainText: i18n("Показать скрытые значки")
    toolTipSubText: count > 0 ? i18np("%1 значок", "%1 значков", count) : i18n("Значков нет")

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

        readonly property real thickness: root.vertical ? width : height

        Layout.minimumWidth: root.vertical ? 0 : row.implicitWidth
        Layout.preferredWidth: root.vertical ? -1 : row.implicitWidth
        Layout.maximumWidth: root.vertical ? Infinity : row.implicitWidth
        Layout.minimumHeight: root.vertical ? row.implicitHeight : 0
        Layout.preferredHeight: root.vertical ? row.implicitHeight : -1
        Layout.maximumHeight: root.vertical ? row.implicitHeight : Infinity

        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        property bool wasExpanded: false
        onPressed: wasExpanded = root.expanded
        onClicked: root.expanded = !wasExpanded

        Rectangle {
            anchors.fill: parent
            anchors.margins: Math.round(Kirigami.Units.smallSpacing / 2)
            radius: Kirigami.Units.cornerRadius
            color: compact.pressed || root.expanded ? Qt.alpha(Kirigami.Theme.textColor, 0.14)
                 : compact.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.08)
                 : "transparent"
            Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
        }

        Grid {
            id: row
            anchors.centerIn: parent
            columns: root.vertical ? 1 : 2
            spacing: Kirigami.Units.smallSpacing / 2
            padding: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                id: arrow
                width: Kirigami.Units.iconSizes.small
                height: width
                source: "arrow-up"
                active: compact.containsMouse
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
                visible: Plasmoid.configuration.showCount && root.count > 0
                text: root.count
                height: arrow.height
                verticalAlignment: Text.AlignVCenter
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

        Layout.minimumWidth: root.count > 0 ? gridWidth : Kirigami.Units.gridUnit * 12
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.minimumHeight: root.count > 0 ? gridHeight : Kirigami.Units.gridUnit * 6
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
            text: i18n("Пока пусто")
        }
    }
}
