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

// 4.1 #4: una voce della griglia del menu allegati: icona in un disco e etichetta
// sotto, come Telegram per Android. Stessa interfaccia di IconButton (icon.source,
// icon.sourceSize, highlighted, down, clicked) cosi' i gestori di prima restano uguali.
MouseArea {
    id: button

    property string attachLabel: ""
    property alias icon: iconImage
    // Il disco dell'icona, per chi ci mette sopra una scritta (GIF) o un segno (★).
    readonly property Item discItem: disc
    property bool highlighted: pressed
    readonly property bool down: pressed && containsMouse

    readonly property bool neon: appSettings.useNeonTheme
    readonly property color inkColor: BarbaraTheme.active ? BarbaraTheme.ink : Theme.primaryColor
    readonly property color accent: neon ? "#ff9a3d" : (BarbaraTheme.active ? BarbaraTheme.accent : Theme.highlightColor)

    width: parent ? parent.cellWidth : Theme.itemSizeLarge
    height: disc.height + label.height + Theme.paddingSmall * 2

    Rectangle {
        id: disc
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.paddingSmall
        width: Theme.itemSizeMedium
        height: width
        radius: width / 2
        color: button.highlighted ? Theme.rgba(button.accent, 0.35) : Theme.rgba(button.inkColor, 0.1)
    }

    Icon {
        id: iconImage
        anchors.centerIn: disc
        width: Theme.iconSizeMedium
        height: width
        color: button.highlighted ? button.accent : button.inkColor
    }

    Label {
        id: label
        anchors.top: disc.bottom
        anchors.topMargin: Theme.paddingSmall / 2
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - Theme.paddingSmall
        horizontalAlignment: Text.AlignHCenter
        text: button.attachLabel
        font.pixelSize: Theme.fontSizeTiny
        color: button.highlighted ? button.accent : button.inkColor
        truncationMode: TruncationMode.Fade
    }
}
