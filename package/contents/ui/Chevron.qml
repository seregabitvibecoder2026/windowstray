import QtQuick
import QtQuick.Shapes
import org.kde.kirigami as Kirigami

// Thin Windows 11 style "^" chevron, drawn as a stroke so it stays crisp at any scale.
Item {
    id: chevron

    property color color: Kirigami.Theme.textColor
    property real strokeWidth: Math.max(1, Math.round(Screen.devicePixelRatio * 1.25) / Screen.devicePixelRatio)

    implicitWidth: 10
    implicitHeight: 10

    Shape {
        anchors.centerIn: parent
        width: chevron.width
        height: chevron.width / 2
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: chevron.color
            strokeWidth: chevron.strokeWidth
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            startX: chevron.strokeWidth
            startY: chevron.width / 2 - chevron.strokeWidth
            PathLine { x: chevron.width / 2; y: chevron.strokeWidth }
            PathLine { x: chevron.width - chevron.strokeWidth; y: chevron.width / 2 - chevron.strokeWidth }
        }
    }
}
