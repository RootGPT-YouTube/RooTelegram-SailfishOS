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

// 4.1 #6: «Crea» dell'Editor IA (createTextCompositionStyle). Titolo breve (TDLib:
// text_composition_style_title_length_max, 12 di default) e istruzioni per l'AI
// (text_composition_style_prompt_length_max, 1024). L'emoji dello stile si sceglie
// fra le emoji personalizzate dei set installati (gli stessi del selettore Premium).
// ⛔ E' OBBLIGATORIA: senza, il server risponde EMOJI_ID_INVALID (visto il 29/11).
Dialog {
    id: dialog

    readonly property int titleMax: 12
    readonly property int promptMax: 1024

    property string emojiId: ""
    property var emojiSets: {
        var sets = stickerManager.getInstalledCustomEmojiSets() || [];
        var out = [];
        for (var i = 0; i < sets.length; i++) {
            if (sets[i] && sets[i].stickers && sets[i].stickers.length > 0) out.push(sets[i]);
        }
        return out;
    }
    property int setIndex: 0
    function customEmojiIdOf(sticker) {
        if (!sticker) return "";
        if (sticker.custom_emoji_id) return sticker.custom_emoji_id.toString();
        if (sticker.full_type && sticker.full_type.custom_emoji_id) return sticker.full_type.custom_emoji_id.toString();
        if (sticker.type && sticker.type.custom_emoji_id) return sticker.type.custom_emoji_id.toString();
        return "";
    }

    canAccept: titleField.text.trim().length > 0 && promptArea.text.trim().length > 0 && emojiId !== ""
    onAccepted: tdLibWrapper.createTextCompositionStyle(titleField.text.trim(), emojiId, promptArea.text.trim(), showCreatorSwitch.checked)

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width

            DialogHeader {
                //: Conferma della creazione di un nuovo stile dell'Editor IA
                acceptText: qsTr("Create")
                //: Intestazione della pagina per creare uno stile dell'Editor IA
                title: qsTr("New AI Editor style")
            }

            TextField {
                id: titleField
                width: parent.width
                //: Nome di un nuovo stile dell'Editor IA
                label: qsTr("Name")
                placeholderText: label
                maximumLength: dialog.titleMax
                EnterKey.iconSource: "image://theme/icon-m-enter-next"
                EnterKey.onClicked: promptArea.forceActiveFocus()
            }

            TextArea {
                id: promptArea
                width: parent.width
                //: Istruzioni per l'AI di un nuovo stile dell'Editor IA
                label: qsTr("Instructions for the AI")
                //: Esempio di istruzioni per uno stile dell'Editor IA
                placeholderText: qsTr("e.g. Rewrite the text in a polite, formal tone")
                onTextChanged: {
                    if (text.length > dialog.promptMax) {
                        text = text.substring(0, dialog.promptMax);
                        cursorPosition = text.length;
                    }
                }
            }

            SectionHeader {
                //: Scelta dell'emoji che rappresenta un nuovo stile dell'Editor IA
                text: qsTr("Emoji")
            }

            // Emoji scelta (o nessuna)
            Item {
                width: parent.width
                height: Theme.itemSizeMedium
                Image {
                    id: chosenEmoji
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.iconSizeMedium
                    height: width
                    sourceSize.width: width
                    sourceSize.height: height
                    fillMode: Image.PreserveAspectFit
                    property string path: dialog.emojiId !== "" ? tdLibWrapper.getCustomEmojiPath(dialog.emojiId) : ""
                    source: path !== "" ? "file://" + path : ""
                    Connections {
                        target: tdLibWrapper
                        onCustomEmojiUpdated: {
                            if (customEmojiId === dialog.emojiId) chosenEmoji.path = tdLibWrapper.getCustomEmojiPath(dialog.emojiId);
                        }
                    }
                }
                Label {
                    anchors.left: chosenEmoji.right
                    anchors.leftMargin: Theme.paddingMedium
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.secondaryHighlightColor
                    text: dialog.emojiId !== ""
                          //: Emoji dello stile scelta; si puo' toccarne un'altra
                          ? qsTr("Tap another emoji to change it.")
                          //: Nessuna emoji scelta per il nuovo stile (obbligatoria)
                          : qsTr("Choose an emoji for the style.")
                }
            }

            // Set di emoji personalizzate installati
            Flickable {
                width: parent.width
                height: dialog.emojiSets.length > 0 ? Theme.itemSizeExtraSmall : 0
                contentWidth: setRow.width
                clip: true
                Row {
                    id: setRow
                    height: parent.height
                    spacing: Theme.paddingSmall
                    leftPadding: Theme.horizontalPageMargin
                    rightPadding: Theme.horizontalPageMargin
                    Repeater {
                        model: dialog.emojiSets
                        delegate: BackgroundItem {
                            width: setLabel.implicitWidth + 2 * Theme.paddingMedium
                            height: setRow.height
                            onClicked: dialog.setIndex = index
                            Rectangle {
                                anchors.fill: parent
                                radius: height / 2
                                color: index === dialog.setIndex ? Theme.rgba(Theme.highlightColor, 0.28) : Theme.rgba(Theme.primaryColor, 0.1)
                            }
                            Label {
                                id: setLabel
                                anchors.centerIn: parent
                                text: modelData.title || ""
                                font.pixelSize: Theme.fontSizeExtraSmall
                                color: index === dialog.setIndex ? Theme.highlightColor : Theme.primaryColor
                            }
                        }
                    }
                }
            }

            Label {
                visible: dialog.emojiSets.length === 0
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryColor
                //: Nessun set di emoji personalizzate installato: senza emoji lo stile non si puo' creare
                text: qsTr("No custom emoji sets installed: add one from a chat to create a style.")
            }

            Grid {
                id: emojiGrid
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                columns: Math.floor(width / Theme.itemSizeSmall)
                readonly property real cell: width / columns
                Repeater {
                    model: {
                        var set = dialog.emojiSets[dialog.setIndex];
                        return set ? set.stickers.slice(0, 120) : [];
                    }
                    delegate: BackgroundItem {
                        id: emojiCell
                        width: emojiGrid.cell
                        height: emojiGrid.cell
                        readonly property string emojiIdHere: dialog.customEmojiIdOf(modelData)
                        highlighted: down || (emojiIdHere !== "" && emojiIdHere === dialog.emojiId)
                        onClicked: dialog.emojiId = (dialog.emojiId === emojiIdHere ? "" : emojiIdHere)
                        TDLibThumbnail {
                            anchors.fill: parent
                            anchors.margins: Theme.paddingSmall
                            thumbnail: modelData ? modelData.thumbnail : null
                            highlighted: emojiCell.highlighted
                        }
                    }
                }
            }

            TextSwitch {
                id: showCreatorSwitch
                checked: true
                //: Interruttore: mostrare l'utente come autore dello stile a chi lo riceve con un link
                text: qsTr("Show me as the creator")
                description: qsTr("People who add your style from a link will see your name.")
            }
        }
    }
}
