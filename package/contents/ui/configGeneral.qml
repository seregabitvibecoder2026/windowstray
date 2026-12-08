import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_columns: columns.value
    property alias cfg_iconSize: iconSize.value
    property alias cfg_closeOnActivate: closeOnActivate.checked
    property alias cfg_showCount: showCount.checked

    Kirigami.FormLayout {
        QQC2.SpinBox {
            id: columns
            Kirigami.FormData.label: i18n("Columns:")
            from: 1
            to: 12
        }
        QQC2.SpinBox {
            id: iconSize
            Kirigami.FormData.label: i18n("Icon size:")
            from: 16
            to: 48
            stepSize: 2
        }
        QQC2.CheckBox {
            id: closeOnActivate
            Kirigami.FormData.label: i18n("Behavior:")
            text: i18n("Close after clicking an icon")
        }
        QQC2.CheckBox {
            id: showCount
            text: i18n("Show icon count next to the arrow")
        }
    }
}
