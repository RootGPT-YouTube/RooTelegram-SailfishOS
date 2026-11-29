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
import "../js/twemoji.js" as Emoji

// 4.1 #6: «Editor IA» del composer, sul modello di Telegram Android (pannello dal
// basso con tre schede: Traduci, Stile, Correggi). Lavora sul testo del composer:
// «Applica» lo sostituisce, il tasto invio lo sostituisce e invia.
// TDLib: translateText (Traduci), composeTextWithAi (Traduci con emoji, Stile),
// fixTextWithAi (Correggi). Comporre con l'AI e' Premium: controllo preventivo con
// appWindow.requirePremium(); gli errori del server li prende la rete di sicurezza
// globale (#8) in harbour-rootelegram.qml.
Item {
    id: panel
    anchors.fill: parent
    visible: false
    z: 1000

    signal applied(string text)
    signal sendRequested(string text)

    readonly property bool neon: appSettings.useNeonTheme
    readonly property bool barbara: BarbaraTheme.active

    property string sourceText: ""
    // "translate" | "style" | "fix"
    property string mode: "translate"
    property string targetLanguage: "en"
    property bool addEmojis: false
    property string styleName: ""
    property bool sourceExpanded: false

    // Risultato corrente: testo da applicare e, per Correggi, la resa con le modifiche segnate.
    property string resultText: ""
    property string resultRich: ""
    property bool busy: false
    property string pendingId: ""
    property string pendingTranslateLanguage: ""
    property int requestCounter: 0

    property var styles: tdLibWrapper.getTextCompositionStyles()

    // «Always use in this chat»: la scelta corrente viene salvata per la chat e
    // ChatPage riscrive cosi' ogni messaggio prima di inviarlo.
    property string chatId: ""
    property bool alwaysOn: false
    function currentRule() {
        return { mode: mode, language: targetLanguage, style: styleName, emoji: addEmojis };
    }
    function saveRuleIfOn() {
        if (alwaysOn && chatId !== "") {
            appSettings.setAiEditorChatRule(chatId, JSON.stringify(currentRule()));
        }
    }
    function styleTitle(name) {
        for (var i = 0; i < styles.length; i++) {
            if (styles[i].name === name) return styles[i].title || name;
        }
        return name;
    }
    readonly property string choiceLabel: mode === "translate" ? languageName(targetLanguage)
                                        : (mode === "style" ? styleTitle(styleName) : qsTr("Fix"))

    // Nomi delle lingue nella loro lingua: non servono traduzioni.
    readonly property var languages: [
        { code: "en", name: "English" }, { code: "it", name: "Italiano" },
        { code: "de", name: "Deutsch" }, { code: "fr", name: "Français" },
        { code: "es", name: "Español" }, { code: "pt", name: "Português" },
        { code: "nl", name: "Nederlands" }, { code: "pl", name: "Polski" },
        { code: "cs", name: "Čeština" }, { code: "sk", name: "Slovenčina" },
        { code: "sv", name: "Svenska" }, { code: "fi", name: "Suomi" },
        { code: "ru", name: "Русский" }, { code: "uk", name: "Українська" },
        { code: "tr", name: "Türkçe" }, { code: "ar", name: "العربية" },
        { code: "ja", name: "日本語" }, { code: "zh", name: "中文" }
    ]
    function languageName(code) {
        for (var i = 0; i < languages.length; i++) {
            if (languages[i].code === code) return languages[i].name;
        }
        return code;
    }

    function open(text, defaultLanguage, forChatId) {
        sourceText = text || "";
        if (defaultLanguage) targetLanguage = defaultLanguage;
        sourceExpanded = false;
        styles = tdLibWrapper.getTextCompositionStyles();
        if (styleName === "" && styles.length > 0) styleName = styles[0].name;
        chatId = forChatId ? String(forChatId) : "";
        alwaysOn = false;
        var saved = chatId !== "" ? appSettings.aiEditorChatRule(chatId) : "";
        if (saved !== "") {
            try {
                var rule = JSON.parse(saved);
                mode = rule.mode || "translate";
                if (rule.language) targetLanguage = rule.language;
                if (rule.style) styleName = rule.style;
                addEmojis = !!rule.emoji;
                alwaysOn = true;
            } catch (e) {
                appSettings.setAiEditorChatRule(chatId, "");
            }
        }
        visible = true;
        run();
    }
    function close() {
        visible = false;
        busy = false;
        pendingId = "";
        pendingTranslateLanguage = "";
    }

    function needsAi() {
        return mode !== "translate" || addEmojis;
    }

    // Chiede a TDLib il risultato per la scheda e le opzioni correnti.
    function run() {
        saveRuleIfOn();
        resultText = "";
        resultRich = "";
        pendingId = "";
        pendingTranslateLanguage = "";
        busy = false;
        if (sourceText.trim() === "") {
            return;
        }
        if (needsAi() && !appWindow.requirePremium()) {
            return;
        }
        requestCounter++;
        var id = "aied" + requestCounter;
        busy = true;
        if (mode === "translate" && !addEmojis) {
            // Traduzione semplice: translateText, che non e' Premium.
            pendingTranslateLanguage = targetLanguage;
            tdLibWrapper.translateText(sourceText, targetLanguage);
        } else if (mode === "translate") {
            pendingId = id;
            tdLibWrapper.composeTextWithAi(id, sourceText, targetLanguage, "", true);
        } else if (mode === "style") {
            pendingId = id;
            tdLibWrapper.composeTextWithAi(id, sourceText, "", styleName, addEmojis);
        } else {
            pendingId = id;
            tdLibWrapper.fixTextWithAi(id, sourceText);
        }
    }

    function escapeHtml(s) {
        return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>");
    }

    // Correggi: come Telegram Android il risultato mostra il testo corretto con le
    // parti aggiunte o cambiate sottolineate; quelle tolte non compaiono (Qt 5.6 non
    // disegna <s> in StyledText: si vedevano solo grigie, sembravano rimaste).
    function diffToRich(diffText) {
        var text = (diffText && diffText.text) || "";
        var entities = ((diffText && diffText.entities) || []).slice().sort(function(a, b) { return a.offset - b.offset; });
        var out = "";
        var pos = 0;
        var accent = String(Theme.highlightColor);
        for (var i = 0; i < entities.length; i++) {
            var e = entities[i];
            if (e.offset < pos) continue;
            out += escapeHtml(text.substring(pos, e.offset));
            var part = escapeHtml(text.substring(e.offset, e.offset + e.length));
            var type = e.type ? e.type["@type"] : "";
            if (type === "diffEntityTypeDelete") {
                // tolta: non si mostra
            } else {
                out += "<u><font color=\"" + accent + "\">" + part + "</font></u>";
            }
            pos = e.offset + e.length;
        }
        out += escapeHtml(text.substring(pos));
        return out;
    }

    function finishWith(text) {
        busy = false;
        pendingId = "";
        pendingTranslateLanguage = "";
        resultText = text || "";
        resultRich = "";
        if (resultText.trim() === "") {
            appNotification.show(qsTr("The AI returned no text. Try again or choose another option."));
        }
    }

    Connections {
        target: tdLibWrapper
        onTextCompositionStylesUpdated: {
            panel.styles = styles;
            // Lo stile scelto e' stato eliminato: si passa al primo.
            if (panel.styleName === "" && styles.length > 0) {
                panel.styleName = styles[0].name;
                if (panel.visible && panel.mode === "style") panel.run();
            }
        }
        onOkReceived: {
            if (request.indexOf("deleteTextCompositionStyle:") === 0) {
                //: Stile dell'Editor IA eliminato
                appNotification.show(qsTr("Style deleted."));
            } else if (request.indexOf("removeTextCompositionStyle:") === 0) {
                //: Stile dell'Editor IA tolto dalla lista
                appNotification.show(qsTr("Style removed from the AI Editor."));
            }
        }
        // Stile appena creato con «Crea»: lo si sceglie subito.
        onTextCompositionStyleReceived: {
            if (extra === "createTextCompositionStyle") {
                //: Nuovo stile dell'Editor IA creato
                appNotification.show(qsTr("Style created."));
                if (panel.visible && style.name) {
                    panel.mode = "style";
                    panel.styleName = style.name;
                    panel.run();
                }
            }
        }
        onAiTextComposed: {
            if (!panel.visible || requestId !== panel.pendingId) return;
            panel.finishWith(text);
        }
        onAiTextFixed: {
            if (!panel.visible || requestId !== panel.pendingId) return;
            var fixed = fixedText.text ? fixedText.text.text : "";
            panel.finishWith(fixed);
            panel.resultRich = panel.diffToRich(fixedText.diff_text);
        }
        onTextTranslated: {
            if (!panel.visible || panel.pendingTranslateLanguage === "" || toLanguageCode !== panel.pendingTranslateLanguage) return;
            // translateText restituisce la formattazione come tag HTML: qui serve il testo.
            panel.finishWith(chatPage.translatedHtmlToComposerMarkdown(translatedText));
        }
        onErrorReceived: {
            if (extra === "createTextCompositionStyle" && !/PREMIUM.*REQUIRED/.test(message)) {
                //: Creazione di uno stile dell'Editor IA rifiutata dal server
                appNotification.show(qsTr("The style couldn't be created: %1").arg(message));
                return;
            }
            if (!panel.visible || !panel.busy) return;
            if ((panel.pendingId !== "" && (extra === "aiCompose:" + panel.pendingId || extra === "aiFix:" + panel.pendingId))
                    || (panel.pendingTranslateLanguage !== "" && extra === "translateText:" + panel.pendingTranslateLanguage)) {
                panel.busy = false;
                panel.pendingId = "";
                panel.pendingTranslateLanguage = "";
                // Il Premium mancante lo segnala gia' l'avviso globale (#8).
                if (!/PREMIUM.*REQUIRED/.test(message)) {
                    appNotification.show(qsTr("The AI request failed: %1").arg(message));
                }
            }
        }
    }

    // Pieno: Theme.overlayBackgroundColor e' semitrasparente di suo e in Silica dietro
    // le schede si leggevano i messaggi della chat (visto il 29/11).
    readonly property color silicaPanel: Theme.overlayBackgroundColor
    readonly property color panelColor: neon ? Qt.rgba(0.165, 0.07, 0, 1)
                                       : (barbara ? BarbaraTheme.panel : Qt.rgba(silicaPanel.r, silicaPanel.g, silicaPanel.b, 1))
    readonly property color cardColor: barbara ? Theme.rgba(BarbaraTheme.ink, 0.06) : Theme.rgba(Theme.primaryColor, 0.07)
    readonly property color inkColor: barbara ? BarbaraTheme.ink : Theme.primaryColor
    readonly property color inkSecondaryColor: barbara ? BarbaraTheme.inkSecondary : Theme.secondaryColor
    readonly property color accentColor: neon ? "#ff9a3d" : (barbara ? BarbaraTheme.accent : Theme.highlightColor)

    // Velo: il tocco fuori dal pannello lo chiude.
    Rectangle {
        anchors.fill: parent
        color: Theme.rgba("#000000", 0.5)
        MouseArea {
            anchors.fill: parent
            onClicked: panel.close()
        }
    }

    Rectangle {
        id: sheet
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Math.min(sheetColumn.height + Theme.paddingLarge, parent.height - Theme.itemSizeLarge)
        radius: Theme.paddingLarge * 2
        color: panel.panelColor
        // Gli angoli in basso restano dritti: il pannello poggia sul bordo dello schermo.
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: parent.radius
            color: parent.color
        }
        // Assorbe i tocchi, che altrimenti arriverebbero al velo e chiuderebbero.
        MouseArea { anchors.fill: parent }

        SilicaFlickable {
            anchors.fill: parent
            contentHeight: sheetColumn.height
            clip: true

            Column {
                id: sheetColumn
                width: parent.width
                spacing: Theme.paddingMedium

                // Titolo e chiusura
                Item {
                    width: parent.width
                    height: Theme.itemSizeMedium
                    Label {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.horizontalPageMargin
                        anchors.verticalCenter: parent.verticalCenter
                        //: Titolo del pannello dell'intelligenza artificiale nel composer (come Telegram Android)
                        text: qsTr("AI Editor")
                        font.pixelSize: Theme.fontSizeLarge
                        font.bold: true
                        color: panel.inkColor
                    }
                    IconButton {
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.paddingMedium
                        anchors.verticalCenter: parent.verticalCenter
                        icon.source: "image://theme/icon-m-dismiss"
                        onClicked: panel.close()
                    }
                }

                // Schede
                Rectangle {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * Theme.horizontalPageMargin
                    height: Theme.itemSizeLarge
                    radius: height / 2
                    color: panel.cardColor
                    Row {
                        anchors.fill: parent
                        anchors.margins: Theme.paddingSmall
                        Repeater {
                            model: [
                                //: Scheda dell'Editor IA: tradurre il testo
                                { key: "translate", icon: "image://theme/icon-m-website", label: qsTr("Translate") },
                                //: Scheda dell'Editor IA: riscrivere il testo in uno stile
                                { key: "style", icon: "image://theme/icon-m-edit", label: qsTr("Style") },
                                //: Scheda dell'Editor IA: correggere gli errori del testo
                                { key: "fix", icon: "image://theme/icon-m-search-on-page", label: qsTr("Fix") }
                            ]
                            delegate: BackgroundItem {
                                id: tabItem
                                width: parent.width / 3
                                height: parent.height
                                readonly property bool selected: panel.mode === modelData.key
                                onClicked: {
                                    if (panel.mode !== modelData.key) {
                                        panel.mode = modelData.key;
                                        panel.run();
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: height / 2
                                    visible: tabItem.selected
                                    color: Theme.rgba(panel.accentColor, 0.18)
                                }
                                Column {
                                    anchors.centerIn: parent
                                    Icon {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        source: modelData.icon
                                        color: tabItem.selected ? panel.accentColor : panel.inkColor
                                        width: Theme.iconSizeSmallPlus
                                        height: width
                                    }
                                    Label {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: modelData.label
                                        font.pixelSize: Theme.fontSizeExtraSmall
                                        color: tabItem.selected ? panel.accentColor : panel.inkColor
                                    }
                                }
                            }
                        }
                    }
                }

                // Stili (solo scheda Stile)
                ListView {
                    id: stylesList
                    visible: panel.mode === "style"
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * Theme.horizontalPageMargin
                    height: visible ? Theme.itemSizeLarge : 0
                    orientation: ListView.Horizontal
                    spacing: Theme.paddingSmall
                    clip: true
                    model: panel.styles
                    // «Crea», in testa alla fila come su Telegram Android.
                    header: BackgroundItem {
                        width: Math.max(Theme.itemSizeLarge, createLabel.implicitWidth + 2 * Theme.paddingMedium) + stylesList.spacing
                        height: stylesList.height
                        onClicked: {
                            if (appWindow.requirePremium()) {
                                pageStack.push(Qt.resolvedUrl("../pages/CreateTextStyleDialog.qml"));
                            }
                        }
                        Icon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.horizontalCenterOffset: -stylesList.spacing / 2
                            anchors.top: parent.top
                            anchors.topMargin: Theme.paddingSmall
                            source: "image://theme/icon-m-add"
                            color: panel.inkColor
                            width: Theme.iconSizeMedium
                            height: width
                        }
                        Label {
                            id: createLabel
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.horizontalCenterOffset: -stylesList.spacing / 2
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.paddingSmall
                            //: Editor IA: crea un nuovo stile
                            text: qsTr("Create")
                            font.pixelSize: Theme.fontSizeExtraSmall
                            color: panel.inkColor
                        }
                    }
                    delegate: BackgroundItem {
                        id: styleItem
                        width: Math.max(Theme.itemSizeLarge, styleLabel.implicitWidth + 2 * Theme.paddingMedium)
                        height: stylesList.height
                        readonly property bool selected: panel.styleName === modelData.name
                        onClicked: {
                            if (!selected) {
                                panel.styleName = modelData.name;
                                panel.run();
                            }
                        }
                        // Stili personali: pressione prolungata ⇒ eliminare (se creato da noi)
                        // o togliere dalla lista (se aggiunto da un link). I predefiniti no.
                        onPressAndHold: {
                            if (!modelData.is_custom) return;
                            var name = modelData.name;
                            var creator = !!modelData.is_creator;
                            styleMenu.open([{
                                text: creator
                                      //: Editor IA, pressione prolungata su uno stile creato dall'utente
                                      ? qsTr("Delete style “%1”").arg(modelData.title || name)
                                      //: Editor IA, pressione prolungata su uno stile aggiunto da un link
                                      : qsTr("Remove “%1” from the AI Editor").arg(modelData.title || name),
                                destructive: true,
                                callback: function() {
                                    if (creator) tdLibWrapper.deleteTextCompositionStyle(name);
                                    else tdLibWrapper.removeTextCompositionStyle(name);
                                    if (panel.styleName === name) {
                                        panel.styleName = "";
                                    }
                                }
                            }]);
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.paddingMedium
                            visible: styleItem.selected
                            color: Theme.rgba(panel.accentColor, 0.18)
                        }
                        Image {
                            id: styleEmoji
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: Theme.paddingSmall
                            width: Theme.iconSizeMedium
                            height: width
                            sourceSize.width: width
                            sourceSize.height: height
                            fillMode: Image.PreserveAspectFit
                            property string emojiId: modelData.custom_emoji_id ? String(modelData.custom_emoji_id) : ""
                            property string path: emojiId !== "" && emojiId !== "0" ? tdLibWrapper.getCustomEmojiPath(emojiId) : ""
                            source: path !== "" ? "file://" + path : ""
                            Connections {
                                target: tdLibWrapper
                                onCustomEmojiUpdated: {
                                    if (customEmojiId === styleEmoji.emojiId) {
                                        styleEmoji.path = tdLibWrapper.getCustomEmojiPath(styleEmoji.emojiId);
                                    }
                                }
                            }
                        }
                        Label {
                            id: styleLabel
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.paddingSmall
                            text: modelData.title || modelData.name
                            font.pixelSize: Theme.fontSizeExtraSmall
                            color: styleItem.selected ? panel.accentColor : panel.inkColor
                        }
                    }
                }

                // Originale e risultato
                Rectangle {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * Theme.horizontalPageMargin
                    height: cardColumn.height + 2 * Theme.paddingLarge
                    radius: Theme.paddingLarge
                    color: panel.cardColor

                    Column {
                        id: cardColumn
                        x: Theme.paddingLarge
                        y: Theme.paddingLarge
                        width: parent.width - 2 * Theme.paddingLarge
                        spacing: Theme.paddingMedium

                        Label {
                            //: Editor IA: intestazione del testo scritto dall'utente
                            text: qsTr("Original")
                            font.bold: true
                            font.pixelSize: Theme.fontSizeSmall
                            color: panel.inkColor
                        }
                        Label {
                            width: parent.width
                            text: panel.sourceText
                            wrapMode: Text.Wrap
                            maximumLineCount: panel.sourceExpanded ? 1000 : 1
                            truncationMode: TruncationMode.Elide
                            font.pixelSize: Theme.fontSizeSmall
                            color: panel.inkSecondaryColor
                            MouseArea {
                                anchors.fill: parent
                                onClicked: panel.sourceExpanded = !panel.sourceExpanded
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: Theme.rgba(panel.inkColor, 0.15)
                        }

                        // Lingua di arrivo (Traduci) e «con emoji» (Traduci, Stile)
                        Item {
                            width: parent.width
                            height: Math.max(languageButton.height, emojiSwitch.height)
                            visible: panel.mode !== "fix"
                            BackgroundItem {
                                id: languageButton
                                visible: panel.mode === "translate"
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: languageLabel.implicitWidth + Theme.paddingMedium
                                height: Theme.itemSizeExtraSmall
                                onClicked: languageMenu.visible = !languageMenu.visible
                                Label {
                                    id: languageLabel
                                    anchors.verticalCenter: parent.verticalCenter
                                    //: Editor IA: lingua di arrivo della traduzione, %1 = nome della lingua
                                    text: qsTr("To %1").arg("<b><font color=\"" + String(panel.accentColor) + "\">" + panel.languageName(panel.targetLanguage) + " ⌄</font></b>")
                                    textFormat: Text.StyledText
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: panel.inkColor
                                }
                            }
                            Label {
                                visible: panel.mode === "style"
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                //: Editor IA: intestazione del testo prodotto dall'intelligenza artificiale
                                text: qsTr("Result")
                                font.bold: true
                                font.pixelSize: Theme.fontSizeSmall
                                color: panel.inkColor
                            }
                            TextSwitch {
                                id: emojiSwitch
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width * 0.55
                                //: Editor IA: interruttore per far aggiungere emoji al testo
                                text: qsTr("with emoji")
                                checked: panel.addEmojis
                                automaticCheck: false
                                onClicked: {
                                    panel.addEmojis = !panel.addEmojis;
                                    panel.run();
                                }
                            }
                        }

                        // Scelta della lingua
                        Flow {
                            id: languageMenu
                            visible: false
                            width: parent.width
                            spacing: Theme.paddingSmall
                            Repeater {
                                model: panel.languages
                                delegate: BackgroundItem {
                                    width: langItemLabel.implicitWidth + 2 * Theme.paddingMedium
                                    height: Theme.itemSizeExtraSmall
                                    onClicked: {
                                        languageMenu.visible = false;
                                        if (panel.targetLanguage !== modelData.code) {
                                            panel.targetLanguage = modelData.code;
                                            panel.run();
                                        }
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: height / 2
                                        color: panel.targetLanguage === modelData.code ? Theme.rgba(panel.accentColor, 0.25) : Theme.rgba(panel.inkColor, 0.08)
                                    }
                                    Label {
                                        id: langItemLabel
                                        anchors.centerIn: parent
                                        text: modelData.name
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: panel.inkColor
                                    }
                                }
                            }
                        }

                        Label {
                            visible: panel.mode === "fix"
                            text: qsTr("Result")
                            font.bold: true
                            font.pixelSize: Theme.fontSizeSmall
                            color: panel.inkColor
                        }

                        BusyIndicator {
                            anchors.horizontalCenter: parent.horizontalCenter
                            size: BusyIndicatorSize.Small
                            running: panel.busy
                            visible: panel.busy
                        }

                        Item {
                            width: parent.width
                            height: resultLabel.height
                            visible: !panel.busy && panel.resultText !== ""
                            Label {
                                id: resultLabel
                                width: parent.width - copyButton.width - Theme.paddingSmall
                                // Emoji come immagini Twemoji, come nei messaggi della chat.
                                text: Emoji.emojify(panel.resultRich !== "" ? panel.resultRich : panel.escapeHtml(panel.resultText), font.pixelSize)
                                textFormat: Text.StyledText
                                wrapMode: Text.Wrap
                                font.pixelSize: Theme.fontSizeMedium
                                color: panel.inkColor
                            }
                            IconButton {
                                id: copyButton
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                icon.source: "image://theme/icon-m-clipboard"
                                onClicked: {
                                    Clipboard.text = panel.resultText;
                                    appNotification.show(qsTr("Copied to clipboard"));
                                }
                            }
                        }
                    }
                }

                // «Always use in this chat», come su Telegram Android
                Rectangle {
                    visible: panel.chatId !== ""
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * Theme.horizontalPageMargin
                    height: alwaysSwitch.height
                    radius: Theme.paddingLarge
                    color: panel.cardColor
                    TextSwitch {
                        id: alwaysSwitch
                        width: parent.width
                        //: Editor IA: interruttore per riscrivere cosi' ogni messaggio inviato in questa chat
                        text: qsTr("Always use in this chat")
                        description: "→ " + panel.choiceLabel
                        checked: panel.alwaysOn
                        automaticCheck: false
                        onClicked: {
                            if (!panel.alwaysOn && (panel.mode !== "translate" || panel.addEmojis) && !appWindow.requirePremium()) {
                                return;
                            }
                            panel.alwaysOn = !panel.alwaysOn;
                            appSettings.setAiEditorChatRule(panel.chatId, panel.alwaysOn ? JSON.stringify(panel.currentRule()) : "");
                        }
                    }
                }
                Label {
                    visible: panel.chatId !== ""
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * Theme.horizontalPageMargin
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: panel.inkSecondaryColor
                    //: Editor IA: spiegazione sotto «Always use in this chat»
                    text: qsTr("Every message you send in this chat will be rewritten with these settings.")
                }

                // Applica e invia
                Item {
                    width: parent.width
                    height: Theme.itemSizeLarge
                    Button {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.horizontalPageMargin
                        anchors.right: sendAiButton.left
                        anchors.rightMargin: Theme.paddingMedium
                        anchors.verticalCenter: parent.verticalCenter
                        //: Editor IA: sostituisce il testo del messaggio col risultato
                        text: qsTr("Apply")
                        enabled: !panel.busy && panel.resultText !== ""
                        onClicked: {
                            var t = panel.resultText;
                            panel.close();
                            panel.applied(t);
                        }
                    }
                    IconButton {
                        id: sendAiButton
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.horizontalPageMargin
                        anchors.verticalCenter: parent.verticalCenter
                        icon.source: "image://theme/icon-m-send"
                        enabled: !panel.busy && panel.resultText !== ""
                        onClicked: {
                            var t = panel.resultText;
                            panel.close();
                            panel.sendRequested(t);
                        }
                    }
                }
            }
        }
    }

    // Menu della pressione prolungata sugli stili (sopra al pannello).
    NeonMenuOverlay {
        id: styleMenu
    }
}
