/*
    Copyright (C) 2020 Sebastian J. Wolf and other contributors
    Forked in 2026 by RootGPT

    This file is part of RooTelegram, a fork of the Fernschreiber project
    (https://github.com/Wunderfitz/harbour-fernschreiber), which is
    licensed under the GNU General Public License v3.0. The original
    license is available at:
    https://github.com/Wunderfitz/harbour-fernschreiber/blob/master/LICENSE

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
import QtMultimedia 5.6
import Sailfish.Silica 1.0
import QtGraphicalEffects 1.0
import Sailfish.Pickers 1.0
import Nemo.Thumbnailer 1.0
import WerkWolf.RooTelegram 1.0
import "../components"
import "../js/debug.js" as Debug
import "../js/twemoji.js" as Emoji
import "../js/functions.js" as Functions
import "../js/albumlayout.js" as AlbumLayout

Page {
    id: chatPage
    allowedOrientations: Orientation.All
    // Uno swipe durante la registrazione o l'ascolto di un vocale o videomessaggio lo butterebbe via.
    readonly property bool recordingMessage: videoNoteOverlay.visible || (messageRecorder.visible && messageRecorder.phase !== "")
    backNavigation: !stickerPickerLoader.active && !recordingMessage
    forwardNavigation: _belowTop && !recordingMessage

    // Tema Neon (cyberpunk) vs Silica base. In Silica niente glow/corsivo/sfondo neon.
    readonly property bool neon: appSettings.useNeonTheme
    // Tema Barbara (vetro ciano, palette propria chiara/scura). Vedi BarbaraTheme.qml.
    readonly property bool barbara: BarbaraTheme.active
    // Tema Classic (variante di Barbara): composer a pillola col globo della
    // traduzione a sinistra e il tasto invio tondo blu a destra.
    readonly property bool classic: BarbaraTheme.classic

    // 4.1 #7: i tondi della riga di formattazione (✦Ai, M, ‖, S, U, I, B) avevano il
    // fondo trasparente e solo un bordo al 40%: sopra uno sfondo con foto sparivano
    // (screenshot dell'utente). Ora un disco pieno semitrasparente del colore del tema,
    // come i fumetti, e l'inchiostro del tema (in Classic chiaro primaryColor era bianco).
    readonly property color formatButtonFill: chatPage.neon ? Qt.rgba(0.10, 0.04, 0, 0.78)
                                            : (BarbaraTheme.active ? Theme.rgba(BarbaraTheme.panel, 0.9)
                                                                   : Theme.rgba(Theme.highlightDimmerColor, 0.85))
    readonly property color formatButtonInk: BarbaraTheme.active ? BarbaraTheme.ink : Theme.primaryColor

    // Traduzione in inglese del testo del composer (globo). Condivisa dal globo
    // della riga formato e da quello dentro la pillola del tema Classic.
    function translateComposerToEnglish() {
        if (newMessageColumn.translatingInput) {
            return;
        }
        // ⛔ Come in sendMessage(): prima si conferma la parola ancora in
        // COMPOSIZIONE nell'IME, che non sta nel documento letto da composerText().
        // Senza questa riga, con UNA parola scritta il composer risultava vuoto
        // (toast «Prima scrivi il messaggio» col testo ben visibile) e, con più
        // parole, l'ultima restava fuori dalla traduzione.
        if (Qt.inputMethod) {
            Qt.inputMethod.commit();
        }
        if (composerText().length > 0) {
            newMessageColumn.translatingInput = true
            newMessageColumn.originalInputText = composerText()
            tdLibWrapper.translateText(composerText(), chatPage.translateOutgoingLanguage)
        } else {
            appNotification.show(qsTr("Type your message first, then tap this button to translate it to English!"))
        }
    }

    // 4.1 #6: il pulsante AI del composer (al posto del globo) apre l'Editor IA sul
    // testo scritto. La vecchia traduzione diretta in inglese ora e' la scheda Traduci.
    function openAiEditor() {
        // Come in sendMessage(): la parola ancora in composizione nell'IME non e' nel documento.
        if (Qt.inputMethod) {
            Qt.inputMethod.commit();
        }
        var text = composerText();
        if (text.trim().length === 0) {
            //: Toccato il pulsante AI del composer senza aver scritto nulla
            appNotification.show(qsTr("Type your message first, then tap this button to edit it with AI."));
            return;
        }
        aiEditorPanel.open(text, chatPage.translateOutgoingLanguage, chatInformation.id);
    }

    // ===== 4.1 #2: «Traduci la chat» (barra come su Telegram per Android) =====
    // TDLib dice se la traduzione va proposta (chat.is_translatable = permesso del
    // server E Premium) ma non in che lingua sono i messaggi: Android la riconosce sul
    // telefono. Qui un riconoscimento semplice dalle parole piu' comuni delle lingue
    // dell'app, sugli ultimi messaggi ricevuti: se sono gia' nella lingua del telefono
    // la barra non compare (niente «traduci l'italiano in italiano»).
    Timer {
        id: chatTranslateDetectTimer
        interval: 800
        onTriggered: chatPage.refreshChatTranslateSuggestion()
    }
    property bool chatTranslateOn: false
    property bool chatTranslateHidden: false
    property string chatTranslateSource: ""     // lingua riconosciuta dei messaggi
    property bool chatTranslateSuggested: false
    property string chatTranslateTarget: translateTargetLanguage
    property var chatTranslations: ({})         // id messaggio -> testo tradotto
    property var chatTranslationsPending: ({})
    property int chatTranslationsVersion: 0
    // chatTranslateForced: richiesta esplicita dal menu «Traduci» (chatInformation puo'
    // ancora dire is_translatable=false finche' non arriva l'aggiornamento).
    property bool chatTranslateForced: false
    readonly property bool chatTranslateBarVisible: (!!(chatInformation && chatInformation.is_translatable) || chatTranslateForced)
                                                    && !chatTranslateHidden && (chatTranslateSuggested || chatTranslateOn)

    readonly property var chatLanguageWords: ({
        "it": ["il","lo","gli","che","di","non","per","una","sono","con","anche","come","questo","questa","ho","hai","perché","perche","ma","mi","ti","del","della","nel","è","molto","grazie","ciao"],
        "en": ["the","and","is","are","you","to","of","that","this","for","with","have","not","what","was","my","but","it's","i'm","just","thanks","from","they","will","can"],
        "de": ["der","die","das","und","ist","nicht","ich","du","ein","eine","mit","auf","zu","es","wir","auch","aber","danke","ja","nein","sind","oder"],
        "fr": ["le","les","et","est","je","tu","pas","une","des","que","qui","pour","avec","dans","ce","vous","merci","mais","sur","sont","c'est"],
        "es": ["el","los","las","y","es","que","de","en","un","una","por","con","para","pero","gracias","muy","está","yo","como","más"],
        "pl": ["się","nie","jest","że","na","to","jak","co","ale","tak","dla","już","czy","mnie","dziękuję","bardzo"],
        "sk": ["je","sa","že","nie","som","ako","ale","aj","so","pre","už","ďakujem","veľmi","alebo","sme"],
        "ru": ["и","в","не","на","что","я","ты","это","как","с","но","он","она","мы","спасибо","да","нет","так","всё","все"]
    })
    function detectLanguage(text) {
        if (!text) return "";
        var words = text.toLowerCase().replace(/[.,!?;:()"«»“”…]/g, " ").split(/\s+/);
        var best = "", bestScore = 0, second = 0;
        for (var lang in chatLanguageWords) {
            var list = chatLanguageWords[lang], score = 0;
            for (var i = 0; i < words.length; i++) {
                if (words[i] !== "" && list.indexOf(words[i]) !== -1) score++;
            }
            if (score > bestScore) { second = bestScore; bestScore = score; best = lang; }
            else if (score > second) { second = score; }
        }
        return (bestScore >= 2 && bestScore > second) ? best : "";
    }
    function messagePlainText(message) {
        if (!message || !message.content) return "";
        if (message.content.text && message.content.text.text) return message.content.text.text;
        if (message.content.caption && message.content.caption.text) return message.content.caption.text;
        return "";
    }
    function refreshChatTranslateSuggestion() {
        if (!chatInformation || !chatInformation.is_translatable) {
            chatTranslateSuggested = false;
            return;
        }
        var counts = {}, recognised = 0, n = chatModel.rowCount();
        for (var i = n - 1; i >= 0 && i >= n - 40; i--) {
            var m = chatModel.getMessage(i);
            if (!m || m.is_outgoing) continue;
            var lang = detectLanguage(messagePlainText(m));
            if (lang === "") continue;
            counts[lang] = (counts[lang] || 0) + 1;
            recognised++;
        }
        var top = "", topCount = 0;
        for (var l in counts) {
            if (counts[l] > topCount) { top = l; topCount = counts[l]; }
        }
        // Proposta se almeno 3 messaggi riconosciuti e la lingua piu' frequente non e'
        // quella in cui si traduce.
        chatTranslateSuggested = recognised >= 3 && top !== "" && top !== chatTranslateTarget;
        if (!chatTranslateOn) {
            chatTranslateSource = chatTranslateSuggested ? top : "";
        }
    }
    // Il formattedText tradotto (con le entita'), o null.
    function chatTranslationFor(messageId, version) {
        var t = chatTranslations[String(messageId)];
        return t ? t : null;
    }
    function requestChatTranslation(message) {
        var key = String(message.id);
        if (chatTranslations[key] || chatTranslationsPending[key]) return;
        chatTranslationsPending[key] = true;
        tdLibWrapper.translateChatMessage(chatInformation.id, message.id, chatTranslateTarget);
    }
    function setChatTranslateOn(on) {
        chatTranslateOn = on;
    }
    function forceChatTranslation() {
        if (!chatInformation.is_translatable) {
            // Annulla un «Nascondi» precedente (salvato sull'account).
            tdLibWrapper.toggleChatIsTranslatable(chatInformation.id, true);
        }
        chatTranslateForced = true;
        chatTranslateHidden = false;
        chatTranslateOn = true;
    }
    function setChatTranslateTarget(code) {
        if (code === chatTranslateTarget) return;
        chatTranslateTarget = code;
        chatTranslations = ({});
        chatTranslationsPending = ({});
        chatTranslationsVersion++;
        chatTranslateOn = true;
    }
    //: Nomi delle lingue nella lingua dell'app (barra «Traduci in …» della chat)
    function languageDisplayName(code) {
        switch (code) {
        case "it": return qsTr("Italian");
        case "en": return qsTr("English");
        case "de": return qsTr("German");
        case "fr": return qsTr("French");
        case "es": return qsTr("Spanish");
        case "pt": return qsTr("Portuguese");
        case "pl": return qsTr("Polish");
        case "sk": return qsTr("Slovak");
        case "ru": return qsTr("Russian");
        case "uk": return qsTr("Ukrainian");
        case "nl": return qsTr("Dutch");
        default: return code;
        }
    }
    function openChatTranslateSettings() {
        var actions = [];
        var codes = ["it", "en", "de", "fr", "es", "pt", "pl", "sk", "ru", "uk", "nl"];
        for (var i = 0; i < codes.length; i++) {
            (function(code) {
                if (code === chatTranslateTarget) return;
                actions.push({
                    //: Menu della barra di traduzione: traduci la chat in un'altra lingua
                    text: qsTr("Translate to %1").arg(languageDisplayName(code)),
                    callback: function() { chatPage.setChatTranslateTarget(code); }
                });
            })(codes[i]);
        }
        actions.push({
            //: Menu della barra di traduzione: non proporre piu' la traduzione in questa chat (salvato sull'account)
            text: qsTr("Hide translation bar in this chat"),
            destructive: true,
            callback: function() {
                chatPage.chatTranslateHidden = true;
                chatPage.chatTranslateForced = false;
                chatPage.chatTranslateOn = false;
                tdLibWrapper.toggleChatIsTranslatable(chatInformation.id, false);
            }
        });
        messageNeonMenu.open(actions);
    }
    Connections {
        target: tdLibWrapper
        onChatMessageTranslated: {
            if (chatId !== chatPage.chatInformation.id) return;
            var key = String(messageId);
            delete chatPage.chatTranslationsPending[key];
            if (formattedText && formattedText.text && formattedText.text !== "") {
                chatPage.chatTranslations[key] = formattedText;
                chatPage.chatTranslationsVersion++;
            }
        }
    }

    // 4.1 #6, «Always use in this chat»: con la regola attiva il testo passa dall'AI e
    // parte riscritto. Se l'AI fallisce il messaggio NON parte e resta nel composer.
    property string aiRuleJson: ""
    function refreshAiRule() {
        aiRuleJson = chatInformation && chatInformation.id ? appSettings.aiEditorChatRule(chatInformation.id) : "";
    }
    property bool aiRewriteBypass: false
    property string aiAutoId: ""
    property string aiAutoTranslateLanguage: ""
    property var aiAutoSendDate: undefined
    property string aiAutoOriginal: ""
    property int aiAutoCounter: 0
    function aiRewriteThenSend(ruleJson, text, sendDate) {
        var rule;
        try { rule = JSON.parse(ruleJson); } catch (e) { return false; }
        if (aiAutoId !== "" || aiAutoTranslateLanguage !== "") {
            return true;   // riscrittura gia' in corso: niente doppio invio
        }
        aiAutoSendDate = sendDate;
        // Chi chiama (tasto invio, Invio) svuota il composer appena sendMessage()
        // ritorna: se l'AI fallisce il testo si rimette qui, non va perso.
        aiAutoOriginal = text;
        aiAutoCounter++;
        var id = "aiauto" + aiAutoCounter;
        if (rule.mode === "translate" && !rule.emoji) {
            aiAutoTranslateLanguage = rule.language || "en";
            tdLibWrapper.translateText(text, aiAutoTranslateLanguage);
        } else {
            if (!appWindow.requirePremium()) {
                // Premium scaduto dopo aver acceso la regola: si invia il testo cosi'
                // com'e' (l'avviso Premium e' gia' a schermo) invece di perderlo.
                aiAutoOriginal = "";
                return false;
            }
            aiAutoId = id;
            if (rule.mode === "fix") {
                tdLibWrapper.fixTextWithAi(id, text);
            } else if (rule.mode === "style") {
                tdLibWrapper.composeTextWithAi(id, text, "", rule.style || "", !!rule.emoji);
            } else {
                tdLibWrapper.composeTextWithAi(id, text, rule.language || "en", "", true);
            }
        }
        //: Invio con «Always use in this chat» attivo: l'AI sta riscrivendo il messaggio
        appNotification.show(qsTr("Rewriting your message with AI…"));
        return true;
    }
    function aiAutoFinish(text) {
        aiAutoId = "";
        aiAutoTranslateLanguage = "";
        if (!text || text.trim() === "") {
            //: L'AI non ha restituito testo: il messaggio non e' stato inviato
            appNotification.show(qsTr("The AI couldn't rewrite the message: it wasn't sent."));
            aiAutoRestore();
            return;
        }
        // Quel che l'utente ha scritto nel frattempo non si perde: si rimette dopo l'invio.
        var typedMeanwhile = composerText();
        setComposerText(text);
        aiRewriteBypass = true;
        sendMessage(aiAutoSendDate);
        setComposerText(typedMeanwhile);
        aiAutoOriginal = "";
    }
    function aiAutoRestore() {
        if (aiAutoOriginal !== "" && composerText().trim() === "") {
            setComposerText(aiAutoOriginal);
        }
        aiAutoOriginal = "";
    }
    Connections {
        target: tdLibWrapper
        onAiTextComposed: {
            if (chatPage.aiAutoId !== "" && requestId === chatPage.aiAutoId) chatPage.aiAutoFinish(text);
        }
        onAiTextFixed: {
            if (chatPage.aiAutoId !== "" && requestId === chatPage.aiAutoId) chatPage.aiAutoFinish(fixedText.text ? fixedText.text.text : "");
        }
        onTextTranslated: {
            if (chatPage.aiAutoTranslateLanguage !== "" && toLanguageCode === chatPage.aiAutoTranslateLanguage) {
                chatPage.aiAutoFinish(chatPage.translatedHtmlToComposerMarkdown(translatedText));
            }
        }
        onErrorReceived: {
            if ((chatPage.aiAutoId !== "" && (extra === "aiCompose:" + chatPage.aiAutoId || extra === "aiFix:" + chatPage.aiAutoId))
                    || (chatPage.aiAutoTranslateLanguage !== "" && extra === "translateText:" + chatPage.aiAutoTranslateLanguage)) {
                chatPage.aiAutoId = "";
                chatPage.aiAutoTranslateLanguage = "";
                chatPage.aiAutoRestore();
                if (!/PREMIUM.*REQUIRED/.test(message)) {
                    appNotification.show(qsTr("The AI couldn't rewrite the message: it wasn't sent."));
                }
            }
        }
    }

    // Sfondo a circuiti elettrici blu (#19), tenue, dietro la conversazione.
    CircuitBackground {}
    // Sfondo del tema Barbara: superficie propria + reticolo tenue.
    BarbaraBackground {
        chat: true
        chatBackground: chatPage.classicChatBackground
    }
    // Classic: sfondo di QUESTA chat su Telegram (chatBackground), tenuto
    // aggiornato da updateChatBackground; null = sfondo predefinito dell'account.
    property var classicChatBackground: (chatInformation && chatInformation.background) ? chatInformation.background : null
    Connections {
        target: tdLibWrapper
        onChatBackgroundUpdated: {
            if (chatInformation && String(chatId) === String(chatInformation.id)) {
                chatPage.classicChatBackground = (chatBackground && chatBackground.background) ? chatBackground : null;
            }
        }
    }

    // Misura REALE dell'altezza di riga del testo extra-small: serve a dimensionare
    // il chip "in risposta a" (nome + anteprima = 2 righe) senza tagliarne il fondo.
    FontMetrics {
        id: replyChipFontMetrics
        font.pixelSize: Theme.fontSizeExtraSmall
    }

    property bool loading: true;
    property bool isInitialized: false;
    // Traccia lo stato open/close lato TDLib per non sbilanciare le chiamate:
    // apriamo la chat quando la pagina è visibile e la chiudiamo quando viene
    // coperta/distrutta. Così TDLib tiene "aperta" solo la chat in primo piano e
    // scarica i messaggi delle chat in stack dopo message_unload_delay (anti-RAM).
    property bool chatIsOpen: false;
    function _openChatTracked() {
        if (!chatIsOpen && chatInformation && chatInformation.id) {
            tdLibWrapper.openChat(chatInformation.id);
            chatIsOpen = true;
        }
    }
    function _closeChatTracked() {
        if (chatIsOpen && chatInformation && chatInformation.id) {
            tdLibWrapper.closeChat(chatInformation.id);
            chatIsOpen = false;
            // [2.8.8 STRADA 1] Uscendo dalla chat sfoltiamo la cache media (throttle
            // interno 2min): libera i FileNode dei post scrollati in canali grossi.
            tdLibWrapper.optimizeStorage();
        }
    }
    // NB: `var`, non `int`: in QML `int` è 32-bit e tronca gli user_id Telegram
    // moderni (> 2^31). Con la troncatura `myUserId === sender_id.user_id` falliva
    // sempre per gli utenti con id grande → isOwnMessage sempre falso → spariva
    // "Modifica Messaggio" sui propri messaggi (#0 v2.4). Vedi anche chatId come var.
    readonly property var myUserId: tdLibWrapper.getUserInformation().id;
    property var chatInformation;
    // "sta scrivendo…" (#2): chatActionText (override) vs baseStatusText (stato normale).
    property string baseStatusText: ""
    property string chatActionText: ""
    property var secretChatDetails;
    property alias chatPicture: chatPictureThumbnail.photoData
    property bool isPrivateChat: false;
    property bool isSecretChat: false;
    property bool isSecretChatReady: false;
    property bool isBasicGroup: false;
    property bool isSuperGroup: false;
    property bool isChannel: false;
    property bool isDeletedUser: false;
    property bool containsSponsoredMessages: false;
    property var chatPartnerInformation;
    property var botInformation;
    property var chatGroupInformation;
    property int chatOnlineMemberCount: 0;
    property var emojiProposals;
    property bool iterativeInitialization: false;
    property var messageToShow;
    property string messageIdToShow;
    property string messageIdToScrollTo;
    readonly property bool userIsMember: ((isPrivateChat || isSecretChat) && chatInformation["@type"]) || // should be optimized
                                (isBasicGroup || isSuperGroup) && (
                                    (chatGroupInformation.status["@type"] === "chatMemberStatusMember")
                                    || (chatGroupInformation.status["@type"] === "chatMemberStatusAdministrator")
                                    || (chatGroupInformation.status["@type"] === "chatMemberStatusRestricted" && chatGroupInformation.status.is_member)
                                    || (chatGroupInformation.status["@type"] === "chatMemberStatusCreator" && chatGroupInformation.status.is_member)
                                    )
    property var selectedMessages: []
    readonly property bool isSelecting: selectedMessages.length > 0
    // Testo selezionato nel singolo messaggio attivo (popolato dal delegate
    // MessageListViewItem); guida l'icona "copia testo selezionato" nella barra azioni.
    // Composer vuoto: serve alle BINDING, che non possono chiamare una funzione
    // (nessun segnale di notifica => resterebbero ferme al primo valore).
    property bool composerIsEmpty: true
    property string activeSelectedText: ""
    // Offset di inizio della selezione attiva (hint posizione per la quote nativa).
    property int activeSelectedTextPosition: 0
    onSelectedMessagesChanged: {
        // Al cambio della selezione, azzera: il delegate ripopola se c'è una selezione di testo.
        activeSelectedText = "";
        activeSelectedTextPosition = 0;
    }
    readonly property bool canSendMessages: hasSendPrivilege("can_send_basic_messages")
    property bool doSendBotStartMessage
    property string sendBotStartMessageParameter
    property var messageThreadId: 0
    // Messaggi ricevuti: traduci nella lingua di sistema del telefono (per capirli)
    property string translateTargetLanguage: Qt.locale().name.substring(0, 2) || "en"
    // Testo da inviare: traduci sempre in inglese (per i gruppi internazionali)
    property string translateOutgoingLanguage: "en"
    property var topicLastMessageId: 0
    // Ultimo messaggio LETTO del topic: e' l'ancora di apertura (vedi ChatModel).
    property var topicLastReadInboxMessageId: 0
    property var currentTopicInfo: null
    property var pinnedMessagesByThread: ({})
    property var availableReactions
    property var pendingSharedResources: []
    readonly property bool canManageJoinRequests: !!(userIsMember
                                                  && isSuperGroup
                                                  && chatGroupInformation
                                                  && chatGroupInformation.status
                                                  && (chatGroupInformation.status["@type"] === "chatMemberStatusCreator"
                                                      || chatGroupInformation.status.can_invite_users
                                                      || (chatGroupInformation.status.rights && chatGroupInformation.status.rights.can_invite_users)))
    readonly property int pendingJoinRequestsCount: {
        var pendingJoinRequests = (chatInformation && chatInformation.pending_join_requests) ? chatInformation.pending_join_requests : null;
        if (!pendingJoinRequests) {
            return 0;
        }
        var count = Number(pendingJoinRequests.total_count);
        if (isNaN(count) || count < 0) {
            return 0;
        }
        return count;
    }
    readonly property bool showJoinRequestsBanner: canManageJoinRequests
                                                   && pendingJoinRequestsCount > 0
                                                   && chatOverviewItem.visible
                                                   && !chatPage.isSelecting
    signal resetElements()
    signal elementSelected(int elementIndex)
    signal navigatedTo(int targetIndex)

    onMessageThreadIdChanged: {
        resolvePinnedMessageFromCache();
        schedulePinnedMessagesRefresh();
    }

    states: [
        State {
            name: "selectMessages"
            when: isSelecting
            PropertyChanges {
                target: chatNameText
                text: qsTr("Select Messages")
            }
            PropertyChanges {
                target: chatStatusText
                text: qsTr("%Ln messages selected", "number of messages selected", chatPage.selectedMessages.length)
            }
            PropertyChanges {
                target: newMessageTextField
                focus: false
            }
        }

    ]

    function toggleMessageSelection(message) {
        var selectionArray = selectedMessages;
        var foundIndex = -1
        if(selectionArray.length > 0) {
            for(var i = 0; i < selectionArray.length; i += 1) {
                if(selectionArray[i].id === message.id) {
                    foundIndex = i;
                    continue;
                }
            }
        }
        if(foundIndex > -1) {
            selectionArray.splice(foundIndex, 1);
        } else {
            selectionArray.push(message);
        }
        selectedMessages = selectionArray;
    }

    // Cancellazione multipla (#1): in TDLib 1.8.62 le capability (can_be_deleted_*)
    // sono async (getMessageProperties). Raccogliamo le proprietà di tutti i
    // messaggi selezionati, poi mostriamo la scelta "per tutti"/"solo per me" se
    // tutti la supportano, altrimenti cancelliamo diretto. Il Remorse resta.
    property var pendingBatchDelete: null

    // true mentre la live location di QUESTA chat attende il primo fix GPS: mostra
    // la barra "ottengo posizione…" finché il messaggio live non viene inviato.
    property bool liveLocationWaitingFix: false

    function startBatchDelete(messages) {
        startBatchDeleteIds(Functions.getMessagesArrayIds(messages));
    }

    // Vale anche per il singolo messaggio e l'album (menu di MessageListViewItem).
    function startBatchDeleteIds(messageIds) {
        var remaining = {};
        var ids = [];
        for (var i = 0; i < messageIds.length; i++) {
            var id = messageIds[i].toString();
            if (!remaining[id]) {
                remaining[id] = true;
                ids.push(id);
            }
        }
        if (ids.length === 0) {
            return;
        }
        pendingBatchDelete = {
            "chatId": chatInformation.id,
            "ids": ids,
            "count": ids.length,
            "remaining": remaining,
            "pending": ids.length,
            "allForAll": true,
            "allForSelf": true
        };
        for (var j = 0; j < ids.length; j++) {
            tdLibWrapper.getMessageProperties(chatInformation.id, ids[j]);
        }
    }

    function finalizeBatchDeleteIfReady() {
        var b = pendingBatchDelete;
        if (!b || b.pending > 0) {
            return;
        }
        pendingBatchDelete = null;
        var chatId = b.chatId, ids = b.ids, count = b.count;
        var doDelete = function(revoke) {
            Remorse.popupAction(chatPage, qsTr("%Ln Messages deleted", "", count), function() {
                tdLibWrapper.deleteMessages(chatId, ids, revoke);
            });
        };
        if (b.allForAll && b.allForSelf) {
            var dlg = pageStack.push(Qt.resolvedUrl("../components/DeleteMessagesChoiceDialog.qml"), { "count": count });
            dlg.accepted.connect(function() { doDelete(dlg.revoke); });
        } else {
            doDelete(b.allForAll);
        }
    }

    Connections {
        target: tdLibWrapper
        onMessagePropertiesReceived: {
            var b = chatPage.pendingBatchDelete;
            if (!b || chatId !== b.chatId || !b.remaining[messageId]) {
                return;
            }
            delete b.remaining[messageId];
            if (!properties.can_be_deleted_for_all_users) b.allForAll = false;
            if (!properties.can_be_deleted_only_for_self) b.allForSelf = false;
            b.pending--;
            chatPage.finalizeBatchDeleteIfReady();
        }
        onErrorReceived: {
            var b = chatPage.pendingBatchDelete;
            if (!b || !extra || extra.indexOf("messageProperties:" + b.chatId + ":") !== 0) {
                return;
            }
            var mid = extra.split(":")[2];
            if (b.remaining[mid]) {
                delete b.remaining[mid];
                b.allForAll = false;   // in dubbio: niente "per tutti"
                b.pending--;
                chatPage.finalizeBatchDeleteIfReady();
            }
        }
    }

    // #1: modello dei suggerimenti per l'autocomplete delle menzioni @ nei GRUPPI,
    // popolato dai membri REALI della chat (searchChatMembers) invece che da tutti
    // i contatti conosciuti. dynamicRoles serve a conservare photo_small (oggetto
    // file) come variant nel ListModel.
    ListModel {
        id: atMentionSuggestionsModel
        dynamicRoles: true
        // extra dell'ultima richiesta inviata: scartiamo le risposte async di altre
        // chat o di query ormai superate (possono arrivare fuori ordine).
        property string lastExtra: ""
    }

    Connections {
        target: tdLibWrapper
        onChatMembersReceived: {
            if (extra !== atMentionSuggestionsModel.lastExtra) {
                return;
            }
            atMentionSuggestionsModel.clear();
            for (var i = 0; i < members.length; i++) {
                var memberId = members[i].member_id;
                if (!memberId || memberId["@type"] !== "messageSenderUser") {
                    continue;
                }
                var uid = memberId.user_id;
                var userInfo = tdLibWrapper.getUserInformation(uid);
                if (!userInfo) {
                    continue;
                }
                var username = Functions.getPrimaryUsername(userInfo);
                atMentionSuggestionsModel.append({
                    "user_id": uid,
                    "user_name": username,
                    "title": Functions.getUserName(userInfo),
                    "user_handle": "@" + (username !== "" ? username : uid),
                    "photo_small": (userInfo.profile_photo && userInfo.profile_photo.small) ? userInfo.profile_photo.small : undefined
                });
            }
        }
    }

    function updateChatPartnerStatusText() {
        if (chatPage.isSelecting) {
            return
        }
        var statusText = Functions.getChatPartnerStatusText(chatPartnerInformation.status['@type'], chatPartnerInformation.status.was_online);
        if (chatPage.secretChatDetails) {
            var secretChatStatus = Functions.getSecretChatStatus(chatPage.secretChatDetails);
            if (statusText && secretChatStatus) {
                statusText += " - ";
            }
            if (secretChatStatus) {
                statusText += secretChatStatus;
            }
        }
        if (statusText) {
            chatPage.baseStatusText = statusText;
        }
        if (chatPartnerInformation.type['@type'] === "userTypeDeleted") {
            chatNameText.text = qsTr("Deleted User");
            chatPage.isDeletedUser = true;
        }
    }

    function updateGroupStatusText() {
        if (chatPage.isSelecting) {
            return
        }
        if (chatOnlineMemberCount > 0) {
            chatPage.baseStatusText = qsTr("%1, %2", "combination of '[x members], [y online]', which are separate translations")
                .arg(qsTr("%1 members", "", chatGroupInformation.member_count)
                    .arg(Functions.getShortenedCount(chatGroupInformation.member_count)))
                .arg(qsTr("%1 online", "", chatOnlineMemberCount)
                    .arg(Functions.getShortenedCount(chatOnlineMemberCount)));
        } else {
            if (isChannel) {
                chatPage.baseStatusText = qsTr("%1 subscribers", "", chatGroupInformation.member_count).arg(Functions.getShortenedCount(chatGroupInformation.member_count));
            } else {
                chatPage.baseStatusText = qsTr("%1 members", "", chatGroupInformation.member_count).arg(Functions.getShortenedCount(chatGroupInformation.member_count));
            }
        }
        joinLeaveChatMenuItem.text = chatPage.userIsMember ? qsTr("Leave Chat") : qsTr("Join Chat");
    }

    // Testo per l'azione di chat ("sta scrivendo…", #2). Nei gruppi anteponiamo
    // il nome di chi compie l'azione.
    function chatActionToText(userId, action) {
        var who = "";
        if ((chatPage.isBasicGroup || chatPage.isSuperGroup) && userId && userId.toString() !== "0") {
            who = Functions.getUserName(tdLibWrapper.getUserInformation(userId.toString()));
        }
        var verb;
        switch (action) {
        case "chatActionRecordingVoiceNote": verb = qsTr("is recording a voice message"); break;
        case "chatActionRecordingVideoNote": verb = qsTr("is recording a video message"); break;
        case "chatActionRecordingVideo":     verb = qsTr("is recording a video"); break;
        case "chatActionUploadingVoiceNote": verb = qsTr("is sending a voice message"); break;
        case "chatActionUploadingVideoNote": verb = qsTr("is sending a video message"); break;
        case "chatActionUploadingVideo":     verb = qsTr("is sending a video"); break;
        case "chatActionUploadingPhoto":     verb = qsTr("is sending a photo"); break;
        case "chatActionUploadingDocument":  verb = qsTr("is sending a file"); break;
        case "chatActionChoosingSticker":    verb = qsTr("is choosing a sticker"); break;
        case "chatActionChoosingLocation":   verb = qsTr("is choosing a location"); break;
        case "chatActionChoosingContact":    verb = qsTr("is choosing a contact"); break;
        default:                             verb = qsTr("is typing…"); break;
        }
        return who !== "" ? (who + " " + verb) : verb;
    }

    Timer {
        id: chatActionClearTimer
        interval: 6000
        onTriggered: chatPage.chatActionText = ""
    }

    // #17: invio della NOSTRA azione "sta scrivendo" mentre digitiamo. Throttle a
    // 4s (TDLib vuole il refresh ~ogni 5s) + idle timer che manda "cancel" dopo
    // 5s di inattività. stopTyping() anche all'invio o testo vuoto.
    property bool selfTypingActive: false
    Timer { id: selfTypingThrottle; interval: 4000 }
    Timer { id: selfTypingIdle; interval: 5000; onTriggered: chatPage.stopTyping() }
    function notifyTyping() {
        if (composerText() === "") {
            stopTyping();
            return;
        }
        if (!selfTypingThrottle.running) {
            tdLibWrapper.sendChatAction(chatInformation.id, "chatActionTyping");
            selfTypingActive = true;
            selfTypingThrottle.restart();
        }
        selfTypingIdle.restart();
    }
    function stopTyping() {
        selfTypingThrottle.stop();
        selfTypingIdle.stop();
        if (selfTypingActive) {
            tdLibWrapper.sendChatAction(chatInformation.id, "chatActionCancel");
            selfTypingActive = false;
        }
    }

    Connections {
        target: tdLibWrapper
        onChatActionUpdated: {
            if (chatId !== String(chatInformation.id)) {
                return;
            }
            if (userId && userId.toString() === String(chatPage.myUserId)) {
                return; // ignora le proprie azioni
            }
            if (action === "chatActionCancel") {
                chatPage.chatActionText = "";
                chatActionClearTimer.stop();
            } else {
                chatPage.chatActionText = chatActionToText(userId, action);
                chatActionClearTimer.restart(); // fallback se manca il cancel
            }
        }
    }

    function setPendingJoinRequests(pendingJoinRequests) {
        if (!chatInformation) {
            return;
        }
        var updatedChatInformation = {};
        for (var key in chatInformation) {
            updatedChatInformation[key] = chatInformation[key];
        }
        updatedChatInformation.pending_join_requests = pendingJoinRequests || ({});
        chatInformation = updatedChatInformation;
    }

    function decrementPendingJoinRequestForUser(userId) {
        var pendingJoinRequests = (chatInformation && chatInformation.pending_join_requests) ? chatInformation.pending_join_requests : ({});
        var userIds = pendingJoinRequests.user_ids ? pendingJoinRequests.user_ids.slice(0) : [];
        var processedUserId = Number(userId);
        if (!isNaN(processedUserId) && processedUserId > 0) {
            for (var i = userIds.length - 1; i >= 0; i--) {
                if (Number(userIds[i]) === processedUserId) {
                    userIds.splice(i, 1);
                }
            }
        }
        var totalCount = Number(pendingJoinRequests.total_count);
        if (isNaN(totalCount) || totalCount < 0) {
            totalCount = 0;
        } else if (totalCount > 0) {
            totalCount -= 1;
        }
        if (userIds.length > 0) {
            totalCount = Math.max(totalCount, userIds.length);
        }
        pendingJoinRequests.user_ids = userIds;
        pendingJoinRequests.total_count = totalCount;
        setPendingJoinRequests(pendingJoinRequests);
    }

    function requestPinMessage(message) {
        if (!message || !chatInformation || typeof message.id === "undefined") {
            return;
        }
        if (chatPage.isPrivateChat && !chatPage.isSecretChat
                && chatInformation.id !== chatPage.myUserId) {
            var partnerName = chatPartnerInformation ? Functions.getUserName(chatPartnerInformation) : "";
            var dialog = pageStack.push(Qt.resolvedUrl("PinScopeDialog.qml"), {
                "partnerName": partnerName
            });
            dialog.accepted.connect(function() {
                tdLibWrapper.pinMessage(chatInformation.id, message.id, false, dialog.selectedScope === "self");
            });
            return;
        }
        tdLibWrapper.pinMessage(chatInformation.id, message.id, false, false);
    }

    function openJoinRequestsPage() {
        if (!chatInformation || !chatInformation.id) {
            return;
        }
        pageStack.push(Qt.resolvedUrl("../pages/ChatJoinRequestsPage.qml"), {
            "chatId": chatInformation.id,
            "chatTitle": chatInformation.title
        });
    }

    function refreshChatInformationFromModel() {
        var previousPendingJoinRequests = chatInformation ? chatInformation.pending_join_requests : null;
        var latestChatInformation = chatModel.getChatInformation();
        if (!latestChatInformation) {
            return;
        }
        chatInformation = latestChatInformation;
        if ((!chatInformation.pending_join_requests || typeof chatInformation.pending_join_requests.total_count === "undefined") && previousPendingJoinRequests) {
            var updatedChatInformation = {};
            for (var key in chatInformation) {
                updatedChatInformation[key] = chatInformation[key];
            }
            updatedChatInformation.pending_join_requests = previousPendingJoinRequests;
            chatInformation = updatedChatInformation;
        }
    }

    function initializePage() {
        Debug.log("[ChatPage] Initializing chat page...");
        chatView.currentIndex = -1;
        chatView.lastReadSentIndex = -1;
        var chatType = chatInformation.type['@type'];
        isPrivateChat = chatType === "chatTypePrivate";
        isSecretChat = chatType === "chatTypeSecret";
        isBasicGroup = ( chatType === "chatTypeBasicGroup" );
        isSuperGroup = ( chatType === "chatTypeSupergroup" );
        if (isPrivateChat || isSecretChat) {
            chatPartnerInformation = tdLibWrapper.getUserInformation(chatInformation.type.user_id);
            updateChatPartnerStatusText();
            if (isSecretChat) {
                tdLibWrapper.getSecretChat(chatInformation.type.secret_chat_id);
            }
            if(chatPartnerInformation.type["@type"] === "userTypeBot") {
                tdLibWrapper.getUserFullInfo(chatPartnerInformation.id)
            }
        }
        else if (isBasicGroup) {
            chatGroupInformation = tdLibWrapper.getBasicGroup(chatInformation.type.basic_group_id);
            updateGroupStatusText();
        }
        else if (isSuperGroup) {
            chatGroupInformation = tdLibWrapper.getSuperGroup(chatInformation.type.supergroup_id);
            isChannel = chatGroupInformation.is_channel;
            updateGroupStatusText();
        }
        if (stickerManager.needsReload()) {
            Debug.log("[ChatPage] Recent stickers will be reloaded!");
            tdLibWrapper.getRecentStickers();
            stickerManager.setNeedsReload(false);
        }
        chatPage.pinnedMessagesByThread = ({});
        pinnedMessageItem.pinnedMessages = [];
        pinnedMessageItem.pinnedMessage = undefined;
        tdLibWrapper.getChatPinnedMessage(chatInformation.id);
        schedulePinnedMessagesRefresh();
        tdLibWrapper.toggleChatIsMarkedAsUnread(chatInformation.id, false);
        availableReactions = tdLibWrapper.getChatReactions(chatInformation.id);
        var cachedChatInformation = tdLibWrapper.getChat(chatInformation.id.toString());
        if (cachedChatInformation && cachedChatInformation.pending_join_requests) {
            setPendingJoinRequests(cachedChatInformation.pending_join_requests);
        }
        // Verifica autoritativa via TDLib: se la cache mostra richieste
        // pendenti ma sono state già evase da un altro client, il banner
        // resterebbe visibile a vuoto. Il timer dà un istante al resto
        // dell'init prima di interrogare TDLib.
        joinRequestsVerifyTimer.restart();
    }

    Timer {
        id: joinRequestsVerifyTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (!chatInformation || !chatInformation.id) {
                return;
            }
            if (!chatPage.canManageJoinRequests) {
                return;
            }
            if (chatPage.pendingJoinRequestsCount <= 0) {
                return;
            }
            tdLibWrapper.getChatJoinRequests(chatInformation.id, "", "", ({}), 1);
        }
    }

    function getMessageStatusText(message, listItemIndex, lastReadSentIndex, useElapsed) {
        Debug.log("Last read sent index: " + lastReadSentIndex);
        var messageStatusSuffix = "";
        if(!message) {
            return "";
        }

        if (message['@type'] === "sponsoredMessage") {
            return qsTr("Sponsored Message");
        }

        if (message.edit_date > 0) {
            messageStatusSuffix += " - " + qsTr("edited");
        }

        if (chatPage.myUserId === message.sender_id.user_id) {
            // Pallini colorati di stato (#12): verde=letto, blu=consegnato,
            // arancione=in invio, rosso=non recapitato.
            messageStatusSuffix += "&nbsp;&nbsp;"
            if (listItemIndex <= lastReadSentIndex) {
                // Read by other party
                messageStatusSuffix += "<font color=\"#4caf50\">●</font>";
            } else {
                // Not yet read by other party
                if (message.sending_state) {
                    if (message.sending_state['@type'] === "messageSendingStatePending") {
                        messageStatusSuffix += "<font color=\"#ff9800\">●</font>";
                    } else {
                        // Sending failed...
                        messageStatusSuffix += "<font color=\"#f44336\">●</font>";
                    }
                } else {
                    messageStatusSuffix += "<font color=\"#2196f3\">●</font>";
                }
            }
        }
        return ( useElapsed ? Functions.getDateTimeElapsed(message.date) : Functions.getDateTimeTranslated(message.date) ) + messageStatusSuffix;
    }

    function clearAttachmentPreviewRow() {
        attachmentPreviewRow.isPicture = false;
        attachmentPreviewRow.isVideo = false;
        attachmentPreviewRow.isAnimation = false;
        attachmentPreviewRow.isDocument = false;
        attachmentPreviewRow.isLocation = false;
        attachmentPreviewRow.fileProperties = null;
        attachmentPreviewRow.locationData = null;
        attachmentPreviewRow.attachmentDescription = "";
        attachmentPreviewRow.imagePaths = [];
        rootelegramUtils.stopGeoLocationUpdates();
    }

    function controlSendButton() {
        // ⭐ composerLiveText(), NON composerText(): finche' la parola e' in
        // COMPOSIZIONE nell'IME non sta nel documento, e il tasto si credeva vuoto
        // (opacita' 0.4 e primo tocco ignorato). Difetto riscontrato il 2026-09-17:
        // per inviare UNA parola sola servivano due tocchi — il primo chiudeva la
        // tastiera, confermando la composizione, e solo allora il tasto si accendeva.
        var hasContent = composerLiveText().length !== 0
                || attachmentPreviewRow.isPicture
                || attachmentPreviewRow.isDocument
                || attachmentPreviewRow.isVideo
                || attachmentPreviewRow.isAnimation
                || attachmentPreviewRow.isLocation;
        // Manteniamo il bottone sempre enabled per intercettare il long-press
        // (apertura ScheduleMessageDialog per gestire scheduled esistenti),
        // ma riduciamo l'opacità a 0.4 quando vuoto come visual feedback.
        newMessageSendButton.enabled = true;
        newMessageSendButton.opacity = hasContent ? 1.0 : 0.4;
        newMessageSendButton.hasContent = hasContent;
    }

    // Citazione nativa (#2): se l'utente ha quotato una porzione, la passa al wrapper come
    // stato one-shot, iniettato nel prossimo inputMessageReplyToMessage (qualunque tipo di
    // messaggio). Altrimenti azzera eventuali residui.
    function prepareReplyQuote() {
        if (newMessageColumn.replyToMessageId !== "0" && newMessageColumn.replyQuoteText.length > 0) {
            tdLibWrapper.setPendingReplyQuote(newMessageColumn.replyQuoteText, newMessageColumn.replyQuotePosition);
        } else {
            tdLibWrapper.setPendingReplyQuote("", -1);
        }
    }

    // Videomessaggio: si sceglie la fotocamera (frontali per prime) e la registrazione parte.
    function chooseVideoNoteCamera() {
        if (!appSettings.isPermissionGranted("camera")) {
            appNotification.show(qsTr("Camera is turned off in RooTelegram settings."));
            return;
        }
        if (!appSettings.isPermissionGranted("microphone")) {
            appNotification.show(qsTr("Microphone is turned off in RooTelegram settings."));
            return;
        }
        var cameras = QtMultimedia.availableCameras;
        if (cameras.length === 0) {
            // Qt riempie l'elenco solo dopo che e' esistito un oggetto Camera.
            var probe = cameraProbeComponent.createObject(chatPage);
            cameras = QtMultimedia.availableCameras;
            probe.destroy();
        }
        var sorted = [];
        var i;
        for (i = 0; i < cameras.length; i++) {
            if (cameras[i].position === Camera.FrontFace) sorted.push(cameras[i]);
        }
        for (i = 0; i < cameras.length; i++) {
            if (cameras[i].position !== Camera.FrontFace) sorted.push(cameras[i]);
        }
        if (sorted.length === 0) {
            //: Videomessaggio: il telefono non ha fotocamere utilizzabili
            appNotification.show(qsTr("No camera available."));
            return;
        }
        if (newMessageTextField.focus) {
            newMessageTextField.focus = false;
        }
        if (sorted.length === 1) {
            videoNoteOverlay.open(sorted[0]);
            return;
        }
        var fronts = 0, backs = 0;
        messageNeonMenu.open(sorted.map(function(camera) {
            var isFront = camera.position === Camera.FrontFace;
            var number = isFront ? ++fronts : ++backs;
            //: Scelta della fotocamera per un videomessaggio
            var name = isFront ? qsTr("Front camera") : qsTr("Rear camera");
            return {
                text: number > 1 ? name + " " + number : name,
                callback: function() { videoNoteOverlay.open(camera); }
            };
        }));
    }

    function sendMessage(sendDate) {
        // ⛔ PRIMA DI TUTTO: conferma la parola ancora in COMPOSIZIONE nell'IME.
        // composerText() legge il DOCUMENTO, e durante la digitazione le lettere
        // non ci sono ancora (vedi il commento di composerLiveText()). Senza questa
        // riga si invia solo cio' che era gia' confermato e il resto RESTA nel
        // composer: difetto reale riscontrato il 2026-09-17 — "yrs" corretto in
        // "yes" partiva come "y", con "es" rimasta nel campo; premere spazio prima
        // dell'invio lo mascherava, perche' lo spazio conferma la composizione.
        if (Qt.inputMethod) {
            Qt.inputMethod.commit();
        }
        // La posizione è ancora in fase di rilevamento: non c'è un fix da inviare
        // (locationData null → invio fallirebbe). Avvisa e attendi il fix.
        if (attachmentPreviewRow.isLocation && !attachmentPreviewRow.locationData) {
            appNotification.show(qsTr("Still obtaining your position, please wait…"));
            return;
        }
        // 4.1 #6: «Always use in this chat» (solo testo nuovo: niente modifiche ne' allegati).
        if (aiRewriteBypass) {
            aiRewriteBypass = false;
        } else if (newMessageColumn.editMessageId === "0" && !attachmentPreviewRow.visible) {
            var aiRule = appSettings.aiEditorChatRule(chatInformation.id);
            var aiText = composerText();
            if (aiRule !== "" && aiText.trim() !== "" && aiRewriteThenSend(aiRule, aiText, sendDate)) {
                return;
            }
        }
        chatPage.stopTyping();   // #17: ferma "sta scrivendo" all'invio
        var messageEntities = getComposerEntitiesForSend();
        tdLibWrapper.setPendingScheduledSendDate(sendDate ? Math.floor(sendDate) : 0);
        if (newMessageColumn.editMessageId !== "0") {
            if (newMessageColumn.editMessageIsMedia) {
                // Foto/video/animazione/audio/documento/vocale: si modifica la
                // didascalia (editMessageCaption), non il testo (editMessageText
                // fallirebbe su questi tipi).
                if (messageEntities.length > 0) {
                    tdLibWrapper.editMessageCaptionWithEntities(chatInformation.id, newMessageColumn.editMessageId, composerText(), messageEntities);
                } else {
                    tdLibWrapper.editMessageCaption(chatInformation.id, newMessageColumn.editMessageId, composerText());
                }
            } else if (messageEntities.length > 0) {
                tdLibWrapper.editMessageTextWithEntities(chatInformation.id, newMessageColumn.editMessageId, composerText(), messageEntities);
            } else {
                tdLibWrapper.editMessageText(chatInformation.id, newMessageColumn.editMessageId, composerText());
            }
        } else {
            prepareReplyQuote();
            if (attachmentPreviewRow.visible) {
                if (attachmentPreviewRow.isPicture) {
                    if (attachmentPreviewRow.imagePaths && attachmentPreviewRow.imagePaths.length > 1) {
                        tdLibWrapper.sendPhotoAlbum(chatInformation.id, attachmentPreviewRow.imagePaths, composerText(), newMessageColumn.replyToMessageId);
                    } else {
                        tdLibWrapper.sendPhotoMessage(chatInformation.id, attachmentPreviewRow.fileProperties.filePath, composerText(), newMessageColumn.replyToMessageId);
                    }
                }
                if (attachmentPreviewRow.isVideo) {
                    // Sonda i metadati (durata/dimensioni/rotazione) con l'ffmpeg
                    // software, così TDLib non manda il video con duration=0 e
                    // dimensioni placeholder (che impediscono l'anteprima).
                    var vDuration = 0, vWidth = 0, vHeight = 0;
                    var vThumbPath = "", vThumbW = 0, vThumbH = 0;
                    var vPath = attachmentPreviewRow.fileProperties.filePath;
                    if (typeof videoTranscoder !== "undefined" && videoTranscoder) {
                        var vInfo = videoTranscoder.probeVideo(vPath);
                        if (vInfo) {
                            vDuration = Math.round(vInfo.durationS ? vInfo.durationS : 0);
                            vWidth = vInfo.width ? vInfo.width : 0;
                            vHeight = vInfo.height ? vInfo.height : 0;
                            // Per rotazioni di 90/270° le dimensioni visualizzate
                            // sono invertite rispetto al frame memorizzato.
                            var vRot = vInfo.rotation ? vInfo.rotation : 0;
                            if (vRot === 90 || vRot === 270) {
                                var vTmp = vWidth; vWidth = vHeight; vHeight = vTmp;
                            }
                        }
                        // Thumbnail (il server non la genera): estrai il 1° frame
                        // come JPEG riscalato al lato lungo max 320px (formato Telegram).
                        if (vWidth > 0 && vHeight > 0) {
                            var maxThumb = 320;
                            if (vWidth >= vHeight) {
                                vThumbW = Math.min(maxThumb, vWidth);
                                vThumbH = Math.max(1, Math.round(vHeight * vThumbW / vWidth));
                            } else {
                                vThumbH = Math.min(maxThumb, vHeight);
                                vThumbW = Math.max(1, Math.round(vWidth * vThumbH / vHeight));
                            }
                            // scale di ffmpeg richiede dimensioni pari per alcuni encoder;
                            // mjpeg le accetta dispari, ma arrotondiamo a pari per sicurezza.
                            vThumbW -= (vThumbW % 2); vThumbH -= (vThumbH % 2);
                            if (vThumbW < 2) vThumbW = 2;
                            if (vThumbH < 2) vThumbH = 2;
                            vThumbPath = videoTranscoder.extractThumbnail(vPath, vThumbW, vThumbH);
                        }
                    }
                    tdLibWrapper.sendVideoMessage(chatInformation.id, vPath, composerText(), newMessageColumn.replyToMessageId, vDuration, vWidth, vHeight, vThumbPath, vThumbW, vThumbH);
                }
                if (attachmentPreviewRow.isAnimation) {
                    // GIF -> inputMessageAnimation (Telegram la converte in MP4 animato).
                    // Sondiamo dimensioni/durata con ffmpeg così l'anteprima non nasce
                    // con placeholder; se il probe fallisce, il server le deriva.
                    var aDur = 0, aW = 0, aH = 0;
                    var aPath = attachmentPreviewRow.fileProperties.filePath;
                    if (typeof videoTranscoder !== "undefined" && videoTranscoder) {
                        var aInfo = videoTranscoder.probeVideo(aPath);
                        if (aInfo) {
                            aDur = Math.round(aInfo.durationS ? aInfo.durationS : 0);
                            aW = aInfo.width ? aInfo.width : 0;
                            aH = aInfo.height ? aInfo.height : 0;
                        }
                    }
                    tdLibWrapper.sendAnimationMessage(chatInformation.id, aPath, composerText(), newMessageColumn.replyToMessageId, aDur, aW, aH);
                }
                if (attachmentPreviewRow.isDocument) {
                    tdLibWrapper.sendDocumentMessage(chatInformation.id, attachmentPreviewRow.fileProperties.filePath, composerText(), newMessageColumn.replyToMessageId);
                }
                if (attachmentPreviewRow.isLocation) {
                    tdLibWrapper.sendLocationMessage(chatInformation.id, attachmentPreviewRow.locationData.latitude, attachmentPreviewRow.locationData.longitude, attachmentPreviewRow.locationData.horizontalAccuracy, newMessageColumn.replyToMessageId);
                }
                clearAttachmentPreviewRow();
            } else {
                if (messageEntities.length > 0) {
                    tdLibWrapper.sendTextMessageWithEntities(chatInformation.id, composerText(), messageEntities, newMessageColumn.replyToMessageId);
                } else {
                    tdLibWrapper.sendTextMessage(chatInformation.id, composerText(), newMessageColumn.replyToMessageId);
                }
            }

            if(appSettings.focusTextAreaAfterSend) {
                lostFocusTimer.start();
            }
        }
        // Dopo l'invio la bozza sul server va azzerata subito: altrimenti quella
        // salvata durante la digitazione (o al passaggio in background) sopravvive
        // all'invio e ricompare nella lista chat e nel composer alla riapertura.
        chatPage.clearDraft();
        controlSendButton();
        newMessageInReplyToRow.inReplyToMessage = null;
        newMessageColumn.editMessageId = "0";
        rootelegramUtils.stopGeoLocationUpdates();
        attachmentOptionsFlickable.isNeeded = false;
        newMessageColumn.quickEmojiPickerVisible = false;
        newMessageColumn.quickPremiumEmojiPickerVisible = false;
        newMessageColumn.customEmojiEntities = [];
        newMessageColumn.activeFormatMarkers = [];
        newMessageColumn.previousComposerText = composerText();
    }

    function getWordBoundaries(text, cursorPosition) {
        var wordBoundaries = { beginIndex : 0, endIndex : text.length};
        var currentIndex = 0;
        for (currentIndex = (cursorPosition - 1); currentIndex > 0; currentIndex--) {
            if (text.charAt(currentIndex) === ' ') {
                wordBoundaries.beginIndex = currentIndex + 1;
                break;
            }
        }
        for (currentIndex = cursorPosition; currentIndex < text.length; currentIndex++) {
            if (text.charAt(currentIndex) === ' ') {
                wordBoundaries.endIndex = currentIndex;
                break;
            }
        }
        return wordBoundaries;
    }

    function handleMessageTextReplacement(text, cursorPosition) {
        if(!newMessageTextField.focus) {
            return;
        }

        var wordBoundaries = getWordBoundaries(text, cursorPosition);

        var currentWord = text.substring(wordBoundaries.beginIndex, wordBoundaries.endIndex);
        if (currentWord.length > 1 && currentWord.charAt(0) === ':') {
            tdLibWrapper.searchEmoji(currentWord.substring(1));
        } else {
            chatPage.emojiProposals = null;
        }
        var isGroupForMention = chatPage.isBasicGroup || (chatPage.isSuperGroup && !chatPage.isChannel);
        if (currentWord.charAt(0) === '@' && isGroupForMention) {
            // #1: nei gruppi suggerisci SOLO i membri reali della chat (ricerca
            // server-side), non tutti i contatti conosciuti. Basta il solo "@"
            // (query vuota = tutti i membri ordinati per menzione); l'extra include
            // la query per scartare le risposte async stantie/fuori ordine.
            var mentionQuery = currentWord.substring(1);
            var mentionExtra = "mentionSuggestions:" + chatInformation.id + ":" + mentionQuery;
            atMentionSuggestionsModel.lastExtra = mentionExtra;
            knownUsersRepeater.model = atMentionSuggestionsModel;
            tdLibWrapper.searchChatMembers(chatInformation.id, mentionQuery, 30, mentionExtra);
        } else if (currentWord.length > 1 && currentWord.charAt(0) === '@') {
            // Chat private/canali: fallback all'elenco utenti conosciuti (serve
            // almeno una lettera, l'elenco globale è troppo grande per il solo "@").
            knownUsersRepeater.model = knownUsersProxyModel;
            knownUsersProxyModel.setFilterWildcard("*" + currentWord.substring(1) + "*");
        } else {
            knownUsersRepeater.model = undefined;
        }

    }

    // --- Proiezione del composer (#4) --------------------------------------------
    // Con textFormat=RichText la property `.text` del campo diventa il documento HTML
    // INTERO di Qt (491 byte a campo vuoto) e durante la composizione IME e' pure
    // CORROTTA: il PreeditText applica l'offset del cursore, calcolato sul testo plain,
    // alla stringa HTML e infila le lettere dentro il markup (misurato nello spike
    // dell'11/09). Da qui in poi il testo del composer si legge e si scrive SOLO con
    // queste funzioni, che parlano col QTextDocument tramite composerFormatter e
    // valgono identiche in PlainText e in RichText.
    function composerEditor() {
        return newMessageTextField ? newMessageTextField._editor : null;
    }

    function composerText() {
        var editor = composerEditor();
        return editor ? composerFormatter.plainText(editor) : (newMessageTextField.text || "");
    }

    function setComposerText(text) {
        var editor = composerEditor();
        if (editor) {
            composerFormatter.setFormattedText(editor, text || "", []);
        } else {
            newMessageTextField.text = text || "";
        }
        refreshComposerState();
    }

    // Sostituisce la porzione [start, end) con `insertion`. NON si ricostruisce tutta
    // la stringa: con RichText una riscrittura totale butterebbe via la formattazione
    // di tutto il resto del messaggio.
    function composerSplice(start, end, insertion) {
        var editor = composerEditor();
        var text = composerText();
        if (start < 0) { start = 0; }
        if (end > text.length) { end = text.length; }
        if (end < start) { end = start; }
        if (!editor) {
            newMessageTextField.text = text.substring(0, start) + insertion + text.substring(end);
            refreshComposerState();
            return;
        }
        // ⚠️ NON si usa editor.insert(): in RichText interpreterebbe la stringa come
        // HTML, e un messaggio che contiene "<b>" verrebbe mangiato invece che scritto.
        composerFormatter.spliceText(editor, start, end, insertion);
        refreshComposerState();
    }

    // ⛔ Le BINDING non possono chiamare composerText(): una funzione non notifica, e il
    // binding resterebbe fermo al primo valore letto. Chi deve reagire al composer vuoto
    // (il tasto della posizione, il microfono) si aggancia a questa property.
    // ⭐ Quello che l'utente VEDE in questo istante: documento piu' la parola in
    // composizione. Durante la digitazione con l'IME le lettere non sono ancora nel
    // documento, quindi chi deve reagire LIVE (@menzioni, "sta scrivendo", sostituzione
    // testo) deve chiedere questo, non composerText().
    // ⛔ onTextChanged NON scatta durante la composizione IME: il preedit non entra
    // nel documento, quindi controlSendButton() non veniva piu' richiamata finche'
    // la parola non era confermata. Qt 5.6 non espone `preeditText` e
    // composerFormatter non emette segnali, ma il RETTANGOLO DEL CURSORE si sposta
    // a ogni lettera composta: e' quello il segnale che si puo' ascoltare da QML.
    Connections {
        target: Qt.inputMethod
        onCursorRectangleChanged: {
            if (newMessageTextField && newMessageTextField.activeFocus) {
                chatPage.controlSendButton();
                chatPage.refreshComposerState();
            }
        }
    }

    function composerLiveText() {
        var editor = composerEditor();
        return editor ? composerFormatter.liveText(editor) : (newMessageTextField.text || "");
    }

    function refreshComposerState() {
        // Anche qui conta cio' che si VEDE: con una parola in composizione il
        // composer non e' vuoto, quindi microfono e posizione devono sparire.
        chatPage.composerIsEmpty = (composerLiveText() === "");
    }

    function replaceMessageText(text, cursorPosition, newText) {
        var wordBoundaries = getWordBoundaries(text, cursorPosition);
        var newIndex = wordBoundaries.beginIndex + newText.length + 1;
        // Sostituisce SOLO la parola: una riscrittura totale butterebbe via la
        // formattazione di tutto il resto del messaggio.
        composerSplice(wordBoundaries.beginIndex, wordBoundaries.endIndex, newText + " ");
        newMessageTextField.cursorPosition = newIndex;
        lostFocusTimer.start();
    }

    function insertTextAtCursor(newText) {
        var currentText = composerText();
        var position = Number(newMessageTextField.cursorPosition);
        if (position < 0 || position > currentText.length) {
            position = currentText.length;
        }
        composerSplice(position, position, newText);
        newMessageTextField.cursorPosition = position + newText.length;
        lostFocusTimer.start();
    }

    function extractCustomEmojiEntitiesFromFormattedText(formattedText) {
        var extractedEntities = [];
        if (!formattedText || !formattedText.entities) {
            return extractedEntities;
        }
        for (var i = 0; i < formattedText.entities.length; i++) {
            var entity = formattedText.entities[i];
            if (!entity || entity['@type'] !== "textEntity" || !entity.type || entity.type['@type'] !== "textEntityTypeCustomEmoji") {
                continue;
            }
            var customEmojiId = entity.type.custom_emoji_id ? entity.type.custom_emoji_id.toString() : "";
            var offset = Number(entity.offset);
            var length = Number(entity.length);
            if (customEmojiId !== "" && !isNaN(offset) && !isNaN(length) && offset >= 0 && length > 0) {
                extractedEntities.push({ "offset": offset, "length": length, "custom_emoji_id": customEmojiId });
            }
        }
        extractedEntities.sort(function(a, b) { return a.offset - b.offset; });
        return extractedEntities;
    }

    // #4 stadio 2: cio' che viaggia insieme al testo all'invio. Due sorgenti che si
    // sommano: le emoji personalizzate, che il composer traccia per offset da sempre, e
    // gli STILI, che ComposerFormatter legge direttamente dal documento del campo.
    // ⭐ I marcatori scritti a mano (**grassetto**) continuano a funzionare: li converte
    // il C++ dopo, e nel farlo sposta gli offset delle entita' che gli passiamo qui.
    function getComposerEntitiesForSend() {
        var entities = getComposerCustomEmojiEntitiesForSend();
        var editor = composerEditor();
        if (!editor) {
            return entities;
        }
        var documentEntities = composerFormatter.toFormattedText(editor).entities || [];
        for (var i = 0; i < documentEntities.length; i++) {
            entities.push(documentEntities[i]);
        }
        entities.sort(function(a, b) { return a.offset - b.offset; });
        return entities;
    }

    function getComposerCustomEmojiEntitiesForSend() {
        var messageText = composerText();
        var result = [];
        var customEmojiEntities = newMessageColumn.customEmojiEntities || [];
        for (var i = 0; i < customEmojiEntities.length; i++) {
            var entity = customEmojiEntities[i];
            if (!entity) {
                continue;
            }
            var customEmojiId = entity.custom_emoji_id ? entity.custom_emoji_id.toString() : "";
            var offset = Number(entity.offset);
            var length = Number(entity.length);
            if (customEmojiId === "" || isNaN(offset) || isNaN(length)) {
                continue;
            }
            if (offset < 0 || length <= 0 || (offset + length) > messageText.length) {
                continue;
            }
            result.push({ "offset": offset, "length": length, "custom_emoji_id": customEmojiId });
        }
        result.sort(function(a, b) { return a.offset - b.offset; });
        return result;
    }

    function adjustComposerCustomEmojiEntities(oldText, newText) {
        if (newMessageColumn.suspendCustomEmojiTracking) {
            return;
        }
        var previousText = oldText || "";
        var currentText = newText || "";
        if (previousText === currentText) {
            return;
        }
        var entities = newMessageColumn.customEmojiEntities || [];
        if (entities.length === 0) {
            return;
        }

        var prefixLength = 0;
        while (prefixLength < previousText.length
               && prefixLength < currentText.length
               && previousText.charAt(prefixLength) === currentText.charAt(prefixLength)) {
            prefixLength++;
        }

        var previousSuffixIndex = previousText.length - 1;
        var currentSuffixIndex = currentText.length - 1;
        while (previousSuffixIndex >= prefixLength
               && currentSuffixIndex >= prefixLength
               && previousText.charAt(previousSuffixIndex) === currentText.charAt(currentSuffixIndex)) {
            previousSuffixIndex--;
            currentSuffixIndex--;
        }

        var replacedOldLength = Math.max(0, previousSuffixIndex - prefixLength + 1);
        var insertedLength = Math.max(0, currentSuffixIndex - prefixLength + 1);
        var offsetDelta = insertedLength - replacedOldLength;
        var replacedEndInOld = prefixLength + replacedOldLength;

        var adjustedEntities = [];
        for (var i = 0; i < entities.length; i++) {
            var entity = entities[i];
            if (!entity || !entity.custom_emoji_id) {
                continue;
            }
            var offset = Number(entity.offset);
            var length = Number(entity.length);
            if (isNaN(offset) || isNaN(length) || length <= 0) {
                continue;
            }
            var entityEnd = offset + length;
            if (entityEnd <= prefixLength) {
                adjustedEntities.push({ "offset": offset, "length": length, "custom_emoji_id": entity.custom_emoji_id });
            } else if (offset >= replacedEndInOld) {
                adjustedEntities.push({ "offset": offset + offsetDelta, "length": length, "custom_emoji_id": entity.custom_emoji_id });
            }
        }
        adjustedEntities.sort(function(a, b) { return a.offset - b.offset; });
        newMessageColumn.customEmojiEntities = adjustedEntities;
    }

    function insertCustomEmojiAtCursor(customEmojiId, fallbackEmoji) {
        if (!customEmojiId || customEmojiId === "") {
            return;
        }
        var customEmojiFallback = fallbackEmoji && fallbackEmoji.length > 0 ? fallbackEmoji : tdLibWrapper.getCustomEmojiFallback(customEmojiId);
        if (!customEmojiFallback || customEmojiFallback.length === 0) {
            customEmojiFallback = "⬜";
        }
        var currentText = composerText();
        var cursorPosition = Number(newMessageTextField.cursorPosition);
        if (isNaN(cursorPosition) || cursorPosition < 0 || cursorPosition > currentText.length) {
            cursorPosition = currentText.length;
        }

        var shiftedEntities = [];
        var customEmojiEntities = newMessageColumn.customEmojiEntities || [];
        for (var i = 0; i < customEmojiEntities.length; i++) {
            var entity = customEmojiEntities[i];
            if (!entity || !entity.custom_emoji_id) {
                continue;
            }
            var offset = Number(entity.offset);
            var length = Number(entity.length);
            if (isNaN(offset) || isNaN(length) || length <= 0) {
                continue;
            }
            if (offset >= cursorPosition) {
                offset += customEmojiFallback.length;
            }
            shiftedEntities.push({ "offset": offset, "length": length, "custom_emoji_id": entity.custom_emoji_id });
        }
        shiftedEntities.push({ "offset": cursorPosition, "length": customEmojiFallback.length, "custom_emoji_id": customEmojiId });
        shiftedEntities.sort(function(a, b) { return a.offset - b.offset; });

        newMessageColumn.suspendCustomEmojiTracking = true;
        composerSplice(cursorPosition, cursorPosition, customEmojiFallback);
        newMessageTextField.cursorPosition = cursorPosition + customEmojiFallback.length;
        newMessageColumn.suspendCustomEmojiTracking = false;

        newMessageColumn.customEmojiEntities = shiftedEntities;
        newMessageColumn.previousComposerText = composerText();
        tdLibWrapper.ensureCustomEmoji(customEmojiId);
        controlSendButton();
        lostFocusTimer.start();
    }

    function beginMessageEdit(messageId, message) {
        // Un articolo si modifica nel suo editor, non nella barra di scrittura
        if (message && message.content && message.content["@type"] === "messageRichMessage") {
            var article = Functions.richMessageToComposerBlocks(message.content);
            if (article.unsupported.length > 0) {
                appNotification.show(qsTr("This article contains elements the editor cannot keep yet (%1): editing it would remove them.").arg(article.unsupported.join(", ")));
                return;
            }
            pageStack.push(Qt.resolvedUrl("../pages/RichMessageComposerPage.qml"), {
                "chatId": chatInformation.id,
                "chatTitle": chatInformation.title,
                "editMessageId": String(messageId),
                "initialBlocks": article.blocks,
                "lossyFormatting": article.lossy
            });
            return;
        }
        newMessageColumn.editMessageId = messageId;
        // I media con didascalia (foto/video/animazione/audio/documento/vocale)
        // si modificano via editMessageCaption: editMessageText fallirebbe.
        var editContentType = (message && message.content) ? message.content["@type"] : "";
        newMessageColumn.editMessageIsMedia =
            (["messagePhoto", "messageVideo", "messageAnimation",
              "messageAudio", "messageDocument", "messageVoiceNote"].indexOf(editContentType) !== -1);
        newMessageInReplyToRow.inReplyToMessage = null;
        newMessageColumn.activeFormatMarkers = [];
        // Il testo formattato sta in content.text (messaggi di testo) oppure in
        // content.caption (media).
        var editFormattedText = (message && message.content) ? (message.content.text || message.content.caption) : null;
        var editText;
        var editEntities = [];
        if (editFormattedText && Functions.formattedTextHasFormatting(editFormattedText)) {
            // #4 stadio 3: la formattazione si ricarica come STILI sul documento, non
            // piu' come marcatori markdown da leggere a occhio.
            editText = editFormattedText.text || "";
            editEntities = editFormattedText.entities || [];
        } else {
            editText = Functions.getMessageText(message, false, chatPage.myUserId, true);
        }
        newMessageColumn.suspendCustomEmojiTracking = true;
        setComposerText(editText);
        if (editEntities.length > 0 && composerEditor()) {
            composerFormatter.setFormattedText(composerEditor(), editText, editEntities);
        }
        newMessageTextField.cursorPosition = editText.length;
        newMessageColumn.suspendCustomEmojiTracking = false;
        // Custom emoji tracciati solo quando NON c'è formattazione (con i marcatori
        // gli offset si sfaserebbero): per i messaggi formattati i custom degradano.
        if (editFormattedText && Functions.formattedTextHasFormatting(editFormattedText)) {
            newMessageColumn.customEmojiEntities = [];
        } else {
            newMessageColumn.customEmojiEntities = extractCustomEmojiEntitiesFromFormattedText(editFormattedText);
        }
        newMessageColumn.previousComposerText = composerText();
        newMessageTextField.focus = true;
        controlSendButton();
    }

    // translateText di Telegram restituisce la formattazione come tag HTML
    // (<b>, <i>, ...). Li riconvertiamo nei marcatori markdown del composer
    // (**, __, ++, ~~, `, ||) così il messaggio tradotto resta formattabile/inviabile.
    function translatedHtmlToComposerMarkdown(html) {
        if (!html) return html;
        var s = html;
        s = s.replace(/<\/?(?:b|strong)>/gi, "**");
        s = s.replace(/<\/?(?:i|em)>/gi, "__");
        s = s.replace(/<\/?(?:u|ins)>/gi, "++");
        s = s.replace(/<\/?(?:s|strike|del)>/gi, "~~");
        s = s.replace(/<\/?(?:code|pre)>/gi, "`");
        s = s.replace(/<tg-spoiler>|<\/tg-spoiler>/gi, "||");
        s = s.replace(/<span[^>]*tg-spoiler[^>]*>|<\/span>/gi, "||");
        // Link: tieni solo il testo visibile
        s = s.replace(/<a\b[^>]*>([\s\S]*?)<\/a>/gi, "$1");
        // Rimuovi eventuali tag residui non gestiti
        s = s.replace(/<[^>]+>/g, "");
        // Unescape entità HTML (&amp; per ultimo)
        s = s.replace(/&lt;/g, "<").replace(/&gt;/g, ">")
             .replace(/&quot;/g, '"').replace(/&#0?39;/g, "'")
             .replace(/&amp;/g, "&");
        return s;
    }

    // Toggle di un marcatore di formattazione (B/I/U/S/code/spoiler).
    // - Con testo SELEZIONATO: avvolge subito la selezione (comportamento classico),
    //   senza entrare in "modalità digitazione".
    // - Senza selezione: ATTIVA inserendo la coppia di marcatori col cursore in mezzo
    //   (quel che scrivi finisce dentro), il pulsante resta premuto; ri-premendo
    //   DISATTIVA saltando oltre il marcatore di chiusura. Più formati insieme si
    //   annidano (LIFO): B poi I → **__testo__**.
    // #4 stadio 3: i pulsanti della barra non scrivono piu' i marcatori, marcano il
    // DOCUMENTO. Con una selezione lo stile si applica subito; senza selezione resta
    // "armato": lo mette il filtro sugli eventi della tastiera sul testo digitato dopo.
    function toggleFormat(style) {
        var tf = newMessageTextField;
        var editor = composerEditor();
        var selStart = Number(tf.selectionStart);
        var selEnd = Number(tf.selectionEnd);
        if (!editor) {
            return;
        }
        if (selStart === selEnd && (style === "code" || style === "spoiler")) {
            // Monospazio e spoiler valgono SOLO su una selezione: senza, non si armano.
            return;
        }
        if (selStart !== selEnd) {
            composerFormatter.toggleStyle(editor, style, Math.min(selStart, selEnd), Math.max(selStart, selEnd));
            newMessageColumn.activeStyles = [];
            composerFormatter.setArmedStyles([]);
            lostFocusTimer.start();
            controlSendButton();
            return;
        }
        var styles = newMessageColumn.activeStyles.slice();
        var idx = styles.indexOf(style);
        if (idx === -1) {
            styles.push(style);
        } else {
            styles.splice(idx, 1);
        }
        newMessageColumn.activeStyles = styles;
        composerFormatter.setArmedStyles(styles);
        // Su una riga vuota si arma anche il formato del BLOCCO: cosi' la parola in
        // composizione si vede gia' formattata, invece di cambiare aspetto allo spazio.
        composerFormatter.armStyleForTyping(editor, style, idx === -1);
        lostFocusTimer.start();
        controlSendButton();
    }

    // Il testo appena digitato eredita gli stili "armati" dalla barra. Si applica al
    // pezzo INSERITO, che si trova confrontando prima e dopo: il prefisso e il suffisso
    // in comune restano fuori.
    readonly property var composerAllStyles: ["bold", "italic", "underline", "strike", "code", "spoiler"]

    // Quando il cursore si sposta, la barra mostra com'e' il testo LI': e' cosi' che
    // l'utente capisce in che formato sta per scrivere, ed e' anche il modo per
    // spegnere uno stile ereditato (il pulsante si accende, lo si ripreme, si spegne).
    function syncActiveStylesFromCursor() {
        var editor = composerEditor();
        if (!editor) {
            return;
        }
        // ⛔ Se il testo e' cambiato e non e' ancora stato "assestato", questo segnale
        // arriva IN MEZZO a una battuta: sincronizzarsi ora cancellerebbe lo stile che
        // l'utente ha appena armato col pulsante. Misurato: il cursore si sposta prima
        // che arrivi onTextChanged.
        if (composerText().length !== (newMessageColumn.previousComposerText || "").length) {
            return;
        }
        var position = Number(newMessageTextField.cursorPosition);
        if (isNaN(position) || position <= 0) {
            newMessageColumn.activeStyles = [];
            composerFormatter.setArmedStyles([]);
            return;
        }
        var found = [];
        for (var i = 0; i < chatPage.composerAllStyles.length; i++) {
            var candidate = chatPage.composerAllStyles[i];
            if (candidate === "code" || candidate === "spoiler") {
                continue;   // non si armano: valgono solo sulla selezione
            }
            if (composerFormatter.hasStyle(editor, candidate, position - 1, position)) {
                found.push(candidate);
            }
        }
        newMessageColumn.activeStyles = found;
        composerFormatter.setArmedStyles(found);
    }

    // (storico) La vecchia toggleFormat a marcatori, tenuta per i pochi punti che
    // ancora inseriscono coppie di marcatori a mano.
    function toggleFormatMarker(marker) {
        var tf = newMessageTextField;
        var selStart = Number(tf.selectionStart);
        var selEnd = Number(tf.selectionEnd);
        if (selStart !== selEnd) {
            applyInlineFormatting(marker, marker);
            return;
        }
        var cur = composerText();
        var pos = Number(tf.cursorPosition);
        if (isNaN(pos) || pos < 0 || pos > cur.length) {
            pos = cur.length;
        }
        var markers = newMessageColumn.activeFormatMarkers.slice();
        var idx = markers.indexOf(marker);
        if (idx === -1) {
            // Attiva: inserisci coppia, cursore tra i due marcatori.
            markers.push(marker);
            newMessageColumn.activeFormatMarkers = markers;
            composerSplice(pos, pos, marker + marker);
            tf.cursorPosition = pos + marker.length;
            lostFocusTimer.pendingCursorPosition = pos + marker.length;
        } else {
            // Disattiva: l'utente vuole tornare a scrivere SENZA formattazione →
            // azzero TUTTI i toggle e porto il cursore in FONDO al testo, così può
            // riprendere a scrivere subito. Se la coppia è vuota (niente digitato in
            // mezzo) la rimuovo per non lasciare marcatori orfani.
            var before = cur.substr(Math.max(0, pos - marker.length), marker.length);
            var after = cur.substr(pos, marker.length);
            if (before === marker && after === marker) {
                composerSplice(pos - marker.length, pos + marker.length, "");
            }
            newMessageColumn.activeFormatMarkers = [];
            tf.cursorPosition = composerText().length;
            lostFocusTimer.pendingCursorPosition = composerText().length;
        }
        // lostFocusTimer (refocus differito) mantiene la tastiera in vista; un
        // forceActiveFocus immediato qui la farebbe invece sparire. La posizione
        // del cursore viene riapplicata DENTRO il timer (dopo il refocus), altrimenti
        // forceActiveFocus la riporterebbe dov'era prima.
        lostFocusTimer.start();
        controlSendButton();
    }

    function applyInlineFormatting(prefix, suffix) {
        var currentText = composerText();
        var selectionStart = Number(newMessageTextField.selectionStart);
        var selectionEnd = Number(newMessageTextField.selectionEnd);
        var cursorPosition = Number(newMessageTextField.cursorPosition);
        if (isNaN(cursorPosition) || cursorPosition < 0) {
            cursorPosition = currentText.length;
        }
        if (cursorPosition > currentText.length) {
            cursorPosition = currentText.length;
        }
        if (isNaN(selectionStart) || selectionStart < 0) {
            selectionStart = cursorPosition;
        }
        if (isNaN(selectionEnd) || selectionEnd < 0) {
            selectionEnd = cursorPosition;
        }
        if (selectionStart > selectionEnd) {
            var tmp = selectionStart;
            selectionStart = selectionEnd;
            selectionEnd = tmp;
        }
        if (selectionStart === selectionEnd) {
            var insertion = prefix + suffix;
            composerSplice(selectionStart, selectionEnd, insertion);
            newMessageTextField.cursorPosition = selectionStart + prefix.length;
        } else {
            var selectedText = currentText.substring(selectionStart, selectionEnd);
            var replacement = prefix + selectedText + suffix;
            composerSplice(selectionStart, selectionEnd, replacement);
            var newSelectionStart = selectionStart + prefix.length;
            var newSelectionEnd = newSelectionStart + selectedText.length;
            if (typeof newMessageTextField.select === "function") {
                newMessageTextField.select(newSelectionStart, newSelectionEnd);
            } else {
                newMessageTextField.cursorPosition = newSelectionEnd;
            }
        }
        controlSendButton();
        lostFocusTimer.start();
    }

    // Citazione nativa (#2): risponde al messaggio citando SOLO la porzione di
    // testo selezionata, come Telegram ufficiale (TDLib inputTextQuote). Non
    // inietta pi\u00f9 il blocco Markdown "> \u2026" nel composer: imposta la reply e lo
    // stato quote, che verr\u00e0 passato al wrapper all'invio e mostrato nella barra.
    function quoteSelectedText(message, selectedText, position) {
        var sanitized = (selectedText || "").replace(/\u2029/g, "\n");
        if (sanitized.replace(/^\s+|\s+$/g, "") === "") {
            return;
        }
        newMessageColumn.editMessageId = "0";
        // Imposta prima la reply: onInReplyToMessageChanged azzera la quote, che
        // reimpostiamo subito dopo qui sotto.
        newMessageInReplyToRow.inReplyToMessage = message;
        newMessageColumn.replyQuoteText = sanitized;
        newMessageColumn.replyQuotePosition = (typeof position === "number" && position >= 0) ? position : -1;
        newMessageInReplyToRow.quoteText = sanitized;
        newMessageTextField.focus = true;
        controlSendButton();
        lostFocusTimer.start();
    }

    // Tastiera personalizzata del bot (replyMarkupShowKeyboard): e' della CHAT, non di
    // un messaggio. Il messaggio che la porta arriva da chat.reply_markup_message_id
    // all'apertura e da updateChatReplyMarkup dopo; null = nessuna tastiera.
    property var botKeyboardMessage: null
    property bool botKeyboardHidden: false
    readonly property bool hasBotKeyboard: !!(botKeyboardMessage && botKeyboardMessage.reply_markup
                                              && botKeyboardMessage.reply_markup["@type"] === "replyMarkupShowKeyboard")

    function sendBotKeyboardText(text) {
        var markup = botKeyboardMessage.reply_markup;
        // nei gruppi una tastiera «personale» si usa rispondendo al messaggio che la porta
        var replyTo = (!chatPage.isPrivateChat && markup.is_personal) ? botKeyboardMessage.id : "0";
        tdLibWrapper.sendTextMessage(chatInformation.id, text, replyTo);
        if (markup.one_time) {
            botKeyboardHidden = true;
        }
    }

    function setMessageText(text, doSend) {
        if(doSend) {
            tdLibWrapper.sendTextMessage(chatInformation.id, text, "0");
        }
        else {
            newMessageColumn.customEmojiEntities = [];
            newMessageColumn.previousComposerText = text || "";
            setComposerText(text)
            newMessageTextField.cursorPosition = text.length
            lostFocusTimer.start();
        }

    }

    function normalizeSharedFilePath(filePath) {
        if (!filePath) {
            return "";
        }
        var normalizedPath = filePath.toString();
        if (normalizedPath.indexOf("file://") === 0) {
            var encodedPath = normalizedPath.substring(7);
            try {
                normalizedPath = decodeURIComponent(encodedPath);
            } catch (error) {
                normalizedPath = encodedPath;
            }
        }
        return normalizedPath;
    }

    function getSharedFileName(filePath) {
        if (!filePath) {
            return "";
        }
        var slashIndex = filePath.lastIndexOf("/");
        if (slashIndex === -1 || slashIndex === (filePath.length - 1)) {
            return filePath;
        }
        return filePath.substring(slashIndex + 1);
    }

    function isSharedPicture(filePath) {
        return /\.(jpg|jpeg|png|gif|webp|bmp|heic|heif)$/i.test(filePath);
    }

    // Le GIF vanno inviate come animazione (inputMessageAnimation), non come foto
    // statica. Riconosciute per estensione .gif.
    function isGifFile(filePath) {
        return /\.gif$/i.test(filePath);
    }

    function isSharedVideo(filePath) {
        return /\.(mp4|m4v|mov|mkv|webm|avi|3gp|mpeg|mpg)$/i.test(filePath);
    }

    function prepareSharedAttachment(filePath) {
        var normalizedPath = normalizeSharedFilePath(filePath);
        if (normalizedPath === "") {
            return false;
        }
        clearAttachmentPreviewRow();
        attachmentPreviewRow.fileProperties = {
            filePath: normalizedPath,
            fileName: getSharedFileName(normalizedPath),
            mimeType: "",
            url: "file://" + encodeURI(normalizedPath)
        };
        if (isGifFile(normalizedPath)) {
            attachmentPreviewRow.isAnimation = true;
        } else if (isSharedPicture(normalizedPath)) {
            attachmentPreviewRow.isPicture = true;
        } else if (isSharedVideo(normalizedPath)) {
            attachmentPreviewRow.isVideo = true;
        } else {
            attachmentPreviewRow.isDocument = true;
        }
        return true;
    }

    function handleSharedResources(resources) {
        if (!resources || resources.length === 0) {
            return;
        }
        var sharedTextParts = [];
        var sharedFilePath = "";
        var extraFilesCount = 0;
        for (var i = 0; i < resources.length; i += 1) {
            var resource = resources[i];
            if (!resource || !resource.type) {
                continue;
            }
            if (resource.type === "text") {
                var textData = resource.data ? resource.data.toString().trim() : "";
                if (textData !== "") {
                    sharedTextParts.push(textData);
                }
            } else if (resource.type === "file") {
                var currentPath = resource.filePath ? resource.filePath.toString() : "";
                if (currentPath !== "") {
                    if (sharedFilePath === "") {
                        sharedFilePath = currentPath;
                    } else {
                        extraFilesCount += 1;
                    }
                }
            }
        }
        if (sharedTextParts.length > 0) {
            setMessageText(sharedTextParts.join("\n"), false);
        }
        if (sharedFilePath !== "") {
            if (prepareSharedAttachment(sharedFilePath) && extraFilesCount > 0) {
                appNotification.show(qsTr("Only the first shared file has been prepared."));
            }
        }
        controlSendButton();
    }

    function startForwardingMessages(messages) {
        var ids = Functions.getMessagesArrayIds(messages);
        var neededPermissions = Functions.getMessagesNeededForwardPermissions(messages);
        var chatId = chatInformation.id;
        pageStack.push(Qt.resolvedUrl("../pages/ChatSelectionPage.qml"), {
            myUserId: chatPage.myUserId,
            headerDescription: qsTr("Forward %Ln messages", "dialog header", ids.length),
            payload: {fromChatId: chatId, messageIds:ids, neededPermissions: neededPermissions},
            state: "forwardMessages"
        });
    }

    function forwardMessages(fromChatId, messageIds) {
        forwardMessagesTimer.fromChatId = fromChatId;
        forwardMessagesTimer.messageIds = messageIds;
        forwardMessagesTimer.start();
    }
    function hasSendPrivilege(privilege) {
        var groupStatus = chatGroupInformation ? chatGroupInformation.status : null
        var groupStatusType = groupStatus ? groupStatus["@type"] : null
        return chatPage.isPrivateChat
                    || (groupStatusType === "chatMemberStatusMember" && chatInformation.permissions[privilege])
                    || groupStatusType === "chatMemberStatusAdministrator"
                    || groupStatusType === "chatMemberStatusCreator"
                    || (groupStatusType === "chatMemberStatusRestricted" && groupStatus.permissions[privilege])
                    || (chatPage.isSecretChat && chatPage.isSecretChatReady)
    }
    function canPinMessages() {
        Debug.log("Can we pin messages?");
        if (chatPage.chatInformation && chatPage.chatInformation.id === chatPage.myUserId) {
            Debug.log("Saved Messages: Yes!");
            return true;
        }
        if (chatPage.isSecretChat) {
            Debug.log("Secret Chat: No!");
            return false;
        }
        if (chatPage.isPrivateChat) {
            Debug.log("Private Chat: Yes (con scelta per entrambi/solo me)!");
            return true;
        }
        var groupInfo = chatPage.chatGroupInformation || {};
        var status = groupInfo.status || {};
        var statusType = status["@type"] || "";
        var statusRights = status.rights || {};
        var chatPermissions = (chatPage.chatInformation && chatPage.chatInformation.permissions) ? chatPage.chatInformation.permissions : {};

        if (statusType === "chatMemberStatusCreator") {
            Debug.log("Creator of this chat: Yes!");
            return true;
        }
        if (chatPermissions.can_pin_messages === true) {
            Debug.log("All people can pin: Yes!");
            return true;
        }
        if (statusType === "chatMemberStatusAdministrator") {
            Debug.log("Admin with privileges? ", status.can_pin_messages, statusRights.can_pin_messages);
            return status.can_pin_messages === true || statusRights.can_pin_messages === true;
        }
        if (statusType === "chatMemberStatusRestricted") {
            var restrictedPermissions = status.permissions || {};
            Debug.log("Restricted, but can pin messages? ", restrictedPermissions.can_pin_messages);
            return restrictedPermissions.can_pin_messages === true;
        }
        Debug.log("Something else: No!");
        return false;
    }
    function getMessageForumTopicId(message) {
        if (!message) {
            return "0";
        }
        var topicId = "0";
        if (message.topic_id && typeof message.topic_id.forum_topic_id !== "undefined") {
            topicId = String(message.topic_id.forum_topic_id);
        }
        if ((topicId === "0" || topicId === "") && typeof message.message_thread_id !== "undefined") {
            topicId = String(message.message_thread_id);
        }
        return topicId || "0";
    }

    function pinnedMessageMatchesCurrentThread(message) {
        if (!message || !message.is_pinned) {
            return false;
        }
        var currentThreadId = String(chatPage.messageThreadId || 0);
        if (currentThreadId === "0") {
            return true;
        }
        var pinnedThreadId = getMessageForumTopicId(message);
        if (currentThreadId === "1") {
            return pinnedThreadId === "0" || pinnedThreadId === "1";
        }
        return pinnedThreadId === currentThreadId;
    }

    function pinnedMessageListContains(messageId) {
        if (!messageId) {
            return false;
        }
        var messages = pinnedMessageItem.pinnedMessages || [];
        for (var i = 0; i < messages.length; i++) {
            var message = messages[i];
            if (message && String(message.id) === String(messageId)) {
                return true;
            }
        }
        return false;
    }

    function pinnedMessagesForThread(threadId) {
        var messages = chatPage.pinnedMessagesByThread[String(threadId)];
        var filtered = [];
        if (!messages || !messages.length) {
            return [];
        }
        for (var i = 0; i < messages.length; i++) {
            var message = messages[i];
            if (message && pinnedMessageMatchesCurrentThread(message)) {
                filtered.push(message);
            }
        }
        return filtered;
    }

    function resolvePinnedMessageFromCache() {
        var currentThreadId = String(chatPage.messageThreadId || 0);
        var selectedMessages = pinnedMessagesForThread(currentThreadId);
        if ((!selectedMessages || !selectedMessages.length) && currentThreadId === "1") {
            selectedMessages = pinnedMessagesForThread("0");
        }
        pinnedMessageItem.pinnedMessages = selectedMessages || [];
    }

    function requestPinnedMessagesRefresh() {
        if (!chatInformation || !chatInformation.id) {
            return;
        }
        var threadId = Number(chatPage.messageThreadId || 0);
        tdLibWrapper.getPinnedMessages(chatInformation.id, 0, 0, 50);
        if (threadId > 0) {
            tdLibWrapper.getPinnedMessages(chatInformation.id, threadId, 0, 50);
        }
    }

    function schedulePinnedMessagesRefresh() {
        pinnedMessagesRefreshTimer.restart();
    }

    function resetFocus() {
        if (searchInChatField.text === "") {
            chatOverviewItem.visible = true;
        }
        searchInChatField.focus = false;
        chatPage.focus = true;
    }
    function mapSourceIndexToProxyIndex(sourceIndex) {
        if (sourceIndex < 0) {
            return -1;
        }
        var proxyIndex = chatProxyModel.mapRowFromSource(sourceIndex, -1);
        if (proxyIndex !== -1) {
            return proxyIndex;
        }

        var sourceMessage = chatModel.getMessage(sourceIndex);
        var albumId = sourceMessage && sourceMessage.media_album_id ? sourceMessage.media_album_id : "0";
        if (String(albumId) === "0") {
            return -1;
        }

        var albumMessageIds = chatModel.getMessageIdsForAlbum(albumId);
        for (var i = 0; i < albumMessageIds.length; i++) {
            var albumSourceIndex = chatModel.getMessageIndex(albumMessageIds[i]);
            if (albumSourceIndex === -1) {
                continue;
            }
            var albumProxyIndex = chatProxyModel.mapRowFromSource(albumSourceIndex, -1);
            if (albumProxyIndex !== -1) {
                return albumProxyIndex;
            }
        }
        return -1;
    }

    function showMessage(messageId, initialRun) {
        // Means we tapped a quoted message and had to load it.
        if(initialRun) {
            chatPage.messageIdToScrollTo = messageId
        }
        if (chatPage.messageIdToScrollTo && chatPage.messageIdToScrollTo != "") {
            var sourceIndex = chatModel.getMessageIndex(chatPage.messageIdToScrollTo);
            if(sourceIndex !== -1) {
                var proxyIndex = mapSourceIndexToProxyIndex(sourceIndex);
                if (proxyIndex === -1) {
                    return;
                }
                chatPage.messageIdToScrollTo = "";
                chatView.scrollToIndex(proxyIndex);
                navigatedTo(proxyIndex);
            } else if(initialRun) {
                // we only want to do this once.
                chatModel.triggerLoadHistoryForMessage(chatPage.messageIdToScrollTo)
            }
        }
    }

    Timer {
        id: forwardMessagesTimer
        interval: 200

        property string fromChatId
        property var messageIds
        onTriggered: {
            if(chatPage.loading) {
                forwardMessagesTimer.start()
            } else {
                var forwardedToSecretChat = chatInformation.type["@type"] === "chatTypeSecret";
                tdLibWrapper.forwardMessages(chatInformation.id, fromChatId, messageIds, forwardedToSecretChat, false);
            }
        }
    }

    Timer {
        id: searchInChatTimer
        interval: 300
        running: false
        repeat: false
        onTriggered: {
            Debug.log("Searching for '" + searchInChatField.text + "'");
            chatModel.setSearchQuery(searchInChatField.text);
        }
    }

    Timer {
        id: pinnedMessagesRefreshTimer
        interval: 120
        running: false
        repeat: false
        onTriggered: {
            requestPinnedMessagesRefresh();
        }
    }

    Component.onCompleted: {
        refreshAiRule();   // 4.1 #6: «AI» evidenziato se la chat ha la regola dell'Editor IA
        initializePage();
    }

    // Salva la bozza (testo + eventuale reply) sul server via TDLib.
    function saveDraft() {
        // Quando è in corso una MODIFICA, il composer contiene il TESTO DEL
        // MESSAGGIO da editare (non una nuova bozza): NON va salvato come bozza.
        // Su SFOS l'app perde spesso lo stato attivo (menu a tendina, app switcher,
        // blocco schermo) → onActiveChanged chiamava saveDraft a metà modifica e il
        // messaggio "ricompariva come bozza" (#2 v2.4, frequente nei gruppi dove si
        // modificano spesso i propri messaggi). Idem uscendo a metà (onDestruction).
        if (newMessageColumn.editMessageId !== "0") {
            return;
        }
        if (chatPage.canSendMessages && !chatPage.isDeletedUser) {
            tdLibWrapper.setChatDraftMessage(chatInformation.id, 0, newMessageColumn.replyToMessageId, composerText(),
                newMessageInReplyToRow.inReplyToMessage ? newMessageInReplyToRow.inReplyToMessage.id : 0);
        }
    }

    // Azzera esplicitamente la bozza sul server (testo vuoto = clear lato TDLib).
    // Va chiamata dopo l'invio: indipendente dal contenuto del composer, così non
    // resta una bozza fantasma dopo aver mandato il messaggio.
    function clearDraft() {
        if (chatInformation && chatInformation.id) {
            newMessageColumn.replyToMessageId = "0";
            tdLibWrapper.setChatDraftMessage(chatInformation.id, 0, 0, "");
        }
    }

    Component.onDestruction: {
        // Salva la bozza SOLO se: (a) l'app è ancora attiva → l'utente sta uscendo
        // davvero da QUESTA chat (pop / navigazione indietro) e il testo non inviato
        // va persistito; oppure (b) questa è la chat in primo piano. Allo swipe-close
        // dell'app, invece, onDestruction scatta su OGNI ChatPage ancora impilata:
        // senza questo guard ognuna riscriverebbe la propria bozza → "bozza fantasma"
        // in una chat diversa da quella in uso (gemello del bug già fixato su
        // onActiveChanged). La chat in primo piano ha comunque già persistito lì.
        if (Qt.application.active || chatPage.status === PageStatus.Active) {
            saveDraft();
        }
        rootelegramUtils.stopGeoLocationUpdates();
        _closeChatTracked();
    }

    // Salva la bozza anche quando l'app passa in background: se il sistema poi
    // sospende e uccide il processo, la bozza è già persistita sul server e viene
    // ripristinata al riavvio (Component.onDestruction non scatta in quel caso).
    Connections {
        target: Qt.application
        onActiveChanged: {
            // Solo la chat in PRIMO PIANO persiste la bozza quando l'app va in
            // background/chiusura. Questo Connections vive in OGNI ChatPage ancora
            // in memoria (es. una chat precedente impilata sotto quella corrente):
            // senza il guard, alla disattivazione dell'app TUTTE salvavano la loro
            // bozza → "bozza fantasma" in una chat diversa da quella in uso. Il
            // testo non inviato della chat lasciata viene comunque salvato dal suo
            // Component.onDestruction quando la si chiude davvero.
            if (!Qt.application.active && chatPage.status === PageStatus.Active) {
                chatPage.saveDraft();
            }
        }
    }

    Connections {
        target: liveLocationManager
        // Attesa del primo fix GPS per la live location di questa chat: accendiamo
        // la barra "ottengo posizione…" (analoga alla posizione statica).
        onLiveLocationPending: {
            if (chatPage.chatInformation && chatId === chatPage.chatInformation.id) {
                chatPage.liveLocationWaitingFix = true;
            }
        }
        // Messaggio live iniziale inviato: spegniamo la barra e confermiamo.
        onLiveLocationStarted: {
            if (chatPage.chatInformation && chatId === chatPage.chatInformation.id) {
                chatPage.liveLocationWaitingFix = false;
                appNotification.show(qsTr("Sharing your live location…"));
            }
        }
        onLiveLocationError: {
            chatPage.liveLocationWaitingFix = false;
            appNotification.show(message);
        }
    }

    onStatusChanged: {
        switch(status) {
        case PageStatus.Activating:
            _openChatTracked();
            // Ripristina la barra "ottengo posizione…" se rientrando nella chat la
            // live location è ancora in attesa del primo fix (gestita headless dal C++).
            chatPage.liveLocationWaitingFix = liveLocationManager.isPending(chatInformation.id);
            if(!chatPage.isInitialized) {
                var keyboardMessageId = chatInformation.reply_markup_message_id;
                if (keyboardMessageId && String(keyboardMessageId) !== "0") {
                    tdLibWrapper.getMessage(chatInformation.id, keyboardMessageId);
                }
                if(chatInformation.draft_message) {
                    var draftContent = chatInformation.draft_message.content;
                    if (draftContent && draftContent['@type'] === "draftMessageContentText" && draftContent.text) {
                        setComposerText(draftContent.text.text);
                        if(chatInformation.draft_message.reply_to_message_id) {
                            tdLibWrapper.getMessage(chatInformation.id, chatInformation.draft_message.reply_to_message_id);
                        }
                    }
                }
            }
            break;
        case PageStatus.Deactivating:
            messageOptionsDrawer.open = false
            // Chiudi la chat lato TDLib quando la pagina viene coperta (push di una
            // sotto-pagina o navigazione verso un'altra chat): le chat in stack non
            // restano "aperte" e i loro messaggi vengono scaricati dalla RAM.
            // Riaperta automaticamente su Activating al ritorno.
            _closeChatTracked();
            break;
        case PageStatus.Active:
            // Imposta SEMPRE il messageThreadId corretto quando la pagina è attiva
            tdLibWrapper.setCurrentMessageThreadId(chatPage.messageThreadId);
            // is_forum vero solo per supergruppi forum (topics); per i discussion thread
            // di canale (linked supergroup non-forum) deve essere false: il send deve
            // mettere reply_to=threadId, non topic_id forum.
            tdLibWrapper.setCurrentChatIsForum(!!(chatGroupInformation && chatGroupInformation.is_forum));
            // NB: qui c'era un mark-as-read immediato dell'ULTIMO messaggio del topic con
            // force=true. Siccome segnare letto l'ultimo messaggio segna letto tutto il
            // topic, aprire un topic ne azzerava il contatore anche senza leggere nulla.
            // La lettura la registra ora il solo viewMessageTimer (force=false), che segue
            // lo scroll e marca fin dove si e' arrivati davvero.
            // chatModel è un singleton C++ condiviso da tutte le ChatPage nello stack:
            // se una pagina figlio (es. discussion chat dei commenti) lo ha riassegnato,
            // tornando qui dobbiamo re-inizializzarlo per la nostra chat/thread.
            var modelMismatch = chatPage.isInitialized && (
                String(chatModel.chatId) !== String(chatInformation.id)
                || Number(chatModel.messageThreadId || 0) !== Number(chatPage.messageThreadId || 0)
            );
            if (!chatPage.isInitialized || modelMismatch) {
                chatModel.messageThreadId = chatPage.messageThreadId;
                chatModel.topicLastMessageId = chatPage.topicLastMessageId;
                chatModel.topicLastReadInboxMessageId = chatPage.topicLastReadInboxMessageId;
                // Deep-link da notifica (vai-a-messaggio): ancora il caricamento
                // iniziale al messaggio target così non carica le centinaia di
                // messaggi intermedi (evita il freeze su cold-start).
                chatModel.initialMessageId = (chatPage.messageIdToShow && !chatPage.messageThreadId)
                    ? Number(chatPage.messageIdToShow) : 0;
                chatModel.initialize(chatInformation);
            }
            if (!chatPage.isInitialized) {
                pageStack.pushAttached(Qt.resolvedUrl("ChatInformationPage.qml"), { "chatInformation" : chatInformation, "privateChatUserInformation": chatPartnerInformation, "groupInformation": chatGroupInformation, "chatOnlineMemberCount": chatOnlineMemberCount});

                if(doSendBotStartMessage) {
                    tdLibWrapper.sendBotStartMessage(chatInformation.id, chatInformation.id, sendBotStartMessageParameter, "")
                }
            }
            if (chatPage.pendingSharedResources && chatPage.pendingSharedResources.length > 0) {
                chatPage.handleSharedResources(chatPage.pendingSharedResources);
                chatPage.pendingSharedResources = [];
            }
            break;
        case PageStatus.Inactive:
            if (pageStack.depth === 1) {
                // Solo quando si torna alla overview: azzera threadId e pulisci il modello
                tdLibWrapper.setCurrentMessageThreadId(0);
                tdLibWrapper.setCurrentChatIsForum(false);
                chatModel.clear();
                // Reclama l'heap JS del motore V4: uscendo dalla chat il modello
                // è stato svuotato, ma gli oggetti JS dei messaggi (conversione
                // QVariant->JS) restano nell'heap V4 finché un gc non li libera.
                // Senza questo l'Anonymous heap fa ratchet sessione dopo sessione.
                gc();
            } else {
                resetElements();
            }

            break;
        }
    }

    Connections {
        target: tdLibWrapper
        onUserUpdated: {
            if ((isPrivateChat || isSecretChat) && chatPartnerInformation.id.toString() === userId ) {
                chatPartnerInformation = userInformation;
                updateChatPartnerStatusText();
            }
        }
        onBasicGroupUpdated: {
            if (isBasicGroup && chatGroupInformation.id.toString() === groupId ) {
                chatGroupInformation = groupInformation;
                updateGroupStatusText();
            }
        }
        onSuperGroupUpdated: {
            if (isSuperGroup && chatGroupInformation.id.toString() === groupId ) {
                chatGroupInformation = groupInformation;
                updateGroupStatusText();
            }
        }
        onChatOnlineMemberCountUpdated: {
            Debug.log(isSuperGroup, "/", isBasicGroup, "/", chatInformation.id.toString(), "/", chatId);
            if ((isSuperGroup || isBasicGroup) && chatInformation.id.toString() === chatId) {
                chatOnlineMemberCount = onlineMemberCount;
                updateGroupStatusText();
            }
        }
        onFileUpdated: {
            uploadStatusRow.visible = fileInformation.remote.is_uploading_active;
            if (uploadStatusRow.visible) {
                uploadingProgressBar.maximumValue = fileInformation.size;
                uploadingProgressBar.value = fileInformation.remote.uploaded_size;
            }
        }
        onEmojiSearchSuccessful: {
            chatPage.emojiProposals = result;
        }
        onErrorReceived: {
            Functions.handleErrorMessage(code, message);
        }
        onChatPendingJoinRequestsUpdated: {
            if (!chatInformation || chatId.toString() !== chatInformation.id.toString()) {
                return;
            }
            setPendingJoinRequests(pendingJoinRequests);
        }
        onChatJoinRequestsReceived: {
            // Risposta alla verifica autoritativa: se TDLib dichiara 0
            // richieste pendenti per questa chat, puliamo lo stato locale
            // così il banner sparisce anche se la cache lo teneva attivo.
            if (!chatInformation || chatId.toString() !== chatInformation.id.toString()) {
                return;
            }
            var actualCount = Number(totalCount);
            if (isNaN(actualCount)) {
                actualCount = 0;
            }
            if (actualCount === 0 || !requests || requests.length === 0) {
                setPendingJoinRequests({ total_count: 0, user_ids: [] });
            }
        }
        onOkReceived: {
            // L'aggiornamento del banner pending_join_requests è gestito
            // da onChatPendingJoinRequestsUpdated, che il wrapper C++
            // emette anche dopo un reject (TDLib non lo invia da solo).
        }
        onChatReplyMarkupUpdated: {
            if (String(chatId) !== String(chatInformation.id)) {
                return;
            }
            // tastiera nuova (o cambiata): si mostra; nessun messaggio = tastiera tolta
            chatPage.botKeyboardMessage = (replyMarkupMessage && replyMarkupMessage.id) ? replyMarkupMessage : null;
            chatPage.botKeyboardHidden = false;
        }
        onReceivedMessage: {
            if (message && String(chatId) === String(chatInformation.id)
                    && String(messageId) === String(chatInformation.reply_markup_message_id || "0")
                    && !chatPage.botKeyboardMessage) {
                chatPage.botKeyboardMessage = message;
            }
            if (message && (message.is_pinned || pinnedMessageListContains(message.id))) {
                schedulePinnedMessagesRefresh();
            }
            if (chatInformation.draft_message && messageId === chatInformation.draft_message.reply_to_message_id) {
                newMessageInReplyToRow.inReplyToMessage = message;
            }
            Debug.log("Received message ID: " + messageId + ", message ID to show: " + chatPage.messageIdToShow)
            if (chatPage.messageIdToShow && chatPage.messageIdToShow === String(messageId)) {
                // Deep-link da notifica: scrolla al messaggio nella chat invece di
                // aprirlo in overlay a tutto schermo.
                chatPage.showMessage(String(messageId), true);
                chatPage.messageIdToShow = "";
            }
        }
        onPinnedMessagesReceived: {
            if (!chatInformation || Number(chatInformation.id) !== Number(chatId)) {
                return;
            }
            var cache = chatPage.pinnedMessagesByThread || {};
            cache[String(messageThreadId)] = messages || [];
            chatPage.pinnedMessagesByThread = cache;
            resolvePinnedMessageFromCache();
        }
        onSecretChatReceived: {
            if (secretChatId === chatInformation.type.secret_chat_id) {
                Debug.log("[ChatPage] Received detailed information about this secret chat");
                chatPage.secretChatDetails = secretChat;
                updateChatPartnerStatusText();
                chatPage.isSecretChatReady = chatPage.secretChatDetails.state["@type"] === "secretChatStateReady";
            }
        }
        onSecretChatUpdated: {
            if (secretChatId.toString() === chatInformation.type.secret_chat_id.toString()) {
                Debug.log("[ChatPage] Detailed information about this secret chat was updated");
                chatPage.secretChatDetails = secretChat;
                updateChatPartnerStatusText();
                chatPage.isSecretChatReady = chatPage.secretChatDetails.state["@type"] === "secretChatStateReady";
            }
        }
        onCallbackQueryAnswer: {
            if(text.length > 0) { // ignore bool "alert", just show as notification:
                appNotification.show(Emoji.emojify(text, Theme.fontSizeSmall));
            }
            if(url.length > 0) {
                Functions.handleLink(url);
            }
        }
        onUserFullInfoReceived: {
            if ((isPrivateChat || isSecretChat) && userFullInfo["@extra"] === chatPartnerInformation.id.toString()) {
                chatPage.botInformation = userFullInfo;
            }
        }
        onUserFullInfoUpdated: {
            if ((isPrivateChat || isSecretChat) && userId === chatPartnerInformation.id) {
                chatPage.botInformation = userFullInfo;
            }
        }
        onSponsoredMessageReceived: {
            chatPage.containsSponsoredMessages = true;
        }
        onReactionsUpdated: {
            availableReactions = tdLibWrapper.getChatReactions(chatInformation.id);
        }
    }

    Connections {
        target: chatModel
        onMessagesReceived: {
            chatTranslateDetectTimer.restart();   // 4.1 #2
            var proxyIndex = chatProxyModel.mapRowFromSource(modelIndex, -1);
            Debug.log("[ChatPage] Messages received, view has ", chatView.count, " messages, last known message index ", proxyIndex, "("+modelIndex+"), own messages were read before index ", lastReadSentIndex);
            if (totalCount === 0) {
                if (chatPage.iterativeInitialization) {
                    chatPage.iterativeInitialization = false;
                    Debug.log("[ChatPage] actually, skipping that: No Messages in Chat.");
                    chatView.positionViewAtEnd();
                    chatPage.loading = false;
                    return;
                } else {
                    chatPage.iterativeInitialization = true;
                }
            }

            chatView.lastReadSentIndex = lastReadSentIndex;
            chatView.scrollToIndex(proxyIndex);
            chatPage.loading = false;
            if (chatOverviewItem.visible && proxyIndex >= (chatView.count - 10)) {
                chatView.inCooldown = true;
                chatModel.triggerLoadMoreFuture();
            }

            if (chatView.height > chatView.contentHeight) {
                Debug.log("[ChatPage] Chat content quite small...");
                viewMessageTimer.queueViewMessage(chatView.count - 1);
            }

            chatViewCooldownTimer.restart();
            chatViewStartupReadTimer.restart();

            /*
            // Double-tap for reactions is currently disabled, let's see if we'll ever need it again
            var remainingDoubleTapHints = appSettings.remainingDoubleTapHints;
            Debug.log("Remaining double tap hints: " + remainingDoubleTapHints);
            if (remainingDoubleTapHints > 0) {
                doubleTapHintTimer.start();
                tapHint.visible = true;
                tapHintLabel.visible = true;
                appSettings.remainingDoubleTapHints = remainingDoubleTapHints - 1;
            }
             */

        }
        onNewMessageReceived: {
            if (( chatView.manuallyScrolledToBottom && Qt.application.state === Qt.ApplicationActive ) || message.sender_id.user_id === chatPage.myUserId) {
                Debug.log("[ChatPage] Own message received or was scrolled to bottom, scrolling down to see it...");
                chatView.scrollToIndex(chatView.count - 1);
                viewMessageTimer.queueViewMessage(chatView.count - 1);
            }
        }
        onUnreadCountUpdated: {
            Debug.log("[ChatPage] Unread count updated, new count: ", unreadCount);
            chatInformation.unread_count = unreadCount;
            chatUnreadMessagesItem.visible = ( !chatPage.loading && unreadCount > 0 && chatOverviewItem.visible );
            chatUnreadMessagesCount.text = Functions.formatUnreadCount(unreadCount)
            if (unreadCount === 0 && chatPage.status === PageStatus.Active) {
                // Fix notifiche-fantasma: prima mention/reaction venivano marcate
                // lette solo se il viewMessageTimer vedeva GIÀ unread_count === 0
                // (spesso non ancora aggiornato → race persa). Qui reagiamo al
                // momento esatto in cui l'unread arriva a 0: mention/reaction
                // residue vengono lette e TDLib rimuove il loro gruppo notifiche,
                // che altrimenti ricomparirebbe al riciclo anti-RAM successivo.
                tdLibWrapper.readAllChatMentions(chatInformation.id);
                tdLibWrapper.readAllChatReactions(chatInformation.id);
            }
        }
        onLastReadSentMessageUpdated: {
            Debug.log("[ChatPage] Updating last read sent index, new index: ", lastReadSentIndex);
            chatView.lastReadSentIndex = lastReadSentIndex;
        }
        onMessagesIncrementalUpdate: {
            var proxyIndex = chatProxyModel.mapRowFromSource(modelIndex, -1);
            Debug.log("Incremental update received. View now has ", chatView.count, " messages, view is on index ", proxyIndex, "("+modelIndex+"), own messages were read before index ", lastReadSentIndex);
            chatView.lastReadSentIndex = lastReadSentIndex;
            if (!chatPage.isInitialized) {
                if (proxyIndex > -1) {
                    chatView.scrollToIndex(proxyIndex);
                }
            }
            if (chatView.height > chatView.contentHeight) {
                Debug.log("[ChatPage] Chat content quite small...");
                viewMessageTimer.queueViewMessage(chatView.count - 1);
            } else if (chatPage.messageIdToScrollTo && chatPage.messageIdToScrollTo != "") {
                showMessage(chatPage.messageIdToScrollTo, false)
            }
            chatViewCooldownTimer.restart();
            chatViewStartupReadTimer.restart();
        }
        onNotificationSettingsUpdated: {
            refreshChatInformationFromModel();
            muteChatMenuItem.text = chatInformation.notification_settings.mute_for > 0 ? qsTr("Unmute Chat") : qsTr("Mute Chat");
        }
        onPinnedMessageChanged: {
            refreshChatInformationFromModel();
            pinnedMessageItem.pinnedMessages = [];
            pinnedMessageItem.pinnedMessage = undefined;
            schedulePinnedMessagesRefresh();
        }
    }

    Connections {
        target: chatListModel
        onChatJoined: {
            appNotification.show(qsTr("You joined the chat %1").arg(chatTitle));
        }
    }

    Connections {
        target: tdLibWrapper
        onForumTopicInfoUpdated: {
            if (chatId === chatPage.chatInformation.id) {
                chatPage.currentTopicInfo = topicInfo;
            }
        }
    }

    Timer {
        id: lostFocusTimer
        interval: 200
        running: false
        repeat: false
        // Posizione cursore da applicare DOPO il refocus (-1 = non toccare). Serve
        // ai toggle di formattazione: forceActiveFocus ripristinerebbe il cursore
        // alla posizione precedente, quindi lo riposizioniamo qui, per ultimo.
        property int pendingCursorPosition: -1
        onTriggered: {
            newMessageTextField.forceActiveFocus();
            if (pendingCursorPosition >= 0) {
                var len = composerLiveText().length;
                newMessageTextField.cursorPosition = Math.min(pendingCursorPosition, len);
                pendingCursorPosition = -1;
            }
        }
    }

    Timer {
        id: textReplacementTimer
        interval: 600
        running: false
        repeat: false
        onTriggered: {
            handleMessageTextReplacement(composerLiveText(), newMessageTextField.cursorPosition);
        }
    }

    Timer {
        id: chatContactTimeUpdater
        interval: 60000
        running: isPrivateChat || isSecretChat
        repeat: true
        onTriggered: {
            updateChatPartnerStatusText();
        }
    }
    Timer {
        id: viewMessageTimer
        interval: appSettings.delayMessageRead ? 1000 : 0
        property int lastQueuedIndex: -1
        function queueViewMessage(index) {
            if (index > lastQueuedIndex) {
                lastQueuedIndex = index;
                start();
            }
        }

        onTriggered: {
            Debug.log("scroll position changed, message index: ", lastQueuedIndex);
            Debug.log("unread count: ", chatInformation.unread_count);
            if (lastQueuedIndex < 0) {
                return;
            }
            var modelIndex = chatProxyModel.mapRowToSource(lastQueuedIndex);
            if (modelIndex === undefined || modelIndex === null || modelIndex < 0) {
                lastQueuedIndex = -1
                return;
            }
            var messageToRead = chatModel.getMessage(modelIndex);
            if (!messageToRead || !messageToRead.id) {
                lastQueuedIndex = -1
                return;
            }
            if (messageToRead['@type'] === "sponsoredMessage") {
                Debug.log("sponsored message to read: ", messageToRead.id);
                tdLibWrapper.viewMessage(chatInformation.id, messageToRead.message_id, false);
                // Nei canali i sponsorizzati stanno SEMPRE in fondo (ChatModel::MessageData::lessThan)
                // e queueViewMessage tiene solo l'indice piu' alto: arrivati in fondo si leggeva
                // solo lo sponsorizzato e l'ultimo post reale restava non letto → badge mai azzerato.
                messageToRead = null;
                for (var row = lastQueuedIndex - 1; row >= 0; row--) {
                    var realIndex = chatProxyModel.mapRowToSource(row);
                    var candidate = (realIndex !== undefined && realIndex !== null && realIndex >= 0) ? chatModel.getMessage(realIndex) : null;
                    if (candidate && candidate.id && candidate['@type'] !== "sponsoredMessage") {
                        messageToRead = candidate;
                        break;
                    }
                }
            }
            if (messageToRead) {
                Debug.log("message to read: ", messageToRead.id);
                var messageId = messageToRead.id;
                if (messageToRead.media_album_id !== '0') {
                    var albumIds = chatModel.getMessageIdsForAlbum(messageToRead.media_album_id);
                    if (albumIds.length > 0) {
                        messageId = albumIds[albumIds.length - 1];
                        Debug.log("message to read last album message id: ", messageId);
                    }
                }
                if (messageId) {
                    tdLibWrapper.viewMessage(chatInformation.id, messageId, false);
                }
            }
            lastQueuedIndex = -1
            if (chatInformation.unread_count === 0) {
                tdLibWrapper.readAllChatMentions(chatInformation.id);
                tdLibWrapper.readAllChatReactions(chatInformation.id);
            }
        }
    }

    Drawer {
        id: messageOptionsDrawer

        property var myMessage: ({})
        property var userInformation: ({})
        property var additionalItemsModel: 0
        // [2.7 fix2] Gli oggetti con closure (additionalItemsModel: ban/elimina/
        // segnala) vanno tenuti QUI in una property var: assegnati a model di una
        // ListView verrebbero convertiti in QVariantMap e la funzione `action`
        // andrebbe persa (sopravvive solo `name`, stringa) → il tap era muto. Il
        // delegate invoca l'azione indicizzando jointActions[index], dove le
        // JSValue (e i NamedAction QObject) restano intatte.
        property var jointActions: []
        property var sourceItem
        property bool showCopyMessageToClipboardMenuItem
        property bool showForwardMessageMenuItem
        property bool showDeleteMessageMenuItem
        property bool showEditMessageMenuItem
        property bool showCopySelectedTextMenuItem
        property bool showQuoteSelectedTextMenuItem

        property list<NamedAction> messageOptionsModel: [
            NamedAction {
                visible: messageOptionsDrawer.showCopySelectedTextMenuItem
                name: qsTr("Copy Selected Text")
                action: function() {
                    if (messageOptionsDrawer.sourceItem) {
                        messageOptionsDrawer.sourceItem.copySelectedTextToClipboard()
                    }
                }
            },
            NamedAction {
                visible: messageOptionsDrawer.showQuoteSelectedTextMenuItem
                name: qsTr("Quote Selected Text")
                action: function() {
                    if (messageOptionsDrawer.sourceItem) {
                        messageOptionsDrawer.sourceItem.quoteSelectedTextToComposer()
                    }
                }
            },
            NamedAction {
                visible: messageOptionsDrawer.showEditMessageMenuItem
                name: qsTr("Edit Message")
                action: function() {
                    if (messageOptionsDrawer.sourceItem) {
                        messageOptionsDrawer.sourceItem.requestEditMessage()
                    }
                }
            },
            NamedAction {
                visible: messageOptionsDrawer.showCopyMessageToClipboardMenuItem
                name: qsTr("Copy Message")
                action: function() {
                    if (messageOptionsDrawer.sourceItem) {
                        messageOptionsDrawer.sourceItem.copyMessageToClipboard()
                    }
                }
            },
            NamedAction {
                // can_be_forwarded non esiste più inline (TDLib 1.8.62) → niente guardia
                // capability qui, come il forward del ContextMenu/NeonMenu (che non la usa).
                visible: messageOptionsDrawer.showForwardMessageMenuItem && messageOptionsDrawer.myMessage.can_be_saved !== false
                name: qsTr("Forward message")
                action: function () {
                    startForwardingMessages([messageOptionsDrawer.myMessage])
                }
            },
            NamedAction {
                visible: messageOptionsDrawer.showDeleteMessageMenuItem
                name: qsTr("Delete message")
                action: function() {
                    // [2.7 fix] Non passare dal delegate (sourceItem può essere già
                    // distrutto dalla ListView quando il Drawer apre): usiamo il flusso
                    // delete a livello PAGINA, che fa il fetch async delle capability +
                    // la scelta per-me/per-tutti ed è del tutto indipendente dal delegate.
                    if (messageOptionsDrawer.myMessage && typeof messageOptionsDrawer.myMessage.id !== "undefined") {
                        startBatchDelete([ messageOptionsDrawer.myMessage ]);
                    }
                }
            }
        ]

        onOpenChanged: {
            if (open) {
                var jointModel = [];
                for (var j = 0; j < additionalItemsModel.length; j++) {
                    jointModel.push(additionalItemsModel[j]);
                }
                for (var i = 0; i < messageOptionsModel.length; i++) {
                    var item = messageOptionsModel[i]
                    if (item.visible) jointModel.push(item)
                }
                // jointActions conserva gli oggetti REALI (con le closure intatte);
                // drawerListView.model riceve lo stesso array ma per la sola
                // visualizzazione (name/visible). L'azione si invoca da jointActions.
                messageOptionsDrawer.jointActions = jointModel;
                drawerListView.model = jointModel;
                focus = true // Take the focus away from the text field
            }
        }

        anchors.fill: parent
        dock: chatPage.isPortrait ? Dock.Bottom : Dock.Right
        backgroundSize: chatPage.isPortrait ? height / 3 : width / 2

        background: SilicaListView {
            id: drawerListView

            anchors.fill: parent
            clip: true

            VerticalScrollDecorator {}

            header: Row {
                id: drawerHeaderRow
                width: parent.width - ( 2 * Theme.horizontalPageMargin)
                height: messageOptionsLabel.height + Theme.paddingLarge + ( chatPage.isPortrait ? ( 2 * Theme.paddingSmall ) : 0 )
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingMedium
                Label {
                    id: messageOptionsLabel
                    text: qsTr("Additional Options")
                    color: Theme.highlightColor
                    font.pixelSize: Theme.fontSizeLarge
                    width: parent.width - closeMessageOptionsButton.width - Theme.paddingMedium
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight

                }
                IconButton {
                    id: closeMessageOptionsButton
                    icon.source: "image://theme/icon-m-clear"
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: {
                        messageOptionsDrawer.open = false
                    }
                }
            }

            delegate: ListItem {
                Label {
                    width: parent.width - ( 2 * Theme.horizontalPageMargin )
                    text: modelData.name
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.horizontalCenter: parent.horizontalCenter
                    horizontalAlignment: Text.AlignHCenter
                }
                onClicked: {
                    // Invoca l'azione dall'array che conserva le closure (vedi
                    // jointActions), NON da modelData (model = funzioni perse).
                    var entry = messageOptionsDrawer.jointActions[index];
                    if (entry && entry.action) {
                        entry.action();
                    }
                    messageOptionsDrawer.open = false
                }
                hidden: !modelData.visible
            }
        }

        SilicaFlickable {
            id: chatContainer
            // Sotto il videomessaggio la chat e' coperta, e la finestra si ridisegna a ogni
            // fotogramma: a opacita' 0 la chat non viene disegnata inutilmente.
            opacity: videoNoteOverlay.visible ? 0 : 1

            onContentYChanged: {
                // For some strange reason contentY sometimes is > 0 which doesn't make sense without a PushUpMenu (?)
                // That leads to the problem that the whole flickable is moved slightly (or sometimes considerably) up
                // which creates UX issues... As a workaround we are setting it to 0 in such cases.
                // Better solutions are highly appreciated, contributions always welcome! ;)
                if (contentY > 0) {
                    contentY = 0;
                }
            }

            anchors.fill: parent
            contentHeight: height
            contentWidth: width

            PullDownMenu {
                // ⚠️ Niente guardia su myUserId qui: nei Messaggi salvati (la chat
                // con se' stessi) nascondere il menu INTERO portava via anche la
                // ricerca, che li' serve piu' che altrove. La guardia sta ora sulle
                // singole voci che in quella chat non hanno senso.
                visible: !stickerPickerLoader.active && !messageOverlayLoader.active && !stickerSetOverlayLoader.active

                // 4.1 #2: «Traduci», come nel menu della chat di Telegram per Android. Serve a
                // far tornare la barra dopo «Nascondi» (che la spegne sul server) e a tradurre
                // chat la cui lingua il nostro riconoscimento non ha capito.
                MenuItem {
                    visible: appWindow.isPremium && !chatPage.chatTranslateBarVisible
                             && !!chatInformation && chatInformation.id !== chatPage.myUserId
                    //: Menu della chat: traduci tutti i messaggi (fa ricomparire la barra di traduzione)
                    text: qsTr("Translate")
                    onClicked: chatPage.forceChatTranslation()
                }

                // Classic: sfondo di questa chat (Telegram lo permette nelle chat
                // private e segrete; nei gruppi serve il potenziamento).
                MenuItem {
                    visible: chatPage.classic && (chatPage.isPrivateChat || chatPage.isSecretChat)
                    text: qsTr("Chat background")
                    onClicked: pageStack.push(Qt.resolvedUrl("ChatBackgroundsPage.qml"), {
                                                  "chatId": String(chatInformation.id),
                                                  "chatTitle": chatInformation.title || ""
                                              })
                }

                MenuItem {
                    id: deleteChatMenuItem
                    // isPrivateChat e' vero anche nei Messaggi salvati: senza la
                    // seconda condizione si offrirebbe di cancellare il proprio archivio.
                    visible: chatPage.isPrivateChat && chatInformation.id !== chatPage.myUserId
                    onClicked: {
                        var privateChatId = chatInformation.id;
                        Remorse.popupAction(chatPage, qsTr("Deleting chat"), function() {
                            tdLibWrapper.deleteChat(privateChatId);
                            pageStack.pop(pageStack.find( function(page){ return(page._depth === 0)} ));
                        }, 10000);
                    }
                    text: qsTr("Delete Chat")
                }

                MenuItem {
                    id: closeSecretChatMenuItem
                    visible: chatPage.isSecretChat && chatPage.secretChatDetails.state["@type"] !== "secretChatStateClosed"
                    onClicked: {
                        var secretChatId = chatPage.secretChatDetails.id;
                        Remorse.popupAction(chatPage, qsTr("Closing chat"), function() { tdLibWrapper.closeSecretChat(secretChatId) });
                    }
                    text: qsTr("Close Chat")
                }

                MenuItem {
                    id: joinLeaveChatMenuItem
                    visible: (chatPage.isSuperGroup || chatPage.isBasicGroup) && chatGroupInformation && chatGroupInformation.status["@type"] !== "chatMemberStatusBanned"
                    onClicked: {
                        if (chatPage.userIsMember) {
                            var chatId = chatInformation.id;
                            Remorse.popupAction(chatPage, qsTr("Leaving chat"), function() {
                                tdLibWrapper.leaveChat(chatId);
                                // this does not care about the response (ideally type "ok" without further reference) for now
                                pageStack.pop(pageStack.find( function(page){ return(page._depth === 0)} ));
                            });
                        } else {
                            tdLibWrapper.joinChat(chatInformation.id);
                        }
                    }
                    text: chatPage.userIsMember ? qsTr("Leave Chat") : qsTr("Join Chat")
                }

                MenuItem {
                    id: muteChatMenuItem
                    // Idem: userIsMember e' vero nei Messaggi salvati, ma silenziare
                    // se stessi non vuol dire niente.
                    visible: chatPage.userIsMember && chatInformation.id !== chatPage.myUserId
                    onClicked: {
                        var newNotificationSettings = chatInformation.notification_settings;
                        if (newNotificationSettings.mute_for > 0) {
                            newNotificationSettings.mute_for = 0;
                        } else {
                            newNotificationSettings.mute_for = 6666666;
                        }
                        newNotificationSettings.use_default_mute_for = false;
                        tdLibWrapper.setChatNotificationSettings(chatInformation.id, newNotificationSettings);
                    }
                    text: chatInformation.notification_settings.mute_for > 0 ? qsTr("Unmute Chat") : qsTr("Mute Chat")
                }

                MenuItem {
                    id: searchInChatMenuItem
                    visible: !chatPage.isSecretChat && chatOverviewItem.visible
                    onClicked: {
                        // This automatically shows the search field as well
                        chatOverviewItem.visible = false;
                        searchInChatField.focus = true;
                    }
                    text: qsTr("Search in Chat")
                }
            }

            // Tema Classic: barra superiore piena come nell'app Android.
            Rectangle {
                visible: chatPage.classic
                width: parent.width
                height: headerRow.height
                color: BarbaraTheme.panel
            }

            BackgroundItem {
                id: headerMouseArea
                height: headerRow.height
                width: parent.width
                onClicked: {
                    if (chatPage.isSelecting) {
                        chatPage.selectedMessages = [];
                    } else {
                        pageStack.navigateForward();
                    }
                }
            }

            Column {
                id: chatColumn
                width: parent.width
                height: parent.height

                Row {
                    id: headerRow
                    width: parent.width - (3 * Theme.horizontalPageMargin)
                    height: chatOverviewItem.height + ( chatPage.isPortrait ? (2 * Theme.paddingMedium) : (2 * Theme.paddingSmall) )
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Theme.paddingMedium

                    Item {
                        width: chatOverviewItem.height
                        height: chatOverviewItem.height
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: chatPage.isPortrait ? Theme.paddingMedium : Theme.paddingSmall

                        ProfileThumbnail {
                            id: chatPictureThumbnail
                            replacementStringHint: chatNameText.text
                            width: parent.height
                            height: parent.height

                            // Setting it directly may cause an stale state for the thumbnail in case the chat page
                            // was previously loaded with a picture and now it doesn't have one. Instead setting it
                            // when the ChatModel indicates a change. This also avoids flickering when the page is loaded...
                            Connections {
                                target: chatModel
                                onSmallPhotoChanged: {
                                    chatPictureThumbnail.photoData = chatModel.smallPhoto;
                                }
                            }
                        }

                        Rectangle {
                            id: chatSecretBackground
                            color: Theme.rgba(Theme.overlayBackgroundColor, Theme.opacityFaint)
                            width: chatPage.isPortrait ? Theme.fontSizeLarge : Theme.fontSizeMedium
                            height: width
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            radius: parent.width / 2
                            visible: chatPage.isSecretChat
                        }

                        Image {
                            source: "image://theme/icon-s-secure"
                            width: chatPage.isPortrait ? Theme.fontSizeSmall : Theme.fontSizeExtraSmall
                            height: width
                            anchors.centerIn: chatSecretBackground
                            visible: chatPage.isSecretChat
                        }

                    }

                    Item {
                        id: chatOverviewItem
                        opacity: visible ? 1 : 0
                        Behavior on opacity { FadeAnimation {} }
                        width: parent.width - chatPictureThumbnail.width - Theme.paddingMedium
                        height: chatNameText.height + (topicNameText.visible ? topicNameText.height : 0) + chatStatusText.height
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: chatPage.isPortrait ? Theme.paddingMedium : Theme.paddingSmall
                        // Nome chat in stile NEON come il brand "R∞Telegram" della home:
                        // alone arancione largo dietro + nucleo chiaro con glow stretto.
                        // truncationMode Elide (NON Fade): il Fade usa un layer e va in
                        // conflitto col layer.effect Glow.
                        Label {
                            id: chatNameHalo
                            // Neon con «Abilita NEON» acceso (Impostazioni > Aspetto).
                            visible: chatPage.neon && NeonStyle.enabled
                            width: chatNameText.width
                            anchors.right: parent.right
                            anchors.top: parent.top
                            text: chatNameText.text
                            textFormat: Text.StyledText
                            font.pixelSize: chatNameText.font.pixelSize
                            font.family: Theme.fontFamilyHeading
                            font.italic: true
                            color: NeonStyle.haloColor
                            truncationMode: TruncationMode.Elide
                            maximumLineCount: 1
                            layer.enabled: true
                            layer.effect: Glow {
                                color: NeonStyle.haloColor
                                radius: 18
                                samples: 37
                                spread: 0.30
                                transparentBorder: true
                            }
                        }
                        Label {
                            id: chatNameText
                            width: Math.min(implicitWidth, parent.width)
                            // Classic: titolo e stato allineati a SINISTRA, accanto all'avatar.
                            anchors.right: chatPage.classic ? undefined : parent.right
                            anchors.left: chatPage.classic ? parent.left : undefined
                            anchors.top: parent.top
                            text: chatInformation.title !== "" ? Emoji.emojify(chatInformation.title, font.pixelSize) : qsTr("Unknown")
                            textFormat: Text.StyledText
                            font.pixelSize: chatPage.isPortrait ? Theme.fontSizeLarge : Theme.fontSizeMedium
                            // Barbara: titoli in corsivo serif come il brand della home.
                            // Classic: sans in grassetto (token del tema).
                            font.family: chatPage.barbara ? BarbaraTheme.fontFamilyTitle
                                       : (chatPage.neon ? Theme.fontFamilyHeading : Theme.fontFamily)
                            font.italic: chatPage.neon || (chatPage.barbara && BarbaraTheme.titleItalic)
                            font.bold: chatPage.barbara && BarbaraTheme.titleBold
                            color: chatPage.barbara ? BarbaraTheme.ink
                                 : (chatPage.neon ? NeonStyle.titleColor : Theme.highlightColor)
                            truncationMode: TruncationMode.Elide
                            maximumLineCount: 1
                            // Alone: Neon col neon acceso, Barbara solo con ambience scura.
                            layer.enabled: (chatPage.neon && NeonStyle.enabled) || (chatPage.barbara && BarbaraTheme.glowTitles)
                            layer.effect: Glow {
                                color: chatPage.barbara ? BarbaraTheme.accent : NeonStyle.coreGlowColor
                                radius: chatPage.barbara ? BarbaraTheme.glowRadius : 6
                                samples: chatPage.barbara ? BarbaraTheme.glowSamples : 13
                                spread: chatPage.barbara ? BarbaraTheme.glowSpread : 0.55
                                transparentBorder: true
                            }
                        }
                        Label {
                            id: topicNameText
                            visible: chatPage.messageThreadId !== 0
                            width: Math.min(implicitWidth, parent.width)
                            anchors.right: chatPage.classic ? undefined : parent.right
                            anchors.left: chatPage.classic ? parent.left : undefined
                            anchors.top: chatNameText.bottom
                            text: chatPage.currentTopicInfo ? Emoji.emojify("# " + (chatPage.currentTopicInfo.name || ""), font.pixelSize) : "# …"
                            textFormat: Text.StyledText
                            font.pixelSize: chatPage.isPortrait ? Theme.fontSizeSmall : Theme.fontSizeTiny
                            font.family: Theme.fontFamilyHeading
                            color: Theme.highlightColor
                            truncationMode: TruncationMode.Fade
                            maximumLineCount: 1
                        }
                        Label {
                            id: chatStatusText
                            width: Math.min(implicitWidth, parent.width)
                            anchors {
                                right: chatPage.classic ? undefined : parent.right
                                left: chatPage.classic ? parent.left : undefined
                                bottom: parent.bottom
                            }
                            // "sta scrivendo…" (#2) ha priorità sullo stato normale.
                            text: chatPage.chatActionText !== "" ? chatPage.chatActionText : chatPage.baseStatusText
                            textFormat: Text.StyledText
                            font.pixelSize: chatPage.isPortrait ? Theme.fontSizeExtraSmall : Theme.fontSizeTiny
                            // Barbara: i metadati sono in monospace (mockup: sottotitolo
                            // mono 10px a destra del titolo).
                            font.family: chatPage.barbara ? BarbaraTheme.fontFamilyMono : Theme.fontFamilyHeading
                            color: chatPage.barbara
                                   ? (chatPage.chatActionText !== "" ? BarbaraTheme.accent : BarbaraTheme.inkSecondary)
                                   : (chatPage.chatActionText !== "" ? Theme.highlightColor
                                      : (headerMouseArea.pressed ? Theme.secondaryHighlightColor : Theme.secondaryColor))
                            truncationMode: TruncationMode.Fade
                            maximumLineCount: 1
                        }
                    }

                    Item {
                        id: searchInChatItem
                        visible: !chatOverviewItem.visible
                        opacity: visible ? 1 : 0
                        Behavior on opacity { FadeAnimation {} }
                        width: parent.width - chatPictureThumbnail.width - Theme.paddingMedium
                        height: searchInChatField.height
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: chatPage.isPortrait ? Theme.paddingSmall : 0

                        SearchField {
                            id: searchInChatField
                            visible: false
                            width: visible ? parent.width : 0
                            placeholderText: qsTr("Search in chat...")
                            active: searchInChatItem.visible
                            canHide: text === ""

                            onTextChanged: {
                                searchInChatTimer.restart();
                            }

                            onHideClicked: {
                                resetFocus();
                            }

                            EnterKey.iconSource: "image://theme/icon-m-enter-close"
                            EnterKey.onClicked: {
                                resetFocus();
                            }
                        }
                    }
                }


                PinnedMessageItem {
                    id: pinnedMessageItem
                    onRequestShowMessage: {
                        if (messageId && messageId !== "0") {
                            messageOverlayLoader.overlayMessage = undefined;
                            messageOverlayLoader.active = false;
                            chatPage.showMessage(String(messageId), true);
                        }
                    }
                    onRequestCloseMessage: {
                        messageOverlayLoader.overlayMessage = undefined;
                        messageOverlayLoader.active = false;
                        pinnedMessageItem.pinnedMessages = [];
                        pinnedMessageItem.pinnedMessage = undefined;
                    }
                }
                // 4.1 #2: «Traduci in …» / «Mostra originale (…)», come su Telegram per Android.
                ChatTranslateBar {
                    id: chatTranslateBar
                    visible: chatPage.chatTranslateBarVisible
                    translated: chatPage.chatTranslateOn
                    targetName: chatPage.languageDisplayName(chatPage.chatTranslateTarget)
                    sourceName: chatPage.chatTranslateSource !== "" ? chatPage.languageDisplayName(chatPage.chatTranslateSource) : ""
                    onToggleRequested: chatPage.setChatTranslateOn(!chatPage.chatTranslateOn)
                    onSettingsRequested: chatPage.openChatTranslateSettings()
                }
                BackgroundItem {
                    id: joinRequestsBanner
                    width: parent.width
                    height: showJoinRequestsBanner ? Theme.itemSizeSmall : 0
                    visible: height > 0
                    opacity: showJoinRequestsBanner ? 1.0 : 0.0
                    Behavior on height { SmoothedAnimation { duration: 160 } }
                    Behavior on opacity { FadeAnimation {} }
                    onClicked: {
                        openJoinRequestsPage();
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: Theme.rgba(Theme.highlightBackgroundColor, 0.20)
                    }
                    Row {
                        width: parent.width - (2 * Theme.horizontalPageMargin)
                        height: parent.height
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Theme.paddingSmall
                        layoutDirection: Qt.RightToLeft
                        Image {
                            source: "image://theme/icon-m-right"
                            width: Theme.iconSizeSmall
                            height: Theme.iconSizeSmall
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Label {
                            width: parent.width - Theme.iconSizeSmall - Theme.paddingSmall
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("%Ln join requests", "", pendingJoinRequestsCount)
                            color: Theme.highlightColor
                            font.pixelSize: Theme.fontSizeSmall
                            truncationMode: TruncationMode.Fade
                            maximumLineCount: 1
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                }

                Item {
                    id: chatViewItem
                    width: parent.width
                    height: parent.height - headerRow.height - pinnedMessageItem.height - chatTranslateBar.height - joinRequestsBanner.height - botKeyboardPanel.height - newMessageColumn.height - selectedMessagesActions.height

                    property int previousHeight;

                    Component.onCompleted: {
                        previousHeight = height;
                    }

                    onHeightChanged: {
                        if (previousHeight > height) {
                            var deltaHeight = previousHeight - height;
                            chatView.contentY = chatView.contentY + deltaHeight;
                        } else {
                            chatView.handleScrollPositionChanged();
                        }
                        previousHeight = height;
                    }

                    Timer {
                        id: chatViewCooldownTimer
                        interval: 2000
                        repeat: false
                        running: false
                        onTriggered: {
                            Debug.log("[ChatPage] Cooldown completed...");
                            chatView.inCooldown = false;

                            if (!chatPage.isInitialized) {
                                Debug.log("Page is initialized!");
                                chatPage.isInitialized = true;
                                chatView.handleScrollPositionChanged();
                            }
                        }
                    }

                    Timer {
                        id: chatViewStartupReadTimer
                        interval: 200
                        repeat: false
                        running: false
                        onTriggered: {
                            if (!chatPage.isInitialized) {
                                Debug.log("Page is initialized!");
                                chatPage.isInitialized = true;
                                chatView.handleScrollPositionChanged();
                                if (chatPage.isChannel) {
                                    tdLibWrapper.getChatSponsoredMessage(chatInformation.id);
                                }
                                if (typeof chatPage.messageToShow !== "undefined" && chatPage.messageToShow !== {}) {
                                    messageOverlayLoader.overlayMessage = chatPage.messageToShow;
                                    messageOverlayLoader.active = true;
                                }
                                if (chatPage.messageIdToShow) {
                                    // Tap su notifica (messaggio ricevuto o reaction sui
                                    // propri messaggi): porta in vista il messaggio NELLA
                                    // chat (scroll + highlight), non in overlay a tutto
                                    // schermo. showMessage carica la cronologia attorno al
                                    // messaggio se non è ancora nel modello.
                                    chatPage.showMessage(String(chatPage.messageIdToShow), true);
                                    chatPage.messageIdToShow = "";
                                }
                            }
                        }
                    }

                    Loader {
                        asynchronous: true
                        active: chatView.blurred
                        anchors.fill: chatView
                        sourceComponent: Component {
                            Rectangle {
                                color: Theme.overlayBackgroundColor
                                opacity: 0.7
                            }
                        }
                    }

                    SilicaListView {
                        id: chatView

                        visible: !blurred
                        property bool blurred: messageOverlayLoader.item || stickerPickerLoader.item || inlineQuery.hasOverlay || stickerSetOverlayLoader.item

                        anchors.fill: parent
                        opacity: chatPage.loading ? 0 : 1
                        Behavior on opacity { FadeAnimation {} }
                        clip: true
                        highlightMoveDuration: 0
                        highlightResizeDuration: 0
                        property int lastReadSentIndex: -1
                        property bool inCooldown: false
                        property bool manuallyScrolledToBottom
                        property QtObject precalculatedValues: QtObject {
                            readonly property alias page: chatPage
                            readonly property bool showUserInfo: page.isBasicGroup || ( page.isSuperGroup && !page.isChannel)
                            readonly property int profileThumbnailDimensions: showUserInfo ? Theme.itemSizeSmall : 0
                            readonly property int pageMarginDouble: 2 * Theme.horizontalPageMargin
                            readonly property int paddingMediumDouble: 2 * Theme.paddingMedium
                            readonly property int entryWidth: chatView.width - 6
                            readonly property int textItemWidth: entryWidth - profileThumbnailDimensions - Theme.paddingSmall
                            readonly property int backgroundWidth: page.isChannel ? textItemWidth : textItemWidth - pageMarginDouble
                            readonly property int backgroundRadius: textItemWidth/50
                            readonly property int textColumnWidth: backgroundWidth - Theme.horizontalPageMargin
                            // 2 righe extra-small (nome + anteprima) + spacing della Column.
                            // Misura REALE (FontMetrics.height) invece del vecchio moltiplicatore
                            // 2.571 che era leggermente troppo corto → tagliava il fondo del chip.
                            readonly property int messageInReplyToHeight: Math.ceil(2 * replyChipFontMetrics.height) + Theme.paddingSmall;
                            readonly property int webPagePreviewHeight: ( (textColumnWidth * 2 / 3) + (6 * Theme.fontSizeExtraSmall) + ( 7 * Theme.paddingSmall) )
                            readonly property bool pageIsSelecting: chatPage.isSelecting
                            // [2.8.8 STRADA 1] Vero mentre la lista è in movimento (drag, flick,
                            // quick-scroll). Le foto dei post NON scaricano/decodificano la versione
                            // piena finché la vista scorre: resta il minithumbnail (già in RAM), la
                            // piena arriva solo a vista ferma. Taglia il picco RAM/CPU del deep-scroll
                            // nei canali grossi (causa dell'OOM kill).
                            readonly property bool viewMoving: chatView.moving || chatView.flicking || chatView.dragging || chatView.quickScrollAnimating
                        }

                        function handleScrollPositionChanged() {
                            Debug.log("Current position: ", chatView.contentY);
                            Debug.log("Contains sponsored messages?", chatPage.containsSponsoredMessages);
                            if (chatOverviewItem.visible && ( chatInformation.unread_count > 0 || chatPage.containsSponsoredMessages ) ) {
                                var bottomIndex = chatView.indexAt(chatView.contentX, ( chatView.contentY + chatView.height - Theme.horizontalPageMargin ));
                                if (bottomIndex > -1) {
                                    viewMessageTimer.queueViewMessage(bottomIndex)
                                }
                            } else {
                                tdLibWrapper.readAllChatMentions(chatInformation.id);
                                tdLibWrapper.readAllChatReactions(chatInformation.id);
                            }
                            manuallyScrolledToBottom = chatView.atYEnd
                        }

                        function scrollToIndex(index, mode) {
                            if(index >= 0 && index < chatView.count) {
                                positionViewAtIndex(index, (mode === undefined) ? ListView.Contain : mode)
                                if(index === chatView.count - 1) {
                                    manuallyScrolledToBottom = true;
                                    if(!chatView.atYEnd) {
                                        chatView.positionViewAtEnd();
                                    }
                                }
                            }
                        }

                        onContentYChanged: {
                            if (!chatPage.loading && !chatView.inCooldown) {
                                if (chatView.indexAt(chatView.contentX, chatView.contentY) < 10) {
                                    Debug.log("[ChatPage] Trying to get older history items...");
                                    chatView.inCooldown = true;
                                    chatModel.triggerLoadMoreHistory();
                                } else if (chatOverviewItem.visible && chatView.indexAt(chatView.contentX, chatView.contentY) > ( count - 10)) {
                                    Debug.log("[ChatPage] Trying to get newer history items...");
                                    chatView.inCooldown = true;
                                    chatModel.triggerLoadMoreFuture();
                                }
                            }
                        }

                        onMovementEnded: {
                            handleScrollPositionChanged();
                        }

                        onQuickScrollAnimatingChanged: {
                            if (!quickScrollAnimating) {
                                handleScrollPositionChanged();
                                if(atYEnd) { // handle some false guesses from quick scroll
                                    chatView.scrollToIndex(chatView.count - 2)
                                    chatView.scrollToIndex(chatView.count - 1)
                                }
                            }
                        }

                        BoolFilterModel {
                            id: chatProxyModel
                            sourceModel: chatModel
                            filterRoleName: "album_entry_filter"
                            filterValue: false
                        }
                        model: chatProxyModel
                        header: Component {
                            Loader {
                                active: !!chatPage.botInformation
                                        && !!chatPage.botInformation.bot_info && chatPage.botInformation.bot_info.description.length > 0
                                asynchronous: true
                                width: chatView.width
                                sourceComponent: Component {
                                    Label {
                                        id: botInfoLabel
                                        topPadding: Theme.paddingLarge
                                        bottomPadding: Theme.paddingLarge
                                        leftPadding: Theme.horizontalPageMargin
                                        rightPadding: Theme.horizontalPageMargin
                                        text: Emoji.emojify(chatPage.botInformation.bot_info.description, font.pixelSize)
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.highlightColor
                                        wrapMode: Text.Wrap
                                        textFormat: Text.StyledText
                                        horizontalAlignment: Text.AlignHCenter
                                        onLinkActivated: {
                                            var chatCommand = Functions.handleLink(link);
                                            if(chatCommand) {
                                                tdLibWrapper.sendTextMessage(chatInformation.id, chatCommand);
                                            }
                                        }
                                        linkColor: Theme.primaryColor
                                        visible: (text !== "")
                                    }
                                }
                            }
                        }

                        // Altezza dell'album a MOSAICO (js/albumlayout.js), calcolata con gli
                        // stessi messaggi che userà MessagePhotoAlbum: la stima coincide con
                        // l'altezza vera e il messaggio non «salta» quando l'album si carica.
                        function albumEstimateHeight(content, parentWidth, albumId) {
                            var msgs = [{ content: content }];
                            if (albumId && albumId !== "0") {
                                chatModel.getMessagesForAlbum(albumId, 1).forEach(function(msg) { msgs.push(msg); });
                            }
                            var mosaic = AlbumLayout.calculate(msgs.map(function(msg) { return AlbumLayout.aspectOf(msg); }));
                            return mosaic.width > 0 ? Math.round(mosaic.height * parentWidth / mosaic.width) : 0;
                        }
                        function getContentComponentHeight(contentType, content, parentWidth, albumEntries, albumId) {
                            var unit;
                            switch(contentType) {
                            case "messageAnimatedEmoji":
                                return content.animated_emoji.sticker.height;
                            case "messageAnimation":
                                return Functions.getVideoHeight(parentWidth, content.animation);
                            case "messageAudio":
                            case "messageVoiceNote":
                            case "messageDocument":
                                return Theme.itemSizeLarge;
                            case "messageGame":
                                return parentWidth * 0.66666666 + Theme.itemSizeLarge; // 2 / 3;
                            case "messageLocation":
                            case "messageLiveLocation":
                            case "messageVenue":
                                return parentWidth * 0.66666666; // 2 / 3;
                            case "messageRichMessage":
                                // stima prima del caricamento: il media come un messagePhoto /
                                // messageVideo / messageAnimation + i blocchi che lo precedono
                                // (quasi sempre un titolo)
                                var richLayout = Functions.getRichMessageLayout(content);
                                if (!richLayout.mediaBlock) {
                                    return 0;
                                }
                                return getContentComponentHeight(Functions.richMediaMessageType(richLayout.mediaBlock), richLayout.mediaBlock, parentWidth, 0)
                                        + richLayout.head.length * Math.round(Theme.fontSizeLarge * 1.5);
                            case "messagePhoto":
                                if(albumEntries > 0) {
                                    return albumEstimateHeight(content, parentWidth, albumId)
                                }
                                var biggest = content.photo.sizes[content.photo.sizes.length - 1];
                                if ((biggest.width === 0 || biggest.height === 0) && content.photo.sizes.length > 1) {
                                    for (var pictureSizeIndex = (content.photo.sizes.length - 2); pictureSizeIndex >= 0; pictureSizeIndex--) {
                                        biggest = content.photo.sizes[pictureSizeIndex];
                                        if (biggest.width > 0 && biggest.height > 0) {
                                            break;
                                        }
                                    }
                                }
                                var aspectRatio = (biggest.width > 0 && biggest.height > 0) ? (biggest.width / biggest.height) : 1;
                                var targetAspectRatio = aspectRatio < 1 ? (9.0 / 16.0) : (16.0 / 9.0);
                                var previewAreaBase = parentWidth * (parentWidth * 0.66666666);
                                var previewWidth = Math.min(parentWidth, Math.sqrt(previewAreaBase * targetAspectRatio));
                                return Math.max(Theme.itemSizeExtraSmall, Math.round(previewWidth / targetAspectRatio));
                            case "messagePoll":
                                return Theme.itemSizeSmall * (4 + content.poll.options.length);
                            case "messageSticker":
                                return content.sticker.height;
                            case "messageVideo":
                                if(albumEntries > 0) {
                                    return albumEstimateHeight(content, parentWidth, albumId)
                                }
                                return Functions.getVideoHeight(parentWidth, content.video);
                            case "messageVideoNote":
                                return parentWidth
                            }
                        }

                        readonly property var delegateMessagesContent: [
                            "messageAnimatedEmoji",
                            "messageAnimation",
                            "messageAudio",
                            "messageContact",
                            // "messageDice"
                            "messageDocument",
                            "messageGame",
                            // "messageInvoice",
                            "messageLocation",
                            "messageLiveLocation",
                            // "messagePassportDataSent",
                            // "messagePaymentSuccessful",
                            "messagePhoto",
                            "messagePoll",
                            "messageRichMessage",
                            // "messageProximityAlertTriggered",
                            "messageSticker",
                            "messageVenue",
                            "messageVideo",
                            "messageVideoNote",
                            "messageVoiceNote"
                        ]

                        readonly property var simpleDelegateMessages: ["messageBasicGroupChatCreate",
                                                                       "messageChatAddMembers",
                                                                       "messageChatChangePhoto",
                                                                       "messageChatChangeTitle",
                                                                       "messageChatDeleteMember",
                                                                       "messageChatDeletePhoto",
                                                                       "messageChatJoinByLink",
                                                                       "messageChatJoinByRequest",
                                                                       "messageVideoChatStarted",
                                                                       "messageVideoChatEnded",
                                                                       "messageVideoChatScheduled",
                                                                       "messageInviteVideoChatParticipants",
                                                                       "messageChatSetTheme",
                                                                       "messageChatSetBackground",
                                                                       "messageChatSetTtl",
                                                                       "messageChatUpgradeFrom",
                                                                       "messageContactRegistered",
                                                                       // "messageExpiredPhoto", "messageExpiredVideo","messageWebsiteConnected"
                                                                       "messageGameScore",
                                                                       "messageChatUpgradeTo",
                                                                       "messageCustomServiceAction",
                                                                       "messagePinMessage",
                                                                       "messageScreenshotTaken",
                                                                       "messageSupergroupChatCreate",
                                                                       "messageUnsupported"]
                        delegate: Loader {
                            width: chatView.width
                            Component {
                                id: messageListViewItemComponent
                                MessageListViewItem {
                                    precalculatedValues: chatView.precalculatedValues
                                    neonMenu: (chatPage.neon || chatPage.barbara) ? messageNeonMenu : null
                                    reactionPopup: messageReactionPopup
                                    chatId: chatModel.chatId
                                    myMessage: model.display
                                    messageId: model.message_id
                                    messageAlbumMessageIds: model.album_message_ids
                                    messageViewCount: model.view_count
                                    reactions: model.reactions
                                    chatReactions: availableReactions
                                    messageIndex: chatProxyModel.mapRowToSource(model.index)
                                    hasContentComponent: !!myMessage.content && chatView.delegateMessagesContent.indexOf(model.content_type) > -1
                                                         && (model.content_type !== "messageRichMessage" || !!Functions.getRichMessageFirstMediaBlock(myMessage.content))
                                    canReplyToMessage: chatPage.canSendMessages
                                    onReplyToMessage: {
                                        newMessageInReplyToRow.inReplyToMessage = myMessage
                                        newMessageTextField.focus = true
                                    }
                                    onEditMessage: {
                                        beginMessageEdit(messageId, myMessage)
                                    }
                                    onForwardMessage: {
                                        startForwardingMessages([myMessage])
                                    }
                                    onQuoteSelectedText: {
                                        chatPage.quoteSelectedText(myMessage, selectedText, position)
                                    }
                                }
                            }
                            Component {
                                id: messageListViewItemSimpleComponent
                                MessageListViewItemSimple {}
                            }
                            Component {
                                id: messageListViewItemHiddenComponent
                                Item {
                                    property var myMessage: display
                                    property bool senderIsUser: myMessage.sender_id["@type"] === "messageSenderUser"
                                    property var userInformation: senderIsUser ? tdLibWrapper.getUserInformation(myMessage.sender_id.user_id) : null
                                    property bool isOwnMessage: senderIsUser && chatPage.myUserId === myMessage.sender_id.user_id
                                    height: 1
                                }
                            }
                            sourceComponent: chatView.simpleDelegateMessages.indexOf(model.content_type) > -1
                                               ? messageListViewItemSimpleComponent
                                               : messageListViewItemComponent
                        }
                        VerticalScrollDecorator { flickable: chatView }

                        ViewPlaceholder {
                            id: chatViewPlaceholder
                            enabled: chatView.count === 0
                            text: (chatPage.isSecretChat && !chatPage.isSecretChatReady) ? qsTr("This secret chat is not yet ready. Your chat partner needs to go online first.") : qsTr("This chat is empty.")
                        }
                    }

                    Column {
                        width: parent.width
                        height: loadingLabel.height + loadingBusyIndicator.height + Theme.paddingMedium
                        spacing: Theme.paddingMedium
                        anchors.verticalCenter: parent.verticalCenter

                        opacity: chatPage.loading ? 1 : 0
                        Behavior on opacity { FadeAnimation {} }
                        visible: chatPage.loading

                        InfoLabel {
                            id: loadingLabel
                            text: qsTr("Loading messages...")
                        }

                        BusyIndicator {
                            id: loadingBusyIndicator
                            anchors.horizontalCenter: parent.horizontalCenter
                            running: chatPage.loading
                            size: BusyIndicatorSize.Large
                        }
                    }

                    Item {
                        id: chatUnreadMessagesItem
                        width: Theme.fontSizeHuge
                        height: Theme.fontSizeHuge
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.paddingMedium
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Theme.paddingMedium
                        // Nei commenti dei canali (thread mode) il contatore globale
                        // della chat canale è fuorviante: l'utente è nel thread, non
                        // nella history broadcast. Lo nascondiamo.
                        visible: !chatPage.loading && chatInformation.unread_count > 0 && chatOverviewItem.visible && (!chatPage.messageThreadId || chatPage.messageThreadId === 0)
                        Rectangle {
                            id: chatUnreadMessagesCountBackground
                            color: Theme.highlightBackgroundColor
                            anchors.fill: parent
                            radius: width / 2
                            visible: chatUnreadMessagesItem.visible
                        }

                        Text {
                            id: chatUnreadMessagesCount
                            font.pixelSize: Theme.fontSizeMedium
                            font.bold: true
                            color: Theme.primaryColor
                            anchors.centerIn: chatUnreadMessagesCountBackground
                            visible: chatUnreadMessagesItem.visible
                            text: Functions.formatUnreadCount(chatInformation.unread_count)
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                chatView.scrollToIndex(chatView.count - 1 - chatInformation.unread_count)
                            }
                        }
                    }

                    Loader {
                        id: stickerPickerLoader
                        active: false
                        asynchronous: true
                        width: parent.width
                        height: active ? parent.height : 0
                        source: "../components/StickerPicker.qml"
                    }

                    Connections {
                        target: stickerPickerLoader.item
                        onStickerPicked: {
                            if (!stickerId || stickerId === "") {
                                appNotification.show(qsTr("Unable to send this sticker."));
                                return;
                            }
                            Debug.log("Sticker picked: " + stickerId);
                            stickerManager.setNeedsReload(true);
                            tdLibWrapper.sendStickerMessage(chatInformation.id, stickerId, newMessageColumn.replyToMessageId);
                            stickerPickerLoader.active = false;
                            attachmentOptionsFlickable.isNeeded = false;
                            newMessageInReplyToRow.inReplyToMessage = null;
                            newMessageColumn.editMessageId = "0";
                            newMessageColumn.quickEmojiPickerVisible = false;
                            newMessageColumn.quickPremiumEmojiPickerVisible = false;
                        }
                        onCustomEmojiPicked: {
                            insertCustomEmojiAtCursor(customEmojiId, fallbackEmoji);
                            stickerPickerLoader.active = false;
                            attachmentOptionsFlickable.isNeeded = false;
                            newMessageColumn.quickEmojiPickerVisible = false;
                            newMessageColumn.quickPremiumEmojiPickerVisible = false;
                        }
                    }

                    Loader {
                        id: messageOverlayLoader

                        property var overlayMessage;

                        active: false
                        asynchronous: true
                        width: parent.width
                        height: active ? parent.height : 0
                        sourceComponent: Component {
                            MessageOverlayFlickable {
                                overlayMessage: messageOverlayLoader.overlayMessage
                                showHeader: !chatPage.isChannel
                                onRequestClose: {
                                    messageOverlayLoader.active = false;
                                }
                            }
                        }
                    }

                    Loader {
                        id: stickerSetOverlayLoader

                        property string stickerSetId;

                        active: false
                        asynchronous: true
                        width: parent.width
                        height: active ? parent.height : 0
                        sourceComponent: Component {
                            StickerSetOverlay {
                                stickerSetId: stickerSetOverlayLoader.stickerSetId
                                onRequestClose: {
                                    stickerSetOverlayLoader.active = false;
                                }
                            }
                        }

                        onActiveChanged: {
                            if (active) {
                                attachmentOptionsFlickable.isNeeded = false;
                            }
                        }
                    }

                    InlineQuery {
                        id: inlineQuery
                        textField: newMessageTextField
                        chatId: chatInformation.id
                    }
                }

                BotKeyboard {
                    id: botKeyboardPanel
                    width: parent.width - 2 * Theme.horizontalPageMargin
                    anchors.horizontalCenter: parent.horizontalCenter
                    topPadding: Theme.paddingSmall
                    markupMessage: chatPage.botKeyboardMessage
                    visible: chatPage.hasBotKeyboard && !chatPage.botKeyboardHidden && newMessageColumn.visible
                    height: visible ? implicitHeight : 0
                    onTextButtonClicked: chatPage.sendBotKeyboardText(text)
                }

                Column {
                    id: newMessageColumn
                    spacing: Theme.paddingSmall
                    topPadding: Theme.paddingSmall + inlineQuery.buttonPadding
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: height > 0 && !(chatPage.currentTopicInfo && chatPage.currentTopicInfo.is_closed)
                    property bool translatingInput: false
                    property string originalInputText: ""

                    Connections {
                        target: tdLibWrapper
                        onTextTranslated: {
                            // Solo la pagina che ha CHIESTO la traduzione la usa: il segnale
                            // arriva a tutte le ChatPage aperte nello stack (chat aperta da
                            // un'altra chat), e senza questo controllo il testo tradotto
                            // finiva anche nel composer delle altre.
                            if (!newMessageColumn.translatingInput) {
                                return;
                            }
                            newMessageColumn.translatingInput = false
                            var converted = (translatedText !== "") ? chatPage.translatedHtmlToComposerMarkdown(translatedText) : ""
                            // Due casi di "non traducibile" lato Telegram, entrambi da segnalare
                            // invece di restare muti:
                            //  - testo VUOTO: il server non ha prodotto traduzione;
                            //  - testo IDENTICO all'originale: lingua non rilevata o già uguale
                            //    alla destinazione (es. anglicismi "emoji", "reaction"…).
                            if (converted.trim() === "" || converted.trim() === newMessageColumn.originalInputText.trim()) {
                                appNotification.show(qsTr("RooTelegram couldn't detect the language of the text — maybe you wrote a multilingual message?"))
                            } else {
                                setComposerText(converted)
                            }
                        }
                        onErrorReceived: {
                            // Sblocca il pulsante se la traduzione del testo in uscita fallisce.
                            if (extra === "translateText:" + chatPage.translateOutgoingLanguage) {
                                newMessageColumn.translatingInput = false
                            }
                        }
                        // GIF salvate (tab GIF del composer): arrivano da getSavedAnimations().
                        onSavedAnimationsReceived: {
                            newMessageColumn.quickSavedAnimations = animations;
                        }
                        // Risoluzione del bot di ricerca GIF (searchPublicChat su "gif").
                        onChatReceived: {
                            if (newMessageColumn.gifBotUserId == 0 && newMessageColumn.gifBotUsername !== ""
                                    && chat["@extra"] === "searchPublicChat:" + newMessageColumn.gifBotUsername) {
                                if (!chat.type || chat.type["@type"] !== "chatTypePrivate") return;
                                var botInfo = tdLibWrapper.getUserInformation(chat.type.user_id);
                                if (botInfo && botInfo.type && botInfo.type["@type"] === "userTypeBot" && botInfo.type.is_inline) {
                                    newMessageColumn.gifBotUserId = chat.type.user_id;
                                    if (newMessageColumn.gifSearchActive) {
                                        newMessageColumn.runGifSearch("");
                                    }
                                }
                            }
                        }
                        // Risultati della ricerca GIF (inline query verso il bot @gif).
                        onInlineQueryResults: {
                            if (extra !== "gifSearch:" + newMessageColumn.gifSearchQuery) return;
                            newMessageColumn.gifSearchLoading = false;
                            newMessageColumn.gifSearchInlineQueryId = inlineQueryId;
                            newMessageColumn.gifSearchNextOffset = nextOffset;
                            for (var i = 0; i < results.length; i++) {
                                if (results[i] && results[i]["@type"] === "inlineQueryResultAnimation") {
                                    gifSearchResultModel.append(results[i]);
                                }
                            }
                        }
                    }

                // Banner topic chiuso
                Rectangle {
                    visible: chatPage.currentTopicInfo && chatPage.currentTopicInfo.is_closed
                    width: parent.width
                    height: closedLabel.height + Theme.paddingMedium * 2
                    color: Theme.overlayBackgroundColor
                    opacity: 0.9

                    Label {
                        id: closedLabel
                        anchors.centerIn: parent
                        text: qsTr("Topic is closed")
                        color: Theme.secondaryColor
                        font.pixelSize: Theme.fontSizeSmall
                    }
                }
                    width: parent.width - ( 2 * Theme.horizontalPageMargin )
                    height: isNeeded ? implicitHeight : 0
                    Behavior on height { SmoothedAnimation { duration: 200 } }

                    readonly property bool isNeeded: !chatPage.isSelecting && chatPage.canSendMessages
                    property string replyToMessageId: "0";
                    // Citazione (#2): porzione di testo del messaggio quotato + posizione
                    // (offset UTF-16, hint per TDLib). Vuoto = reply normale senza quote.
                    property string replyQuoteText: "";
                    property int replyQuotePosition: -1;
                    property string editMessageId: "0";
                    // true se il messaggio in modifica è un media con didascalia
                    // (foto/video/...): su send si usa editMessageCaption.
                    property bool editMessageIsMedia: false;
                    // Marcatori di formattazione attivi (toggle B/I/U/S/code/spoiler):
                    // stack LIFO dei marker (es. ["**","__"]) inseriti come coppia col
                    // cursore in mezzo; ciò che si digita finisce dentro la formattazione.
                    property var activeFormatMarkers: [];
                    // Il monospazio non si combina con gli altri stili (ne' Telegram lo fa):
                    // se la selezione e' gia' monospazio, B/I/U/S si spengono. Il pulsante M
                    // invece resta ACCESO, perche' deve poter TOGLIERE il monospazio.
                    // ⚠️ Queste due property devono stare QUI, in newMessageColumn: messe nella
                    // riga dei pulsanti, i delegate leggevano newMessageColumn.selectionIsMono
                    // = undefined, e "!undefined" e' true => pulsanti sempre attivi, in silenzio.
                    property bool selectionIsMono: newMessageTextField.selectedText.length > 0
                                                   && newMessageTextField._editor
                                                   && composerFormatter.hasStyle(newMessageTextField._editor, "code",
                                                                                 Math.min(newMessageTextField.selectionStart, newMessageTextField.selectionEnd),
                                                                                 Math.max(newMessageTextField.selectionStart, newMessageTextField.selectionEnd))
                    property bool selectionIsSpoiler: newMessageTextField.selectedText.length > 0
                                                      && newMessageTextField._editor
                                                      && composerFormatter.hasStyle(newMessageTextField._editor, "spoiler",
                                                                                    Math.min(newMessageTextField.selectionStart, newMessageTextField.selectionEnd),
                                                                                    Math.max(newMessageTextField.selectionStart, newMessageTextField.selectionEnd))
                    // Stili "armati" dalla barra: vanno sul testo che si digita dopo.
                    property var activeStyles: [];
                    property bool quickEmojiPickerVisible: false;
                    property bool quickPremiumEmojiPickerVisible: false;
                    property bool quickStickerPickerVisible: false;
                    property bool quickGifPickerVisible: false;
                    property var quickSavedAnimations: [];
                    function savedAnimationRemoteId(animation) {
                        if (!animation || !animation.animation || !animation.animation.remote || !animation.animation.remote.id) return "";
                        return animation.animation.remote.id.toString();
                    }
                    // Ricerca GIF: bot inline (opzione TDLib "animation_search_bot_username",
                    // default "gif") risolto una volta, poi getInlineQueryResults come per @bot.
                    property var gifBotUserId: 0;
                    property string gifBotUsername: "";
                    property string gifSearchQuery: "";
                    property string gifSearchInlineQueryId: "";
                    property string gifSearchNextOffset: "";
                    property bool gifSearchLoading: false;
                    readonly property bool gifSearchActive: gifSearchQuery.trim() !== "";
                    function resolveGifBot() {
                        if (gifBotUserId != 0) return;
                        var u = tdLibWrapper.getOptionString("animation_search_bot_username");
                        if (!u || u === "") u = "gif";
                        gifBotUsername = u;
                        tdLibWrapper.searchPublicChat(u, false);
                    }
                    function runGifSearch(offset) {
                        if (gifBotUserId == 0) { resolveGifBot(); return; }
                        if (!gifSearchActive) return;
                        gifSearchLoading = true;
                        tdLibWrapper.getInlineQueryResults(gifBotUserId, chatInformation.id, ({}), gifSearchQuery, offset || "", "gifSearch:" + gifSearchQuery);
                    }
                    onGifSearchQueryChanged: {
                        gifSearchResultModel.clear();
                        gifSearchNextOffset = "";
                        if (gifSearchActive) {
                            gifSearchTimer.restart();
                        } else {
                            gifSearchTimer.stop();
                            gifSearchLoading = false;
                        }
                    }
                    property var quickStickerSets: [];
                    property int quickStickerSelectedSetIndex: -1;
                    function refreshQuickStickerSets() {
                        if (typeof stickerManager !== "undefined" && stickerManager) {
                            quickStickerSets = stickerManager.getInstalledStickerSets();
                            if (quickStickerSelectedSetIndex >= quickStickerSets.length) quickStickerSelectedSetIndex = -1;
                        }
                    }
                    function selectedQuickStickerList() {
                        if (quickStickerSelectedSetIndex < 0) {
                            return (typeof stickerManager !== "undefined" && stickerManager) ? stickerManager.getRecentStickers() : [];
                        }
                        if (quickStickerSelectedSetIndex >= quickStickerSets.length) return [];
                        var s = quickStickerSets[quickStickerSelectedSetIndex];
                        return (s && s.stickers) ? s.stickers : [];
                    }
                    function stickerRemoteIdFromSticker(sticker) {
                        if (!sticker || !sticker.sticker || !sticker.sticker.remote || !sticker.sticker.remote.id) return "";
                        return sticker.sticker.remote.id.toString();
                    }
                    property var customEmojiEntities: [];
                    property string previousComposerText: "";
                    property bool suspendCustomEmojiTracking: false;
                    property var installedCustomEmojiSets: stickerManager.getInstalledCustomEmojiSets();
                    property var quickPremiumEmojiSets: [];
                    property int quickPremiumSelectedSetIndex: 0;
                    // 0 = nessun limite: mostra tutti i set custom emoji
                    // installati nel quick picker premium (prima era cap a 8).
                    property int quickPremiumSetLimit: 0;
                    property int quickPremiumPerSetLimit: 120;
                    readonly property real compactAttachmentButtonSize: Math.max(Math.round(Theme.itemSizeSmall * 0.6), Theme.itemSizeExtraSmall)
                    readonly property real compactAttachmentSpacing: Math.max(Math.round(Theme.paddingSmall * 0.5), 4)

                    function customEmojiIdFromSticker(sticker) {
                        if (!sticker) {
                            return "";
                        }
                        if (sticker.custom_emoji_id) {
                            return sticker.custom_emoji_id.toString();
                        }
                        if (sticker.full_type
                                && sticker.full_type["@type"] === "stickerFullTypeCustomEmoji"
                                && sticker.full_type.custom_emoji_id) {
                            return sticker.full_type.custom_emoji_id.toString();
                        }
                        if (sticker.type
                                && sticker.type["@type"] === "stickerTypeCustomEmoji"
                                && sticker.type.custom_emoji_id) {
                            return sticker.type.custom_emoji_id.toString();
                        }
                        return "";
                    }

                    function selectedQuickPremiumSet() {
                        if (quickPremiumEmojiSets.length === 0) {
                            return null;
                        }
                        var selectedIndex = quickPremiumSelectedSetIndex;
                        if (selectedIndex < 0 || selectedIndex >= quickPremiumEmojiSets.length) {
                            selectedIndex = 0;
                        }
                        return quickPremiumEmojiSets[selectedIndex];
                    }

                    // Riordino dei gruppi (pressione prolungata su un gruppo): l'ordine
                    // va a Telegram ed e' lo stesso delle altre app (StickerManager).
                    function moveQuickPremiumSet(setId, where) {
                        var ids = [];
                        for (var i = 0; i < quickPremiumEmojiSets.length; i++) {
                            ids.push(quickPremiumEmojiSets[i].id);
                        }
                        var from = ids.indexOf(setId);
                        if (from < 0) return;
                        var to = where === "first" ? 0
                               : where === "last" ? ids.length - 1
                               : where === "prev" ? Math.max(0, from - 1)
                                                  : Math.min(ids.length - 1, from + 1);
                        if (to === from) return;
                        ids.splice(to, 0, ids.splice(from, 1)[0]);
                        quickPremiumSelectedSetIndex = to;
                        stickerManager.setCustomEmojiSetOrder(ids);
                    }

                    function quickPremiumSetPosition(setId) {
                        for (var i = 0; i < quickPremiumEmojiSets.length; i++) {
                            if (quickPremiumEmojiSets[i].id === setId) return i;
                        }
                        return -1;
                    }

                    // Porta in vista il gruppo selezionato (dopo uno spostamento puo'
                    // finire fuori dalla parte visibile della fila).
                    function showSelectedQuickPremiumSet() {
                        var row = quickPremiumSetRow;
                        for (var i = 0; i < row.children.length; i++) {
                            var chip = row.children[i];
                            if (chip.isCurrentSet === true) {
                                var flick = quickPremiumSetFlickable;
                                var maxX = Math.max(0, flick.contentWidth - flick.width);
                                if (chip.x < flick.contentX) {
                                    flick.contentX = Math.max(0, chip.x - Theme.paddingSmall);
                                } else if (chip.x + chip.width > flick.contentX + flick.width) {
                                    flick.contentX = Math.min(maxX, chip.x + chip.width - flick.width + Theme.paddingSmall);
                                }
                                return;
                            }
                        }
                    }

                    function refreshQuickPremiumEmojiSets() {
                        var result = [];
                        var sets = installedCustomEmojiSets || [];
                        var maxSets = quickPremiumSetLimit > 0 ? quickPremiumSetLimit : sets.length;
                        var maxPerSet = quickPremiumPerSetLimit > 0 ? quickPremiumPerSetLimit : 120;
                        for (var i = 0; i < sets.length && result.length < maxSets; i++) {
                            var currentSet = sets[i];
                            if (!currentSet || !currentSet.stickers) {
                                continue;
                            }
                            var setStickers = [];
                            var stickers = currentSet.stickers;
                            for (var j = 0; j < stickers.length && setStickers.length < maxPerSet; j++) {
                                var sticker = stickers[j];
                                var customEmojiId = customEmojiIdFromSticker(sticker);
                                if (customEmojiId === "") {
                                    continue;
                                }
                                sticker.custom_emoji_id = customEmojiId;
                                setStickers.push(sticker);
                            }
                            if (setStickers.length > 0) {
                                result.push({
                                    "id": currentSet.id ? currentSet.id.toString() : ("" + i),
                                    "title": currentSet.title ? currentSet.title : qsTr("Premium set"),
                                    "thumbnail": currentSet.thumbnail,
                                    "stickers": setStickers
                                });
                            }
                        }
                        quickPremiumEmojiSets = result;
                        if (quickPremiumSelectedSetIndex < 0 || quickPremiumSelectedSetIndex >= quickPremiumEmojiSets.length) {
                            quickPremiumSelectedSetIndex = 0;
                        }
                    }

                    // NIENTE listener su onInstalledCustomEmojiSetsChanged:
                    // l'assegnamento dentro il debounce sotto la fa "scattare"
                    // e si crea un feedback loop che rieseguiva il refresh
                    // ogni 80ms indefinitamente, causando lag visibile anche
                    // sulle animazioni delle custom emoji. La sincronizzazione
                    // viene fatta solo via signal dello StickerManager.

                    // Nessun pre-warming all'apertura: iterare 80 set × 120
                    // sticker (~9600 elementi) è sincrono e blocca la chat per
                    // 1-2s anche con Timer deferred (la chunked-yield non
                    // l'abbiamo). Il fallback lazy esiste già: al primo click
                    // sul bottone "premium emoji" (vedi sotto), se
                    // quickPremiumEmojiSets è vuoto, il refresh parte on-demand.
                    // Il debounce su onCustomEmojiStickerSetsReceived continua
                    // a coprire l'arrivo asincrono di nuovi set durante la
                    // sessione.

                    // Debounce: la rimozione di un set genera N response in
                    // cascata (una per ogni set restante che TDLib ci rimanda).
                    // Senza coalescenza, refreshQuickPremiumEmojiSets veniva
                    // chiamata N volte di fila e bloccava la UI. Coalesciamo
                    // a 80ms come fa StickerPicker.qml.
                    Timer {
                        id: refreshQuickPremiumDebounce
                        interval: 80
                        repeat: false
                        onTriggered: {
                            newMessageColumn.installedCustomEmojiSets = stickerManager.getInstalledCustomEmojiSets();
                            newMessageColumn.refreshQuickPremiumEmojiSets();
                            if (chatPage.pendingEmojiSetId !== "") {
                                newMessageColumn.showSelectedQuickPremiumSet();
                            }
                        }
                    }
                    // Task 3.4 #1: si ricalcola solo se la barra e' gia' stata
                    // aperta. Tocco della notifica ad app chiusa: la chat si apre
                    // mentre TDLib manda ancora i set uno per uno (li chiede
                    // updateSecondaryContentTimer dell'OverviewPage), e ogni
                    // refresh rilegge tutti i set — il thread principale non si
                    // liberava piu' (misurato sul POCO: 100% di CPU, poi abort).
                    // Se la barra e' chiusa ci pensa il tocco sul suo pulsante.
                    Connections {
                        target: stickerManager
                        onCustomEmojiStickerSetsReceived: {
                            if (newMessageColumn.quickPremiumEmojiSets.length > 0
                                    || newMessageColumn.quickPremiumEmojiPickerVisible) {
                                refreshQuickPremiumDebounce.restart();
                            }
                        }
                        onStickerSetsReceived: {
                            if (newMessageColumn.quickStickerPickerVisible) {
                                newMessageColumn.refreshQuickStickerSets();
                            }
                        }
                    }

                    InReplyToRow {
                        onInReplyToMessageChanged: {
                            if (inReplyToMessage) {
                                newMessageColumn.replyToMessageId = newMessageInReplyToRow.inReplyToMessage.id.toString()
                                newMessageInReplyToRow.visible = true;
                            } else {
                                newMessageInReplyToRow.visible = false;
                                newMessageColumn.replyToMessageId = "0";
                            }
                            // Ogni cambio del messaggio di reply azzera la quote (una
                            // reply normale non ha citazione). quoteSelectedText la
                            // reimposta DOPO aver settato inReplyToMessage.
                            newMessageColumn.replyQuoteText = "";
                            newMessageColumn.replyQuotePosition = -1;
                            newMessageInReplyToRow.quoteText = "";
                        }

                        editable: true

                        onClearRequested: {
                            newMessageInReplyToRow.inReplyToMessage = null;
                        }

                        id: newMessageInReplyToRow
                        myUserId: chatPage.myUserId
                        visible: false
                    }

                    // 4.1 #4: il menu allegati non e' piu' una fila da scorrere (le ultime voci
                    // restavano nascoste a destra) ma una scheda a comparsa con TUTTE le voci in
                    // griglia, icona ed etichetta, come il menu allegati di Telegram per Android.
                    // Il nome resta «Flickable» per i tanti punti che usano isNeeded.
                    Item {
                        id: attachmentOptionsFlickable

                        property bool isNeeded: false
                        width: chatPage.width
                        x: -Theme.horizontalPageMargin
                        height: isNeeded && !inlineQuery.userNameIsValid ? attachmentCard.height + Theme.paddingMedium : 0
                        Behavior on height { SmoothedAnimation { duration: 200 } }
                        visible: height > 0
                        clip: true

                        Rectangle {
                            id: attachmentCard
                            x: Theme.paddingMedium
                            width: parent.width - 2 * Theme.paddingMedium
                            height: attachmentOptionsRow.height + 2 * Theme.paddingMedium
                            radius: Theme.paddingLarge
                            color: chatPage.neon ? Qt.rgba(0.10, 0.04, 0, 0.94)
                                 : (BarbaraTheme.active ? BarbaraTheme.panel : Qt.rgba(Theme.highlightDimmerColor.r, Theme.highlightDimmerColor.g, Theme.highlightDimmerColor.b, 0.96))
                            border.width: chatPage.neon ? 1 : (BarbaraTheme.active ? BarbaraTheme.borderWidth : 0)
                            border.color: chatPage.neon ? Theme.rgba("#ff8a3d", 0.5) : (BarbaraTheme.active ? BarbaraTheme.glassBorder : "transparent")
                        }

                        Grid {
                            id: attachmentOptionsRow
                            readonly property int cellWidth: Math.floor(attachmentCard.width / columns)
                            x: attachmentCard.x
                            y: Theme.paddingMedium
                            columns: 5
                            rowSpacing: Theme.paddingSmall
                            // 4.1 #5: fotocamera dell'app (come Telegram per Android): scatta e allega.
                            AttachMenuButton {
                                visible: chatPage.hasSendPrivilege("can_send_photos")
                                //: Menu allegati: scatta una foto con la fotocamera
                                attachLabel: qsTr("Camera")
                                icon.source: "image://theme/icon-m-camera"
                                onClicked: {
                                    if (!appSettings.isPermissionGranted("camera")) {
                                        //: La fotocamera e' disattivata nei permessi dell'app
                                        appNotification.show(qsTr("Camera is turned off in RooTelegram settings."));
                                        return;
                                    }
                                    attachmentOptionsFlickable.isNeeded = false;
                                    newMessageColumn.quickEmojiPickerVisible = false;
                                    newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                    var cam = pageStack.push(Qt.resolvedUrl("../pages/CameraCapturePage.qml"));
                                    cam.photoTaken.connect(function(path) {
                                        attachmentPreviewRow.fileProperties = {
                                            filePath: path,
                                            fileName: path.substring(path.lastIndexOf("/") + 1),
                                            url: "file://" + path,
                                            mimeType: "image/jpeg",
                                            fileSize: 0
                                        };
                                        attachmentPreviewRow.imagePaths = [ path ];
                                        attachmentPreviewRow.isPicture = true;
                                        controlSendButton();
                                    });
                                }
                            }
                            AttachMenuButton {
                                id: attachImageIconButton
                                visible: chatPage.hasSendPrivilege("can_send_photos")
                                //: Menu allegati: foto e immagini dalla galleria
                                attachLabel: qsTr("Gallery")
                                icon.source: "image://theme/icon-m-image"
                                onClicked: {
                                    if (!appSettings.isPermissionGranted("pictures")) {
                                        appNotification.show(qsTr("Image access is turned off in RooTelegram settings."));
                                        return;
                                    }
                                    var picker = pageStack.push("Sailfish.Pickers.MultiImagePickerDialog", {
                                        allowedOrientations: chatPage.allowedOrientations
                                    })
                                    var maxAlbumSize = 10;
                                    picker.accepted.connect(function() {
                                        if (!picker.selectedContent || picker.selectedContent.count === 0) {
                                            return;
                                        }
                                        var paths = [];
                                        var firstProps = null;
                                        var totalCount = picker.selectedContent.count;
                                        var count = Math.min(totalCount, maxAlbumSize);
                                        for (var i = 0; i < count; i++) {
                                            var entry = picker.selectedContent.get(i);
                                            if (entry && entry.filePath) {
                                                paths.push(entry.filePath);
                                                if (!firstProps) {
                                                    firstProps = {
                                                        filePath: entry.filePath,
                                                        fileName: entry.fileName,
                                                        url: entry.url,
                                                        mimeType: entry.mimeType,
                                                        fileSize: entry.fileSize
                                                    };
                                                }
                                            }
                                        }
                                        if (paths.length === 0) {
                                            return;
                                        }
                                        if (totalCount > maxAlbumSize) {
                                            appNotification.show(qsTr("Telegram allows up to %1 images per album.").arg(maxAlbumSize));
                                        }
                                        attachmentOptionsFlickable.isNeeded = false;
                                        newMessageColumn.quickEmojiPickerVisible = false;
                                        newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                        Debug.log("Selected images: ", paths.length, paths[0]);
                                        attachmentPreviewRow.fileProperties = firstProps;
                                        // GIF singola: inviala come animazione, non come foto statica.
                                        if (paths.length === 1 && isGifFile(paths[0])) {
                                            attachmentPreviewRow.isAnimation = true;
                                        } else {
                                            attachmentPreviewRow.imagePaths = paths;
                                            attachmentPreviewRow.isPicture = true;
                                        }
                                        controlSendButton();
                                    });
                                }
                            }
                            AttachMenuButton {
                                visible: chatPage.hasSendPrivilege("can_send_videos")
                                //: Menu allegati: video
                                attachLabel: qsTr("Video")
                                icon.source: "image://theme/icon-m-video"
                                onClicked: {
                                    if (!appSettings.isPermissionGranted("videos")) {
                                        appNotification.show(qsTr("Video access is turned off in RooTelegram settings."));
                                        return;
                                    }
                                    var picker = pageStack.push("Sailfish.Pickers.VideoPickerPage", {
                                        allowedOrientations: chatPage.allowedOrientations
                                    })
                                    picker.selectedContentPropertiesChanged.connect(function(){
                                        attachmentOptionsFlickable.isNeeded = false;
                                        newMessageColumn.quickEmojiPickerVisible = false;
                                        newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                        Debug.log("Selected video: ", picker.selectedContentProperties.filePath );
                                        attachmentPreviewRow.fileProperties = picker.selectedContentProperties;
                                        attachmentPreviewRow.isVideo = true;
                                        controlSendButton();
                                    })
                                }
                            }
                            AttachMenuButton {
                                visible: chatPage.hasSendPrivilege("can_send_documents")
                                //: Menu allegati: file/documento
                                attachLabel: qsTr("File")
                                icon.source: "image://theme/icon-m-document"
                                onClicked: {
                                    if (!appSettings.isPermissionGranted("documents")) {
                                        appNotification.show(qsTr("File access is turned off in RooTelegram settings."));
                                        return;
                                    }
                                    var picker = pageStack.push("Sailfish.Pickers.FilePickerPage", {
                                        allowedOrientations: chatPage.allowedOrientations
                                    })
                                    picker.selectedContentPropertiesChanged.connect(function(){
                                        attachmentOptionsFlickable.isNeeded = false;
                                        newMessageColumn.quickEmojiPickerVisible = false;
                                        newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                        Debug.log("Selected document: ", picker.selectedContentProperties.filePath );
                                        attachmentPreviewRow.fileProperties = picker.selectedContentProperties;
                                        attachmentPreviewRow.isDocument = true;
                                        controlSendButton();
                                    })
                                }
                            }
                            // Articolo (messageRichMessage): funzione Premium, e non nelle chat segrete
                            AttachMenuButton {
                                visible: !chatPage.isSecretChat && chatPage.canSendMessages
                                         && !!(tdLibWrapper.userInformation && tdLibWrapper.userInformation.is_premium)
                                //: Menu allegati: articolo (messaggio impaginato, Premium)
                                attachLabel: qsTr("Article")
                                icon.source: "image://theme/icon-m-note"
                                onClicked: {
                                    pageStack.push(Qt.resolvedUrl("../pages/RichMessageComposerPage.qml"), { "chatId": chatInformation.id, "chatTitle": chatInformation.title });
                                    attachmentOptionsFlickable.isNeeded = false;
                                    newMessageColumn.quickEmojiPickerVisible = false;
                                    newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                }
                            }
                            AttachMenuButton {
                                visible: rootelegramUtils.supportsGeoLocation() && appSettings.isPermissionGranted("location") && chatPage.composerIsEmpty
                                //: Menu allegati: posizione
                                attachLabel: qsTr("Location")
                                icon.source: "image://theme/icon-m-location"
                                icon.sourceSize {
                                    width: Theme.iconSizeMedium
                                    height: Theme.iconSizeMedium
                                }
                                onClicked: {
                                    attachmentOptionsFlickable.isNeeded = false;
                                    newMessageColumn.quickEmojiPickerVisible = false;
                                    newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                    var locDialog = pageStack.push(Qt.resolvedUrl("../pages/LiveLocationDialog.qml"), {
                                        sharingActive: liveLocationManager.isSharing(chatInformation.id)
                                    });
                                    locDialog.accepted.connect(function() {
                                        if (locDialog.resultMode === "current") {
                                            // Flusso posizione statica esistente: GPS → preview → invio.
                                            rootelegramUtils.startGeoLocationUpdates();
                                            attachmentPreviewRow.isLocation = true;
                                            attachmentPreviewRow.attachmentDescription = qsTr("Location: Obtaining position...");
                                            controlSendButton();
                                        } else if (locDialog.resultMode === "live") {
                                            // La conferma ("Sharing your live location…") e la barra
                                            // "ottengo posizione…" sono pilotate dai segnali del manager
                                            // (liveLocationStarted / liveLocationPending).
                                            liveLocationManager.startLiveLocation(chatInformation.id, locDialog.resultPeriod);
                                        } else if (locDialog.resultMode === "stop") {
                                            liveLocationManager.stopLiveLocation(chatInformation.id);
                                            chatPage.liveLocationWaitingFix = false;
                                            appNotification.show(qsTr("Live location sharing stopped"));
                                        }
                                    });
                                }
                            }
                            AttachMenuButton {
                                // Invia un contatto dalla rubrica di Sailfish (#7B).
                                visible: chatPage.composerIsEmpty
                                //: Menu allegati: contatto della rubrica
                                attachLabel: qsTr("Contact")
                                icon.source: "image://theme/icon-m-contact"
                                icon.sourceSize {
                                    width: Theme.iconSizeMedium
                                    height: Theme.iconSizeMedium
                                }
                                onClicked: {
                                    if (!appSettings.isPermissionGranted("contacts")) {
                                        appNotification.show(qsTr("Contacts are turned off in RooTelegram settings."));
                                        return;
                                    }
                                    attachmentOptionsFlickable.isNeeded = false;
                                    newMessageColumn.quickEmojiPickerVisible = false;
                                    newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                    var replyId = newMessageColumn.replyToMessageId;
                                    var picker = pageStack.push(Qt.resolvedUrl("../pages/ContactPickerPage.qml"));
                                    picker.contactPicked.connect(function(firstName, lastName, phoneNumber) {
                                        tdLibWrapper.sendContactMessage(chatInformation.id, firstName, lastName, phoneNumber, replyId);
                                    });
                                }
                            }
                            AttachMenuButton {
                                visible: !(chatPage.isPrivateChat || chatPage.isSecretChat) && chatPage.hasSendPrivilege("can_send_polls")
                                //: Menu allegati: sondaggio
                                attachLabel: qsTr("Poll")
                                icon.source: "image://theme/icon-m-question"
                                onClicked: {
                                    pageStack.push(Qt.resolvedUrl("../pages/PollCreationPage.qml"), { "chatId" : chatInformation.id, groupName: chatInformation.title});
                                    attachmentOptionsFlickable.isNeeded = false;
                                    newMessageColumn.quickEmojiPickerVisible = false;
                                    newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                }
                            }
                            AttachMenuButton {
                                visible: chatPage.hasSendPrivilege("can_send_other_messages")
                                //: Menu allegati: sticker
                                attachLabel: qsTr("Stickers")
                                icon.source: "../../images/icon-m-sticker.svg"
                                icon.sourceSize {
                                    width: Theme.iconSizeMedium
                                    height: Theme.iconSizeMedium
                                }
                                highlighted: down || newMessageColumn.quickStickerPickerVisible
                                onClicked: {
                                    if (!newMessageColumn.quickStickerPickerVisible) {
                                        newMessageColumn.refreshQuickStickerSets();
                                    }
                                    newMessageColumn.quickStickerPickerVisible = !newMessageColumn.quickStickerPickerVisible;
                                    stickerPickerLoader.active = false;
                                    newMessageColumn.quickEmojiPickerVisible = false;
                                    newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                    newMessageColumn.quickGifPickerVisible = false;
                                }
                            }
                            // Tab GIF: libreria delle GIF salvate (come gli sticker, ma animazioni).
                            AttachMenuButton {
                                id: attachGifIconButton
                                visible: chatPage.hasSendPrivilege("can_send_other_messages")
                                attachLabel: "GIF"
                                // Niente icona dedicata: mostriamo la scritta "GIF" (stile Telegram),
                                // così resta leggibile su qualsiasi ambiance Silica.
                                highlighted: down || newMessageColumn.quickGifPickerVisible
                                onClicked: {
                                    newMessageColumn.quickGifPickerVisible = !newMessageColumn.quickGifPickerVisible;
                                    if (newMessageColumn.quickGifPickerVisible) {
                                        tdLibWrapper.getSavedAnimations();
                                        newMessageColumn.resolveGifBot();
                                    }
                                    stickerPickerLoader.active = false;
                                    newMessageColumn.quickStickerPickerVisible = false;
                                    newMessageColumn.quickEmojiPickerVisible = false;
                                    newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                }
                                Label {
                                    anchors.centerIn: attachGifIconButton.discItem
                                    text: "GIF"
                                    font.pixelSize: Theme.fontSizeTiny
                                    font.bold: true
                                    color: attachGifIconButton.highlighted ? Theme.highlightColor
                                                                           : (attachGifIconButton.down ? Theme.highlightColor : Theme.primaryColor)
                                }
                            }
                            AttachMenuButton {
                                id: attachEmojiIconButton
                                visible: chatPage.canSendMessages
                                //: Menu allegati: emoji
                                attachLabel: qsTr("Emoji")
                                icon.source: "../../images/icon-m-emoji.svg"
                                icon.sourceSize {
                                    width: Theme.iconSizeMedium
                                    height: Theme.iconSizeMedium
                                }
                                highlighted: down || newMessageColumn.quickEmojiPickerVisible
                                onClicked: {
                                    newMessageColumn.quickEmojiPickerVisible = !newMessageColumn.quickEmojiPickerVisible;
                                    newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                    newMessageColumn.quickStickerPickerVisible = false;
                                    newMessageColumn.quickGifPickerVisible = false;
                                    stickerPickerLoader.active = false;
                                }
                            }
                            AttachMenuButton {
                                id: attachPremiumEmojiIconButton
                                visible: chatPage.canSendMessages
                                //: Menu allegati: emoji personalizzate (Premium)
                                attachLabel: qsTr("Custom emoji")
                                icon.source: "../../images/icon-m-emoji.svg"
                                icon.sourceSize {
                                    width: Theme.iconSizeMedium
                                    height: Theme.iconSizeMedium
                                }
                                highlighted: down || newMessageColumn.quickPremiumEmojiPickerVisible
                                onClicked: {
                                    if (newMessageColumn.quickPremiumEmojiSets.length === 0) {
                                        // i set possono essere arrivati dopo l'apertura della chat
                                        newMessageColumn.installedCustomEmojiSets = stickerManager.getInstalledCustomEmojiSets();
                                        newMessageColumn.refreshQuickPremiumEmojiSets();
                                    }
                                    if (!newMessageColumn.installedCustomEmojiSets
                                            || newMessageColumn.installedCustomEmojiSets.length === 0) {
                                        tdLibWrapper.getInstalledCustomEmojiSets();
                                    }
                                    newMessageColumn.quickPremiumEmojiPickerVisible = !newMessageColumn.quickPremiumEmojiPickerVisible;
                                    stickerPickerLoader.active = false;
                                    newMessageColumn.quickEmojiPickerVisible = false;
                                    newMessageColumn.quickStickerPickerVisible = false;
                                    newMessageColumn.quickGifPickerVisible = false;
                                }
                                Label {
                                    anchors.right: attachPremiumEmojiIconButton.discItem.right
                                    anchors.bottom: attachPremiumEmojiIconButton.discItem.bottom
                                    text: "★"
                                    color: Theme.highlightColor
                                    font.pixelSize: Theme.fontSizeTiny
                                }
                            }
                        }

                    }


                    Item {
                        id: quickEmojiPickerContainer
                        width: parent.width
                        visible: newMessageColumn.quickEmojiPickerVisible && !inlineQuery.userNameIsValid
                        height: visible ? emojiPickerLoader.height : 0
                        clip: true
                        Behavior on height { SmoothedAnimation { duration: 160 } }

                        Loader {
                            id: emojiPickerLoader
                            width: parent.width
                            active: quickEmojiPickerContainer.visible
                            sourceComponent: EmojiPicker {
                                onEmojiPicked: {
                                    // Le emoji standard si usano spesso a raffica (più
                                    // faccine come rafforzativo): inseriamo l'emoji ma
                                    // teniamo aperto il pannello. Si chiude solo ritoccando
                                    // l'icona emoji (attachEmojiIconButton, che fa toggle).
                                    insertTextAtCursor(emoji);
                                    // insertTextAtCursor avvia lostFocusTimer (refocus →
                                    // tastiera): qui lo annulliamo, così scegliere un'emoji
                                    // non apre la tastiera e il pannello resta visibile.
                                    lostFocusTimer.stop();
                                }
                            }
                        }
                    }

                    Item {
                        id: quickPremiumEmojiPickerContainer
                        width: parent.width
                        visible: newMessageColumn.quickPremiumEmojiPickerVisible && !inlineQuery.userNameIsValid
                        height: visible ? quickPremiumEmojiPanelColumn.height : 0
                        clip: true
                        Behavior on height { SmoothedAnimation { duration: 160 } }
                        Column {
                            id: quickPremiumEmojiPanelColumn
                            width: parent.width
                            height: childrenRect.height
                            spacing: Theme.paddingSmall

                            Flickable {
                                id: quickPremiumSetFlickable
                                width: parent.width
                                height: newMessageColumn.quickPremiumEmojiSets.length > 0 ? (newMessageColumn.compactAttachmentButtonSize + Theme.paddingSmall) : 0
                                visible: newMessageColumn.quickPremiumEmojiSets.length > 0
                                contentWidth: Math.max(width, quickPremiumSetRow.width)
                                contentHeight: quickPremiumSetRow.height
                                clip: true

                                Row {
                                    id: quickPremiumSetRow
                                    height: newMessageColumn.compactAttachmentButtonSize
                                    // LTR: il primo set (index 0, nell'ordine di Telegram) va a sinistra.
                                    // Quando la Row è più stretta della Flickable la centriamo;
                                    // quando è più larga la lasciamo allineata a sinistra (scrolla a destra).
                                    x: width <= parent.width ? ((parent.width - width) / 2) : 0
                                    spacing: newMessageColumn.compactAttachmentSpacing
                                    leftPadding: Theme.paddingSmall
                                    rightPadding: Theme.paddingSmall

                                    Repeater {
                                        model: newMessageColumn.quickPremiumEmojiSets
                                        BackgroundItem {
                                            id: quickPremiumSetButton
                                            width: Math.min(Math.max(setTitleLabel.implicitWidth + Theme.paddingMedium * 2, Theme.itemSizeMedium), Theme.itemSizeExtraLarge * 2)
                                            height: newMessageColumn.compactAttachmentButtonSize
                                            readonly property bool isCurrentSet: index === newMessageColumn.quickPremiumSelectedSetIndex

                                            onClicked: {
                                                newMessageColumn.quickPremiumSelectedSetIndex = index;
                                            }
                                            onPressAndHold: {
                                                if (!modelData || !modelData.id) return;
                                                newMessageColumn.quickPremiumSelectedSetIndex = index;
                                                chatPage.pendingEmojiSetId = modelData.id;
                                                chatPage.pendingEmojiSetName = modelData.title || "";
                                            }

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: height / 2
                                                color: quickPremiumSetButton.isCurrentSet ? Theme.rgba(Theme.highlightColor, 0.28) : Theme.rgba(Theme.primaryColor, 0.12)
                                            }

                                            Label {
                                                id: setTitleLabel
                                                anchors.centerIn: parent
                                                width: parent.width - Theme.paddingSmall
                                                text: modelData && modelData.title ? modelData.title : qsTr("Premium set")
                                                color: quickPremiumSetButton.isCurrentSet ? Theme.highlightColor : Theme.primaryColor
                                                font.pixelSize: Theme.fontSizeExtraSmall
                                                maximumLineCount: 1
                                                truncationMode: TruncationMode.Elide
                                                horizontalAlignment: Text.AlignHCenter
                                            }
                                        }
                                    }
                                }
                            }

                            GridView {
                                id: quickPremiumEmojiGridView
                                width: parent.width
                                height: newMessageColumn.quickPremiumEmojiSets.length > 0 ? ((newMessageColumn.compactAttachmentButtonSize * 3) + Theme.paddingSmall) : 0
                                cellWidth: newMessageColumn.compactAttachmentButtonSize
                                cellHeight: newMessageColumn.compactAttachmentButtonSize
                                clip: true
                                model: {
                                    var selectedSet = newMessageColumn.selectedQuickPremiumSet();
                                    return selectedSet && selectedSet.stickers ? selectedSet.stickers : [];
                                }
                                delegate: BackgroundItem {
                                    id: quickPremiumEmojiButton
                                    width: quickPremiumEmojiGridView.cellWidth
                                    height: quickPremiumEmojiGridView.cellHeight
                                    property var stickerData: modelData
                                    property string customEmojiId: newMessageColumn.customEmojiIdFromSticker(stickerData)
                                    property string fallbackEmoji: stickerData && stickerData.emoji ? stickerData.emoji : "⭐"

                                    onClicked: {
                                        if (customEmojiId === "") {
                                            return;
                                        }
                                        // Come le emoji standard: inseriamo ma teniamo
                                        // aperto il pannello (uso a raffica) e NON apriamo
                                        // la tastiera (annulliamo il refocus differito).
                                        // Si chiude ritoccando l'icona emoji pro o inviando.
                                        insertCustomEmojiAtCursor(customEmojiId, fallbackEmoji);
                                        lostFocusTimer.stop();
                                    }

                                    TDLibThumbnail {
                                        anchors.fill: parent
                                        thumbnail: stickerData ? stickerData.thumbnail : null
                                        highlighted: quickPremiumEmojiButton.highlighted
                                    }

                                    Label {
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        font.pixelSize: Theme.fontSizeTiny
                                        text: Emoji.emojify(fallbackEmoji, font.pixelSize)
                                    }
                                }

                                VerticalScrollDecorator {}
                            }

                            Label {
                                width: parent.width - Theme.paddingMedium * 2
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: newMessageColumn.quickPremiumEmojiSets.length === 0
                                text: qsTr("No premium emoji set available")
                                color: Theme.secondaryColor
                                font.pixelSize: Theme.fontSizeExtraSmall
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                    }

                    Item {
                        id: quickStickerPickerContainer
                        width: parent.width
                        visible: newMessageColumn.quickStickerPickerVisible && !inlineQuery.userNameIsValid
                        height: visible ? quickStickerPanelColumn.height : 0
                        clip: true
                        Behavior on height { SmoothedAnimation { duration: 160 } }
                        Column {
                            id: quickStickerPanelColumn
                            width: parent.width
                            height: childrenRect.height
                            spacing: Theme.paddingSmall

                            Flickable {
                                id: quickStickerSetFlickable
                                width: parent.width
                                height: newMessageColumn.compactAttachmentButtonSize + Theme.paddingSmall
                                contentWidth: Math.max(width, quickStickerSetRow.width)
                                contentHeight: quickStickerSetRow.height
                                clip: true

                                Row {
                                    id: quickStickerSetRow
                                    height: newMessageColumn.compactAttachmentButtonSize
                                    x: width <= parent.width ? ((parent.width - width) / 2) : 0
                                    spacing: newMessageColumn.compactAttachmentSpacing
                                    leftPadding: Theme.paddingSmall
                                    rightPadding: Theme.paddingSmall

                                    BackgroundItem {
                                        id: quickStickerRecentsChip
                                        width: Math.max(recentsChipLabel.implicitWidth + Theme.paddingMedium * 2, Theme.itemSizeMedium)
                                        height: newMessageColumn.compactAttachmentButtonSize
                                        readonly property bool isCurrent: newMessageColumn.quickStickerSelectedSetIndex === -1
                                        onClicked: newMessageColumn.quickStickerSelectedSetIndex = -1
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: height / 2
                                            color: quickStickerRecentsChip.isCurrent ? Theme.rgba(Theme.highlightColor, 0.28) : Theme.rgba(Theme.primaryColor, 0.12)
                                        }
                                        Label {
                                            id: recentsChipLabel
                                            anchors.centerIn: parent
                                            text: qsTr("Recent")
                                            color: quickStickerRecentsChip.isCurrent ? Theme.highlightColor : Theme.primaryColor
                                            font.pixelSize: Theme.fontSizeExtraSmall
                                        }
                                    }

                                    Repeater {
                                        model: newMessageColumn.quickStickerSets
                                        BackgroundItem {
                                            id: quickStickerSetButton
                                            width: Math.min(Math.max(stickerSetLabel.implicitWidth + Theme.paddingMedium * 2, Theme.itemSizeMedium), Theme.itemSizeExtraLarge * 2)
                                            height: newMessageColumn.compactAttachmentButtonSize
                                            readonly property bool isCurrent: index === newMessageColumn.quickStickerSelectedSetIndex
                                            onClicked: newMessageColumn.quickStickerSelectedSetIndex = index
                                            onPressAndHold: {
                                                if (!modelData || !modelData.id) return;
                                                var stype = (modelData.sticker_type && modelData.sticker_type["@type"])
                                                            ? modelData.sticker_type["@type"] : "stickerTypeRegular";
                                                chatPage.requestDeleteSet(modelData.id, stype, modelData.title);
                                            }
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: height / 2
                                                color: quickStickerSetButton.isCurrent ? Theme.rgba(Theme.highlightColor, 0.28) : Theme.rgba(Theme.primaryColor, 0.12)
                                            }
                                            Label {
                                                id: stickerSetLabel
                                                anchors.centerIn: parent
                                                width: parent.width - Theme.paddingSmall
                                                text: modelData && modelData.title ? modelData.title : qsTr("Sticker set")
                                                color: quickStickerSetButton.isCurrent ? Theme.highlightColor : Theme.primaryColor
                                                font.pixelSize: Theme.fontSizeExtraSmall
                                                maximumLineCount: 1
                                                truncationMode: TruncationMode.Elide
                                                horizontalAlignment: Text.AlignHCenter
                                            }
                                        }
                                    }
                                }
                            }

                            GridView {
                                id: quickStickerGridView
                                width: parent.width
                                height: (newMessageColumn.compactAttachmentButtonSize * 3) + Theme.paddingSmall
                                cellWidth: newMessageColumn.compactAttachmentButtonSize
                                cellHeight: newMessageColumn.compactAttachmentButtonSize
                                clip: true
                                model: newMessageColumn.selectedQuickStickerList()
                                delegate: BackgroundItem {
                                    id: quickStickerButton
                                    width: quickStickerGridView.cellWidth
                                    height: quickStickerGridView.cellHeight
                                    onClicked: {
                                        var sid = newMessageColumn.stickerRemoteIdFromSticker(modelData);
                                        if (sid === "") return;
                                        stickerManager.setNeedsReload(true);
                                        tdLibWrapper.sendStickerMessage(chatInformation.id, sid, newMessageColumn.replyToMessageId);
                                        attachmentOptionsFlickable.isNeeded = false;
                                        newMessageInReplyToRow.inReplyToMessage = null;
                                        newMessageColumn.editMessageId = "0";
                                        newMessageColumn.quickStickerPickerVisible = false;
                                    }
                                    TDLibThumbnail {
                                        anchors.fill: parent
                                        thumbnail: modelData ? modelData.thumbnail : null
                                        highlighted: quickStickerButton.highlighted
                                    }
                                    Label {
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        font.pixelSize: Theme.fontSizeTiny
                                        text: modelData && modelData.emoji ? Emoji.emojify(modelData.emoji, font.pixelSize) : ""
                                    }
                                }
                                VerticalScrollDecorator {}
                            }

                            Label {
                                width: parent.width - Theme.paddingMedium * 2
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: quickStickerGridView.count === 0
                                text: newMessageColumn.quickStickerSelectedSetIndex === -1
                                      ? qsTr("No recent stickers")
                                      : qsTr("No stickers in this set")
                                color: Theme.secondaryColor
                                font.pixelSize: Theme.fontSizeExtraSmall
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                    }

                    // Pannello GIF salvate (clone del pannello sticker, ma con le
                    // animazioni di getSavedAnimations): tap = invia subito.
                    Item {
                        id: quickGifPickerContainer
                        width: parent.width
                        visible: newMessageColumn.quickGifPickerVisible && !inlineQuery.userNameIsValid
                        height: visible ? quickGifPanelColumn.height : 0
                        clip: true
                        Behavior on height { SmoothedAnimation { duration: 160 } }
                        Column {
                            id: quickGifPanelColumn
                            width: parent.width
                            height: childrenRect.height
                            spacing: Theme.paddingSmall

                            SearchField {
                                id: gifSearchField
                                width: parent.width
                                placeholderText: qsTr("Search GIFs")
                                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                                onTextChanged: newMessageColumn.gifSearchQuery = text
                                EnterKey.iconSource: "image://theme/icon-m-enter-close"
                                EnterKey.onClicked: focus = false
                            }

                            // Griglia delle GIF SALVATE (tab di default, quando non si cerca).
                            GridView {
                                id: quickGifGridView
                                width: parent.width
                                visible: !newMessageColumn.gifSearchActive
                                height: visible ? (cellHeight * 3) : 0
                                cellWidth: Math.floor(width / 3)
                                cellHeight: Math.round(cellWidth * 0.75)
                                clip: true
                                model: newMessageColumn.quickSavedAnimations
                                delegate: BackgroundItem {
                                    id: quickGifButton
                                    width: quickGifGridView.cellWidth
                                    height: quickGifGridView.cellHeight
                                    onClicked: {
                                        var aid = newMessageColumn.savedAnimationRemoteId(modelData);
                                        if (aid === "") return;
                                        tdLibWrapper.sendSavedAnimation(chatInformation.id, aid, newMessageColumn.replyToMessageId);
                                        attachmentOptionsFlickable.isNeeded = false;
                                        newMessageInReplyToRow.inReplyToMessage = null;
                                        newMessageColumn.editMessageId = "0";
                                        newMessageColumn.quickGifPickerVisible = false;
                                    }
                                    TDLibThumbnail {
                                        anchors.fill: parent
                                        anchors.margins: Theme.paddingSmall / 2
                                        thumbnail: modelData ? modelData.thumbnail : null
                                        minithumbnail: modelData ? modelData.minithumbnail : null
                                        fillMode: Image.PreserveAspectCrop
                                        highlighted: quickGifButton.highlighted
                                    }
                                }
                                VerticalScrollDecorator {}
                            }

                            // Griglia dei RISULTATI di ricerca (inline query verso @gif).
                            GridView {
                                id: quickGifSearchGridView
                                width: parent.width
                                visible: newMessageColumn.gifSearchActive
                                height: visible ? (cellHeight * 3) : 0
                                cellWidth: Math.floor(width / 3)
                                cellHeight: Math.round(cellWidth * 0.75)
                                clip: true
                                model: gifSearchResultModel
                                onContentYChanged: {
                                    if (!newMessageColumn.gifSearchLoading && newMessageColumn.gifSearchNextOffset
                                            && contentHeight - contentY - height < cellHeight) {
                                        newMessageColumn.runGifSearch(newMessageColumn.gifSearchNextOffset);
                                    }
                                }
                                delegate: BackgroundItem {
                                    id: quickGifSearchButton
                                    width: quickGifSearchGridView.cellWidth
                                    height: quickGifSearchGridView.cellHeight
                                    onClicked: {
                                        if (!model.id || newMessageColumn.gifSearchInlineQueryId === "") return;
                                        tdLibWrapper.sendInlineQueryResultMessage(chatInformation.id, 0, newMessageColumn.replyToMessageId, newMessageColumn.gifSearchInlineQueryId, model.id);
                                        attachmentOptionsFlickable.isNeeded = false;
                                        newMessageInReplyToRow.inReplyToMessage = null;
                                        newMessageColumn.editMessageId = "0";
                                        newMessageColumn.quickGifPickerVisible = false;
                                    }
                                    TDLibThumbnail {
                                        anchors.fill: parent
                                        anchors.margins: Theme.paddingSmall / 2
                                        thumbnail: model.animation ? model.animation.thumbnail : null
                                        minithumbnail: model.animation ? model.animation.minithumbnail : null
                                        fillMode: Image.PreserveAspectCrop
                                        highlighted: quickGifSearchButton.highlighted
                                    }
                                }
                                VerticalScrollDecorator {}
                            }

                            BusyIndicator {
                                anchors.horizontalCenter: parent.horizontalCenter
                                size: BusyIndicatorSize.Small
                                running: newMessageColumn.gifSearchActive && newMessageColumn.gifSearchLoading && gifSearchResultModel.count === 0
                                visible: running
                            }

                            Label {
                                width: parent.width - Theme.paddingMedium * 2
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: !newMessageColumn.gifSearchActive && quickGifGridView.count === 0
                                text: qsTr("No saved GIFs")
                                color: Theme.secondaryColor
                                font.pixelSize: Theme.fontSizeExtraSmall
                                horizontalAlignment: Text.AlignHCenter
                            }

                            Label {
                                width: parent.width - Theme.paddingMedium * 2
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: newMessageColumn.gifSearchActive && gifSearchResultModel.count === 0 && !newMessageColumn.gifSearchLoading
                                text: qsTr("No GIFs found")
                                color: Theme.secondaryColor
                                font.pixelSize: Theme.fontSizeExtraSmall
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }

                        ListModel {
                            id: gifSearchResultModel
                            dynamicRoles: true
                        }

                        Timer {
                            id: gifSearchTimer
                            interval: 600
                            onTriggered: newMessageColumn.runGifSearch("")
                        }
                    }

                    Row {
                        id: attachmentPreviewRow
                        // isLocation incluso: la barra deve comparire SUBITO con
                        // "ottengo posizione…", non solo quando arriva il fix GPS
                        // (locationData si popola dopo, all'arrivo della posizione).
                        visible: (!!locationData || isLocation || !!fileProperties) && !inlineQuery.userNameIsValid
                        spacing: Theme.paddingMedium
                        width: parent.width
                        layoutDirection: Qt.RightToLeft
                        anchors.right: parent.right

                        property bool isPicture: false;
                        property bool isVideo: false;
                        property bool isAnimation: false;
                        property bool isDocument: false;
                        property bool isLocation: false;
                        property var locationData: null;
                        property var geocodedAddress: qsTr("Unknown address")
                        property var fileProperties: null;
                        property var imagePaths: [];
                        property string attachmentDescription: "";
                        property real landscapePreviewAspectRatio: (16.0 / 9.0);
                        property real portraitPreviewAspectRatio: (9.0 / 16.0);
                        property real picturePreviewAspectRatio: landscapePreviewAspectRatio;
                        readonly property real previewAreaBase: Theme.itemSizeMedium * Theme.itemSizeMedium;
                        readonly property real picturePreviewWidth: Math.round(Math.sqrt(previewAreaBase * picturePreviewAspectRatio));
                        readonly property real picturePreviewHeight: Math.round(Math.sqrt(previewAreaBase / picturePreviewAspectRatio));

                        function getLocationDescription() {
                            return qsTr("Location (%1/%2)").arg(attachmentPreviewRow.locationData.latitude).arg(attachmentPreviewRow.locationData.longitude) + " | "
                                    + qsTr("Accuracy: %1m").arg(attachmentPreviewRow.locationData.horizontalAccuracy) + "\n"
                                    + attachmentPreviewRow.geocodedAddress;
                        }
                        function getAttachmentFileUrl() {
                            if (!attachmentPreviewRow.fileProperties) {
                                return "";
                            }
                            var directUrl = attachmentPreviewRow.fileProperties.url ? attachmentPreviewRow.fileProperties.url.toString() : "";
                            if (directUrl !== "") {
                                return directUrl;
                            }
                            var filePath = attachmentPreviewRow.fileProperties.filePath ? attachmentPreviewRow.fileProperties.filePath.toString() : "";
                            if (filePath === "") {
                                return "";
                            }
                            if (filePath.indexOf("file://") === 0) {
                                return filePath;
                            }
                            return "file://" + encodeURI(filePath);
                        }

                        function updatePicturePreviewAspectRatio() {
                            if (!attachmentPreviewRow.isPicture || !attachmentPreviewRow.fileProperties) {
                                attachmentPreviewRow.picturePreviewAspectRatio = attachmentPreviewRow.landscapePreviewAspectRatio;
                                return;
                            }

                            var pixelWidth = Number(attachmentPreviewRow.fileProperties.width || attachmentPreviewRow.fileProperties.imageWidth || attachmentPreviewRow.fileProperties.pixelWidth || 0);
                            var pixelHeight = Number(attachmentPreviewRow.fileProperties.height || attachmentPreviewRow.fileProperties.imageHeight || attachmentPreviewRow.fileProperties.pixelHeight || 0);
                            var orientationValue = Number(
                                        attachmentPreviewRow.fileProperties.orientation
                                        || attachmentPreviewRow.fileProperties.imageOrientation
                                        || attachmentPreviewRow.fileProperties.exifOrientation
                                        || 0);

                            if (orientationValue >= 5 && orientationValue <= 8) {
                                var swappedWidth = pixelWidth;
                                pixelWidth = pixelHeight;
                                pixelHeight = swappedWidth;
                            }

                            if (!(pixelWidth > 0 && pixelHeight > 0) && attachmentPreviewOrientationProbe.status === Image.Ready) {
                                pixelWidth = Number(attachmentPreviewOrientationProbe.implicitWidth || attachmentPreviewOrientationProbe.sourceSize.width || 0);
                                pixelHeight = Number(attachmentPreviewOrientationProbe.implicitHeight || attachmentPreviewOrientationProbe.sourceSize.height || 0);
                            }

                            if (!(pixelWidth > 0 && pixelHeight > 0)) {
                                attachmentPreviewRow.picturePreviewAspectRatio = attachmentPreviewRow.landscapePreviewAspectRatio;
                                return;
                            }

                            attachmentPreviewRow.picturePreviewAspectRatio = (pixelHeight > pixelWidth)
                                    ? attachmentPreviewRow.portraitPreviewAspectRatio
                                    : attachmentPreviewRow.landscapePreviewAspectRatio;
                        }

                        onFilePropertiesChanged: updatePicturePreviewAspectRatio()
                        onIsPictureChanged: updatePicturePreviewAspectRatio()

                        Connections {
                            target: rootelegramUtils
                            onNewPositionInformation: {
                                attachmentPreviewRow.locationData = positionInformation;
                                if (attachmentPreviewRow.isLocation) {
                                    attachmentPreviewRow.attachmentDescription = attachmentPreviewRow.getLocationDescription();
                                }
                            }
                            onNewGeocodedAddress: {
                                attachmentPreviewRow.geocodedAddress = geocodedAddress;
                                if (attachmentPreviewRow.isLocation) {
                                    attachmentPreviewRow.attachmentDescription = attachmentPreviewRow.getLocationDescription();
                                }
                            }
                        }

                        Image {
                            id: attachmentPreviewOrientationProbe
                            visible: false
                            asynchronous: true
                            autoTransform: true
                            source: (attachmentPreviewRow.isPicture && !!attachmentPreviewRow.fileProperties) ? attachmentPreviewRow.getAttachmentFileUrl() : ""
                            onStatusChanged: attachmentPreviewRow.updatePicturePreviewAspectRatio()
                        }
                        IconButton {
                            id: removeAttachmentsIconButton
                            icon.source: "image://theme/icon-m-clear"
                            onClicked: {
                                clearAttachmentPreviewRow();
                                controlSendButton();
                            }
                        }

                        Thumbnail {
                            id: attachmentPreviewImage
                            width: attachmentPreviewRow.isPicture ? attachmentPreviewRow.picturePreviewWidth : Theme.itemSizeMedium
                            height: attachmentPreviewRow.isPicture ? attachmentPreviewRow.picturePreviewHeight : Theme.itemSizeMedium
                            sourceSize.width: width
                            sourceSize.height: height

                            fillMode: Thumbnail.PreserveAspectCrop
                            mimeType: !!attachmentPreviewRow.fileProperties ? attachmentPreviewRow.fileProperties.mimeType || "" : ""
                            source: !!attachmentPreviewRow.fileProperties ? attachmentPreviewRow.getAttachmentFileUrl() : ""
                            visible: attachmentPreviewRow.isPicture || attachmentPreviewRow.isVideo || attachmentPreviewRow.isAnimation

                            Rectangle {
                                id: albumCountBadge
                                visible: attachmentPreviewRow.isPicture && attachmentPreviewRow.imagePaths && attachmentPreviewRow.imagePaths.length > 1
                                anchors {
                                    right: parent.right
                                    bottom: parent.bottom
                                    margins: Theme.paddingSmall
                                }
                                width: albumCountLabel.implicitWidth + Theme.paddingMedium
                                height: albumCountLabel.implicitHeight + Theme.paddingSmall
                                radius: height / 2
                                color: Theme.rgba(Theme.highlightBackgroundColor, Theme.opacityHigh)

                                Label {
                                    id: albumCountLabel
                                    anchors.centerIn: parent
                                    text: "+" + (attachmentPreviewRow.imagePaths ? attachmentPreviewRow.imagePaths.length : 0)
                                    color: Theme.primaryColor
                                    font.pixelSize: Theme.fontSizeExtraSmall
                                    font.bold: true
                                }
                            }
                        }

                        Label {
                            id: attachmentPreviewText
                            font.pixelSize: Theme.fontSizeSmall
                            text: attachmentPreviewRow.isLocation ? attachmentPreviewRow.attachmentDescription : ( !!attachmentPreviewRow.fileProperties ? attachmentPreviewRow.fileProperties.fileName || "" : "" );
                            anchors.verticalCenter: parent.verticalCenter

                            width: parent.width - removeAttachmentsIconButton.width - Theme.paddingMedium
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            truncationMode: TruncationMode.Fade
                            color: Theme.secondaryColor
                            visible: attachmentPreviewRow.isDocument || attachmentPreviewRow.isLocation
                        }
                    }

                    Row {
                        // Barra di stato della live location: compare quando la
                        // condivisione in tempo reale è in attesa del primo fix GPS
                        // ("ottengo posizione…"), come per la posizione statica. La X
                        // annulla la condivisione prima ancora che parta il messaggio.
                        id: liveLocationStatusRow
                        visible: chatPage.liveLocationWaitingFix && !inlineQuery.userNameIsValid
                        spacing: Theme.paddingMedium
                        width: parent.width
                        layoutDirection: Qt.RightToLeft
                        anchors.right: parent.right

                        IconButton {
                            id: liveLocationCancelButton
                            icon.source: "image://theme/icon-m-clear"
                            onClicked: {
                                liveLocationManager.stopLiveLocation(chatInformation.id);
                                chatPage.liveLocationWaitingFix = false;
                                appNotification.show(qsTr("Live location sharing stopped"));
                            }
                        }

                        BusyIndicator {
                            anchors.verticalCenter: parent.verticalCenter
                            size: BusyIndicatorSize.Small
                            running: liveLocationStatusRow.visible
                        }

                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - liveLocationCancelButton.width - 2 * Theme.paddingMedium - Theme.itemSizeSmall
                            text: qsTr("Live location: Obtaining position...")
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            truncationMode: TruncationMode.Fade
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.secondaryColor
                        }
                    }

                    Row {
                        id: uploadStatusRow
                        visible: false
                        spacing: Theme.paddingMedium
                        width: parent.width
                        anchors.right: parent.right

                        Text {
                            id: uploadingText
                            font.pixelSize: Theme.fontSizeSmall
                            text: qsTr("Uploading...")
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.secondaryColor
                            visible: uploadStatusRow.visible
                        }

                        ProgressBar {
                            id: uploadingProgressBar
                            minimumValue: 0
                            maximumValue: 100
                            value: 0
                            visible: uploadStatusRow.visible
                            width: parent.width - uploadingText.width - Theme.paddingMedium
                        }

                    }

                    Column {
                        id: emojiColumn
                        width: parent.width
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: emojiProposals ? ( emojiProposals.length > 0 ? true : false ) : false
                        opacity: emojiProposals ? ( emojiProposals.length > 0 ? 1 : 0 ) : 0
                        Behavior on opacity { NumberAnimation {} }
                        spacing: Theme.paddingMedium

                        Flickable {
                            width: parent.width
                            height: emojiResultRow.height + Theme.paddingSmall
                            anchors.horizontalCenter: parent.horizontalCenter
                            contentWidth: emojiResultRow.width
                            clip: true
                            Row {
                                id: emojiResultRow
                                spacing: Theme.paddingMedium
                                Repeater {
                                    model: emojiProposals

                                    Item {
                                        height: singleEmojiRow.height
                                        width: singleEmojiRow.width

                                        Row {
                                            id: singleEmojiRow
                                            spacing: Theme.paddingSmall

                                            Image {
                                                id: emojiPicture
                                                source: "../js/emoji/" + modelData.file_name +".svg"
                                                width: Theme.fontSizeLarge
                                                height: Theme.fontSizeLarge
                                            }

                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: {
                                                replaceMessageText(composerLiveText(), newMessageTextField.cursorPosition, modelData.emoji);
                                                emojiProposals = null;
                                            }
                                        }
                                    }

                                }
                            }
                        }
                    }

                    Column {
                        id: atMentionColumn
                        width: parent.width
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: opacity > 0
                        opacity: knownUsersRepeater.count > 0 ? 1 : 0
                        Behavior on opacity { NumberAnimation {} }
                        height: knownUsersRepeater.count > 0 ? childrenRect.height : 0
                        Behavior on height { SmoothedAnimation { duration: 200 } }
                        spacing: Theme.paddingMedium

                        Flickable {
                            width: parent.width
                            height: atMentionResultRow.height + Theme.paddingSmall
                            anchors.horizontalCenter: parent.horizontalCenter
                            contentWidth: atMentionResultRow.width
                            clip: true
                            Row {
                                id: atMentionResultRow
                                spacing: Theme.paddingMedium
                                Repeater {
                                    id: knownUsersRepeater

                                    Item {
                                        id: knownUserItem
                                        height: singleAtMentionRow.height
                                        width: singleAtMentionRow.width

                                        // Lo username si rilegge AL TOCCO: i dati dell'utente possono
                                        // essere arrivati dopo la costruzione del suggerimento, e solo
                                        // se manca davvero si ripiega sulla forma @<id>(<nome>).
                                        function atMentionText() {
                                            var liveUsername = Functions.getPrimaryUsername(tdLibWrapper.getUserInformation(String(user_id)));
                                            var mentionUsername = liveUsername || user_name;
                                            return "@" + (mentionUsername ? mentionUsername : user_id + "(" + title + ")");
                                        }

                                        Row {
                                            id: singleAtMentionRow
                                            spacing: Theme.paddingSmall

                                            Item {
                                                width: Theme.fontSizeHuge
                                                height: Theme.fontSizeHuge
                                                anchors.verticalCenter: parent.verticalCenter
                                                ProfileThumbnail {
                                                    id: atMentionThumbnail
                                                    replacementStringHint: title
                                                    width: parent.width
                                                    height: parent.width
                                                    photoData: photo_small
                                                }
                                            }

                                            Column {
                                                Text {
                                                    text: Emoji.emojify(title, Theme.fontSizeExtraSmall)
                                                    textFormat: Text.StyledText
                                                    color: Theme.primaryColor
                                                    font.pixelSize: Theme.fontSizeExtraSmall
                                                    font.bold: true
                                                }
                                                Text {
                                                    id: userHandleText
                                                    text: user_handle
                                                    textFormat: Text.StyledText
                                                    color: Theme.primaryColor
                                                    font.pixelSize: Theme.fontSizeExtraSmall
                                                }
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: {
                                                replaceMessageText(composerLiveText(), newMessageTextField.cursorPosition, knownUserItem.atMentionText());
                                                knownUsersRepeater.model = undefined;
                                            }
                                        }
                                    }

                                }
                            }
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: Theme.paddingSmall
                        visible: newMessageColumn.editMessageId !== "0"

                        Text {
                            width: parent.width - Theme.paddingSmall - removeEditMessageIconButton.width

                            anchors.verticalCenter: parent.verticalCenter

                            id: editMessageText
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                            text: qsTr("Edit Message")
                            color: Theme.secondaryColor
                        }

                        IconButton {
                            id: removeEditMessageIconButton
                            icon.source: "image://theme/icon-m-clear"
                            onClicked: {
                                newMessageColumn.editMessageId = "0";
                                newMessageColumn.customEmojiEntities = [];
                                newMessageColumn.previousComposerText = "";
                                setComposerText("");
                            }
                        }
                    }

                    Item {
                        id: formattingRow
                        width: parent.width
                        height: Theme.itemSizeExtraSmall
                        visible: chatPage.canSendMessages && !inlineQuery.userNameIsValid

                        // Globo traduzione: staccato dai tasti formato, allineato a sinistra,
                        // stessa dimensione. Sempre visibile; toast se il testo è vuoto.
                        Item {
                            id: translateFormatButton
                            // Classic: il globo sta dentro la pillola del composer.
                            visible: !chatPage.classic
                            width: !chatPage.classic ? newMessageColumn.compactAttachmentButtonSize : 0
                            height: newMessageColumn.compactAttachmentButtonSize
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            opacity: newMessageColumn.translatingInput ? 0.4 : 1.0
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                // 4.1 #7: disco pieno come gli altri tondi della riga.
                                color: chatPage.formatButtonFill
                                border.width: 1
                                border.color: chatPage.neon ? Theme.rgba("#ff8a3d", 0.4) : Theme.rgba(Theme.primaryColor, 0.4)
                            }
                            // Alone neon arancione dietro l'icona mappamondo (solo Neon).
                            Glow {
                                visible: chatPage.neon
                                anchors.fill: translateGlobeIcon
                                source: translateGlobeIcon
                                // Stretto: con 8 l'alone impastava le stelline di ✦Ai.
                                radius: 4
                                samples: 9
                                color: "#ff8a3d"
                                z: -1
                            }
                            // 4.1 #6: «AI» al posto del globo (apre l'Editor IA).
                            AiSparkleIcon {
                                id: translateGlobeIcon
                                anchors.centerIn: parent
                                width: implicitWidth
                                height: implicitHeight
                                size: parent.height * 0.36
                                // Regola «Always use in this chat» attiva: icona evidenziata.
                                color: chatPage.aiRuleJson !== "" ? Theme.highlightColor
                                     : (chatPage.neon ? "#ff9a3d" : chatPage.formatButtonInk)
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !newMessageColumn.translatingInput
                                onClicked: chatPage.openAiEditor()
                            }
                        }


                        Row {
                            id: selectionOnlyButtonsRow
                            // ⚠️ NON al bordo sinistro: li' c'e' gia' il globo della traduzione e i
                            // due si sovrapponevano. Si parte da dove finisce il globo.
                            anchors.left: translateFormatButton.right
                            anchors.leftMargin: newMessageColumn.compactAttachmentSpacing
                            anchors.verticalCenter: parent.verticalCenter
                            height: Theme.itemSizeExtraSmall
                            spacing: newMessageColumn.compactAttachmentSpacing
                            // Senza testo selezionato non hanno nulla su cui agire: spenti.
                            property bool hasSelection: newMessageTextField.selectedText.length > 0

                            Repeater {
                                model: [
                                    { "label": "M",  "style": "code" },
                                    { "label": "||", "style": "spoiler" }
                                ]
                                delegate: Item {
                                    id: selBtn
                                    width: newMessageColumn.compactAttachmentButtonSize
                                    height: width
                                    // Spenti senza selezione: sbiadisce la lettera, non il disco
                                    // (con tutto il pulsante al 35% sparivano sopra le foto).
                                    readonly property real inkOpacity: selectionOnlyButtonsRow.hasSelection ? 1.0 : 0.4
                                    // Acceso = la selezione ha GIA' quello stile, quindi premendo
                                    // lo si toglie. Senza questo, "si puo' togliere" resterebbe
                                    // vero ma invisibile.
                                    property bool active: modelData.style === "code" ? newMessageColumn.selectionIsMono
                                                                                     : newMessageColumn.selectionIsSpoiler

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: width / 2
                                        color: selBtn.active ? (chatPage.neon ? Theme.rgba("#ffffff", 0.18) : Theme.rgba(Theme.highlightColor, 0.35))
                                                             : chatPage.formatButtonFill
                                        border.width: selBtn.active ? 2 : 1
                                        border.color: chatPage.neon ? Theme.rgba("#ff8a3d", selBtn.active ? 0.9 : 0.4)
                                                                    : Theme.rgba(selBtn.active ? Theme.highlightColor : Theme.primaryColor,
                                                                                 selBtn.active ? 0.9 : 0.4)
                                    }
                                    Label {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        font.family: modelData.style === "code" ? "monospace" : Theme.fontFamily
                                        font.bold: modelData.style === "spoiler"
                                        font.pixelSize: Theme.fontSizeExtraSmall
                                        color: selBtn.active ? (chatPage.neon ? "#fff3e6" : Theme.highlightColor) : chatPage.formatButtonInk
                                        opacity: selBtn.inkOpacity
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: selectionOnlyButtonsRow.hasSelection
                                        onClicked: chatPage.toggleFormat(modelData.style)
                                    }
                                }
                            }
                        }

                        Row {
                            id: formattingButtonsRow
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: Theme.itemSizeExtraSmall
                            layoutDirection: Qt.RightToLeft
                            spacing: newMessageColumn.compactAttachmentSpacing

                        Repeater {
                            // ⭐ Decisione dell'utente (16/09): monospazio e spoiler funzionano SOLO
                            // sulla selezione, e i loro pulsanti stanno a SINISTRA, staccati dagli
                            // altri. Sono i due che stanno male "in corsa": il monospazio cambia la
                            // metrica del testo sotto le dita, e lo spoiler non ha un aspetto che Qt
                            // sappia disegnare mentre si scrive. Limitarli alla selezione toglie il
                            // problema invece di rincorrerlo.
                            model: [
                                { "label": "B",   "marker": "**", "style": "bold" },
                                { "label": "I",   "marker": "__", "style": "italic" },
                                { "label": "U",   "marker": "++", "style": "underline" },
                                { "label": "S",   "marker": "~~", "style": "strike" }
                            ]
                            delegate: Item {
                                id: fmtBtn
                                width: newMessageColumn.compactAttachmentButtonSize
                                height: width
                                // Toggle attivo = marcatore presente nello stack.
                                property bool active: newMessageColumn.activeStyles.indexOf(modelData.style === "mono" ? "code" : modelData.style) !== -1
                                opacity: newMessageColumn.selectionIsMono ? 0.35 : 1.0
                                Behavior on opacity { FadeAnimation {} }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: width / 2
                                    // Vetro neon (più acceso se attivo), oppure bordo Silica discreto.
                                    color: fmtBtn.active ? (chatPage.neon ? Theme.rgba("#ffffff", 0.18) : Theme.rgba(Theme.highlightColor, 0.35))
                                                         : chatPage.formatButtonFill
                                    border.width: fmtBtn.active ? 2 : 1
                                    border.color: chatPage.neon ? Theme.rgba("#ff8a3d", fmtBtn.active ? 0.9 : 0.4)
                                                                : Theme.rgba(fmtBtn.active ? Theme.highlightColor : Theme.primaryColor, fmtBtn.active ? 0.9 : 0.4)
                                }
                                // Alone neon GEMELLO dietro l'etichetta (solo Neon, quando attivo).
                                Glow {
                                    anchors.fill: fmtLabel
                                    source: fmtLabel
                                    radius: 8
                                    samples: 17
                                    color: "#ff8a3d"
                                    visible: fmtBtn.active && chatPage.neon
                                    z: -1
                                }
                                Label {
                                    id: fmtLabel
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.bold: modelData.style === "bold" || modelData.style === "spoiler"
                                    font.italic: modelData.style === "italic"
                                    font.underline: modelData.style === "underline"
                                    font.strikeout: modelData.style === "strike"
                                    font.pixelSize: modelData.style === "mono" ? Theme.fontSizeTiny : Theme.fontSizeExtraSmall
                                    color: fmtBtn.active ? (chatPage.neon ? "#fff3e6" : Theme.highlightColor) : chatPage.formatButtonInk
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !newMessageColumn.selectionIsMono
                                    onClicked: chatPage.toggleFormat(modelData.style === "mono" ? "code" : modelData.style)
                                }
                            }
                        }
                        }
                    }


                    Row {
                        id: newMessageRow
                        width: parent.width
                        anchors.horizontalCenter: parent.horizontalCenter

                        // Tema Classic: globo della traduzione (al posto dell'icona AI
                        // di Telegram per Android) all'inizio della pillola. Fa anche da
                        // «ancora» per il fondo della pillola: essendo il PRIMO figlio
                        // della Row, il suo figlio a z:-1 viene disegnato sotto a tutti.
                        Item {
                            id: classicGlobeButton
                            visible: chatPage.classic
                            width: chatPage.classic ? Theme.itemSizeSmall : 0
                            height: Theme.itemSizeSmall
                            anchors.bottom: parent.bottom

                            // Fondo a pillola: dal globo fino al tasto invio escluso.
                            Rectangle {
                                z: -1
                                x: Theme.paddingSmall / 2
                                y: classicGlobeButton.height - newMessageRow.height + Theme.paddingSmall / 2
                                width: newMessageRow.width - x - Theme.paddingSmall
                                       - (newMessageSendButton.visible ? newMessageSendButton.width : 0) - (messageRecorder.visible ? messageRecorder.width : 0)
                                height: newMessageRow.height - Theme.paddingSmall
                                radius: Math.min(height / 2, Theme.itemSizeSmall / 2)
                                color: BarbaraTheme.panel
                                border.width: BarbaraTheme.dark ? 0 : 1
                                border.color: BarbaraTheme.glassBorder
                            }

                            // 4.1 #6: «AI» al posto del globo, come Telegram per Android.
                            AiSparkleIcon {
                                anchors.centerIn: parent
                                width: implicitWidth
                                height: implicitHeight
                                size: Theme.fontSizeMedium * 0.9
                                color: chatPage.aiRuleJson !== "" ? BarbaraTheme.accent : BarbaraTheme.inkSecondary
                                opacity: newMessageColumn.translatingInput ? 0.4 : 1.0
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !newMessageColumn.translatingInput
                                onClicked: chatPage.openAiEditor()
                            }
                        }

                        TextArea {
                            id: newMessageTextField
                            width: parent.width - classicGlobeButton.width - (botKeyboardToggleButton.visible ? botKeyboardToggleButton.width : 0) - (attachmentIconButton.visible ? attachmentIconButton.width : 0) - (newMessageSendButton.visible ? newMessageSendButton.width : 0) - (messageRecorder.visible ? messageRecorder.width : 0) - (cancelInlineQueryButton.visible ? cancelInlineQueryButton.width : 0)
                            height: Math.min(chatContainer.height / 3, implicitHeight)
                            anchors.verticalCenter: parent.verticalCenter
                            font.pixelSize: Theme.fontSizeSmall
                            // il bot puo' suggerire cosa scrivere mentre la sua tastiera e' attiva
                            placeholderText: (chatPage.hasBotKeyboard && !chatPage.botKeyboardHidden
                                              && chatPage.botKeyboardMessage.reply_markup.input_field_placeholder)
                                             ? chatPage.botKeyboardMessage.reply_markup.input_field_placeholder
                                             : qsTr("Your message")
                            // Barbara: il composer poggia sul pannello del tema, non
                            // sull'ambience → testo e segnaposto vengono dai token.
                            color: chatPage.barbara ? BarbaraTheme.ink : Theme.primaryColor
                            placeholderColor: chatPage.barbara ? BarbaraTheme.inkSecondary : Theme.secondaryColor
                            labelVisible: false
                            textLeftMargin: 0
                            textTopMargin: 0
                            enabled: !attachmentPreviewRow.isLocation
                            focus: appSettings.focusTextAreaOnChatOpen
                            // #4 stadio 3: da qui il campo MOSTRA gli stili invece dei
                            // marcatori. `_editor` e' il QQuickTextEdit interno di TextArea,
                            // pubblico e scrivibile (verificato nei plugins.qmltypes di Silica).
                            Component.onCompleted: {
                                if (newMessageTextField._editor) {
                                    newMessageTextField._editor.textFormat = TextEdit.RichText;
                                    // Filtro sugli eventi della tastiera: e' l'unico punto in cui
                                    // si puo' imporre il formato della parola in COMPOSIZIONE.
                                    composerFormatter.watchComposer(newMessageTextField._editor);
                                }
                            }

                            EnterKey.onClicked: {
                                if (appSettings.sendByEnter) {
                                    composerSplice(newMessageTextField.cursorPosition - 1, newMessageTextField.cursorPosition, "");
                                    sendMessage();
                                    setComposerText("");
                                    if(!appSettings.focusTextAreaAfterSend) {
                                        newMessageTextField.focus = false;
                                    }
                                }
                            }

                            EnterKey.enabled: !inlineQuery.userNameIsValid && (!appSettings.sendByEnter || !chatPage.composerIsEmpty)
                            EnterKey.iconSource: appSettings.sendByEnter ? "image://theme/icon-m-chat" : "image://theme/icon-m-enter"

                            onTextChanged: {
                                adjustComposerCustomEmojiEntities(newMessageColumn.previousComposerText, composerText());
                                // ⛔ Lo stile NON si applica qui: si modificherebbe il documento
                                // mentre Qt sta ancora emettendo il segnale della modifica in
                                // corso, e si finisce in SIGSEGV (misurato sul device, non
                                // dedotto). Si rimanda al giro successivo del loop.
                                // ⛔ Qui NON si applica nessuno stile: ci pensa il filtro
                                // sugli eventi della tastiera, che sa con che formato l'utente
                                // ha VISTO la parola mentre la scriveva. Un secondo meccanismo
                                // qui glielo toglieva subito dopo (misurato con IMEDBG il 16/09).
                                newMessageColumn.previousComposerText = composerText();
                                // Tiene allineata la property su cui sono agganciate le binding
                                // (tasto posizione, microfono): una funzione non le notificherebbe.
                                chatPage.refreshComposerState();
                                controlSendButton();
                                textReplacementTimer.restart();
                                chatPage.notifyTyping();
                            }
                            onCursorPositionChanged: chatPage.syncActiveStylesFromCursor()

                            onActiveFocusChanged: {
                                if (activeFocus) {
                                    messageOptionsDrawer.open = false
                                }
                            }
                        }

                        // mostra/nasconde la tastiera personalizzata del bot
                        IconButton {
                            id: botKeyboardToggleButton
                            icon.source: "image://theme/icon-m-keyboard?" + (chatPage.botKeyboardHidden ? Theme.primaryColor : Theme.highlightColor)
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.paddingSmall
                            visible: chatPage.hasBotKeyboard
                            onClicked: chatPage.botKeyboardHidden = !chatPage.botKeyboardHidden
                        }

                        IconButton {
                            id: attachmentIconButton
                            icon.source: "image://theme/icon-m-attach?" +  (attachmentOptionsFlickable.isNeeded ? Theme.highlightColor : Theme.primaryColor)
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.paddingSmall
                            enabled: !attachmentPreviewRow.visible && !stickerSetOverlayLoader.item
                            visible: !inlineQuery.userNameIsValid
                            onClicked: {
                                if (attachmentOptionsFlickable.isNeeded) {
                                    attachmentOptionsFlickable.isNeeded = false;
                                    stickerPickerLoader.active = false;
                                    newMessageColumn.quickEmojiPickerVisible = false;
                                    newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                    newMessageColumn.quickStickerPickerVisible = false;
                                    newMessageColumn.quickGifPickerVisible = false;
                                } else {
                                    attachmentOptionsFlickable.isNeeded = true;
                                    newMessageColumn.quickEmojiPickerVisible = false;
                                    newMessageColumn.quickPremiumEmojiPickerVisible = false;
                                    newMessageColumn.quickStickerPickerVisible = false;
                                    newMessageColumn.quickGifPickerVisible = false;
                                }
                            }
                        }

                        IconButton {
                            id: newMessageSendButton
                            // Barbara: freccia scura sopra la pastiglia in accento.
                            // Classic: niente icona di sistema, c'e' l'aeroplanino qui sotto.
                            icon.source: chatPage.classic
                                         ? ""
                                         : chatPage.barbara
                                         ? ("image://theme/icon-m-enter?" + BarbaraTheme.onAccent)
                                         : "image://theme/icon-m-enter"
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.paddingSmall

                            // Pastiglia d'accento dietro l'icona (solo Barbara).
                            Rectangle {
                                visible: chatPage.barbara
                                z: -1
                                anchors.centerIn: parent
                                // Classic: tasto tondo blu più grande, come nell'app Android.
                                width: chatPage.classic ? Math.round(Theme.iconSizeMedium * 1.45)
                                                         : Math.round(Theme.iconSizeMedium * 1.15)
                                height: width
                                radius: chatPage.classic ? width / 2 : BarbaraTheme.radiusAvatar
                                color: BarbaraTheme.accent
                            }
                            // Classic: aeroplanino di carta bianco sul tondo blu.
                            Icon {
                                visible: chatPage.classic
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: Math.round(width * 0.06)
                                source: "../../images/icon-m-send-plane.svg"
                                width: Math.round(Theme.iconSizeMedium * 0.72)
                                height: width
                                sourceSize: Qt.size(width, height)
                                color: "#ffffff"
                            }
                            visible: !inlineQuery.userNameIsValid && !messageRecorder.visible
                                     && (!appSettings.sendByEnter || attachmentPreviewRow.visible)
                            enabled: true
                            opacity: 0.4
                            property bool hasContent: false
                            onClicked: {
                                if (!hasContent) return;
                                sendMessage();
                                setComposerText("");
                                if(!appSettings.focusTextAreaAfterSend) {
                                    newMessageTextField.focus = false;
                                }
                            }
                            onPressAndHold: {
                                var dialog = pageStack.push(Qt.resolvedUrl("ScheduleMessageDialog.qml"), {
                                    chatIdString: chatInformation.id ? chatInformation.id.toString() : "0"
                                });
                                dialog.accepted.connect(function() {
                                    var ts = Math.floor(dialog.selectedDateTime.getTime() / 1000);
                                    sendMessage(ts);
                                    setComposerText("");
                                    if(!appSettings.focusTextAreaAfterSend) {
                                        newMessageTextField.focus = false;
                                    }
                                    if (typeof appNotification !== 'undefined') {
                                        appNotification.show(qsTr("Scheduled for %1").arg(Qt.formatDateTime(dialog.selectedDateTime, "d MMM hh:mm")));
                                    }
                                });
                            }
                        }

                        // Composer vuoto: microfono o videocamera al posto della freccia.
                        MessageRecorder {
                            id: messageRecorder
                            composerRow: newMessageRow
                            anchors.bottom: parent.bottom
                            canVoice: chatPage.hasSendPrivilege("can_send_voice_notes")
                            canVideo: chatPage.hasSendPrivilege("can_send_video_notes")
                            visible: (canVoice || canVideo) && !newMessageSendButton.hasContent
                                     && !attachmentPreviewRow.visible && !inlineQuery.userNameIsValid
                                     && newMessageColumn.editMessageId === "0"
                            onRecordingAction: tdLibWrapper.sendChatAction(chatInformation.id, "chatActionRecordingVoiceNote")
                            onVoiceRecorded: {
                                chatPage.prepareReplyQuote();
                                tdLibWrapper.sendVoiceNoteMessage(chatInformation.id, path, "", newMessageColumn.replyToMessageId, duration);
                                newMessageInReplyToRow.inReplyToMessage = null;
                            }
                            onCameraRequested: chatPage.chooseVideoNoteCamera()
                        }

                        Item {
                            width: cancelInlineQueryButton.width
                            height: cancelInlineQueryButton.height
                            visible: inlineQuery.userNameIsValid
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.paddingSmall

                            IconButton {
                                id: cancelInlineQueryButton
                                icon.source: "image://theme/icon-m-cancel"
                                visible: parent.visible
                                opacity: inlineQuery.isLoading ? 0.2 : 1
                                Behavior on opacity { FadeAnimation {} }
                                onClicked: {
                                    if(inlineQuery.query !== "") {
                                        setComposerText("@" + inlineQuery.userName + " ")
                                        newMessageTextField.cursorPosition = composerText().length
                                        lostFocusTimer.start();
                                    } else {
                                        setComposerText("")
                                    }
                                }
                                onPressAndHold: {
                                    setComposerText("")
                                }
                            }

                            BusyIndicator {
                                size: BusyIndicatorSize.Small
                                anchors.centerIn: parent
                                running: inlineQuery.isLoading
                            }
                        }


                    }
                }
            }
        }


    }


    Loader {
        id: selectedMessagesActions
        asynchronous: true
        anchors.bottom: parent.bottom
        readonly property bool isNeeded: chatPage.isSelecting
        active: height > 0
        width: parent.width
        height: isNeeded ? Theme.itemSizeMedium : 0
        Behavior on height { SmoothedAnimation { duration: 200 } }
        sourceComponent: Component {
            Item {
                clip: true

                IconButton {
                    anchors {
                        left: parent.left
                        leftMargin: Theme.horizontalPageMargin
                        verticalCenter: parent.verticalCenter
                    }
                    icon.source: "image://theme/icon-m-cancel"
                    onClicked: {
                        chatPage.selectedMessages = [];
                    }
                }

                Row {
                    spacing: Theme.paddingSmall
                    anchors {
                        right: parent.right
                        rightMargin: Theme.horizontalPageMargin
                        verticalCenter: parent.verticalCenter
                    }

                    IconButton {
                        icon.source: "image://theme/icon-m-edit"
                        visible: selectedMessages.length === 1 &&
                                 selectedMessages[0] &&
                                 (selectedMessages[0].can_be_edited === true ||
                                  ((selectedMessages[0].sender_id && selectedMessages[0].sender_id.user_id === chatPage.myUserId) &&
                                   selectedMessages[0].content &&
                                   // gli stessi tipi del menu del messaggio (editableContentTypes in
                                   // MessageListViewItem): can_be_edited non arriva piu' nel messaggio
                                   ["messageText", "messagePhoto", "messageVideo", "messageAnimation", "messageAudio",
                                    "messageDocument", "messageVoiceNote", "messageRichMessage"].indexOf(selectedMessages[0].content["@type"]) !== -1))
                        icon.sourceSize: Qt.size(Theme.iconSizeMedium, Theme.iconSizeMedium)
                        onClicked: {
                            var selectedMessage = selectedMessages[0];
                            chatPage.beginMessageEdit(selectedMessage.id.toString(), selectedMessage);
                            chatPage.selectedMessages = [];
                        }
                    }

                    // Copia SOLO il testo selezionato del singolo messaggio attivo.
                    // Collocata tra la penna (edit) e l'icona "copia intero messaggio".
                    IconButton {
                        icon.source: "image://theme/icon-m-clipboard"
                        icon.sourceSize: Qt.size(Theme.iconSizeMedium, Theme.iconSizeMedium)
                        visible: selectedMessages.length === 1 && chatPage.activeSelectedText.length > 0
                        onClicked: {
                            Clipboard.text = chatPage.activeSelectedText;
                            appNotification.show(qsTr("Selected text copied to clipboard"));
                            chatPage.selectedMessages = [];
                        }
                    }

                    // Cita (#2): risponde citando SOLO la porzione di testo selezionata
                    // (quote nativa TDLib). Compare accanto al "copia selezionato".
                    IconButton {
                        icon.source: "image://theme/icon-m-message-reply"
                        icon.sourceSize: Qt.size(Theme.iconSizeMedium, Theme.iconSizeMedium)
                        visible: selectedMessages.length === 1 && chatPage.activeSelectedText.length > 0 && chatPage.canSendMessages
                        onClicked: {
                            chatPage.quoteSelectedText(selectedMessages[0], chatPage.activeSelectedText, chatPage.activeSelectedTextPosition);
                            chatPage.selectedMessages = [];
                        }
                    }

                    IconButton {
                        icon.source: "../../images/icon-m-copy.svg"
                        icon.sourceSize: Qt.size(Theme.iconSizeMedium, Theme.iconSizeMedium)
                        onClicked: {
                            Clipboard.text = Functions.getMessagesArrayText(chatPage.selectedMessages);
                            appNotification.show(qsTr("%Ln messages have been copied", "", selectedMessages.length));
                            chatPage.selectedMessages = [];
                        }
                    }

                    IconButton {
                        // TDLib 1.8.62 non espone più `can_be_forwarded` inline nel
                        // message (→ undefined) → il vecchio every() era sempre falso e
                        // il pulsante inoltra non compariva MAI in selezione multipla.
                        // Usiamo l'unico flag rimasto, `can_be_saved` (content-protection):
                        // se assente (undefined) consideriamo inoltrabile, come fa il
                        // forward del singolo messaggio (che non ha guardia).
                        visible: !chatPage.isSecretChat && selectedMessages.length > 0 && selectedMessages.every(function(message){
                            return message && message.can_be_saved !== false
                        })
                        icon.sourceSize: Qt.size(Theme.iconSizeMedium, Theme.iconSizeMedium)
                        icon.source: "image://theme/icon-m-forward"
                        onClicked: {
                            startForwardingMessages(chatPage.selectedMessages);
                        }

                    }
                    IconButton {
                        icon.source: "image://theme/icon-m-delete"
                        visible: chatInformation.id === chatPage.myUserId || chatPage.isPrivateChat || chatPage.isSecretChat || selectedMessages.every(function(message){
                            return message.can_be_deleted_for_all_users ||
                                   message.can_be_deleted_only_for_self ||
                                   (message.sender_id && message.sender_id.user_id === chatPage.myUserId)
                        })
                        icon.sourceSize: Qt.size(Theme.iconSizeMedium, Theme.iconSizeMedium)
                        onClicked: {
                            // Fetch async delle capability di tutti i selezionati, poi
                            // scelta per tutti/per me o cancellazione diretta (#1).
                            chatPage.startBatchDelete(chatPage.selectedMessages);
                            chatPage.selectedMessages = [];
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: doubleTapHintTimer
        running: true
        triggeredOnStart: false
        repeat: false
        interval: 6000
        onTriggered: {
            tapHint.visible = false;
            tapHintLabel.visible = false;
        }
    }

    property string pendingDeleteSetId: ""
    property string pendingDeleteSetType: ""
    property string pendingDeleteSetName: ""

    function requestDeleteSet(setId, setType, setName) {
        if (!setId) return;
        chatPage.pendingDeleteSetId = setId;
        chatPage.pendingDeleteSetType = setType || "stickerTypeRegular";
        chatPage.pendingDeleteSetName = setName || "";
    }

    MouseArea {
        id: deleteSetDismiss
        anchors.fill: parent
        visible: chatPage.pendingDeleteSetId !== ""
        z: 150
        onClicked: chatPage.pendingDeleteSetId = ""
    }

    Rectangle {
        id: deleteSetPanel
        z: 200
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 2 * Theme.horizontalPageMargin
        color: Theme.highlightBackgroundColor
        radius: Theme.paddingMedium
        visible: chatPage.pendingDeleteSetId !== ""
        height: visible ? deleteSetColumn.height + 2 * Theme.paddingLarge : 0

        Column {
            id: deleteSetColumn
            anchors.top: parent.top
            anchors.topMargin: Theme.paddingLarge
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: Theme.paddingMedium

            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: chatPage.pendingDeleteSetName !== ""
                      ? qsTr("Do you want to delete \"%1\"?").arg(chatPage.pendingDeleteSetName)
                      : qsTr("Do you want to delete this set?")
                color: Theme.primaryColor
                font.pixelSize: Theme.fontSizeMedium
            }

            NeonSeparator {
                width: parent.width
            }

            BackgroundItem {
                width: parent.width
                height: Theme.itemSizeSmall
                onClicked: {
                    var sid = chatPage.pendingDeleteSetId;
                    var stype = chatPage.pendingDeleteSetType;
                    var sname = chatPage.pendingDeleteSetName;
                    chatPage.pendingDeleteSetId = "";
                    Remorse.popupAction(chatPage,
                        sname !== "" ? qsTr("Deleting \"%1\"").arg(sname) : qsTr("Deleting set"),
                        function() {
                            tdLibWrapper.changeStickerSet(sid, false, stype);
                        });
                }
                Label {
                    anchors.centerIn: parent
                    text: qsTr("Yes")
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                    font.pixelSize: Theme.fontSizeLarge
                }
            }

            BackgroundItem {
                width: parent.width
                height: Theme.itemSizeSmall
                onClicked: chatPage.pendingDeleteSetId = ""
                Label {
                    anchors.centerIn: parent
                    text: qsTr("No")
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                    font.pixelSize: Theme.fontSizeLarge
                }
            }
        }
    }

    // Pannello del gruppo di emoji speciali (pressione prolungata sul gruppo):
    // spostarlo, ordinare tutti i gruppi per nome, o rimuoverlo. Resta aperto
    // dopo uno spostamento, cosi' si puo' toccare piu' volte «a sinistra».
    property string pendingEmojiSetId: ""
    property string pendingEmojiSetName: ""

    MouseArea {
        anchors.fill: parent
        visible: chatPage.pendingEmojiSetId !== ""
        z: 150
        onClicked: chatPage.pendingEmojiSetId = ""
    }

    Rectangle {
        id: emojiSetPanel
        z: 200
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.itemSizeLarge
        width: parent.width - 2 * Theme.horizontalPageMargin
        color: Theme.highlightBackgroundColor
        radius: Theme.paddingMedium
        visible: chatPage.pendingEmojiSetId !== ""
        height: visible ? emojiSetColumn.height + 2 * Theme.paddingLarge : 0

        readonly property int position: visible
                                        ? newMessageColumn.quickPremiumSetPosition(chatPage.pendingEmojiSetId)
                                        : -1
        readonly property int setCount: newMessageColumn.quickPremiumEmojiSets.length

        Column {
            id: emojiSetColumn
            anchors.top: parent.top
            anchors.topMargin: Theme.paddingLarge
            anchors.left: parent.left
            anchors.right: parent.right

            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: chatPage.pendingEmojiSetName
                color: Theme.primaryColor
                font.pixelSize: Theme.fontSizeMedium
            }

            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                visible: emojiSetPanel.position >= 0
                text: qsTr("Position %1 of %2").arg(emojiSetPanel.position + 1).arg(emojiSetPanel.setCount)
                color: Theme.secondaryColor
                font.pixelSize: Theme.fontSizeExtraSmall
            }

            NeonSeparator {
                width: parent.width
            }

            Repeater {
                model: [
                    { "action": "first", "label": qsTr("Move to the start") },
                    { "action": "prev",  "label": qsTr("Move left") },
                    { "action": "next",  "label": qsTr("Move right") },
                    { "action": "last",  "label": qsTr("Move to the end") }
                ]
                BackgroundItem {
                    width: emojiSetColumn.width
                    height: Theme.itemSizeExtraSmall
                    enabled: (modelData.action === "first" || modelData.action === "prev")
                             ? emojiSetPanel.position > 0
                             : emojiSetPanel.position >= 0 && emojiSetPanel.position < emojiSetPanel.setCount - 1
                    onClicked: newMessageColumn.moveQuickPremiumSet(chatPage.pendingEmojiSetId, modelData.action)
                    Label {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: parent.enabled
                               ? (parent.highlighted ? Theme.highlightColor : Theme.primaryColor)
                               : Theme.secondaryColor
                        opacity: parent.enabled ? 1.0 : Theme.opacityLow
                        font.pixelSize: Theme.fontSizeMedium
                    }
                }
            }

            BackgroundItem {
                width: parent.width
                height: Theme.itemSizeExtraSmall
                onClicked: stickerManager.sortCustomEmojiSetsByTitle()
                Label {
                    anchors.centerIn: parent
                    text: qsTr("Sort all groups A to Z")
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                    font.pixelSize: Theme.fontSizeMedium
                }
            }

            NeonSeparator {
                width: parent.width
            }

            BackgroundItem {
                width: parent.width
                height: Theme.itemSizeExtraSmall
                onClicked: {
                    var sid = chatPage.pendingEmojiSetId;
                    var sname = chatPage.pendingEmojiSetName;
                    chatPage.pendingEmojiSetId = "";
                    chatPage.requestDeleteSet(sid, "stickerTypeCustomEmoji", sname);
                }
                Label {
                    anchors.centerIn: parent
                    text: qsTr("Remove group")
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                    font.pixelSize: Theme.fontSizeMedium
                }
            }

            BackgroundItem {
                width: parent.width
                height: Theme.itemSizeExtraSmall
                onClicked: chatPage.pendingEmojiSetId = ""
                Label {
                    anchors.centerIn: parent
                    text: qsTr("Done")
                    color: parent.highlighted ? Theme.highlightColor : Theme.primaryColor
                    font.pixelSize: Theme.fontSizeMedium
                }
            }
        }
    }

    TapInteractionHint {
        id: tapHint
        loops: Animation.Infinite
        taps: 2
        anchors.centerIn: parent
        visible: false
    }

    InteractionHintLabel {
        id: tapHintLabel
        anchors.bottom: parent.bottom
        text: qsTr("Double-tap on a message to choose a reaction")
        visible: false
    }

    // Menù neon a comparsa per il long-press sui messaggi (sostituisce il ContextMenu Silica).
    NeonMenuOverlay {
        id: messageNeonMenu
    }

    Component {
        id: cameraProbeComponent
        Camera { cameraState: Camera.UnloadedState }   // non accende nulla
    }

    VideoNoteOverlay {
        id: videoNoteOverlay
        onRecordingAction: tdLibWrapper.sendChatAction(chatInformation.id, "chatActionRecordingVideoNote")
        onSendRequested: {
            chatPage.prepareReplyQuote();
            tdLibWrapper.sendVideoNoteMessage(chatInformation.id, path, newMessageColumn.replyToMessageId, duration, 384,
                                              videoTranscoder.videoNoteThumbnailPath(path));
            newMessageInReplyToRow.inReplyToMessage = null;
        }
    }

    // Reazioni: fumetto di emoji accanto al punto toccato sul messaggio.
    ReactionPopup {
        id: messageReactionPopup
        Connections {
            target: chatPage
            onResetElements: messageReactionPopup.close()
        }
    }

    // 4.1 #6: Editor IA (Traduci / Stile / Correggi) sul testo del composer.
    AiEditorPanel {
        id: aiEditorPanel
        onVisibleChanged: chatPage.refreshAiRule()
        onApplied: chatPage.setComposerText(text)
        onSendRequested: {
            chatPage.setComposerText(text);
            // Il testo arriva gia' dall'Editor IA: la regola della chat non lo riscrive di nuovo.
            chatPage.aiRewriteBypass = true;
            chatPage.sendMessage();
            chatPage.setComposerText("");
        }
    }
}
