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
            Kirigami.FormData.label: i18n("Колонок в сетке:")
            from: 1
            to: 12
        }
        QQC2.SpinBox {
            id: iconSize
            Kirigami.FormData.label: i18n("Размер значков:")
            from: 16
            to: 48
            stepSize: 2
        }
        QQC2.CheckBox {
            id: closeOnActivate
            Kirigami.FormData.label: i18n("Поведение:")
            text: i18n("Закрывать после клика по значку")
        }
        QQC2.CheckBox {
            id: showCount
            text: i18n("Показывать число значков рядом со стрелкой")
        }
    }
}
