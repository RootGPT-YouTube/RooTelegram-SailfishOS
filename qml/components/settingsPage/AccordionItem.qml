/*
    Copyright (C) 2021 Sebastian J. Wolf and other contributors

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
import QtGraphicalEffects 1.0
import Sailfish.Silica 1.0
import ".."

Item {
    id: area
    width: parent.width
    height: button.height + content.height
    property alias icon: image
    property alias text: label.text
    property alias asynchronous: content.asynchronous
    property bool expanded: false
    // Tema Neon (card di vetro) vs Silica (header piatto nativo).
    readonly property bool neon: appSettings.useNeonTheme
    // Tema Barbara: header a card col titolo in corsivo serif e l'indicatore −/+.
    readonly property bool barbara: BarbaraTheme.active
    default property alias els: content.sourceComponent
    states: [
        State {
            when: area.expanded
            PropertyChanges { target: image; rotation: 90 }
            PropertyChanges { target: content; height: content.implicitHeight + Theme.paddingLarge; opacity: 1.0 }
        }
    ]
    transitions: Transition {
        to: "*"
        enabled: area.parent.animate
        NumberAnimation { target: content; properties: "height, opacity"; duration: 200}
        NumberAnimation { target: image; properties: "rotation"; duration: 200}
    }
    Connections {
        target: area.parent
        onSetActiveArea: {
            var expand = (activeAreaTitle === area.text);
            if(area.expanded && !expand && area.parent.scrollUpFlickable) {
                area.parent.scrollUpFlickable(content.implicitHeight + Theme.paddingLarge);
            }

            area.expanded = expand;
        }
    }
    BackgroundItem {
        id: button
        height: Theme.itemSizeMedium
        onClicked: {
            area.parent.animate = true;
            area.parent.setActiveArea(area.expanded ? -1 : area.text)
        }
        // "Cartello di vetro": pannello translucido + bordo arancione luminoso
        // (stesso linguaggio dei fumetti glassmorphism delle chat). Niente blur (CPU).
        Rectangle {
            id: glassCard
            anchors.fill: parent
            anchors.leftMargin: Theme.horizontalPageMargin
            anchors.rightMargin: Theme.horizontalPageMargin
            anchors.topMargin: Theme.paddingSmall / 2
            anchors.bottomMargin: Theme.paddingSmall / 2
            // Tema Silica: nessuna card di vetro (trasparente, piatta).
            radius: area.neon ? Theme.paddingLarge
                  : (area.barbara ? BarbaraTheme.radiusBubble : 0)
            color: area.neon ? Theme.rgba("#ffffff", (button.highlighted || area.expanded) ? 0.14 : 0.06)
                 : area.barbara ? ((button.highlighted || area.expanded) ? BarbaraTheme.accentWash : BarbaraTheme.glass)
                                : (button.highlighted ? Theme.rgba(Theme.highlightColor, 0.1) : "transparent")
            border.width: area.neon ? 2 : (area.barbara ? BarbaraTheme.borderWidth : 0)
            border.color: area.barbara
                          ? ((button.highlighted || area.expanded)
                             ? Theme.rgba(BarbaraTheme.accent, 0.55) : BarbaraTheme.glassBorder)
                          : Theme.rgba("#ff8a3d", (button.highlighted || area.expanded) ? 0.80 : 0.45)
            Behavior on color { ColorAnimation { duration: 150 } }
            Behavior on border.color { ColorAnimation { duration: 150 } }
        }
        // Scritta della scheda in NEON BIANCO, centrata (alone Glow): solo in tema Neon.
        Label {
            id: labelHalo
            visible: area.neon
            anchors {
                left: glassCard.left
                right: glassCard.right
                verticalCenter: glassCard.verticalCenter
                leftMargin: Theme.paddingLarge
                rightMargin: Theme.paddingLarge
            }
            horizontalAlignment: Text.AlignHCenter
            truncationMode: TruncationMode.Fade
            text: label.text
            font.family: Theme.fontFamilyHeading
            font.italic: true
            color: "#ffffff"
            textFormat: Text.PlainText
            layer.enabled: NeonStyle.enabled
            layer.effect: Glow {
                color: "#ffffff"
                radius: 12
                samples: 25
                spread: 0.20
                transparentBorder: true
            }
        }
        Label {
            id: label
            anchors {
                left: glassCard.left
                right: glassCard.right
                verticalCenter: glassCard.verticalCenter
                leftMargin: Theme.paddingLarge
                rightMargin: Theme.paddingLarge
            }
            // Tema Silica: header allineato a sinistra, colore highlight, non corsivo.
            // Tema Barbara: titolo in corsivo serif a sinistra, inchiostro del tema.
            horizontalAlignment: area.neon ? Text.AlignHCenter : Text.AlignLeft
            truncationMode: TruncationMode.Fade
            font.family: area.barbara ? BarbaraTheme.fontFamilyTitle
                       : (area.neon ? Theme.fontFamilyHeading : Theme.fontFamily)
            font.italic: area.neon || (area.barbara && BarbaraTheme.titleItalic)
            font.bold: area.barbara && BarbaraTheme.titleBold
            color: area.neon ? "#ffffff"
                 : area.barbara ? BarbaraTheme.ink
                                : ((button.highlighted || area.expanded) ? Theme.highlightColor : Theme.primaryColor)
            textFormat: Text.PlainText
        }

        // Barbara: indicatore aperto/chiuso in mono (−/+), al posto della freccia.
        Label {
            visible: area.barbara
            anchors {
                right: glassCard.right
                rightMargin: Theme.paddingLarge
                verticalCenter: glassCard.verticalCenter
            }
            text: area.expanded ? "\u2212" : "+"
            font.family: BarbaraTheme.fontFamilyMono
            font.pixelSize: Theme.fontSizeSmall
            color: BarbaraTheme.accent
        }
        // Freccia rimossa dall'UI (id mantenuto per alias `icon` e stato expanded).
        HighlightImage {
            id: image
            visible: false
            width: 0
            source: "image://theme/icon-m-left"
            rotation: -90
        }
    }
    Loader {
        id: content
        width: parent.width
        height: 0
        opacity: 0
        anchors.top: button.bottom
        asynchronous: true
        clip: true
    }
}
