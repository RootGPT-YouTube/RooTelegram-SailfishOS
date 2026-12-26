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
import Sailfish.Share 1.0
import Nemo.DBus 2.0
import WerkWolf.RooTelegram 1.0
import "pages"
import "components"
import "./js/functions.js" as Functions

ApplicationWindow
{
    id: appWindow

    initialPage: Qt.resolvedUrl("pages/OverviewPage.qml")
    cover: Qt.resolvedUrl("pages/CoverPage.qml")
    allowedOrientations: defaultAllowedOrientations
    property var pendingShareResources: []

    // ── Tema Classic: fondo del tema dietro OGNI pagina ──────────────────────
    // Le finestre Silica sono trasparenti: lo sfondo dell'ambience lo disegna il
    // compositore SOTTO l'app. Classic ha palette proprie e, come l'app ufficiale,
    // le sue pagine hanno un fondo pieno: senza, le pagine «di sistema» (impostazioni,
    // info chat, dialog) dipendono dallo sfondo del compositore — e dove manca
    // (POCO con RooTundra, 26/11/2026) restano nere col testo scuro illeggibile.
    // Si usa la proprietà PUBBLICA Page.backgroundColor; con gli altri temi non si
    // tocca nulla, e uscendo da Classic si rimette il trasparente di Silica.
    // Le pagine che hanno un fondo loro (album, storie: nero) restano come sono.
    property var classicColoredPages: []
    function applyClassicPageBackground(page) {
        if (!page || page.backgroundColor === undefined) {
            return;
        }
        var mine = classicColoredPages.indexOf(page) >= 0;
        if (BarbaraTheme.classic) {
            if (!mine && page.backgroundColor.a !== 0) {
                return; // fondo proprio della pagina
            }
            page.backgroundColor = BarbaraTheme.surface;
            if (!mine) {
                classicColoredPages.push(page);
            }
        } else if (mine) {
            page.backgroundColor = Theme.rgba(Theme.overlayBackgroundColor, 0);
            classicColoredPages.splice(classicColoredPages.indexOf(page), 1);
        }
    }
    function applyClassicBackgroundToStack() {
        // Le pagine già colorate (anche sotto quella corrente) e quella corrente.
        // Prima si tolgono quelle chiuse (oggetto distrutto: niente più proprietà).
        classicColoredPages = classicColoredPages.filter(function(p) {
            return !!p && p.backgroundColor !== undefined;
        });
        var pages = classicColoredPages.slice();
        for (var i = 0; i < pages.length; i++) {
            applyClassicPageBackground(pages[i]);
        }
        applyClassicPageBackground(pageStack.currentPage);
    }
    Connections {
        target: pageStack
        onCurrentPageChanged: appWindow.applyClassicBackgroundToStack()
    }
    Connections {
        target: BarbaraTheme
        onClassicChanged: appWindow.applyClassicBackgroundToStack()
        // Ambience chiara ↔ scura: cambia la palette, quindi la tinta del fondo.
        onSurfaceChanged: appWindow.applyClassicBackgroundToStack()
    }

    // Velocità di riproduzione per vocali e audio, condivisa tra i player e
    // valida per la sessione. Il backend GStreamer di Jolla usa scaletempo
    // come audio-filter: il tempo cambia, il pitch no. SOLO audio: sui video
    // il cambio rate è un seek trick-play che il decoder hardware droid non
    // regge (crash dell'app verificato sul campo, 2026-07-17).
    property real mediaPlaybackRate: 1.0
    function cycleMediaPlaybackRate() {
        mediaPlaybackRate = (mediaPlaybackRate === 1.0) ? 1.25
                          : (mediaPlaybackRate === 1.25) ? 1.5 : 1.0;
    }

    // UN SOLO player per brani e vocali, che vive quanto la finestra e non quanto
    // la pagina. Prima ogni messaggio aveva il suo Audio: chiudendo l'app la chat
    // restava viva nascosta e continuava a suonare, e riaprendo la stessa chat da
    // un'altra strada (notifica, info chat) se ne apriva una seconda che non ne
    // sapeva niente: niente modo di fermarla, e lo stesso vocale due volte insieme
    // (segnalazione di un tester, riprodotta sul POCO il 16/10/2026).
    // ownerKey = "<chat_id>_<message_id>" del messaggio che lo sta usando: i
    // MessageAudio si agganciano a questo player solo quando la chiave e' la loro.
    // message: il messaggio (brano o vocale). Serve a trovare il precedente/
    // successivo nella stessa chat e a riempire la cover.
    property alias sharedAudio: sharedAudio
    property alias audioPlaylist: audioPlaylist
    function playSharedAudio(ownerKey, path, title, message) {
        audioPlaylist.cancel();
        if (sharedAudio.ownerKey !== ownerKey || sharedAudio.source.toString() === "") {
            sharedAudio.stop();
            sharedAudio.ownerKey = ownerKey;
            sharedAudio.title = title || "";
            sharedAudio.message = message || null;
            sharedAudio.coverArt = message ? audioPlaylist.coverArtOf(message) : "";
            sharedAudio.source = path;
        }
        sharedAudio.play();
    }
    function stopSharedAudio() {
        audioPlaylist.cancel();
        sharedAudio.stop();
        sharedAudio.ownerKey = "";
        sharedAudio.title = "";
        sharedAudio.message = null;
        sharedAudio.coverArt = "";
        sharedAudio.source = "";
    }

    Audio {
        id: sharedAudio
        property string ownerKey: ""
        property string title: ""
        property var message: null
        property string coverArt: ""
        autoPlay: false
        playbackRate: appWindow.mediaPlaybackRate
        // Il backend GStreamer applica il rate con un seek: impostato a player
        // fermo puo' non "attaccare" alla partenza, quindi lo si ri-aggancia
        // (via Qt.binding, per non perdere il binding) appena parte.
        onPlaybackStateChanged: {
            if (playbackState === Audio.PlayingState) {
                playbackRate = Qt.binding(function() { return appWindow.mediaPlaybackRate; });
            }
        }
        // Finito un brano (o un vocale) parte il successivo della chat, come in Telegram.
        onStatusChanged: {
            if (status === Audio.EndOfMedia && message) {
                audioPlaylist.step(1, true);
            }
        }
    }

    AudioPlaylist {
        id: audioPlaylist
        player: sharedAudio
    }

    // Con UnifiedPush acceso il processo si chiude a finestra chiusa: non mentre
    // suona la musica o c'e' una chiamata.
    Binding {
        target: unifiedPushManager
        property: "uiBusy"
        value: sharedAudio.playbackState === Audio.PlayingState || callScreen.visible
    }

    AudioPlayerBar {
        player: sharedAudio
        playlist: audioPlaylist
        z: 9000
    }

    // Rientrando nell'app mentre suona un brano o un vocale si torna alla sua
    // chat, a quel messaggio (la "playlist" dell'utente e' quella chat). Non se il rientro e' dovuto a
    // una notifica, a un link o a una condivisione: li' vince la loro pagina.
    property double externalOpenAt: 0
    function revealSharedAudioChat() {
        var message = sharedAudio.message;
        if (!message || sharedAudio.playbackState !== Audio.PlayingState
                || tdLibWrapper.authorizationState !== TelegramAPI.AuthorizationReady
                || Date.now() - appWindow.externalOpenAt < 3000
                || callScreen.visible) {
            return;
        }
        function isAudioChat(page) {
            return page && page.hasOwnProperty("messageIdToShow") && page.chatInformation
                    && String(page.chatInformation.id) === String(message.chat_id);
        }
        if (isAudioChat(pageStack.currentPage)) {
            return;
        }
        var existing = pageStack.find(isAudioChat);
        if (existing) {
            pageStack.pop(existing, PageStackAction.Immediate);
            return;
        }
        var chatInfo = tdLibWrapper.getChat(String(message.chat_id));
        if (!chatInfo || !chatInfo.id) {
            return;
        }
        pageStack.pop(null, PageStackAction.Immediate);
        pageStack.push(Qt.resolvedUrl("pages/ChatPage.qml"),
                       { "chatInformation": chatInfo, "messageIdToShow": String(message.id) },
                       PageStackAction.Immediate);
    }
    // Rimandato: la richiesta di aprire una notifica arriva spesso subito DOPO
    // l'attivazione, e deve poter passare avanti.
    Timer {
        id: revealSharedAudioTimer
        interval: 500
        onTriggered: appWindow.revealSharedAudioChat()
    }

    function openShareDialog(resources) {
        if (!resources || resources.length === 0) {
            return;
        }
        var normalizedResources = [];
        var requiredPermissions = [];
        var hasTextResources = false;
        var hasFileResources = false;
        for (var i = 0; i < resources.length; i += 1) {
            var resource = resources[i];
            if (!resource) {
                continue;
            }
            if (typeof resource === 'string') {
                var asString = resource.toString();
                if (asString.indexOf("file://") === 0 || asString.indexOf("/") === 0) {
                    normalizedResources.push({
                        type: "file",
                        filePath: asString.indexOf("file://") === 0 ? asString.substring(7) : asString
                    });
                    hasFileResources = true;
                } else {
                    normalizedResources.push({
                        type: "text",
                        name: "",
                        data: asString
                    });
                    hasTextResources = true;
                }
                continue;
            }
            var filePath = resource.filePath ? resource.filePath.toString() : "";
            if (filePath !== "") {
                normalizedResources.push({
                    type: "file",
                    filePath: filePath
                });
                hasFileResources = true;
                continue;
            }
            var statusText = resource.status ? resource.status.toString() : "";
            if (statusText !== "") {
                normalizedResources.push({
                    type: "text",
                    name: resource.linkTitle ? resource.linkTitle.toString() : "",
                    data: statusText
                });
                hasTextResources = true;
                continue;
            }
            var resourceData = resource.data ? resource.data.toString() : "";
            if (resourceData !== "") {
                normalizedResources.push({
                    type: "text",
                    name: resource.name ? resource.name.toString() : "",
                    data: resourceData
                });
                hasTextResources = true;
            }
        }
        if (normalizedResources.length === 0) {
            return;
        }
        if (hasFileResources) {
            requiredPermissions = [
                "can_send_media_messages",
                "can_send_other_messages",
                "can_send_documents",
                "can_send_photos",
                "can_send_videos"
            ];
        } else if (hasTextResources) {
            requiredPermissions = [ "can_send_basic_messages" ];
        }
        pageStack.push(Qt.resolvedUrl("pages/ChatSelectionPage.qml"), {
            myUserId: tdLibWrapper.getUserInformation().id,
            headerDescription: qsTr("Send shared content"),
            payload: {
                resources: normalizedResources,
                neededPermissions: requiredPermissions
            },
            state: "shareResources"
        });
    }

    Timer {
        id: shareDispatchTimer
        interval: 0
        running: false
        repeat: false
        onTriggered: {
            if (appWindow.pendingShareResources && appWindow.pendingShareResources.length > 0) {
                var nextResources = appWindow.pendingShareResources;
                appWindow.pendingShareResources = [];
                appWindow.openShareDialog(nextResources);
            }
        }
    }

    ShareAction {
        id: shareActionParser
    }

    DBusAdaptor {
        service: "com.github.RootGPT_YouTube.rootelegram"
        path: "/share/rootelegram_share"
        iface: "org.sailfishos.share"

        function share(shareConfiguration) {
            shareActionParser.loadConfiguration(shareConfiguration);
            appWindow.externalOpenAt = Date.now();
            appWindow.activate();
            var queuedResources = [];
            if (shareActionParser.resources && shareActionParser.resources.length > 0) {
                for (var i = 0; i < shareActionParser.resources.length; i += 1) {
                    queuedResources.push(shareActionParser.resources[i]);
                }
            }
            appWindow.pendingShareResources = queuedResources;
            shareDispatchTimer.restart();
        }
    }

    Connections {
        target: dBusAdaptor
        onPleaseActivateApp: {
            appWindow.activate();
        }
        onPleaseOpenMessage: {
            appWindow.externalOpenAt = Date.now();
            appWindow.activate();
        }
        onPleaseOpenUrl: {
            appWindow.externalOpenAt = Date.now();
            appWindow.activate();
        }
        onPleaseOpenStories: {
            appWindow.externalOpenAt = Date.now();
            appWindow.activate();
        }
    }

    Connections {
        target: tdLibWrapper
        onOpenFileExternally: {
            Qt.openUrlExternally(filePath);
        }
        onTgUrlFound: {
            Functions.handleLink(tgUrl);
        }
        // 4.1 #8, rete di sicurezza: qualunque richiesta rifiutata dal server perche'
        // serve Telegram Premium (errore MTProto «PREMIUM_ACCOUNT_REQUIRED» e simili)
        // mostra lo stesso avviso, da qualunque pagina parta. Cosi' anche le funzioni
        // che non sappiamo in anticipo essere Premium non falliscono in silenzio.
        onErrorReceived: {
            if (/PREMIUM.*REQUIRED/.test(message)) {
                appWindow.showPremiumRequired();
            }
            if (extra === "searchTextCompositionStyle:" + appWindow.pendingTextStyleName) {
                appWindow.pendingTextStyleName = "";
                //: Il link a uno stile dell'Editor IA non porta a nessuno stile
                appNotification.show(qsTr("This AI Editor style doesn't exist anymore."));
            }
            if (extra.indexOf("addTextCompositionStyle:") === 0 && !/PREMIUM.*REQUIRED/.test(message)) {
                appNotification.show(qsTr("The style couldn't be added: %1").arg(message));
            }
        }
        // 4.1 #6: risposta a searchTextCompositionStyle partita da un link t.me/addstyle.
        onTextCompositionStyleReceived: {
            if (appWindow.pendingTextStyleName !== "" && extra === "searchTextCompositionStyle:" + appWindow.pendingTextStyleName) {
                appWindow.pendingTextStyleName = "";
                pageStack.push(Qt.resolvedUrl("pages/AddTextStyleDialog.qml"), { style: style });
            }
        }
        onOkReceived: {
            if (request.indexOf("addTextCompositionStyle:") === 0) {
                //: Stile aggiunto all'Editor IA da un link
                appNotification.show(qsTr("Style added to the AI Editor."));
            }
        }
    }

    // 4.1 #6: link t.me/addstyle/<nome> (Functions.handleLink): prima si cerca lo stile,
    // poi AddTextStyleDialog lo mostra e propone di aggiungerlo.
    property string pendingTextStyleName: ""
    function openAddTextStyleLink(name) {
        if (!name) return;
        pendingTextStyleName = name;
        tdLibWrapper.searchTextCompositionStyle(name);
    }

    AppNotification {
        id: appNotification
        parent: pageStack.currentPage
    }

    // Composer vuoto: microfono (false) o videocamera (true). Vale per tutte le chat.
    property bool recordVideoMode: false

    // 4.1 #8: avviso unico per le funzioni riservate a Telegram Premium.
    readonly property bool isPremium: !!(tdLibWrapper.userInformation && tdLibWrapper.userInformation.is_premium)
    property double premiumNoticeShownAt: 0
    function showPremiumRequired() {
        // Una richiesta rifiutata puo' arrivare insieme al controllo preventivo o in
        // raffica (piu' messaggi): un avviso solo ogni 3 secondi.
        var now = Date.now();
        if (now - premiumNoticeShownAt < 3000) {
            return;
        }
        premiumNoticeShownAt = now;
        // Stessa stringa (e stesse traduzioni) di Impostazioni -> Privacy.
        appNotification.show(qsTranslate("SettingsPrivacy", "This is a Premium-only feature."));
    }
    // Controllo preventivo, per le funzioni che sappiamo essere Premium:
    //   if (!appWindow.requirePremium()) return;
    // Restituisce true se l'account ha Premium; altrimenti mostra l'avviso.
    function requirePremium() {
        if (isPremium) {
            return true;
        }
        showPremiumRequired();
        return false;
    }

    // Tocco su un link web in un messaggio: menu «Apri link» / «Copia link» /
    // «Condividi link»
    // (richiesta di un utente: non c'era modo di copiare un link). Ci arriva da
    // Functions.handleLink, che e' il punto unico per tutti i link della app.
    NeonMenuOverlay {
        id: linkMenu
    }
    function showLinkMenu(link) {
        var url = (link.indexOf("://") === -1) ? "https://" + link : link;
        linkMenu.parent = pageStack.currentPage;
        linkMenu.open([
            //: Menu che compare toccando un link in un messaggio
            { text: qsTr("Open link"), callback: function() { appWindow.openLinkInBrowser(url); } },
            //: Menu che compare toccando un link in un messaggio
            { text: qsTr("Copy link"), callback: function() {
                Clipboard.text = url;
                appNotification.show(qsTr("Link copied to clipboard"));
            } },
            //: Menu che compare toccando un link in un messaggio
            { text: qsTr("Share link"), callback: function() { appWindow.shareLink(url); } }
        ]);
    }

    // «Condividi link»: finestra di condivisione di Sailfish (SMS, email, altre app e
    // RooTelegram stesso, cioe' un'altra chat). L'indirizzo va in «status»: e' il campo
    // che leggono i metodi di sistema per il tipo text/x-url.
    ShareAction {
        id: linkShareAction
        mimeType: "text/x-url"
    }
    function shareLink(url) {
        linkShareAction.resources = [ { "type": "text/x-url", "linkTitle": "", "status": url } ];
        linkShareAction.trigger();
    }

    // «Apri link»: se RooTitanium e' installato lo usa sempre (scelta dell'utente:
    // Sailfish non ha un'impostazione del browser predefinito). Lo chiamiamo sul suo
    // servizio D-Bus, che lo avvia anche se e' chiuso; se la chiamata fallisce
    // (RooTitanium non c'e') si passa al browser di sistema.
    DBusInterface {
        id: rooTitanium
        service: "com.github.RootGPT_YouTube.rootitanium"
        path: "/com/github/RootGPT_YouTube/rootitanium"
        iface: "org.freedesktop.Application"
    }
    function openLinkInBrowser(url) {
        rooTitanium.typedCall("openUrl", [ { "type": "as", "value": [ url ] } ],
                              function() {},
                              function(error, message) {
                                  console.warn("[LINK] RooTitanium non raggiungibile (" + error + " " + message
                                               + "): apro col browser di sistema");
                                  Qt.openUrlExternally(url);
                              });
    }

    Component.onCompleted: {
        Functions.setGlobals({
            tdLibWrapper: tdLibWrapper,
            appNotification: appNotification,
            showLinkMenu: appWindow.showLinkMenu,
            openAddTextStyleLink: appWindow.openAddTextStyleLink
        });
        // Classic: la pagina iniziale c'è già, currentPage potrebbe non cambiare.
        applyClassicPageBackground(pageStack.currentPage);
    }

    // ── Schermata chiamata vocale (T3 entranti + T4 UI) ──────────────────────
    // Handler GLOBALE a livello di ApplicationWindow: l'onCallUpdated della
    // ChatInformationTabView vive solo sulla pagina info di quella chat. Gestisce
    // sia entranti che uscenti. Guardato da voiceCallsAvailable: build spedibile
    // (voce OFF) → callUpdated non arriva mai, overlay invisibile, nessun cambio.
    readonly property bool voiceCallsEnabled: (typeof voiceCallsAvailable !== 'undefined') && voiceCallsAvailable === true

    // Suoneria + vibrazione su chiamata entrante via ngfd (evento voip_ringtone:
    // suono e vibrazione gestiti dal profilo di sistema). ngfd è sul SYSTEM bus.
    DBusInterface {
        id: callFeedback
        bus: DBus.SystemBus
        service: "com.nokia.NonGraphicFeedback1.Backend"
        path: "/com/nokia/NonGraphicFeedback1"
        iface: "com.nokia.NonGraphicFeedback1"
    }
    property int ringtoneEventId: 0
    function startCallRingtone() {
        if (appWindow.ringtoneEventId !== 0) {
            return;
        }
        // Con il plugin voicecall attivo la suoneria la suona il sistema (plugin
        // ngf di voicecall, per ogni chiamata in stato INCOMING): se suonassimo
        // anche noi si sentirebbe doppia.
        // ⚠️ ...ma solo per le VOCALI: le videochiamate non le diamo al sistema
        // (task 2.9.5 #10), quindi la loro suoneria resta nostra.
        if (typeof callManager !== 'undefined' && callManager.systemCallUiActive
                && !callScreen.isVideo) {
            return;
        }
        callFeedback.typedCall("Play",
            [ {"type": "s", "value": "voip_ringtone"}, {"type": "a{sv}", "value": {}} ],
            function(result) { appWindow.ringtoneEventId = result; },
            function() { /* ngf non disponibile: ignora */ });
    }
    function stopCallRingtone() {
        if (appWindow.ringtoneEventId === 0) {
            return;
        }
        callFeedback.typedCall("Stop", [ {"type": "u", "value": appWindow.ringtoneEventId} ]);
        appWindow.ringtoneEventId = 0;
    }

    // Chiude la schermata di chiamata e la libera per la prossima (callId 0):
    // da qui in poi gli aggiornamenti tardivi della chiamata chiusa non la
    // trovano piu' e vengono ignorati.
    function closeCallScreen() {
        callScreen.visible = false;
        callScreen.callId = 0;
        callScreen.callState = "";
        callScreen.verifyEmojis = [];
        // Ripristina l'orientamento della pagina sotto.
        if (callScreen.savedOrientations !== undefined && pageStack.currentPage) {
            pageStack.currentPage.allowedOrientations = callScreen.savedOrientations;
        }
        callScreen.savedOrientations = undefined;
    }

    // Toni telefonici della chiamata USCENTE, riprodotti localmente nell'auricolare
    // (nessun evento ngfd standard li copre): ringback "libero" mentre l'altro
    // squilla, tono di occupato/irraggiungibile rapido se non si connette.
    SoundEffect {
        id: ringbackTone
        source: Qt.resolvedUrl("../sounds/ringback.wav")
        loops: SoundEffect.Infinite
    }
    SoundEffect {
        id: busyTone
        source: Qt.resolvedUrl("../sounds/callbusy.wav")
        loops: 1
    }
    function startRingback() {
        // Instrada nell'auricolare prima di suonare (di default il sink droid è
        // sull'altoparlante). callManager esiste solo con la voce abilitata.
        if (typeof callManager !== 'undefined') {
            callManager.setSpeakerphoneOn(false);
        }
        ringbackTone.play();
    }
    function stopRingback() {
        ringbackTone.stop();
    }
    function playBusyTone() {
        busyTone.play();
    }

    Connections {
        target: tdLibWrapper
        onCallUpdated: {
            if (!appWindow.voiceCallsEnabled) {
                return;
            }
            var st = (call && call.state && call.state["@type"]) ? call.state["@type"] : "";
            var cid = call.id;
            var outgoing = call.is_outgoing === true;
            var ongoing = (st === "callStatePending" || st === "callStateExchangingKeys" || st === "callStateReady");
            if (ongoing) {
                // ⛔ Una seconda chiamata non si prende la schermata di quella in
                // corso (callId torna a 0 solo quando la prima e' chiusa).
                if (callScreen.callId !== 0 && callScreen.callId !== cid) {
                    console.warn("[CALLUI] ignoro la chiamata " + cid + " " + st
                                 + ": e' in corso la " + callScreen.callId);
                    return;
                }
                if (callScreen.callId !== cid) {
                    // Nuova chiamata: risolvi nome + foto del partner.
                    var info = tdLibWrapper.getUserInformation(call.user_id.toString());
                    var nm = "";
                    if (info) {
                        nm = ((info.first_name || "") + " " + (info.last_name || "")).trim();
                    }
                    callScreen.callerName = nm !== "" ? nm : qsTr("Unknown caller");
                    callScreen.callerPhoto = (info && info.profile_photo) ? info.profile_photo.small : ({});
                    callScreen.callId = cid;
                    callScreen.outgoing = outgoing;
                    callScreen.isVideo = call.is_video === true;
                    callScreen.videoEnabled = true;
                    callScreen.muted = false;
                    // Vivavoce: OFF di default nelle vocali (auricolare), ON nelle
                    // videochiamate (si tiene il telefono lontano per inquadrarsi).
                    callScreen.speakerOn = (call.is_video === true);
                    callScreen.connectedAt = 0;
                    callScreen.elapsed = 0;
                    callScreen.verifyEmojis = [];
                    callScreen.broughtToFront = false;
                    if (!outgoing) {
                        appWindow.startCallRingtone();   // entrante: squilla + vibra
                    } else {
                        appWindow.startRingback();       // uscente: "tu-tu" nell'auricolare
                    }
                }
                callScreen.callState = st;
                if (st !== "callStatePending") {
                    appWindow.stopCallRingtone();        // accettata/in connessione: stop
                    appWindow.stopRingback();            // l'altro ha risposto: stop ringback
                }
                if (st === "callStateReady" && callScreen.connectedAt === 0) {
                    callScreen.connectedAt = Date.now();
                    // Allinea l'uscita audio allo stato del toggle all'attivazione.
                    if (typeof callManager !== 'undefined') {
                        callManager.setSpeakerphoneOn(callScreen.speakerOn);
                    }
                }
                // Emoji di verifica cifratura: disponibili da callStateReady in poi.
                if (st === "callStateReady" && call.state && call.state.emojis
                        && callScreen.verifyEmojis.length === 0) {
                    callScreen.verifyEmojis = call.state.emojis;
                }
                // Mentre squilla ed e' il sistema a gestirla, la UI e' sua: non
                // sovrapporre la nostra (task 2.9.5 #10a).
                if (!callScreen.systemHandlesRinging) {
                    callScreen.visible = true;
                    appWindow.activate();
                    // ⭐ appWindow.activate() (Silica) e' la richiesta DEBOLE: in
                    // modalita' daemon la finestra e' caricata ma non mostrata, e da
                    // sola puo' non bastare. Chiediamo la ribalta anche per la via del
                    // launcher (pleaseActivateApp -> show + raise + requestActivate
                    // sulla QQuickView vera), che il 2026-09-05 e' stata MISURATA
                    // funzionare con l'app in background.
                    // ⚠️ Funziona pero' solo quando NON c'e' una chiamata di sistema in
                    // corso, perche' in quel caso lipstick tiene il primo piano a
                    // voicecall-ui: per questo le videochiamate sono state tolte al
                    // sistema (CallManager::callHandledBySystem). Una volta per chiamata.
                    if (!callScreen.broughtToFront && typeof dBusAdaptor !== 'undefined') {
                        callScreen.broughtToFront = true;
                        dBusAdaptor.activateApp();
                    }
                }
                // Blocca l'orientamento a portrait per la durata della chiamata
                // (l'overlay è disegnato verticale). Salva il precedente una volta.
                if (callScreen.savedOrientations === undefined && pageStack.currentPage) {
                    callScreen.savedOrientations = pageStack.currentPage.allowedOrientations;
                    pageStack.currentPage.allowedOrientations = Orientation.Portrait;
                }
            } else if (cid === callScreen.callId) {
                appWindow.stopCallRingtone();
                appWindow.stopRingback();
                if (st === "callStateHangingUp") {
                    // Chiusa da noi: la conferma del server (Discarded) puo' tardare
                    // un minuto, e intanto la chiamata non deve sembrare in corso.
                    appWindow.closeCallScreen();
                } else if (st === "callStateDiscarded" || st === "callStateError") {
                    // Edge-case (T5): feedback breve sul motivo di chiusura.
                    var reason = (call.state && call.state.reason && call.state.reason["@type"]) ? call.state.reason["@type"] : "";
                    // Chiamata uscente mai connessa per occupato/irraggiungibile/
                    // rifiuto/errore: tono "tu-tu-tu" rapido di linea non disponibile.
                    var failedOutgoing = callScreen.outgoing && callScreen.connectedAt === 0
                            && (reason === "callDiscardReasonDeclined"
                                || reason === "callDiscardReasonDisconnected"
                                || reason === "callDiscardReasonEmpty"
                                || st === "callStateError");
                    if (failedOutgoing) {
                        appWindow.playBusyTone();
                    }
                    if (reason === "callDiscardReasonDeclined") {
                        appNotification.show(qsTr("Call declined"));
                    } else if (reason === "callDiscardReasonMissed") {
                        appNotification.show(callScreen.outgoing ? qsTr("No answer") : qsTr("Missed call"));
                    } else if (reason === "callDiscardReasonDisconnected" || st === "callStateError") {
                        appNotification.show(qsTr("Call failed"));
                    }
                    appWindow.closeCallScreen();
                }
            }
        }
    }

    Rectangle {
        id: callScreen
        property int callId: 0
        property string callerName: ""
        property var callerPhoto: ({})   // ProfileThumbnail.photoData è un QVariantMap: mai stringa
        // V4: avatar dell'utente locale (per il placeholder della PiP a video spento).
        readonly property var ownPhoto: (tdLibWrapper.userInformation && tdLibWrapper.userInformation.profile_photo)
                                        ? tdLibWrapper.userInformation.profile_photo.small : ({})
        property bool outgoing: false
        property bool isVideo: false   // V3: videochiamata
        property bool videoEnabled: true  // V4: invio video attivo (toggle on/off)
        // V3: l'overlay chiamata è disegnato per il portrait → blocchiamo
        // l'orientamento della pagina sotto mentre la chiamata è visibile, e lo
        // ripristiniamo a fine chiamata. (var = orientamenti salvati, undefined = nessun lock)
        property var savedOrientations: undefined
        property string callState: ""
        property bool muted: false
        property bool speakerOn: false   // default: auricolare (no vivavoce)
        property double connectedAt: 0
        property int elapsed: 0
        // Emoji di verifica cifratura E2E: le 4 emoji fornite da TDLib in
        // callStateReady (state.emojis), derivate dalla chiave condivisa. Se
        // combaciano con quelle dell'interlocutore la chiamata è cifrata e non
        // intercettata. Azzerate a ogni nuova chiamata / a fine chiamata.
        property var verifyEmojis: []
        // Ribalta chiesta una sola volta per chiamata (vedi sotto): senza questa
        // guardia la chiederemmo a ogni updateCall, rubando il focus di continuo
        // a chi volesse tornare alla UI di sistema.
        property bool broughtToFront: false   // ribalta chiesta una volta sola per chiamata
        readonly property bool ringingIncoming: callState === "callStatePending" && !outgoing
        // Con il plugin voicecall attivo la fase di SQUILLO appartiene al sistema:
        // sua la suoneria, sua la UI di risposta (che compare anche sopra il PIN).
        // Se mostrassimo anche la nostra si risponderebbe DUE volte - e' quel che
        // ha visto un tester sulla 2.9.2 (task 2.9.5 #10a). Il nostro overlay entra
        // in scena da callStateExchangingKeys in poi, dove serve davvero (video,
        // muto, vivavoce, riaggancia). Senza plugin nulla cambia: la guardia si
        // aggiunge al percorso esistente, non lo sostituisce.
        // ⚠️ !isVideo: le videochiamate NON vanno alla UI di sistema (task 2.9.5 #10,
        // e il predicato gemello in C++ e' CallManager::callHandledBySystem), quindi
        // per loro la UI di risposta torna a essere la nostra.
        // ⭐ La condizione la valuta il QML da call.is_video, non chiedendola al
        // CallManager: cosi' non dipende dall'ordine con cui il segnale di TDLib
        // raggiunge C++ e QML, che sarebbe una corsa sottile e fragile.
        readonly property bool systemHandlesRinging: ringingIncoming && !isVideo
                && typeof callManager !== 'undefined' && callManager.systemCallUiActive
        readonly property bool connected: callState === "callStateReady"
        // V3c: videochiamata connessa → layout dedicato (info in alto, controlli in basso).
        readonly property bool videoConnected: isVideo && connected

        function toggleMute() {
            muted = !muted;
            if (typeof callManager !== 'undefined') {
                callManager.setMicrophoneMuted(muted);
            }
        }
        function toggleSpeaker() {
            speakerOn = !speakerOn;
            if (typeof callManager !== 'undefined') {
                callManager.setSpeakerphoneOn(speakerOn);
            }
        }
        function toggleVideo() {
            videoEnabled = !videoEnabled;
            if (typeof callManager !== 'undefined') {
                callManager.setVideoEnabled(videoEnabled);
            }
        }
        function switchCamera() {
            if (typeof callManager !== 'undefined') {
                callManager.switchCamera();
            }
        }
        function rotateCamera() {
            if (typeof callManager !== 'undefined') {
                callManager.rotateCamera();
            }
        }
        function endCall() {
            appWindow.stopRingback();
            tdLibWrapper.discardVoiceCall(callScreen.callId, false, 0, false, 0);
            appWindow.closeCallScreen();
        }
        function statusText() {
            switch (callScreen.callState) {
            case "callStatePending":
                return callScreen.outgoing
                       ? qsTr("Calling…")
                       : (callScreen.isVideo ? qsTr("Incoming video call") : qsTr("Incoming voice call"));
            case "callStateExchangingKeys": return qsTr("Exchanging encryption keys…");
            case "callStateReady": return callScreen.formatElapsed(callScreen.elapsed);
            case "callStateHangingUp": return qsTr("Ending call…");
            default: return "";
            }
        }

        visible: false
        anchors.fill: parent
        z: 10000
        color: Qt.rgba(0, 0, 0, 0.96)

        // Assorbe i tap così non raggiungono la pagina sottostante.
        MouseArea { anchors.fill: parent }

        // V3c: video remoto a tutto schermo (sotto i controlli) + anteprima
        // locale in PiP. Visibili solo nelle videochiamate.
        VideoOutput {
            id: remoteVideoOut
            anchors.fill: parent
            fillMode: VideoOutput.PreserveAspectFit
            source: (typeof callManager !== 'undefined') ? callManager.remoteVideo : null
            // Visibile finché arrivano frame remoti (lo spegnimento del remoto
            // azzera il renderer → hasFrame=false → compare il placeholder).
            visible: callScreen.isVideo && typeof callManager !== 'undefined'
                     && callManager.remoteVideo && callManager.remoteVideo.hasFrame
        }

        // V4: quando il remoto NON invia video, al posto dell'ultimo frame congelato
        // mostriamo l'avatar del contatto, oppure (se non c'è) schermo nero con
        // scritta rossa "Video non / disponibile".
        Rectangle {
            id: remoteVideoPlaceholder
            anchors.fill: parent
            color: "black"
            // Mostrato quando NON arrivano frame dal remoto (camera spenta o non
            // ancora avviata): avatar del contatto, o "Video non disponibile".
            visible: callScreen.videoConnected
                     && !(typeof callManager !== 'undefined'
                          && callManager.remoteVideo && callManager.remoteVideo.hasFrame)
            property bool hasAvatar: callScreen.callerPhoto
                                     && Object.keys(callScreen.callerPhoto).length > 0
            ProfileThumbnail {
                anchors.centerIn: parent
                width: Theme.itemSizeHuge * 1.5
                height: width
                photoData: callScreen.callerPhoto
                replacementStringHint: callScreen.callerName
                optimizeImageSize: false
                visible: remoteVideoPlaceholder.hasAvatar
            }
            Label {
                anchors.centerIn: parent
                visible: !remoteVideoPlaceholder.hasAvatar
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("Video not\navailable")
                color: "#ff4444"
                font.pixelSize: Theme.fontSizeExtraLarge
                font.bold: true
            }
        }
        VideoOutput {
            id: localVideoOut
            width: parent.width * 0.28
            height: width * 4 / 3
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.paddingMedium
            fillMode: VideoOutput.PreserveAspectFit
            source: (typeof callManager !== 'undefined') ? callManager.localVideo : null
            // Nascosta se il video è disattivato (V4) o non è una videochiamata.
            visible: callScreen.isVideo && callScreen.videoEnabled
            z: 1
            // V5: mirror "selfie" dell'anteprima locale, di norma con la frontale (il
            // video INVIATO resta non specchiato → l'altro ti vede correttamente).
            transform: Scale {
                origin.x: localVideoOut.width / 2
                xScale: (typeof callManager !== 'undefined' && callManager.previewMirrored) ? -1 : 1
            }
        }

        // V4: placeholder della PiP quando spegni il TUO video → tuo avatar, o
        // "Video non disponibile" se non hai avatar (stesso trattamento del remoto).
        Rectangle {
            id: localVideoPlaceholder
            width: localVideoOut.width
            height: localVideoOut.height
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.paddingMedium
            z: 1
            color: "black"
            visible: callScreen.videoConnected && !callScreen.videoEnabled
            property bool hasAvatar: callScreen.ownPhoto
                                     && Object.keys(callScreen.ownPhoto).length > 0
            ProfileThumbnail {
                anchors.centerIn: parent
                width: parent.height * 0.6
                height: width
                photoData: callScreen.ownPhoto
                replacementStringHint: ""
                optimizeImageSize: false
                visible: localVideoPlaceholder.hasAvatar
            }
            Label {
                anchors.centerIn: parent
                width: parent.width - 2 * Theme.paddingSmall
                visible: !localVideoPlaceholder.hasAvatar
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: qsTr("Video not\navailable")
                color: "#ff4444"
                font.pixelSize: Theme.fontSizeTiny
                font.bold: true
            }
        }

        Timer {
            interval: 1000
            repeat: true
            running: callScreen.visible && callScreen.connected
            onTriggered: callScreen.elapsed = Math.floor((Date.now() - callScreen.connectedAt) / 1000)
        }

        function formatElapsed(s) {
            var m = Math.floor(s / 60);
            var sec = s % 60;
            return (m < 10 ? "0" + m : m) + ":" + (sec < 10 ? "0" + sec : sec);
        }

        // Layout centrato: chiamate audio e fase di squillo (anche video non ancora
        // connessa). Nelle videochiamate connesse cede il posto ai blocchi top/bottom.
        Column {
            anchors.centerIn: parent
            width: parent.width - 2 * Theme.horizontalPageMargin
            spacing: Theme.paddingLarge
            visible: !callScreen.videoConnected

            ProfileThumbnail {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.itemSizeHuge * 1.5
                height: width
                photoData: callScreen.callerPhoto
                replacementStringHint: callScreen.callerName
                optimizeImageSize: false
                visible: !callScreen.isVideo   // V3c: nelle video lo schermo è il video remoto
            }

            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: callScreen.callerName
                color: Theme.highlightColor
                font.pixelSize: Theme.fontSizeHuge
                truncationMode: TruncationMode.Fade
            }

            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                color: Theme.secondaryHighlightColor
                font.pixelSize: Theme.fontSizeLarge
                text: callScreen.statusText()
            }

            // Emoji di verifica cifratura E2E (le 4 emoji di callStateReady).
            Column {
                width: parent.width
                spacing: Theme.paddingSmall
                visible: callScreen.connected && callScreen.verifyEmojis.length > 0
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Theme.paddingLarge
                    Repeater {
                        model: callScreen.verifyEmojis
                        Label {
                            text: modelData
                            font.pixelSize: Theme.fontSizeExtraLarge * 1.4
                        }
                    }
                }
                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: qsTr("If these emoji match your contact's, the call is end-to-end encrypted")
                    color: Theme.secondaryColor
                    font.pixelSize: Theme.fontSizeExtraSmall
                }
            }

            Item { width: 1; height: Theme.paddingLarge }

            // Entrante che squilla: Accetta / Rifiuta.
            // Nascosta se a rispondere e' la UI di sistema (task 2.9.5 #10a).
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingLarge * 2
                visible: callScreen.ringingIncoming && !callScreen.systemHandlesRinging
                Button {
                    text: qsTr("Decline")
                    color: "#ff4444"
                    onClicked: {
                        appWindow.stopCallRingtone();
                        tdLibWrapper.discardVoiceCall(callScreen.callId, false, 0, false, 0);
                        appWindow.closeCallScreen();
                    }
                }
                Button {
                    text: qsTr("Accept")
                    color: "#44dd44"
                    onClicked: {
                        appWindow.stopCallRingtone();
                        tdLibWrapper.acceptVoiceCall(callScreen.callId, callScreen.isVideo);
                    }
                }
            }

            // Chiamata in corso (audio): Muto / Vivavoce.
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingLarge * 2
                visible: !callScreen.ringingIncoming
                Button {
                    text: callScreen.muted ? qsTr("Unmute") : qsTr("Mute")
                    enabled: callScreen.connected
                    onClicked: callScreen.toggleMute()
                }
                Button {
                    text: callScreen.speakerOn ? qsTr("Speaker off") : qsTr("Speaker")
                    enabled: callScreen.connected
                    onClicked: callScreen.toggleSpeaker()
                }
            }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: !callScreen.ringingIncoming
                text: qsTr("End call")
                color: "#ff4444"
                onClicked: callScreen.endCall()
            }
        }

        // ── V3c: videochiamata connessa — info in ALTO, controlli in BASSO ──
        // Striscia scura in alto per leggibilità di nome + timer sul video.
        Rectangle {
            visible: callScreen.videoConnected
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: videoTopInfo.height + 2 * Theme.paddingLarge
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.6) }
                GradientStop { position: 1.0; color: "transparent" }
            }
            Column {
                id: videoTopInfo
                anchors { top: parent.top; left: parent.left; right: parent.right; topMargin: Theme.paddingLarge }
                spacing: Theme.paddingSmall
                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: callScreen.callerName
                    color: Theme.highlightColor
                    font.pixelSize: Theme.fontSizeLarge
                    truncationMode: TruncationMode.Fade
                }
                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.secondaryHighlightColor
                    font.pixelSize: Theme.fontSizeMedium
                    text: callScreen.statusText()
                }
                // Emoji di verifica cifratura E2E (compatte, sopra il video).
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Theme.paddingMedium
                    visible: callScreen.connected && callScreen.verifyEmojis.length > 0
                    Repeater {
                        model: callScreen.verifyEmojis
                        Label {
                            text: modelData
                            font.pixelSize: Theme.fontSizeLarge
                        }
                    }
                }
            }
        }

        // Vivavoce in alto a sinistra, di fronte all'anteprima: la barra in basso ha
        // l'ordine chiesto dall'utente e non lo comprende.
        IconButton {
            visible: callScreen.videoConnected
            anchors { top: parent.top; left: parent.left; margins: Theme.paddingMedium }
            icon.source: callScreen.speakerOn ? "image://theme/icon-m-speaker-on"
                                              : "image://theme/icon-m-speaker"
            onClicked: callScreen.toggleSpeaker()
        }

        // V4: barra di controllo a icone: microfono, video on/off, specchia,
        // cambia fotocamera, ruota, termina.
        Row {
            id: videoControls
            visible: callScreen.videoConnected
            anchors {
                bottom: parent.bottom
                horizontalCenter: parent.horizontalCenter
                bottomMargin: Theme.paddingLarge * 2
            }
            // Sei pulsanti: sugli schermi stretti si avvicinano invece di uscire dai bordi.
            spacing: Math.min(Theme.paddingLarge,
                              (parent.width - 2 * Theme.paddingMedium - 6 * Theme.itemSizeSmall) / 5)
            IconButton {
                icon.source: callScreen.muted ? "image://theme/icon-m-mic-mute"
                                              : "image://theme/icon-m-mic"
                onClicked: callScreen.toggleMute()
            }
            IconButton {
                icon.source: "image://theme/icon-m-video"
                icon.color: callScreen.videoEnabled ? Theme.primaryColor : Theme.secondaryColor
                onClicked: {
                    // Gate soft fotocamera: se l'utente l'ha disattivata in
                    // Impostazioni → Privacy, non attiviamo il video.
                    if (!callScreen.videoEnabled && !appSettings.isPermissionGranted("camera")) {
                        appNotification.show(qsTr("Camera is turned off in RooTelegram settings."));
                        return;
                    }
                    callScreen.toggleVideo();
                }
            }
            // Specchia solo la propria anteprima: chi riceve vede sempre il verso giusto.
            IconButton {
                icon.source: "image://theme/icon-m-flip"
                enabled: callScreen.videoEnabled
                onClicked: callManager.togglePreviewMirror()
            }
            IconButton {
                icon.source: "image://theme/icon-m-sync"
                // La fotocamera nuova impiega 1-2 s a dare immagini: un secondo tocco
                // nell'attesa riportava a quella di prima, come se non cambiasse.
                enabled: callScreen.videoEnabled && !cameraSwitchPause.running
                onClicked: {
                    cameraSwitchPause.start();
                    callScreen.switchCamera();
                }
                Timer { id: cameraSwitchPause; interval: 2000 }
            }
            // Raddrizza la propria immagine dove il sensore e' montato diversamente:
            // 90° a tocco, ricordati per ciascuna fotocamera.
            IconButton {
                icon.source: "image://theme/icon-m-rotate-right"
                enabled: callScreen.videoEnabled
                onClicked: callScreen.rotateCamera()
            }
            IconButton {
                icon.source: "image://theme/icon-m-call"
                icon.color: "#ff4444"
                onClicked: callScreen.endCall()
            }
        }
    }

    Connections {
        target: Qt.application
        onStateChanged: {
            // Quando l'app va in background, riportiamo lo stack alla Home
            // così la prossima attivazione riparte da OverviewPage.
            //
            // Su Sailfish swipe-close NON emette ApplicationHidden/Suspended,
            // resta in ApplicationInactive ma con appWindow.visible=false.
            // Dim display / notifica → Inactive con visible=true: NON pop.
            //
            // Il daemon è sempre attivo: l'app resta viva indipendentemente.
            var s = Qt.application.state;
            // ANTI-RAM Strada C: informa il wrapper se la UI è in primo piano.
            // Active è l'unico stato "davvero visibile": Inactive copre sia il
            // cover sia lo swipe-close (che NON cambia stato, ma a quel punto
            // siamo già passati per Inactive). Il riciclo del client TDLib parte
            // solo dopo che la UI è rimasta non-attiva per il periodo di grazia.
            tdLibWrapper.setUiVisible(s === Qt.ApplicationActive);
            if (s === Qt.ApplicationActive) {
                revealSharedAudioTimer.restart();
            }
            var isBackground = (s === Qt.ApplicationSuspended
                                || s === Qt.ApplicationHidden
                                || (s === Qt.ApplicationInactive && !appWindow.visible));
            if (isBackground) {
                // Se l'utente ha scelto di restare nella chat alla chiusura
                // (Impostazioni → Comportamento), NON riportiamo lo stack alla
                // Home: riaprendo l'app si ritrova la chat aperta.
                // Con un brano in riproduzione nemmeno: al rientro si torna alla sua
                // chat (revealSharedAudioChat), e se e' gia' questa resta com'era.
                if (pageStack && pageStack.depth > 1 && !appSettings.keepCurrentChatOnMinimize
                        && !(sharedAudio.message && sharedAudio.playbackState === Audio.PlayingState)) {
                    pageStack.pop(null, PageStackAction.Immediate);
                }
                // Libera gli oggetti QML cache-ati dal motore JS: in modalità
                // daemon l'app resta viva e senza un gc esplicito chiusure /
                // model / proxy continuano ad accumularsi. Mitigazione minima
                // per la crescita di RAM osservata; i caching C++ (scheduled
                // messages, discussion threads, custom emoji) restano e vanno
                // ripuliti separatamente.
                gc();
                // [RAM #1] Restituisci al kernel le pagine heap liberate dai
                // MessageData (QVariantMap pesanti): senza trim la RSS resta
                // gonfia anche dopo i delete. Logga anche le istanze vive.
                chatModel.trimMemory();
            }
        }
    }
}
