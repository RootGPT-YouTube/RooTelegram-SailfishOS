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
import "../components"

// 4.1 #6: un link t.me/addstyle/<nome> mostra lo stile dell'Editor IA e propone di
// aggiungerlo (addTextCompositionStyle). Lo stile arriva gia' cercato
// (searchTextCompositionStyle) da harbour-rootelegram.qml.
Dialog {
    id: dialog

    property var style: ({})
    readonly property string emojiId: style.custom_emoji_id ? String(style.custom_emoji_id) : ""
    readonly property bool alreadyAdded: {
        var list = tdLibWrapper.getTextCompositionStyles();
        for (var i = 0; i < list.length; i++) {
            if (list[i].name === style.name) return true;
        }
        return false;
    }

    canAccept: !alreadyAdded
    onAccepted: tdLibWrapper.addTextCompositionStyle(style.name)

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingLarge

            DialogHeader {
                //: Pulsante di conferma: aggiunge uno stile all'Editor IA
                acceptText: qsTr("Add style")
                //: Intestazione della pagina che mostra uno stile dell'Editor IA arrivato da un link
                title: qsTr("AI Editor style")
            }

            Image {
                id: emojiImage
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.iconSizeExtraLarge
                height: width
                sourceSize.width: width
                sourceSize.height: height
                fillMode: Image.PreserveAspectFit
                property string path: dialog.emojiId !== "" && dialog.emojiId !== "0" ? tdLibWrapper.getCustomEmojiPath(dialog.emojiId) : ""
                source: path !== "" ? "file://" + path : ""
                visible: source != ""
                Connections {
                    target: tdLibWrapper
                    onCustomEmojiUpdated: {
                        if (customEmojiId === dialog.emojiId) {
                            emojiImage.path = tdLibWrapper.getCustomEmojiPath(dialog.emojiId);
                        }
                    }
                }
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                horizontalAlignment: Text.AlignHCenter
                text: dialog.style.title || dialog.style.name || ""
                font.pixelSize: Theme.fontSizeExtraLarge
                font.bold: true
                color: Theme.highlightColor
                wrapMode: Text.Wrap
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: dialog.alreadyAdded
                      //: Lo stile del link e' gia' nell'Editor IA
                      ? qsTr("This style is already in your AI Editor.")
                      //: Spiegazione sotto il nome di uno stile dell'Editor IA arrivato da un link
                      : qsTr("Add it to the AI Editor to rewrite your messages in this style.")
            }

            Label {
                visible: !!dialog.style.is_creator
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryColor
                //: Lo stile dell'Editor IA e' stato creato dall'utente stesso
                text: qsTr("You created this style.")
            }

            SectionHeader {
                visible: (dialog.style.prompt || "") !== ""
                //: Istruzioni date all'AI da uno stile dell'Editor IA
                text: qsTr("Instructions")
            }
            Label {
                visible: (dialog.style.prompt || "") !== ""
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.primaryColor
                text: dialog.style.prompt || ""
            }

            SectionHeader {
                visible: !!(dialog.style.english_example && dialog.style.english_example.result_text)
                //: Esempio d'uso di uno stile dell'Editor IA (testo prima e dopo)
                text: qsTr("Example")
            }
            Label {
                visible: !!(dialog.style.english_example && dialog.style.english_example.source_text)
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryColor
                text: dialog.style.english_example && dialog.style.english_example.source_text ? dialog.style.english_example.source_text.text : ""
            }
            Label {
                visible: !!(dialog.style.english_example && dialog.style.english_example.result_text)
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.primaryColor
                text: dialog.style.english_example && dialog.style.english_example.result_text ? "→ " + dialog.style.english_example.result_text.text : ""
            }
        }
    }
}
