/*
    Copyright (C) 2026 RooTelegram contributors

    This file is part of RooTelegram.

    RooTelegram is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    RooTelegram is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with RooTelegram. If not, see <http://www.gnu.org/licenses/>.
*/
import QtQuick 2.6
import Sailfish.Silica 1.0
import "."

// 4.1 #2: barra «Traduci in <lingua>» / «Mostra originale (<lingua>)» sotto il
// messaggio fissato, sul modello di Telegram per Android: testo al centro in colore
// d'accento, impostazioni a destra. Il mappamondo al posto di «文A»: un carattere CJK
// potrebbe non avere font sul telefono (vedi le rune della 4.1).
Item {
    id: bar

    property bool translated: false
    property string targetName: ""
    property string sourceName: ""

    signal toggleRequested()
    signal settingsRequested()

    readonly property bool barbara: BarbaraTheme.active
    readonly property color accent: appSettings.useNeonTheme ? "#ff9a3d" : (barbara ? BarbaraTheme.accent : Theme.highlightColor)

    anchors.left: parent.left
    anchors.right: parent.right
    height: visible ? Theme.itemSizeSmall : 0

    Rectangle {
        anchors.fill: parent
        opacity: 0.1
        color: Theme.secondaryColor
    }

    BackgroundItem {
        id: mainArea
        anchors.left: parent.left
        anchors.right: settingsButton.left
        height: parent.height
        onClicked: bar.toggleRequested()

        Row {
            anchors.centerIn: parent
            spacing: Theme.paddingSmall
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                source: "image://theme/icon-m-website"
                color: bar.accent
                width: Theme.iconSizeSmall
                height: width
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, mainArea.width - Theme.iconSizeSmall - 3 * Theme.paddingSmall)
                truncationMode: TruncationMode.Fade
                color: bar.accent
                font.pixelSize: Theme.fontSizeSmall
                text: bar.translated
                      ? (bar.sourceName !== ""
                         //: Barra di traduzione della chat, traduzione attiva; %1 = lingua originale (es. «inglese»)
                         ? qsTr("Show original (%1)").arg(bar.sourceName)
                         //: Barra di traduzione della chat, traduzione attiva, lingua originale non riconosciuta
                         : qsTr("Show original"))
                      //: Barra di traduzione della chat; %1 = lingua del telefono (es. «italiano»)
                      : qsTr("Translate to %1").arg(bar.targetName)
            }
        }
    }

    IconButton {
        id: settingsButton
        anchors.right: parent.right
        anchors.rightMargin: Theme.paddingSmall
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.itemSizeSmall
        height: Theme.itemSizeSmall
        icon.source: "image://theme/icon-m-levels"   // cursori, come su Android
        icon.color: Theme.secondaryColor
        onClicked: bar.settingsRequested()
    }
}
