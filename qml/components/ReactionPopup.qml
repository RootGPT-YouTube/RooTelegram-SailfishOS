/*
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
import "../js/twemoji.js" as Emoji
import "../js/functions.js" as Functions

// Fumetto delle reazioni: un tocco sul messaggio lo apre vicino al dito, un tocco su
// un'emoji reagisce (o toglie la propria reazione). Aperto del tutto, sotto le emoji
// normali ci sono i pacchetti premium, un blocco per pacchetto nell'ordine di Telegram.
// Una reazione e' una chiave: l'emoji, o "custom:<id>" per una premium. Vive nella ChatPage e tiene copia
// di cio' che gli serve: il delegate del messaggio puo' sparire mentre e' aperto.
Item {
    id: popup
    anchors.fill: parent
    visible: false
    z: 1000

    readonly property int columns: 7
    readonly property bool neon: appSettings.useNeonTheme
    readonly property bool barbara: BarbaraTheme.active
    readonly property color cardColor: neon ? Theme.rgba("#803500", 0.95)
                                            : (barbara ? BarbaraTheme.panel : Theme.overlayBackgroundColor)

    // Il bordo stacca il fumetto dai messaggi, che hanno lo stesso fondo.
    readonly property color borderColor: neon ? "#ff2d2d"
                                              : Theme.rgba(barbara ? BarbaraTheme.accent : Theme.highlightColor, 0.6)
    readonly property int borderWidth: Math.max(2, Math.round(Theme.paddingSmall / 4))

    property var chatId
    property var messageId
    property var emojis: []
    property var chosen: []
    property var addedReactions: []
    property bool expanded: false
    property point tapPoint: Qt.point(0, 0)
    property double openedAt: 0

    property bool premium: false
    property var sets: []
    // Righe della lista: { kind: "emoji"|"set"|"title", from, setId, title }. Gli sticker
    // di un pacchetto si leggono solo quando la loro riga entra nello schermo.
    property var rows: []
    property int assetsVersion: 0
    readonly property bool expandable: emojis.length > columns || premium

    // emojiList: reazioni ammesse; withPremium: anche i pacchetti premium; reactions:
    // quelle gia' sul messaggio (messageReaction[]); point: il tocco, in coordinate di qui.
    function open(chat, message, emojiList, withPremium, reactions, point) {
        var mine = [];
        for (var i = 0; i < reactions.length; i++) {
            var key = reactionKey(reactions[i].type);
            if ((reactions[i].is_chosen === true || reactions[i].is_selected === true) && key !== "") {
                mine.push(key);
            }
        }
        // La propria reazione per prima: si vede e si toglie senza aprire la griglia.
        var list = mine.slice();
        for (var j = 0; j < emojiList.length; j++) {
            if (mine.indexOf(emojiList[j]) === -1) {
                list.push(emojiList[j]);
            }
        }
        if (list.length === 0 && reactions.length === 0 && !withPremium) {
            return;
        }
        chatId = chat;
        messageId = message;
        chosen = mine;
        addedReactions = [];
        premium = withPremium;
        sets = [];
        emojis = list;
        expanded = false;
        rows = [{ kind: "emoji", from: 0 }];
        tapPoint = point;
        openedAt = Date.now();
        visible = true;
        if (reactions.length > 0) {
            tdLibWrapper.getMessageAddedReactions(chat, message);
        }
    }

    function close() {
        visible = false;
        expanded = false;
        rows = [];
        sets = [];
        emojis = [];
        addedReactions = [];
    }

    function expand() {
        expanded = true;
        sets = premium ? stickerManager.getCustomEmojiSetSummaries() : [];
        if (premium && sets.length === 0) {
            tdLibWrapper.getInstalledCustomEmojiSets();
        }
        buildRows();
    }

    function buildRows() {
        var list = [];
        for (var i = 0; i < emojis.length; i += columns) {
            list.push({ kind: "emoji", from: i });
        }
        for (var s = 0; s < sets.length; s++) {
            list.push({ kind: "title", title: sets[s].title });
            for (var k = 0; k < sets[s].count; k += columns) {
                list.push({ kind: "set", setId: sets[s].id, from: k });
            }
        }
        rows = list;
    }

    // Le celle di una riga: { key, thumbnail }.
    function cellsOf(row) {
        var cells = [];
        if (row && row.kind === "emoji") {
            var count = (expandable && !expanded) ? columns - 1 : columns;
            for (var i = row.from; i < emojis.length && i < row.from + count; i++) {
                cells.push({ key: emojis[i] });
            }
        } else if (row && row.kind === "set") {
            var stickers = stickerManager.getCustomEmojiRow(row.setId, row.from, columns);
            for (var j = 0; j < stickers.length; j++) {
                cells.push({ key: "custom:" + stickers[j].id, thumbnail: stickers[j].thumbnail });
            }
        }
        return cells;
    }

    function reactionKey(type) {
        if (type && type.custom_emoji_id) {
            return "custom:" + type.custom_emoji_id;
        }
        return (type && type.emoji) ? type.emoji : "";
    }

    // Immagine di una chiave; version serve solo a rileggerla quando arriva il file.
    function imageOf(key, version) {
        if (!key) {
            return "";
        }
        if (key.indexOf("custom:") === 0) {
            var path = tdLibWrapper.getCustomEmojiPath(key.substring(7));
            return path !== "" ? "file://" + path : "";
        }
        return Emoji.getEmojiPath(key);
    }

    function toggle(key) {
        var add = chosen.indexOf(key) === -1;
        if (key.indexOf("custom:") === 0) {
            tdLibWrapper.setCustomEmojiReaction(chatId, messageId, key.substring(7), add);
        } else if (add) {
            tdLibWrapper.addMessageReaction(chatId, messageId, key);
        } else {
            tdLibWrapper.removeMessageReaction(chatId, messageId, key);
        }
        close();
    }

    function senderName(senderId) {
        var name = "";
        if (senderId && senderId.user_id) {
            name = Functions.getUserName(tdLibWrapper.getUserInformation("" + senderId.user_id));
        } else if (senderId && senderId.chat_id) {
            var chat = tdLibWrapper.getChat("" + senderId.chat_id);
            name = (chat && chat.title) ? chat.title : "";
        }
        return name !== "" ? name : qsTranslate("MessageListViewItem", "Someone");
    }

    Connections {
        target: popup.visible ? tdLibWrapper : null
        onMessageAddedReactionsReceived: {
            if (String(messageId) === String(popup.messageId)) {
                popup.addedReactions = reactions;
            }
        }
        onCustomEmojiAssetsUpdated: popup.assetsVersion++
    }

    // Pacchetti che arrivano a fumetto aperto (TDLib li manda uno per uno).
    Connections {
        target: (popup.expanded && popup.premium) ? stickerManager : null
        onCustomEmojiStickerSetsReceived: setsTimer.restart()
    }
    Timer {
        id: setsTimer
        interval: 300
        onTriggered: {
            var updated = stickerManager.getCustomEmojiSetSummaries();
            if (popup.expanded && popup.premium && updated.length !== popup.sets.length) {
                var position = list.contentY;
                popup.sets = updated;
                popup.buildRows();
                list.contentY = position;
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {
            // Il secondo colpo di un doppio tocco non deve richiudere subito il fumetto.
            if (Date.now() - popup.openedAt > 400) {
                popup.close();
            }
        }
    }

    // La punta del fumetto, verso il dito.
    Rectangle {
        id: tail
        visible: card.pointed
        width: Theme.paddingLarge
        height: width
        rotation: 45
        color: card.color
        border.width: popup.borderWidth
        border.color: popup.borderColor
        x: Math.max(card.x + card.radius, Math.min(card.x + card.width - card.radius - width, popup.tapPoint.x - width / 2))
        y: (card.above ? card.y + card.height : card.y) - height / 2
    }

    Rectangle {
        id: card

        readonly property real cell: Math.min(Theme.itemSizeMedium,
            Math.floor((popup.width - 2 * Theme.horizontalPageMargin - 2 * Theme.paddingSmall) / popup.columns))
        readonly property real gap: Theme.paddingLarge * 1.5
        readonly property bool above: popup.tapPoint.y - gap - height >= Theme.paddingMedium
        readonly property real wantedY: above ? popup.tapPoint.y - gap - height : popup.tapPoint.y + gap
        readonly property bool pointed: y === wantedY

        width: popup.columns * cell + 2 * Theme.paddingSmall
        height: content.height + 2 * Theme.paddingSmall
        x: Math.max(Theme.horizontalPageMargin,
                    Math.min(popup.width - width - Theme.horizontalPageMargin, popup.tapPoint.x - width / 2))
        y: Math.max(Theme.paddingMedium, Math.min(wantedY, popup.height - height - Theme.paddingMedium))
        radius: Theme.paddingLarge
        color: popup.cardColor
        border.width: popup.borderWidth
        border.color: popup.borderColor

        // Apre il bordo dove si attacca la punta.
        Rectangle {
            visible: tail.visible
            width: Math.round(tail.width * 1.414) - 2 * popup.borderWidth
            height: popup.borderWidth
            x: tail.x - card.x + (tail.width - width) / 2
            y: card.above ? card.height - height : 0
            color: card.color
        }

        // Un tocco fra un'emoji e l'altra non chiude.
        MouseArea { anchors.fill: parent }

        Column {
            id: content
            x: Theme.paddingSmall
            y: Theme.paddingSmall
            width: parent.width - 2 * Theme.paddingSmall

            SilicaListView {
                id: list
                width: parent.width
                height: popup.expanded ? Math.min(popup.rows.length * card.cell, Math.max(card.cell, popup.height * 0.5))
                                       : card.cell
                clip: true
                // Il conteggio, non l'array: passando gli oggetti verrebbero convertiti tutti.
                model: popup.rows.length
                delegate: Item {
                    id: rowItem
                    readonly property var row: popup.rows[index]
                    readonly property bool isTitle: !!row && row.kind === "title"
                    width: list.width
                    height: isTitle ? titleLabel.height : card.cell

                    Label {
                        id: titleLabel
                        visible: rowItem.isTitle
                        x: Theme.paddingMedium
                        width: parent.width - 2 * Theme.paddingMedium
                        height: implicitHeight + Theme.paddingMedium
                        verticalAlignment: Text.AlignBottom
                        truncationMode: TruncationMode.Fade
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: popup.barbara ? BarbaraTheme.accent : Theme.highlightColor
                        text: rowItem.isTitle ? rowItem.row.title : ""
                    }

                    Row {
                        Repeater {
                            model: popup.cellsOf(rowItem.row)
                            delegate: MouseArea {
                                id: cellArea
                                readonly property string key: modelData.key
                                width: card.cell
                                height: card.cell
                                onClicked: popup.toggle(key)

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: Math.round(Theme.paddingSmall / 2)
                                    radius: width / 2
                                    visible: cellArea.pressed || popup.chosen.indexOf(cellArea.key) !== -1
                                    color: Theme.rgba(popup.barbara ? BarbaraTheme.accent : Theme.highlightColor, 0.35)
                                }
                                Item {
                                    anchors.centerIn: parent
                                    width: Math.round(card.cell * (modelData.thumbnail ? 0.74 : 0.62))
                                    height: width
                                    scale: cellArea.pressed ? 1.25 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 100 } }

                                    Image {
                                        anchors.fill: parent
                                        sourceSize.width: width
                                        sourceSize.height: height
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                        source: modelData.thumbnail ? "" : popup.imageOf(cellArea.key, popup.assetsVersion)
                                    }
                                    Loader {
                                        anchors.fill: parent
                                        active: !!modelData.thumbnail
                                        sourceComponent: Component {
                                            TDLibThumbnail {
                                                thumbnail: modelData.thumbnail
                                                useBackgroundImage: false
                                                fillMode: Image.PreserveAspectFit
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        IconButton {
                            visible: popup.expandable && !popup.expanded
                            width: card.cell
                            height: card.cell
                            icon.source: "image://theme/icon-m-down"
                            onClicked: popup.expand()
                        }
                    }
                }
                VerticalScrollDecorator {}
            }

            // Chi ha reagito: i primi, poi quanti altri.
            Repeater {
                model: Math.min(5, popup.addedReactions.length)
                delegate: Row {
                    readonly property var added: popup.addedReactions[index]
                    x: Theme.paddingMedium
                    height: Theme.fontSizeSmall + Theme.paddingMedium
                    spacing: Theme.paddingMedium

                    Image {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.fontSizeSmall
                        height: width
                        sourceSize.width: width
                        sourceSize.height: width
                        source: added ? popup.imageOf(popup.reactionKey(added.type), popup.assetsVersion) : ""
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, content.width - Theme.fontSizeSmall - 3 * Theme.paddingMedium)
                        truncationMode: TruncationMode.Fade
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: popup.barbara ? BarbaraTheme.ink : Theme.primaryColor
                        text: added ? popup.senderName(added.sender_id) : ""
                    }
                }
            }
            Label {
                x: Theme.paddingMedium
                visible: popup.addedReactions.length > 5
                text: "+" + (popup.addedReactions.length - 5)
                font.pixelSize: Theme.fontSizeExtraSmall
                color: popup.barbara ? BarbaraTheme.inkSecondary : Theme.secondaryColor
            }
        }
    }
}
