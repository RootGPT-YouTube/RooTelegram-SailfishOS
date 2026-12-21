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
import Sailfish.Silica 1.0
import QtGraphicalEffects 1.0
import Nemo.Notifications 1.0
import WerkWolf.RooTelegram 1.0
import "../components"
import "../js/twemoji.js" as Emoji
import "../js/functions.js" as Functions
import "../js/debug.js" as Debug

Page {
    id: overviewPage
    allowedOrientations: Orientation.All

    property bool initializationCompleted: false;
    property bool loading: true;
    // Tema Neon (cyberpunk) vs Silica base. In Silica niente glow/corsivo/sfondo neon.
    readonly property bool neon: appSettings.useNeonTheme
    // Tema Barbara (vetro ciano, palette propria chiara/scura). Vedi BarbaraTheme.qml.
    readonly property bool barbara: BarbaraTheme.active
    // Filtro per TIPO della fascia Barbara: 0 = tutte, 1 = gruppi, 2 = canali.
    // Con gli altri due temi resta 0 e la catena dei proxy non viene nemmeno creata.
    property int barbaraTypeFilter: 0
    // Non letti complessivi, per la riga mono sotto il brand (solo Barbara).
    property int totalUnreadMessages: 0
    // Non letti PER CARTELLA, per i badge dei chip (solo Barbara): "<id>" -> conteggio.
    property var folderUnreadCounts: ({})
    property bool logoutLoading: false;
    property int connectionState: TelegramAPI.WaitingForNetwork
    property int ownUserId;
    property int activeFolderId: 0;
    // Warm-up cartelle (tema Barbara): vedi startFolderWarmup(). TDLib calcola i
    // non letti di una cartella per bene solo dopo che la sua chat-list e' stata
    // "aperta" almeno una volta (switchChatList + getChats) — altrimenti
    // getFolderUnreadCounts() riflette solo le chat gia' note per altre vie, un
    // numero parziale. Qui le apriamo noi una alla volta cosi' i badge sono
    // gia' giusti senza che l'utente debba toccare nulla.
    property var foldersToWarmUp: []
    property bool folderWarmupActive: false
    property bool chatListCreated: false;

    // link handler:
    property string urlToOpen;
    property var chatToOpen: null; //null or [chatId, messageId]
    // deep-link "apri Storie" da notifica storia (coda per il cold-start)
    property bool openStoriesRequested: false;

    // [2.8.8] Gate di avvio: overlay che BLOCCA l'input finché la lista chat non è
    // davvero pronta. Al primo avvio / dopo un kill, toccare il titolo (ricerca) o
    // il pull-down (ricerca globale / nuova chat) mentre TDLib non è ancora Ready
    // poteva freezare/crashare. La progress bar avanza per milestone (QML → client →
    // auth Ready → connessione/primo batch → lista chat). Gate su authorizationState,
    // NON sulla rete: offline non deve intrappolare l'utente (c'è anche un timeout).
    property bool startupGateActive: true;
    property real startupProgress: 0.05;

    // Avanza il progresso SOLO in avanti (mai indietro) e solo a gate attivo.
    function setStartupProgress(p) {
        if (overviewPage.startupGateActive && p > overviewPage.startupProgress) {
            overviewPage.startupProgress = p;
        }
    }
    // Chiude il gate: porta la barra al 100% e, dopo una breve pausa (così la si vede
    // davvero arrivare in fondo nonostante l'animazione lenta), lascia che il fade la
    // nasconda. Il fade vero parte allo scadere di startupGateHoldTimer.
    function dismissStartupGate() {
        if (!overviewPage.startupGateActive || startupGateHoldTimer.running) {
            return;
        }
        overviewPage.startupProgress = 1.0;
        startupGateSafetyTimer.stop();
        startupGateHoldTimer.start();
    }

    onStatusChanged: {
        if (status === PageStatus.Active) {
            // Badge cartella del tema Barbara: fin qui si ricalcolava solo di
            // riflesso (cambio cartella, arrivo messaggio con chat aperta).
            // Ricalcoliamo anche ad ogni apertura della home, cosi' i chip non
            // mostrano contatori vecchi di quando l'utente e' stato via.
            chatListModel.calculateUnreadState();
            overviewPage.startFolderWarmup();
            if (initializationCompleted && !chatListCreated && !logoutLoading) {
                updateContent();
            }
        }
    }

    Connections {
        target: dBusAdaptor
        onPleaseOpenMessage: {
            Debug.log("[OverviewPage] Opening chat from external requested: ", chatId, messageId);
            // Deep-link al messaggio specifico (es. tap notifica reaction su un proprio
            // messaggio): apriamo la chat E mostriamo quel messaggio (overlay via
            // messageIdToShow). Se non c'è messageId, ripieghiamo sull'apertura chat.
            if (messageId && messageId.length > 0 && messageId !== "0") {
                openChatWithMessageId(chatId, messageId);
            } else {
                openChat(chatId);
            }
        }
        onPleaseOpenUrl: {
            Debug.log("[OverviewPage] Opening URL requested: ", url);
            openUrl(url);
        }
        onPleaseOpenStories: {
            Debug.log("[OverviewPage] Opening Stories from external requested");
            openStories();
        }
    }

    Timer {
        id: chatListCreatedTimer
        interval: 100
        running: false
        repeat: false
        onTriggered: {
            overviewPage.chatListCreated = true;
            // Lista chat pronta: chiudiamo il gate di avvio (sblocca l'input, barra al 100%).
            overviewPage.dismissStartupGate();
            // Deep-link messo in coda mentre la lista non era ancora pronta (tap
            // notifica ad app chiusa / da daemon): ora apriamo chat/messaggio/URL.
            if (overviewPage.openStoriesRequested) {
                overviewPage.openStories();
            } else if (overviewPage.chatToOpen && overviewPage.chatToOpen.length === 2) {
                if (typeof overviewPage.chatToOpen[1] === "object") {
                    overviewPage.openChatWithMessage(overviewPage.chatToOpen[0], overviewPage.chatToOpen[1]);
                } else {
                    overviewPage.openChatWithMessageId(overviewPage.chatToOpen[0], overviewPage.chatToOpen[1]);
                }
            } else if (overviewPage.urlToOpen && overviewPage.urlToOpen.length > 1) {
                overviewPage.openUrl(overviewPage.urlToOpen);
            } else {
                // Apertura normale (niente deep-link): mostra il popup "Novità"
                // una-tantum dopo un aggiornamento di versione.
                overviewPage.maybeShowWhatsNew();
            }
            chatListView.scrollToTop();
            updateSecondaryContentTimer.start();
            overviewPage.startFolderWarmup();
            var remainingInteractionHints = appSettings.remainingInteractionHints;
            Debug.log("Remaining interaction hints: " + remainingInteractionHints);
            if (remainingInteractionHints > 0) {
                interactionHintTimer.start();
                titleInteractionHint.opacity = 1.0;
                appSettings.remainingInteractionHints = remainingInteractionHints - 1;
            }
        }
    }

    Timer {
        id: openInitializationPageTimer
        interval: 0
        onTriggered: {
            pageStack.push(Qt.resolvedUrl("../pages/InitializationPage.qml"));
        }
    }
    Timer {
        id: updateSecondaryContentTimer
        interval: 600
        onTriggered: {
            chatListModel.calculateUnreadState();
            tdLibWrapper.getRecentStickers();
            tdLibWrapper.getInstalledStickerSets();
            // Carica a parte le custom emoji così sono già nella cache
            // quando l'utente apre il picker o riceve un messaggio con
            // emoji premium (evita la sezione vuota / parziale).
            tdLibWrapper.getInstalledCustomEmojiSets();
            tdLibWrapper.getContacts();
            tdLibWrapper.getUserPrivacySettingRules(TelegramAPI.SettingAllowChatInvites);
            tdLibWrapper.getUserPrivacySettingRules(TelegramAPI.SettingAllowFindingByPhoneNumber);
            tdLibWrapper.getUserPrivacySettingRules(TelegramAPI.SettingAllowCalls);
            tdLibWrapper.getUserPrivacySettingRules(TelegramAPI.SettingShowLinkInForwardedMessages);
            tdLibWrapper.getUserPrivacySettingRules(TelegramAPI.SettingShowPhoneNumber);
            tdLibWrapper.getUserPrivacySettingRules(TelegramAPI.SettingShowProfilePhoto);
            tdLibWrapper.getUserPrivacySettingRules(TelegramAPI.SettingShowStatus);
            tdLibWrapper.getUserPrivacySettingRules(TelegramAPI.SettingAllowPrivateVoiceAndVideoNoteMessages);
        }
    }

    // Conteggio non letti per l'header Barbara (riga mono sotto il brand).
    // ⚠️ `unreadStateChanged` NON basta: chatlistmodel.cpp lo emette SOLO in
    // modalita' online-only. Il segnale che arriva sempre e' invece
    // `privateUnreadStateChanged` (lo emette ogni calculateUnreadState), quindi
    // il totale lo CHIEDIAMO al modello a ogni passaggio.
    Connections {
        target: chatListModel
        onUnreadStateChanged: overviewPage.refreshUnreadCounters()
        onPrivateUnreadStateChanged: overviewPage.refreshUnreadCounters()
        onCountChanged: overviewPage.refreshUnreadCounters()
    }

    // Badge cartella (tema Barbara): il ricalcolo su onStatusChanged NON basta
    // per il caso "riapro l'app dallo switcher" — la home resta la Page ATTIVA
    // sullo stack anche quando l'intera applicazione va in background (kill
    // "morbido" dallo switcher, il processo/daemon resta vivo: vedi RECYCLE),
    // quindi il suo `status` non cambia mai e onStatusChanged non riscatta.
    // Qt.application.active e' il segnale giusto: e' lo stesso gia' usato da
    // ChatPage.qml per le bozze nell'identico scenario (swipe-away).
    Connections {
        target: Qt.application
        onActiveChanged: {
            if (Qt.application.active && overviewPage.status === PageStatus.Active) {
                chatListModel.calculateUnreadState();
                overviewPage.startFolderWarmup();
            }
            if (Qt.application.active && overviewPage.whatsNewPending) {
                overviewPage.maybeShowWhatsNew();
            }
        }
    }

    Connections {
        target: chatFoldersModel
        onCountChanged: overviewPage.refreshUnreadCounters()
    }

    // Filtro per TIPO (fascia Barbara): riusa il BoolFilterModel gia' presente nel
    // progetto su due ruoli booleani del modello, `is_group` e `is_channel`.
    // A filtro "Tutte" il sourceModel resta null: nessun proxy, nessun costo.
    BoolFilterModel {
        id: chatTypeFilterModel
        sourceModel: (overviewPage.barbara && overviewPage.barbaraTypeFilter !== 0) ? chatListModel : null
        filterRoleName: overviewPage.barbaraTypeFilter === 2 ? "is_channel" : "is_group"
        filterValue: true
    }

    // Ricerca testuale: si innesta SOPRA il filtro per tipo, cosi' i due si
    // compongono (cercare dentro "Canali" cerca solo fra i canali).
    TextFilterModel {
        id: chatListProxyModel
        sourceModel: (chatSearchField.opacity > 0)
                     ? (chatTypeFilterModel.sourceModel ? chatTypeFilterModel : chatListModel)
                     : null
        filterRoleName: "filter"
        filterText: chatSearchField.text
    }

    // Vero quando la lente è attiva e c'è del testo: in quel caso la home
    // diventa una ricerca globale Telegram (sezione "Le mie chat" = match
    // locali; sezione "Risultati globali" = utenti/gruppi/canali pubblici).
    property bool searching: chatSearchField.opacity > 0 && chatSearchField.text.length > 0

    // Risultati della ricerca GLOBALE (server-side): chat non necessariamente
    // presenti tra le proprie. Popolato dalle risposte searchChatsOnServer /
    // searchPublicChats. dynamicRoles per poter conservare la mappa photo.
    ListModel {
        id: searchResultsModel
        dynamicRoles: true
    }
    // id già aggiunti (dedup) — chiave string del chatId
    property var searchSeenIds: ({})

    function resetSearchResults() {
        searchResultsModel.clear();
        searchSeenIds = ({});
    }

    function addSearchResultChat(chatId) {
        if (chatId === undefined || chatId === null) {
            return;
        }
        var idStr = chatId.toString();
        if (searchSeenIds[idStr]) {
            return;
        }
        searchSeenIds[idStr] = true;
        var chat = tdLibWrapper.getChat(idStr);
        if (!chat || !chat.id) {
            return;
        }
        // Se la chat è già in una tua lista (ha "positions"), compare già nella
        // sezione locale "Le mie chat": non duplicarla tra i risultati globali.
        // NB: non basta getById, perché TDLib conosce (updateNewChat) anche le
        // chat pubbliche trovate, pur non essendo tra le tue.
        if (chat.positions && chat.positions.length > 0) {
            return;
        }
        var chatType = chat.type ? (chat.type["@type"] || "") : "";
        var subtitle = "";
        if (chatType === "chatTypePrivate" || chatType === "chatTypeSecret") {
            subtitle = qsTr("User");
        } else if (chatType === "chatTypeBasicGroup") {
            subtitle = qsTr("Group");
        } else if (chatType === "chatTypeSupergroup") {
            var superGroup = tdLibWrapper.getSuperGroup(chat.type.supergroup_id);
            subtitle = (superGroup && superGroup.is_channel === true) ? qsTr("Channel") : qsTr("Group");
        }
        searchResultsModel.append({
            "resultChatId": chat.id,
            "resultTitle": chat.title || "",
            "resultSubtitle": subtitle,
            "resultPhoto": (chat.photo ? chat.photo.small : null)
        });
    }

    Timer {
        id: serverSearchTimer
        interval: 400
        repeat: false
        onTriggered: {
            var query = chatSearchField.text;
            overviewPage.resetSearchResults();
            if (query && query.length > 0) {
                tdLibWrapper.searchChatsOnServer(query, 50);
                tdLibWrapper.searchContacts(query, 100);
                // Ricerca pubblica (username/titolo) già da 2 caratteri, come
                // il client ufficiale, per trovare utenti/gruppi/canali non
                // ancora tra i propri.
                if (query.length >= 2) {
                    tdLibWrapper.searchPublicChats(query);
                }
            }
        }
    }

    Connections {
        target: tdLibWrapper
        onUsersReceived: {
            if (extra === "searchContacts" && userIds) {
                for (var i = 0; i < userIds.length; i += 1) {
                    var userId = userIds[i];
                    if (userId !== undefined && userId !== null) {
                        tdLibWrapper.createPrivateChat(userId.toString(), "searchContacts");
                    }
                }
            }
        }
    }

    // Apertura da notifica/esterno (#3): marca SUBITO la chat come letta fino
    // all'ultimo messaggio (force_read=true), come fa "Segna tutti come letti".
    // Senza questo, il read affidato alla ListView con force:false poteva non
    // arrivare in fondo (deep-link a un messaggio non ultimo) → badge unread che
    // restava in home dopo aver aperto la chat dalla notifica.
    function markChatReadOnExternalOpen(chatInfo, notifiedMessageId) {
        if (chatInfo && chatInfo.id) {
            // Badge home via SUBITO (serve solo l'id): handleChatOpened non azzera piu'
            // il badge all'apertura per canali/gruppi (letto-da-scroll). FUORI dal guard
            // last_message, che su chat aperte da notifica (getChat) spesso manca →
            // altrimenti il clear non gira affatto e il badge resta.
            chatListModel.markChatReadOptimistically(chatInfo.id);
            // Read FORZATO sul server fino al messaggio piu' recente che conosciamo:
            // l'ultimo della chat o quello della notifica, il maggiore dei due.
            // Segnalazione del 05/11/2026: dal tocco su notifica il read sul server
            // non partiva MAI. chatInfo veniva da tdLibWrapper.getChat(), la cache
            // riempita da updateNewChat e mai aggiornata da updateChatLastMessage:
            // last_message li' e' assente (o vecchio) ⇒ niente viewMessages. Il
            // badge locale si azzerava (ottimistico), ma TDLib, la copertina e gli
            // altri client restavano col messaggio non letto.
            var lastId = (chatInfo.last_message && chatInfo.last_message.id) ? Number(chatInfo.last_message.id) : 0;
            var notifiedId = notifiedMessageId ? Number(notifiedMessageId) : 0;
            var readUpTo = Math.max(lastId, notifiedId);
            if (readUpTo > 0) {
                tdLibWrapper.viewMessage(chatInfo.id, readUpTo, true);
            }
        }
    }

    // Dati della chat per un'apertura esterna: prima il modello della lista (ha
    // last_message aggiornato), poi la cache di TDLibWrapper (solo i dati di
    // updateNewChat). Vedi markChatReadOnExternalOpen.
    function chatInfoForExternalOpen(chatId) {
        var chatInfo = chatListModel.getById(chatId);
        if (!chatInfo || !chatInfo.id) {
            chatInfo = tdLibWrapper.getChat(chatId.toString());
        }
        return chatInfo;
    }

    function openChat(chatId) {
        if(chatListCreated && chatId) {
            Debug.log("[OverviewPage] Opening Chat: ", chatId);
            // Fallback su tdLibWrapper.getChat() se la chat non è nella cartella
            // attiva (getById ritorna mappa vuota): senza id/type ChatPage si rompe
            var chatInfo = chatListModel.getById(chatId);
            if (!chatInfo || !chatInfo.id) {
                Debug.log("[OverviewPage] Chat not in active folder, falling back to TDLib cache");
                chatInfo = tdLibWrapper.getChat(chatId.toString());
            }
            if (!chatInfo || !chatInfo.id) {
                Debug.log("[OverviewPage] Chat unavailable, aborting open: ", chatId);
                return;
            }
            markChatReadOnExternalOpen(chatInfo);
            pageStack.pop(overviewPage, PageStackAction.Immediate);
            pageStack.push(Qt.resolvedUrl("../pages/ChatPage.qml"), { "chatInformation" : chatInfo }, PageStackAction.Immediate);
            chatToOpen = null;
        }
    }

    function openStories() {
        // Se la lista chat non è ancora pronta (notifica ad app chiusa / da daemon)
        // mettiamo in coda: ci ripensa il chatListCreatedTimer.
        if (!chatListCreated) {
            openStoriesRequested = true;
            return;
        }
        Debug.log("[OverviewPage] Opening Stories page from external request");
        pageStack.pop(overviewPage, PageStackAction.Immediate);
        pageStack.push(Qt.resolvedUrl("../pages/StoriesPage.qml"), {}, PageStackAction.Immediate);
        openStoriesRequested = false;
    }

    function openChatWithMessageId(chatId, messageId) {
        if(chatId && messageId) {
            chatToOpen = [chatId, messageId];
        }
        if(chatListCreated && chatToOpen && chatToOpen.length === 2) {
            Debug.log("[OverviewPage] Opening Chat: ", chatToOpen[0], "message ID: " + chatToOpen[1]);
            var chatInfo = chatInfoForExternalOpen(chatToOpen[0]);
            markChatReadOnExternalOpen(chatInfo, chatToOpen[1]);
            pageStack.pop(overviewPage, PageStackAction.Immediate);
            pageStack.push(Qt.resolvedUrl("../pages/ChatPage.qml"), { "chatInformation" : chatInfo, "messageIdToShow" : chatToOpen[1] }, PageStackAction.Immediate);
            chatToOpen = null;
        }
    }

    function openChatWithMessage(chatId, message) {
        if(chatId && message) {
            chatToOpen = [chatId, message];
        }
        if(chatListCreated && chatToOpen && chatToOpen.length === 2) {
            Debug.log("[OverviewPage] Opening Chat (with provided message): ", chatToOpen[0]);
            var chatInfo = chatInfoForExternalOpen(chatToOpen[0]);
            markChatReadOnExternalOpen(chatInfo, chatToOpen[1] ? chatToOpen[1].id : 0);
            pageStack.pop(overviewPage, PageStackAction.Immediate);
            pageStack.push(Qt.resolvedUrl("../pages/ChatPage.qml"), { "chatInformation" : chatInfo, "messageToShow" : chatToOpen[1] }, PageStackAction.Immediate);
            chatToOpen = null;
        }
    }

    // Popup "Novità": mostrato una sola volta dopo ogni aggiornamento di versione.
    // Confronta la versione corrente (appVersion) con l'ultima per cui è già stato
    // mostrato (appSettings.lastSeenVersion). whatsNewChecked evita ri-tentativi
    // nella stessa sessione (es. ritorno alla overview da una chat).
    property bool whatsNewChecked: false
    // Con UnifiedPush il processo nasce da una sveglia, a finestra nascosta, e si
    // richiude da solo: il popup va segnato come visto solo ad app in primo piano,
    // altrimenti sparisce col processo senza che nessuno l'abbia visto (18/10/2026).
    property bool whatsNewPending: false
    function maybeShowWhatsNew() {
        if (whatsNewChecked) {
            return;
        }
        if (!Qt.application.active) {
            whatsNewPending = true;
            return;
        }
        whatsNewPending = false;
        whatsNewChecked = true;
        if (appSettings.lastSeenVersion === appVersion) {
            return;
        }
        appSettings.lastSeenVersion = appVersion;
        pageStack.push(Qt.resolvedUrl("../pages/WhatsNewDialog.qml"));
    }

    function openUrl(url) {
        if(url && url.length > 0) {
            urlToOpen = url;
        }
        if(chatListCreated && urlToOpen && urlToOpen.length > 1) {
            Debug.log("[OverviewPage] Opening URL: ", urlToOpen);
            Functions.handleLink(urlToOpen);
            urlToOpen = "";
        }
    }

    function setPageStatus() {
        switch (overviewPage.connectionState) {
        case TelegramAPI.WaitingForNetwork:
            pageHeader.connectionTitle = qsTr("Waiting for network...");
            break;
        case TelegramAPI.Connecting:
            pageHeader.connectionTitle = qsTr("Connecting to network...");
            break;
        case TelegramAPI.ConnectingToProxy:
            pageHeader.connectionTitle = qsTr("Connecting to proxy...");
            break;
        case TelegramAPI.ConnectionReady:
            // Stato "pronto": il titolo testuale resta vuoto, mostra il brand neon (brandLabel)
            pageHeader.connectionTitle = "";
            break;
        case TelegramAPI.Updating:
            pageHeader.connectionTitle = qsTr("Updating content...");
            break;
        }
    }

    // Colore SEMANTICO del puntino di connessione (Silica): VERDE = connesso,
    // AMBRA = ricerca/instabile, ROSSO = nessuna connessione. Tinte mid-tone
    // leggibili su qualunque ambiance (chiara o scura).
    function connectionDotColor() {
        switch (overviewPage.connectionState) {
        case TelegramAPI.ConnectionReady:   return "#4caf50"; // verde
        case TelegramAPI.WaitingForNetwork: return "#e53935"; // rosso
        default:                            return "#ffb300"; // ambra
        }
    }

    // Stati "in corso/instabile" (l'ambra lampeggia): connessione in corso, al proxy
    // o aggiornamento contenuti.
    function connectionIsConnecting() {
        var s = overviewPage.connectionState;
        return s === TelegramAPI.Connecting
            || s === TelegramAPI.ConnectingToProxy
            || s === TelegramAPI.Updating;
    }

    // Descrizione testuale dello stato (riusa le stesse stringhe già tradotte di
    // setPageStatus). Vuota a connessione pronta (il verde non ha didascalia).
    function connectionDescription() {
        switch (overviewPage.connectionState) {
        case TelegramAPI.WaitingForNetwork: return qsTr("Waiting for network...");
        case TelegramAPI.Connecting:        return qsTr("Connecting to network...");
        case TelegramAPI.ConnectingToProxy: return qsTr("Connecting to proxy...");
        case TelegramAPI.Updating:          return qsTr("Updating content...");
        default:                            return "";
        }
    }

    // Cambio cartella: ri-tappare la cartella attiva torna a "tutte". Unica
    // implementazione, condivisa dalla fascia Barbara e dalla riga cartelle
    // degli altri due temi.
    function switchToFolder(fid) {
        if (overviewPage.activeFolderId === fid) {
            // Tornare a "tutte" non richiede TDLib: chatListModel.setActiveFolder(0)
            // ripristina già in modo sincrono l'ordine principale (tenuto sempre
            // aggiornato anche a cartella attiva, vedi handleChatOrderUpdated in
            // chatlistmodel.cpp). Le chiamate switchChatList(0)+getChats() qui erano
            // ridondanti e innescavano il ciclo di paginazione di onChatsReceived,
            // che e' la causa dei 2-3s di ritardo percepito nel tornare a "tutte".
            folderSwitchTimer.stop();
            overviewPage.activeFolderId = 0;
            chatListModel.setActiveFolder(0);
        } else {
            overviewPage.activeFolderId = fid;
            tdLibWrapper.switchChatList(2, fid);
            folderSwitchTimer.targetFolderId = fid;
            folderSwitchTimer.restart();
        }
    }

    // Contatori dei non letti dell'header Barbara: totale sotto il brand e badge
    // dei chip cartella. Solo in Barbara: altrove nessuno li legge.
    function refreshUnreadCounters() {
        if (overviewPage.barbara) {
            overviewPage.totalUnreadMessages = chatListModel.getTotalUnreadCount();
            overviewPage.folderUnreadCounts = chatListModel.getFolderUnreadCounts();
        }
    }

    // Apre in sequenza la chat-list di ogni cartella (switchChatList + getChats,
    // esattamente cio' che fa un tap su un chip) cosi' TDLib calcola i non letti
    // reali per tutte, non solo per quella eventualmente gia' aperta dall'utente.
    // Non tocca chatListModel.setActiveFolder(): la lista VISIBILE resta quella
    // che l'utente ha gia' selezionata, nessun flicker. onChatsReceived viene
    // messo in pausa (folderWarmupActive) per non confondere la sua logica di
    // paginazione/primo-avvio con queste risposte.
    function startFolderWarmup() {
        if (!overviewPage.barbara || overviewPage.folderWarmupActive || !overviewPage.chatListCreated) {
            return;
        }
        var ids = [];
        for (var i = 0; i < chatFoldersModel.count; i++) {
            var fid = chatFoldersModel.getId(i);
            if (fid > 0) {
                ids.push(fid);
            }
        }
        if (ids.length === 0) {
            return;
        }
        overviewPage.foldersToWarmUp = ids;
        overviewPage.folderWarmupActive = true;
        folderWarmupTimer.restart();
    }

    Timer {
        id: folderWarmupTimer
        interval: 350
        repeat: false
        onTriggered: {
            if (overviewPage.foldersToWarmUp.length === 0) {
                // Fatto: torniamo alla chat-list che l'utente ha davvero attiva.
                tdLibWrapper.switchChatList(overviewPage.activeFolderId === 0 ? 0 : 2,
                                             overviewPage.activeFolderId);
                tdLibWrapper.getChats();
                overviewPage.folderWarmupActive = false;
                chatListModel.calculateUnreadState();
                return;
            }
            var remaining = overviewPage.foldersToWarmUp.slice();
            var fid = remaining.shift();
            overviewPage.foldersToWarmUp = remaining;
            tdLibWrapper.switchChatList(2, fid);
            tdLibWrapper.getChats();
            folderWarmupTimer.restart();
        }
    }

    function updateContent() {
        tdLibWrapper.getChats();
    }

    function initializePage() {
        overviewPage.handleAuthorizationState(true);
        overviewPage.connectionState = tdLibWrapper.getConnectionState();
        overviewPage.setPageStatus();
    }

    function handleAuthorizationState(isOnInitialization) {
        switch (tdLibWrapper.authorizationState) {
        case TelegramAPI.WaitPhoneNumber:
        case TelegramAPI.WaitCode:
        case TelegramAPI.WaitPassword:
        case TelegramAPI.WaitRegistration:
        case TelegramAPI.AuthorizationStateClosed:
            overviewPage.loading = false;
            overviewPage.logoutLoading = false;
            // Non autenticato: l'InitializationPage gestisce il suo flusso (login),
            // togliamo il gate per non sovrapporlo / intrappolare l'utente.
            overviewPage.dismissStartupGate();
            if(isOnInitialization) { // pageStack isn't ready on Component.onCompleted
                openInitializationPageTimer.start()
            } else {
                pageStack.push(Qt.resolvedUrl("../pages/InitializationPage.qml"));
            }
            break;
        case TelegramAPI.AuthorizationReady:
            loadingBusyIndicator.text = qsTr("Loading chat list...");
            overviewPage.loading = false;
            overviewPage.initializationCompleted = true;
            overviewPage.setStartupProgress(0.55); // autenticato: ora si carica la lista chat
            overviewPage.updateContent();
            if (appSettings.disableVideoPreload) {
                Functions.applyVideoPreloadOverride();
            }
            break;
        case TelegramAPI.AuthorizationStateLoggingOut:
            if (logoutLoading) {
                Debug.log("Resources cleared already");
                return;
            }
            Debug.log("Logging out")
            overviewPage.dismissStartupGate();
            overviewPage.initializationCompleted = false;
            overviewPage.loading = false;
            chatListCreatedTimer.stop();
            updateSecondaryContentTimer.stop();
            loadingBusyIndicator.text = qsTr("Logging out")
            overviewPage.logoutLoading = true;
            chatListModel.reset();
            break;
        default:
            // Nothing ;)
        }
    }

    function resetFocus() {
        if (chatSearchField.text === "") {
            chatSearchField.opacity = 0.0;
            pageHeader.opacity = 1.0;
        }
        chatSearchField.focus = false;
        overviewPage.focus = true;
    }

    function markAllChatsAsRead() {
        tdLibWrapper.sendRequest({
            "@type": "readChatList",
            "chat_list": {
                "@type": "chatListMain"
            },
            "@extra": "readChatList:main"
        });
        tdLibWrapper.sendRequest({
            "@type": "readChatList",
            "chat_list": {
                "@type": "chatListArchive"
            },
            "@extra": "readChatList:archive"
        });
        for (var i = 0; i < chatFoldersModel.count; i++) {
            var folderId = chatFoldersModel.getId(i);
            if (folderId <= 0) {
                continue;
            }
            tdLibWrapper.sendRequest({
                "@type": "readChatList",
                "chat_list": {
                    "@type": "chatListFolder",
                    "chat_folder_id": folderId
                },
                "@extra": "readChatList:folder:" + folderId
            });
        }
        tdLibWrapper.getChats();
        chatListModel.calculateUnreadState();
        appNotification.show(qsTr("All chats marked as read."));
    }

    Connections {
        target: tdLibWrapper
        onAuthorizationStateChanged: {
            handleAuthorizationState(false);
        }
        onConnectionStateChanged: {
            overviewPage.connectionState = connectionState;
            if (connectionState === TelegramAPI.ConnectionReady) {
                overviewPage.setStartupProgress(0.8);
            }
            setPageStatus();
        }
        onOwnUserIdFound: {
            overviewPage.ownUserId = ownUserId;
        }
        onUnreadMessageCountUpdated: {
            // Notifica push di TDLib all'arrivo di nuovi messaggi non letti
            // (stesso segnale gia' usato da CoverPage.qml): innesca il
            // ricalcolo cosi' i badge cartella del tema Barbara si aggiornano
            // anche a home aperta, non solo quando si cambia cartella.
            chatListModel.calculateUnreadState();
        }
        onUnreadChatCountUpdated: {
            chatListModel.calculateUnreadState();
        }
        onChatLastMessageUpdated: {
            if (!overviewPage.chatListCreated) {
                chatListCreatedTimer.restart();
            } else {
                chatListModel.calculateUnreadState();
            }
        }
        onChatOrderUpdated: {
            if (!overviewPage.chatListCreated) {
                chatListCreatedTimer.restart();
            } else {
                chatListModel.calculateUnreadState();
            }
        }
        onChatsReceived: {
            // Warm-up cartelle in corso (vedi startFolderWarmup): e' un driver a
            // tempo (Timer), non a esaurimento — queste risposte le ignoriamo,
            // altrimenti la logica sotto (pensata per la paginazione della lista
            // principale / primo avvio) scatterebbe a sproposito.
            if (overviewPage.folderWarmupActive) {
                return;
            }
            // Le risposte di ricerca globale portano il loro @extra: vanno nei
            // risultati, NON nella paginazione della chat-list.
            var chatsExtra = (chats && chats["@extra"] !== undefined && chats["@extra"] !== null) ? chats["@extra"].toString() : "";
            if (chatsExtra === "searchChatsOnServer" || chatsExtra === "searchPublicChats") {
                var foundIds = (chats && chats.chat_ids) ? chats.chat_ids : [];
                for (var i = 0; i < foundIds.length; i += 1) {
                    overviewPage.addSearchResultChat(foundIds[i]);
                }
                return;
            }
            // Primo batch di chat ricevuto (anche offline, da DB locale): la lista sta
            // arrivando. Milestone indipendente dalla rete (può non arrivare ConnectionReady).
            overviewPage.setStartupProgress(0.8);
            if(chats && chats.chat_ids && chats.chat_ids.length === 0) {
                chatListCreatedTimer.restart();
            } else {
                // TDLib ha ancora chat da caricare - ne chiediamo altre
                tdLibWrapper.getChats();
            }
        }
        onChatReceived: {
            if (!chat || !chat.id) {
                return;
            }
            var chatExtra = (chat["@extra"] !== undefined && chat["@extra"] !== null) ? chat["@extra"].toString() : ""
            var openAndSendStartToBot = chatExtra.indexOf("openAndSendStartToBot:") === 0
            if(chatExtra === "openDirectly" || openAndSendStartToBot && chat.type["@type"] === "chatTypePrivate") {
                pageStack.pop(overviewPage, PageStackAction.Immediate)
                // if we get a new chat (no messages?), we can not use the provided data
                var chatinfo = tdLibWrapper.getChat(chat.id);
                var options = { "chatInformation" : chatinfo }
                if(openAndSendStartToBot) {
                    options.doSendBotStartMessage = true;
                    options.sendBotStartMessageParameter = chatExtra.substring(22);
                }
                pageStack.push(Qt.resolvedUrl("../pages/ChatPage.qml"), options);
            }
        }
        onErrorReceived: {
            Functions.handleErrorMessage(code, message);
        }
        onCopyToDownloadsSuccessful: {
            appNotification.show(qsTr("Download of %1 successful.").arg(fileName), filePath);
        }

        onCopyToDownloadsError: {
            appNotification.show(qsTr("Download failed."));
        }
        onMessageLinkInfoReceived: {
            if (extra === "openDirectly") {
                if (messageLinkInfo.chat_id === 0) {
                    appNotification.show(qsTr("Unable to open link."));
                } else {
                    openChatWithMessage(messageLinkInfo.chat_id, messageLinkInfo.message);
                }
            }
        }
    }

    Component.onCompleted: {
        startupGateSafetyTimer.start();
        setStartupProgress(0.2); // QML caricato + client/parametri pronti
        initializePage();
    }

    // Sfondo a circuiti elettrici blu (#19), tenue, dietro la lista.
    CircuitBackground {}
    // Sfondo del tema Barbara: superficie propria + reticolo tenue.
    BarbaraBackground {}

    SilicaFlickable {
        id: overviewContainer
        contentHeight: parent.height
        contentWidth: parent.width
        anchors.fill: parent
        visible: !overviewPage.loading

        PullDownMenu {
            // Solo il TESTO al neon bianco (come il nuovo menù): lo sfondo/comportamento
            // del PullDownMenu resta quello standard Silica. I MenuItem non espongono il
            // colore del testo, quindi svuotiamo `text` e mettiamo una Label figlia neon.
            MenuItem {
                visible: Debug.enabled
                onClicked: pageStack.push(Qt.resolvedUrl("../pages/DebugPage.qml"))
                Label {
                    anchors.centerIn: parent
                    text: qsTr("Debug")
                    font.italic: overviewPage.neon
                    color: overviewPage.neon ? (parent.highlighted ? "#fff3e6" : "#ffffff")
                             : overviewPage.barbara ? (parent.highlighted ? BarbaraTheme.accent : BarbaraTheme.ink)
                                                    : (parent.highlighted ? Theme.highlightColor : Theme.primaryColor)
                    layer.enabled: overviewPage.neon && NeonStyle.enabled
                    layer.effect: Glow { color: "#ffffff"; radius: 6; samples: 13; spread: 0.2; transparentBorder: true }
                }
            }
            MenuItem {
                onClicked: pageStack.push(Qt.resolvedUrl("../pages/SettingsPage.qml"))
                Label {
                    anchors.centerIn: parent
                    text: qsTr("Settings")
                    font.italic: overviewPage.neon
                    color: overviewPage.neon ? (parent.highlighted ? "#fff3e6" : "#ffffff")
                             : overviewPage.barbara ? (parent.highlighted ? BarbaraTheme.accent : BarbaraTheme.ink)
                                                    : (parent.highlighted ? Theme.highlightColor : Theme.primaryColor)
                    layer.enabled: overviewPage.neon && NeonStyle.enabled
                    layer.effect: Glow { color: "#ffffff"; radius: 6; samples: 13; spread: 0.2; transparentBorder: true }
                }
            }
            NeonSeparator {
                width: parent.width
            }
            MenuItem {
                onClicked: pageStack.push(Qt.resolvedUrl("../pages/StoriesPage.qml"))
                Label {
                    id: storiesMenuLabel
                    anchors.centerIn: parent
                    text: qsTr("Stories")
                    font.italic: overviewPage.neon
                    color: overviewPage.neon ? (parent.highlighted ? "#fff3e6" : "#ffffff")
                             : overviewPage.barbara ? (parent.highlighted ? BarbaraTheme.accent : BarbaraTheme.ink)
                                                    : (parent.highlighted ? Theme.highlightColor : Theme.primaryColor)
                    layer.enabled: overviewPage.neon && NeonStyle.enabled
                    layer.effect: Glow { color: "#ffffff"; radius: 6; samples: 13; spread: 0.2; transparentBorder: true }
                }
                // Pallino verde: presente quando ci sono storie non viste
                Rectangle {
                    visible: storiesModel.mainUnreadCount > 0
                    width: Theme.paddingMedium
                    height: width
                    radius: width / 2
                    color: "#4caf50"
                    anchors.left: storiesMenuLabel.right
                    anchors.leftMargin: Theme.paddingSmall
                    anchors.verticalCenter: storiesMenuLabel.verticalCenter
                    layer.enabled: overviewPage.neon
                    layer.effect: Glow { color: "#4caf50"; radius: 8; samples: 17; spread: 0.3; transparentBorder: true }
                }
            }
            NeonSeparator {
                width: parent.width
            }
            MenuItem {
                onClicked: pageStack.push(Qt.resolvedUrl("../pages/CreateSupergroupPage.qml"), { "isChannel": false })
                Label {
                    anchors.centerIn: parent
                    text: qsTr("New Group")
                    font.italic: overviewPage.neon
                    color: overviewPage.neon ? (parent.highlighted ? "#fff3e6" : "#ffffff")
                             : overviewPage.barbara ? (parent.highlighted ? BarbaraTheme.accent : BarbaraTheme.ink)
                                                    : (parent.highlighted ? Theme.highlightColor : Theme.primaryColor)
                    layer.enabled: overviewPage.neon && NeonStyle.enabled
                    layer.effect: Glow { color: "#ffffff"; radius: 6; samples: 13; spread: 0.2; transparentBorder: true }
                }
            }
            MenuItem {
                onClicked: pageStack.push(Qt.resolvedUrl("../pages/CreateSupergroupPage.qml"), { "isChannel": true })
                Label {
                    anchors.centerIn: parent
                    text: qsTr("New Channel")
                    font.italic: overviewPage.neon
                    color: overviewPage.neon ? (parent.highlighted ? "#fff3e6" : "#ffffff")
                             : overviewPage.barbara ? (parent.highlighted ? BarbaraTheme.accent : BarbaraTheme.ink)
                                                    : (parent.highlighted ? Theme.highlightColor : Theme.primaryColor)
                    layer.enabled: overviewPage.neon && NeonStyle.enabled
                    layer.effect: Glow { color: "#ffffff"; radius: 6; samples: 13; spread: 0.2; transparentBorder: true }
                }
            }
            MenuItem {
                onClicked: pageStack.push(Qt.resolvedUrl("../pages/NewChatPage.qml"))
                Label {
                    anchors.centerIn: parent
                    text: qsTr("New Chat")
                    font.italic: overviewPage.neon
                    color: overviewPage.neon ? (parent.highlighted ? "#fff3e6" : "#ffffff")
                             : overviewPage.barbara ? (parent.highlighted ? BarbaraTheme.accent : BarbaraTheme.ink)
                                                    : (parent.highlighted ? Theme.highlightColor : Theme.primaryColor)
                    layer.enabled: overviewPage.neon && NeonStyle.enabled
                    layer.effect: Glow { color: "#ffffff"; radius: 6; samples: 13; spread: 0.2; transparentBorder: true }
                }
            }
        }

        PageHeader {
            id: pageHeader
            title: ""
            leftMargin: Theme.itemSizeMedium
            visible: opacity > 0
            // Non lasciare che l'altezza fissa di default schiacci il titolo neon: cresce col label
            height: Math.max(implicitHeight, brandNeon.visible ? brandNeon.implicitHeight + 2 * Theme.paddingLarge : 0)
            // Barbara: il brand e' su due righe (nome + non letti in mono), quindi
            // l'header cresce quanto basta e non le schiaccia.
            Behavior on opacity { FadeAnimation {} }

            // Barbara: l'header e' un pannello translucido DEL TEMA con bordo
            // inferiore da 1px — non eredita il fondo dell'ambience.
            Rectangle {
                visible: overviewPage.barbara
                anchors.fill: parent
                z: -1
                color: BarbaraTheme.panelTranslucent
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: BarbaraTheme.borderWidth
                    color: BarbaraTheme.glassBorder
                }
            }

            // Testo degli stati di connessione ("Connecting…"): il title nativo del
            // PageHeader sarebbe allineato a destra; qui lo mostriamo CENTRATO e su
            // UNA sola riga, coerente col brand. Assegnato da setPageStatus().
            property string connectionTitle: ""
            Label {
                id: connectionLabel
                anchors.centerIn: parent
                width: parent.width - 2 * Theme.horizontalPageMargin
                text: pageHeader.connectionTitle
                visible: !brandNeon.visible && text !== ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.NoWrap
                maximumLineCount: 1
                truncationMode: TruncationMode.Fade
                font.pixelSize: Theme.fontSizeLarge
                color: Theme.highlightColor
            }

            // Icona connessione internet — SOLO Silica — all'estrema sinistra della
            // riga del brand, a sinistra del puntino di stato: antenna che irradia =
            // connessione a internet. Asset custom monocromatico (images/icon-m-rt-
            // connection.png) tinto col colore del tema via ColorOverlay.
            Image {
                id: connectionIcon
                // Barbara RIPRENDE il pallino di Silica (in Neon resta nascosto):
                // la condizione e' scritta per esteso perche' e' una scelta di
                // design, non una conseguenza del fatto che Barbara non e' Neon.
                visible: !overviewPage.neon || overviewPage.barbara
                source: Qt.resolvedUrl("../../images/icon-m-rt-connection.png")
                sourceSize.width: Theme.iconSizeSmall * 2
                sourceSize.height: Theme.iconSizeSmall * 2
                width: Theme.iconSizeSmall
                height: width
                fillMode: Image.PreserveAspectFit
                smooth: true
                anchors {
                    left: parent.left
                    leftMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                layer.enabled: true
                layer.effect: ColorOverlay {
                    color: overviewPage.barbara ? BarbaraTheme.ink : Theme.primaryColor
                }
            }

            // Puntino di stato connessione — SOLO Silica — subito a destra dell'icona,
            // sulla stessa riga del brand. VERDE = connesso; AMBRA (lampeggiante) =
            // ricerca/instabile; ROSSO = nessuna connessione. La binding chiama
            // connectionDotColor() che legge connectionState → si riaggiorna al cambio.
            // Nel Neon non compare.
            Rectangle {
                id: connectionDot
                visible: !overviewPage.neon || overviewPage.barbara
                width: Theme.paddingMedium * 1.3
                height: width
                radius: width / 2
                anchors {
                    left: connectionIcon.right
                    leftMargin: Theme.paddingSmall
                    verticalCenter: parent.verticalCenter
                }
                color: overviewPage.connectionDotColor()
            }

            // Alone pulsante "sfocato" sopra il puntino quando in ricerca/instabile
            // (stato ambra): un Glow ambra che respira (raggio + opacità). L'Item è più
            // grande del puntino così il glow ha margine trasparente e non viene tagliato.
            // Il puntino sottostante resta solido → il pallino non sparisce, pulsa solo
            // l'alone. Solo Silica e solo nello stato ambra.
            Item {
                id: connectionDotPulse
                visible: (!overviewPage.neon || overviewPage.barbara)
                         && overviewPage.connectionIsConnecting()
                width: connectionDot.width * 2.8
                height: width
                anchors.centerIn: connectionDot
                property real pulseRadius: 6
                Rectangle {
                    anchors.centerIn: parent
                    width: connectionDot.width
                    height: width
                    radius: width / 2
                    color: "#ffb300"
                }
                layer.enabled: true
                layer.effect: Glow {
                    color: "#ffb300"
                    radius: connectionDotPulse.pulseRadius
                    samples: 25
                    spread: 0.2
                    transparentBorder: true
                }
                SequentialAnimation on pulseRadius {
                    running: connectionDotPulse.visible
                    loops: Animation.Infinite
                    // Barbara: alone piu' contenuto (14 invece di 20), stesso ciclo 1.5s.
                    NumberAnimation { to: overviewPage.barbara ? 14 : 20; duration: 750; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 6;  duration: 750; easing.type: Easing.InOutSine }
                }
                SequentialAnimation on opacity {
                    running: connectionDotPulse.visible
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.25; duration: 750; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1.0;  duration: 750; easing.type: Easing.InOutSine }
                }
            }

            // Descrizione dello stato — SOLO Silica — a destra del puntino, per TUTTI gli
            // stati tranne "connesso" (verde, senza didascalia). Colore del TEMA
            // (Theme.highlightColor) per adattarsi all'ambiance SFOS. Si tronca con fade
            // se non c'è spazio fino al brand.
            Label {
                id: connectionDescLabel
                visible: (!overviewPage.neon || overviewPage.barbara)
                         && overviewPage.connectionState !== TelegramAPI.ConnectionReady
                text: overviewPage.connectionDescription()
                // Barbara: metadati in monospace, inchiostro secondario del tema.
                font.family: overviewPage.barbara ? BarbaraTheme.fontFamilyMono : Theme.fontFamily
                font.pixelSize: overviewPage.barbara ? BarbaraTheme.fontSizeMeta : Theme.fontSizeExtraSmall
                color: overviewPage.barbara ? BarbaraTheme.inkSecondary : Theme.highlightColor
                truncationMode: TruncationMode.Fade
                anchors {
                    left: connectionDot.right
                    leftMargin: Theme.paddingMedium
                    right: brandNeon.left
                    rightMargin: Theme.paddingMedium
                    verticalCenter: parent.verticalCenter
                }
            }

            // Brand "R∞Telegram" in vero stile tubo al neon (nucleo chiaro brillante + alone
            // magenta che diffonde), mostrato solo a connessione pronta; negli altri stati il
            // titolo testuale del PageHeader mostra "Connecting…", ecc.
            Item {
                id: brandNeon
                // Neon: brand solo a connessione pronta (gli altri stati mostrano il
                // testo "Connecting…"). Silica: brand SEMPRE visibile — lo stato di
                // connessione è dato dal puntino verde/celeste a sinistra, quindi il
                // testo "Connecting…" non serve (connectionLabel si nasconde da solo
                // perché brandNeon.visible diventa true).
                visible: overviewPage.neon ? (overviewPage.connectionState === TelegramAPI.ConnectionReady) : true
                implicitWidth: overviewPage.barbara
                               ? Math.max(neonCore.implicitWidth, barbaraUnreadLabel.implicitWidth)
                               : neonCore.implicitWidth
                implicitHeight: overviewPage.barbara
                                ? (neonCore.implicitHeight + barbaraUnreadLabel.implicitHeight)
                                : neonCore.implicitHeight
                width: implicitWidth
                height: implicitHeight

                // Task 6 — "neon malfunzionante": glowOn (0..1) pilota l'opacità dei
                // tre layer (backglow/halo/core). Tra una raffica di sfarfallio e
                // l'altra resta 1.0 (nessuna animazione attiva = nessun repaint).
                property real glowOn: 1.0
                // Temi con la scritta al neon: Neon e Classic. In Classic misura e
                // posizione restano quelle del Classic (fontSizeLarge, in alto a destra).
                readonly property bool classicNeon: overviewPage.barbara && BarbaraTheme.classic
                readonly property bool neonTheme: overviewPage.neon || classicNeon
                // Impostazioni > Aspetto > «Abilita NEON»: spento, la scritta resta
                // piatta (niente alone, luce, bagliore, sfarfallio) ma col colore
                // scelto o dell'ambience; in Classic torna il carattere del Classic.
                readonly property bool neonLook: neonTheme && NeonStyle.enabled
                readonly property bool classicNeonLook: classicNeon && neonLook
                // Colori: Impostazioni > Aspetto, regole in NeonStyle.
                readonly property color coreColor: NeonStyle.coreColor
                readonly property color coreGlowColor: NeonStyle.coreGlowColor
                readonly property color haloColor: NeonStyle.haloColor
                readonly property color backglowColor: NeonStyle.backglowColor
                readonly property real backglowAlpha: NeonStyle.backglowAlpha
                readonly property color plainColor: NeonStyle.plainColor
                // Anima SOLO in tema Neon (o Classic), a brand visibile, con la home in primo
                // piano e l'app attiva: niente animazioni off-screen (CPU sprecata).
                readonly property bool flickerActive: brandNeon.neonLook && brandNeon.visible
                                                      && overviewPage.status === PageStatus.Active
                                                      && Qt.application.active

                anchors {
                    // Neon: centrato. Silica: allineato a destra dell'header.
                    horizontalCenter: overviewPage.neon ? parent.horizontalCenter : undefined
                    right: overviewPage.neon ? undefined : parent.right
                    rightMargin: overviewPage.neon ? 0 : Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }

                // Luce proiettata sullo SFONDO dietro la parola (come il muro illuminato dal neon)
                RadialGradient {
                    id: neonBackglow
                    visible: brandNeon.neonLook
                    opacity: brandNeon.glowOn
                    // Sul nucleo, non sul contenitore: in Classic il nucleo sta in
                    // alto a destra, non al centro.
                    anchors.centerIn: neonCore
                    width: neonCore.implicitWidth * 1.5
                    height: neonCore.implicitHeight * 2.6
                    horizontalRadius: width / 2
                    verticalRadius: height / 2
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Theme.rgba(brandNeon.backglowColor, brandNeon.backglowAlpha) }
                        GradientStop { position: 0.55; color: Theme.rgba(brandNeon.backglowColor, brandNeon.backglowAlpha * 0.27) }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }

                // Alone largo e morbido: è il colore "del tubo" che diffonde nell'aria
                Label {
                    id: neonHalo
                    visible: brandNeon.neonLook
                    opacity: brandNeon.glowOn
                    anchors.centerIn: neonCore
                    text: "R∞Telegram"
                    // Stessa misura e stesso carattere del nucleo (Classic: piu' piccolo).
                    font.pixelSize: neonCore.font.pixelSize
                    font.family: neonCore.font.family
                    font.bold: neonCore.font.bold
                    font.italic: true
                    color: brandNeon.haloColor
                    layer.enabled: brandNeon.neonLook
                    layer.effect: Glow {
                        // L'alone scala con la scritta: 32 px sulla misura Huge del Neon.
                        readonly property int r: Math.max(8, Math.round(32 * neonCore.font.pixelSize / Theme.fontSizeHuge))
                        color: brandNeon.haloColor
                        radius: r
                        samples: 2 * r + 1
                        spread: 0.30
                        transparentBorder: true
                    }
                }

                // Nucleo: la scritta quasi bianca/luminosa con un glow stretto rosa acceso
                Label {
                    id: neonCore
                    // In Neon segue lo sfarfallio; in Silica e Barbara sempre pieno.
                    opacity: brandNeon.neonLook ? brandNeon.glowOn : 1.0
                    // Barbara/Classic: il brand sta in alto a destra (in Barbara la riga
                    // dei non letti sotto); Neon e Silica: al centro.
                    // ⛔ Posizione con x/y, NON con ancoraggi che cambiano col tema: al
                    // cambio di tema ad app aperta QML aggiorna un ancoraggio alla volta,
                    // per un attimo c'erano right+horizontalCenter (e top+verticalCenter)
                    // insieme, che FISSANO larghezza e altezza; tolto l'ancoraggio vecchio
                    // la misura fissa restava ⇒ nel Neon nucleo di 308×116 invece di
                    // 493×122, tagliato e sfalsato rispetto all'alone (sonda, 21/12).
                    x: overviewPage.barbara ? parent.width - width : Math.round((parent.width - width) / 2)
                    y: overviewPage.barbara ? 0 : Math.round((parent.height - height) / 2)
                    // Silica: "R∞Telegram" (col simbolo dell'infinito come il Neon) in
                    // grassetto+corsivo, allineato a destra, di misura Large (un gradino
                    // di font più piccolo di prima, su richiesta). Neon: "R∞Telegram"
                    // stilizzato invariato. Il colore in Silica segue il tema SFOS.
                    text: "R∞Telegram"
                    font.pixelSize: overviewPage.neon
                                    ? Theme.fontSizeHuge
                                    : Theme.fontSizeLarge
                    // Barbara: titoli in corsivo serif (font heading), mai in grassetto.
                    font.family: (overviewPage.barbara && !brandNeon.classicNeonLook) ? BarbaraTheme.fontFamilyTitle : Theme.fontFamily
                    // Classic al neon: carattere e corsivo del Neon (vedi classicNeonLook).
                    font.italic: brandNeon.classicNeonLook || !(overviewPage.barbara && !BarbaraTheme.titleItalic)
                    font.bold: !brandNeon.classicNeonLook
                               && ((!overviewPage.neon && !overviewPage.barbara)
                                   || (overviewPage.barbara && BarbaraTheme.titleBold))
                    color: brandNeon.neonLook ? brandNeon.coreColor
                         : brandNeon.neonTheme ? brandNeon.plainColor
                         : (overviewPage.barbara ? BarbaraTheme.ink : Theme.highlightColor)
                    // Alone: Neon sempre, Barbara solo con ambience scura (e se non
                    // e' stato spento dalle impostazioni), Silica mai.
                    layer.enabled: brandNeon.neonLook || (overviewPage.barbara && !brandNeon.classicNeon && BarbaraTheme.glowTitles)
                    layer.effect: Glow {
                        readonly property bool barbaraGlow: overviewPage.barbara && !brandNeon.neonTheme
                        color: barbaraGlow ? BarbaraTheme.accent : brandNeon.coreGlowColor
                        radius: barbaraGlow ? BarbaraTheme.glowRadius : 8
                        samples: barbaraGlow ? BarbaraTheme.glowSamples : 17
                        spread: barbaraGlow ? BarbaraTheme.glowSpread : 0.55
                        transparentBorder: true
                    }
                }

                // Barbara: conteggio non letti in monospace sotto il brand.
                Label {
                    id: barbaraUnreadLabel
                    // Classic: niente riga dei non letti sotto il brand.
                    visible: overviewPage.barbara && !BarbaraTheme.classic
                    anchors { right: parent.right; top: neonCore.bottom }
                    horizontalAlignment: Text.AlignRight
                    text: (!BarbaraTheme.classic && overviewPage.totalUnreadMessages > 0)
                          ? qsTr("%Ln unread", "", overviewPage.totalUnreadMessages)
                          : ""
                    font.family: BarbaraTheme.fontFamilyMono
                    font.pixelSize: BarbaraTheme.fontSizeMetaSmall
                    color: BarbaraTheme.inkSecondary
                    maximumLineCount: 1
                }

                // Una "raffica" di sfarfallio: spegnimenti rapidi e riaccensioni
                // irregolari, come un tubo al neon con lo starter difettoso.
                SequentialAnimation {
                    id: flickerBurst
                    NumberAnimation { target: brandNeon; property: "glowOn"; to: 0.10; duration: 45 }
                    NumberAnimation { target: brandNeon; property: "glowOn"; to: 0.92; duration: 50 }
                    NumberAnimation { target: brandNeon; property: "glowOn"; to: 0.22; duration: 40 }
                    PauseAnimation { duration: 70 }
                    NumberAnimation { target: brandNeon; property: "glowOn"; to: 1.0; duration: 60 }
                    NumberAnimation { target: brandNeon; property: "glowOn"; to: 0.45; duration: 35 }
                    NumberAnimation { target: brandNeon; property: "glowOn"; to: 1.0; duration: 110 }
                }

                // Innesca le raffiche a intervalli casuali (1.8–6 s) finché la home
                // è in primo piano. Off-screen: ferma tutto e lascia il brand acceso.
                Timer {
                    id: flickerTimer
                    running: brandNeon.flickerActive
                    repeat: true
                    interval: 2500
                    onTriggered: {
                        if (!flickerBurst.running) {
                            flickerBurst.restart();
                        }
                        interval = 1800 + Math.round(Math.random() * 4200);
                    }
                    onRunningChanged: {
                        if (!running) {
                            flickerBurst.stop();
                            brandNeon.glowOn = 1.0;
                        }
                    }
                }
            }

            // Lente rimossa dalla home: il comando "Search..." è ora nel menu del titolo.
            MouseArea {
                anchors.fill: parent
                onClicked: titleMenuPanel.opened = !titleMenuPanel.opened
            }
        }

        MouseArea {
            id: titleMenuDismiss
            anchors.fill: parent
            visible: titleMenuPanel.opened
            z: 50
            onClicked: titleMenuPanel.opened = false
        }

        Rectangle {
            id: titleMenuPanel
            property bool opened: false
            anchors.top: pageHeader.bottom
            // Neon: pannello a tutta larghezza (card vetro). Silica: box ALLINEATO A
            // DESTRA come il brand, largo quanto basta alle voci. Sfondo (vedi `color`
            // sotto): Neon = arancio bruciato translucido (come il menu Neon); Silica
            // (task 2) = OPACO e adattivo al tema (Theme.overlayBackgroundColor forzato
            // a alpha 1), niente arancio né trasparenza — su ambiance chiaro l'arancio
            // translucido risultava illeggibile.
            anchors.right: parent.right
            anchors.rightMargin: Theme.horizontalPageMargin
            anchors.left: overviewPage.neon ? parent.left : undefined
            anchors.leftMargin: Theme.horizontalPageMargin
            width: overviewPage.neon
                   ? undefined
                   : Math.min(parent.width - 2 * Theme.horizontalPageMargin, Theme.itemSizeHuge * 2.4)
            // Barbara: card del tema (pannello opaco + bordo del vetro), coerente
            // col menu long-press.
            radius: overviewPage.neon ? Theme.paddingLarge
                  : (overviewPage.barbara ? BarbaraTheme.radiusBubble : 0)
            color: overviewPage.neon ? Theme.rgba("#803500", 0.82)
                 : overviewPage.barbara ? BarbaraTheme.panel
                                        : Theme.rgba(Theme.overlayBackgroundColor, 1.0)
            border.width: overviewPage.neon ? 4 : (overviewPage.barbara ? BarbaraTheme.borderWidth : 0)
            border.color: overviewPage.barbara ? BarbaraTheme.glassBorder : "#ff2d2d"
            z: 100
            clip: true
            height: opened ? titleMenuColumn.height + 2 * Theme.paddingMedium : 0
            visible: height > 0
            Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutQuad } }

            Column {
                id: titleMenuColumn
                anchors.top: parent.top
                anchors.topMargin: Theme.paddingMedium
                anchors.left: parent.left
                anchors.right: parent.right

                Repeater {
                    model: [
                        { "text": qsTr("Search..."), "action": "search" },
                        { "text": qsTr("Search in messages"), "action": "searchMessages" },
                        { "text": qsTr("Mark all as read"), "action": "markRead" },
                        { "text": qsTr("Edit folders"), "action": "editFolders" },
                        { "text": qsTr("Reorder Pinned Chats"), "action": "reorderPinned" },
                        { "text": qsTr("Scheduled messages"), "action": "scheduled" }
                    ]
                    delegate: BackgroundItem {
                        width: parent.width
                        height: Theme.itemSizeSmall
                        onClicked: {
                            titleMenuPanel.opened = false;
                            switch (modelData.action) {
                            case "search":
                                chatSearchField.focus = true;
                                chatSearchField.opacity = 1.0;
                                pageHeader.opacity = 0.0;
                                break;
                            case "searchMessages":
                                pageStack.push(Qt.resolvedUrl("../pages/MessageSearchPage.qml"));
                                break;
                            case "markRead":
                                overviewPage.markAllChatsAsRead();
                                break;
                            case "editFolders":
                                pageStack.push(Qt.resolvedUrl("../pages/ChatFoldersPage.qml"));
                                break;
                            case "reorderPinned":
                                pageStack.push(Qt.resolvedUrl("../pages/ReorderPinnedChatsPage.qml"));
                                break;
                            case "scheduled":
                                pageStack.push(Qt.resolvedUrl("../pages/AllScheduledMessagesPage.qml"));
                                break;
                            }
                        }
                        Label {
                            // Neon: testo centrato. Silica: allineato a sinistra con
                            // padding, come le voci dei ContextMenu nativi.
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: overviewPage.neon ? 0 : Theme.horizontalPageMargin
                            anchors.rightMargin: overviewPage.neon ? 0 : Theme.horizontalPageMargin
                            horizontalAlignment: overviewPage.neon ? Text.AlignHCenter : Text.AlignLeft
                            text: modelData.text
                            font.italic: overviewPage.neon
                            // Scritte bianche al neon su sfondo arancione.
                            color: overviewPage.neon ? (parent.highlighted ? "#fff3e6" : "#ffffff")
                             : overviewPage.barbara ? (parent.highlighted ? BarbaraTheme.accent : BarbaraTheme.ink)
                                                    : (parent.highlighted ? Theme.highlightColor : Theme.primaryColor)
                            layer.enabled: overviewPage.neon && NeonStyle.enabled
                            layer.effect: Glow {
                                color: "#ffffff"
                                radius: 6
                                samples: 13
                                spread: 0.2
                                transparentBorder: true
                            }
                        }
                    }
                }
            }
        }

        SearchField {
            id: chatSearchField
            visible: opacity > 0
            opacity: 0
            Behavior on opacity { FadeAnimation {} }
            width: parent.width
            height: pageHeader.height
            placeholderText: qsTr("Search chat...")
            // Niente lente: resta solo il placeholder "Cerca la chat...".
            leftItem: null
            canHide: text === ""

            onTextChanged: serverSearchTimer.restart()

            onHideClicked: {
                resetFocus();
            }

            EnterKey.iconSource: "image://theme/icon-m-enter-close"
            EnterKey.onClicked: {
                resetFocus();
            }
        }

        // ── Riga cartelle — approccio identico a Yottagram ──────────
        // SilicaListView direttamente nel SilicaFlickable padre,
        // BackgroundItem come delegate, text: folderName accesso diretto al role
        Timer {
            id: folderSwitchTimer
            interval: 400
            repeat: false
            property int targetFolderId: 0
            onTriggered: { chatListModel.setActiveFolder(targetFolderId) }
        }

        SilicaListView {
            id: chatFolderList
            width: parent.width
            // In Barbara le cartelle stanno nella fascia a chip (BarbaraFilterBand),
            // sotto i filtri per tipo: qui non si istanzia nulla.
            height: visible ? Theme.itemSizeExtraLarge : 0
            model: chatFoldersModel
            orientation: Qt.Horizontal
            layoutDirection: Qt.LeftToRight
            anchors.top: pageHeader.bottom
            visible: !overviewPage.barbara && chatFoldersModel.count > 0
            clip: true

            HorizontalScrollDecorator {}

            // "Tutte" — header fisso
            header: ListItem {
                id: allHeader
                width: Theme.itemSizeLarge
                contentHeight: Theme.itemSizeExtraLarge
                highlighted: activeFolderId === 0
                // Long-press su "Tutte" rimosso: le stesse voci sono nel menu del titolo.
                openMenuOnPressAndHold: false
                menu: ContextMenu {
                    MenuItem {
                        text: qsTr("Mark all as read")
                        onClicked: {
                            overviewPage.markAllChatsAsRead();
                        }
                    }
                    MenuItem {
                        text: qsTr("Edit folders")
                        onClicked: {
                            pageStack.push(Qt.resolvedUrl("../pages/ChatFoldersPage.qml"));
                        }
                    }
                    MenuItem {
                        text: qsTr("Reorder Pinned Chats")
                        onClicked: {
                            pageStack.push(Qt.resolvedUrl("../pages/ReorderPinnedChatsPage.qml"));
                        }
                    }
                    MenuItem {
                        text: qsTr("Scheduled messages")
                        onClicked: {
                            pageStack.push(Qt.resolvedUrl("../pages/AllScheduledMessagesPage.qml"));
                        }
                    }
                }

                // alone neon dietro l'icona (icona nitida sopra)
                Glow {
                    visible: overviewPage.neon
                    anchors.fill: allIcon
                    source: allIcon
                    color: "#ffffff"
                    radius: 8
                    samples: 17
                    spread: 0.25
                    transparentBorder: true
                    opacity: allIcon.opacity
                    z: -1
                }
                Image {
                    id: allIcon
                    source: overviewPage.neon ? "image://theme/icon-m-chat?#ffffff" : "image://theme/icon-m-chat"
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: Theme.paddingMedium
                    width: Theme.iconSizeMedium
                    height: Theme.iconSizeMedium
                    fillMode: Image.PreserveAspectFit
                    opacity: activeFolderId === 0 ? 1.0 : 0.6
                }

                Glow {
                    visible: overviewPage.neon
                    anchors.fill: allLabel
                    source: allLabel
                    color: "#ffffff"
                    radius: 6
                    samples: 13
                    spread: 0.2
                    transparentBorder: true
                    opacity: allLabel.opacity
                    z: -1
                }
                Label {
                    id: allLabel
                    text: qsTr("All")
                    font.pixelSize: Theme.fontSizeExtraSmall
                    font.italic: overviewPage.neon
                    anchors.top: allIcon.bottom
                    anchors.topMargin: Theme.paddingSmall
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Theme.itemSizeMedium
                    horizontalAlignment: Text.AlignHCenter
                    color: overviewPage.neon ? "#ffffff" : (activeFolderId === 0 ? Theme.highlightColor : Theme.primaryColor)
                    opacity: activeFolderId === 0 ? 1.0 : 0.6
                }

                onClicked: {
                    folderSwitchTimer.stop()
                    activeFolderId = 0
                    chatListModel.setActiveFolder(0)
                    tdLibWrapper.switchChatList(0)
                    tdLibWrapper.getChats()
                }
            }

            // Delegate cartelle — ESATTAMENTE come Yottagram
            delegate: BackgroundItem {
                width: Theme.itemSizeLarge
                height: Theme.itemSizeExtraLarge
                clip: true
                highlighted: activeFolderId === folderId

                // alone neon dietro l'icona (icona nitida sopra)
                Glow {
                    visible: overviewPage.neon
                    anchors.fill: folderIcon
                    source: folderIcon
                    color: "#ffffff"
                    radius: 8
                    samples: 17
                    spread: 0.3
                    transparentBorder: true
                    opacity: folderIcon.opacity
                    z: -1
                }
                Image {
                    id: folderIcon
                    source: overviewPage.neon ? "image://theme/icon-m-folder?#ffffff" : "image://theme/icon-m-folder"
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: Theme.paddingMedium
                    width: Theme.iconSizeMedium
                    height: Theme.iconSizeMedium
                    fillMode: Image.PreserveAspectFit
                    opacity: activeFolderId === folderId ? 1.0 : 0.6
                }

                Glow {
                    visible: overviewPage.neon
                    anchors.fill: folderLabel
                    source: folderLabel
                    color: "#ffffff"
                    radius: 6
                    samples: 13
                    spread: 0.25
                    transparentBorder: true
                    opacity: folderLabel.opacity
                    z: -1
                }
                Label {
                    id: folderLabel
                    text: folderName
                    font.pixelSize: Theme.fontSizeExtraSmall
                    font.italic: overviewPage.neon
                    anchors.top: folderIcon.bottom
                    anchors.topMargin: Theme.paddingSmall
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Theme.itemSizeMedium
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    lineHeight: 0.8
                    color: overviewPage.neon ? "#ffffff" : (activeFolderId === folderId ? Theme.highlightColor : Theme.primaryColor)
                    opacity: activeFolderId === folderId ? 1.0 : 0.6
                }

                onClicked: overviewPage.switchToFolder(folderId)
            }
        }
        // ── Fascia Barbara: filtri per tipo + cartelle a chip ──────────────
        BarbaraFilterBand {
            id: barbaraFilterBand
            visible: overviewPage.barbara
            // La larghezza la impone il componente (width: parent.width): qui si
            // ancora solo il bordo superiore, come fa la riga cartelle classica.
            // Ancorare anche left/right renderebbe morta quella binding.
            anchors.top: pageHeader.bottom
            activeFolderId: overviewPage.activeFolderId
            typeFilter: overviewPage.barbaraTypeFilter
            folderUnread: overviewPage.folderUnreadCounts

            onTypeFilterClicked: {
                overviewPage.barbaraTypeFilter = filterType;
                // "Tutte" azzera anche l'eventuale filtro per cartella, cosi'
                // non serve ritoccare la cartella attiva per tornare a vederle
                // tutte: riusa switchToFolder, che la spegne se e' gia' attiva.
                if (filterType === 0 && overviewPage.activeFolderId !== 0) {
                    overviewPage.switchToFolder(overviewPage.activeFolderId);
                }
            }
            onFolderClicked: overviewPage.switchToFolder(folderId)
            onEditFoldersClicked: pageStack.push(Qt.resolvedUrl("../pages/ChatFoldersPage.qml"))
        }

        SilicaListView {
            id: chatListView
            anchors {
                top: overviewPage.barbara
                     ? barbaraFilterBand.bottom
                     : (chatFoldersModel.count > 0 ? chatFolderList.bottom : pageHeader.bottom)
                bottom: parent.bottom
                left: parent.left
                right: parent.right
            }
            clip: true
            opacity: (overviewPage.chatListCreated && !overviewPage.logoutLoading) ? 1 : 0
            Behavior on opacity { FadeAnimation {} }
            model: chatListProxyModel.sourceModel ? chatListProxyModel
                 : (chatTypeFilterModel.sourceModel ? chatTypeFilterModel : chatListModel)

            // Sezione "Le mie chat": intestazione sopra i match locali (solo
            // durante la ricerca e se ci sono risultati locali).
            header: Component {
                Item {
                    width: chatListView.width
                    height: (overviewPage.searching && chatListView.count > 0) ? myChatsHeader.height : 0
                    visible: height > 0
                    SectionHeader {
                        id: myChatsHeader
                        text: qsTr("My chats")
                    }
                }
            }

            // Sezione "Risultati globali": utenti/gruppi/canali pubblici trovati
            // su Telegram (anche non tra le proprie chat). Sta nel footer così
            // scorre insieme alla lista, sotto i match locali.
            footer: Component {
                Column {
                    width: chatListView.width

                    SectionHeader {
                        text: qsTr("Global results")
                        visible: overviewPage.searching && searchResultsModel.count > 0
                        height: visible ? implicitHeight : 0
                    }

                    Repeater {
                        model: overviewPage.searching ? searchResultsModel : null
                        delegate: SearchResultItem {
                            width: chatListView.width
                            resultChatId: model.resultChatId
                            resultTitle: model.resultTitle
                            resultSubtitle: model.resultSubtitle
                            resultPhoto: model.resultPhoto
                            onClicked: overviewPage.openChat(resultChatId)
                        }
                    }

                    Label {
                        visible: overviewPage.searching && searchResultsModel.count === 0 && chatSearchField.text.length >= 2
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * Theme.horizontalPageMargin
                        topPadding: Theme.paddingLarge
                        bottomPadding: Theme.paddingLarge
                        wrapMode: Text.Wrap
                        text: qsTr("No public users, groups or channels found.")
                        color: Theme.secondaryColor
                        font.pixelSize: Theme.fontSizeSmall
                    }
                }
            }

            delegate: ChatListViewItem {
                ownUserId: overviewPage.ownUserId
                activeFolderId: overviewPage.activeFolderId
                // Tema Neon e Barbara: menù long-press a comparsa (NeonMenuOverlay),
                // con la card del rispettivo tema.
                // Tema Silica: null → fallback al ContextMenu Silica nativo (2.3 #11b).
                neonMenu: (overviewPage.neon || overviewPage.barbara) ? chatNeonMenu : null
                isVerified: is_verified
                onClicked: {
                    // Se è un supergruppo forum, mostra prima la lista dei topic
                    var chatType = display["type"] || {};
                    if (chatType["@type"] === "chatTypeSupergroup" && !chatType.is_channel) {
                        var groupInfo = tdLibWrapper.getSuperGroup(chatType.supergroup_id);
                        if (groupInfo && groupInfo.is_forum === true) {
                            pageStack.push(Qt.resolvedUrl("../pages/ForumTopicsPage.qml"), {
                                chatInformation: display
                            });
                            return;
                        }
                    }
                    pageStack.push(Qt.resolvedUrl("../pages/ChatPage.qml"), {
                        chatInformation : display,
                        chatPicture: photo_small
                    })
                }
            }

            ViewPlaceholder {
                // Durante la ricerca i risultati (locali + globali) e l'eventuale
                // messaggio "nessun risultato" sono gestiti da header/footer.
                enabled: chatListView.count === 0 && !overviewPage.searching
                text: chatListModel.count === 0 ? qsTr("You don't have any chats yet.") : qsTr("No matching chats found.")
                hintText: qsTr("You can search public chats or create a new chat via the pull-down menu.")
            }

            VerticalScrollDecorator {}
        }

        Column {
            width: parent.width
            spacing: Theme.paddingMedium
            anchors.verticalCenter: chatListView.verticalCenter

            opacity: overviewPage.chatListCreated && !overviewPage.logoutLoading ? 0 : 1
            Behavior on opacity { FadeAnimation {} }
            visible: !overviewPage.chatListCreated || overviewPage.logoutLoading

            BusyLabel {
                    id: loadingBusyIndicator
                    running: true
            }
        }
    }

    Timer {
        id: interactionHintTimer
        running: false
        interval: 4000
        onTriggered: {
            titleInteractionHint.opacity = 0.0;
        }
    }

    InteractionHintLabel {
        id: titleInteractionHint
        text: qsTr("Tap on the title bar to filter your chats")
        visible: opacity > 0
        invert: true
        anchors.fill: parent
        Behavior on opacity { FadeAnimation {} }
        opacity: 0
    }

    // Menù neon a comparsa per il long-press sulle chat (sostituisce il ContextMenu Silica).
    NeonMenuOverlay {
        id: chatNeonMenu
    }

    // [2.8.8] Rete di sicurezza: se per qualunque motivo la lista chat non viene mai
    // segnalata pronta (edge case offline/stallo TDLib), dopo un po' togliamo comunque
    // il gate così l'utente non resta bloccato. Il gate vero si chiude prima, su
    // chatListCreated / auth non-Ready.
    Timer {
        id: startupGateSafetyTimer
        interval: 15000
        repeat: false
        onTriggered: {
            Debug.log("[OverviewPage] Startup gate safety timeout reached, dismissing");
            overviewPage.dismissStartupGate();
        }
    }

    // [2.8.8] Pausa al 100%: dato che la barra è volutamente lenta (~5×), dopo aver
    // raggiunto il 100% la teniamo visibile un attimo prima di avviare il fade, così
    // l'utente vede chiaramente il caricamento completato. ~ durata animazione barra.
    Timer {
        id: startupGateHoldTimer
        interval: 1400
        repeat: false
        onTriggered: {
            overviewPage.startupGateActive = false;
        }
    }

    // [2.8.8] Overlay-gate di avvio: copre la pagina e cattura il tocco (blocca input)
    // finché la lista chat non è pronta, mostrando una progress bar a milestone.
    Rectangle {
        id: startupGate
        anchors.fill: parent
        z: 10000
        color: Theme.overlayBackgroundColor
        visible: opacity > 0
        opacity: overviewPage.startupGateActive ? 1.0 : 0.0
        Behavior on opacity { FadeAnimation { duration: 400 } }

        // Inghiotte tutti i tocchi/gesti finché il gate è visibile: impedisce di
        // toccare titolo/pull-down e avviare azioni pesanti prima che TDLib sia pronto.
        MouseArea {
            anchors.fill: parent
            enabled: startupGate.visible
            preventStealing: true
            onClicked: {}
            onPressAndHold: {}
        }

        Column {
            anchors.centerIn: parent
            width: parent.width - 2 * Theme.horizontalPageMargin
            spacing: Theme.paddingLarge

            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                size: BusyIndicatorSize.Large
                running: overviewPage.startupGateActive
            }

            ProgressBar {
                id: startupProgressBar
                width: parent.width
                minimumValue: 0.0
                maximumValue: 1.0
                value: overviewPage.startupProgress
                label: qsTr("Starting RooTelegram...")
                // La percentuale segue il valore ANIMATO della barra (non il target
                // startupProgress, che salta subito): così testo e barra avanzano insieme.
                valueText: Math.round(startupProgressBar.value * 100) + "%"
                // Animazione volutamente LENTA (~5×: 250→1250ms) per dare la certezza
                // visiva che ogni fase di caricamento sia stata completata.
                Behavior on value { NumberAnimation { duration: 1250; easing.type: Easing.OutQuad } }
            }
        }
    }

}
