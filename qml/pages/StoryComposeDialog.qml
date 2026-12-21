/*
    Copyright (C) 2026 RootGPT

    This file is part of RooTelegram.

    RooTelegram is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.
*/
import QtQuick 2.6
import Sailfish.Silica 1.0
import QtGraphicalEffects 1.0
import "../components"

// Compose + pubblicazione di una storia (foto o video). È una Page (non Dialog)
// perché i video richiedono due fasi visibili con barra di avanzamento —
// "Conversione video" (crop landscape→9:16 via ffmpeg bundlato) e "Upload" —
// che un Dialog non potrebbe mostrare (l'accept lo chiuderebbe subito).
Page {
    id: composePage
    allowedOrientations: Orientation.All

    property string mediaPath: ""
    property bool isVideo: false
    property real videoDurationS: 0      // significativo solo se isVideo
    property int videoWidth: 0
    property int videoHeight: 0
    // Rotazione del tag contenitore MP4 (0/90/180/270): ffmpeg la applica da solo,
    // ma ci serve per capire l'orientamento "vero" su cui decidere il crop.
    property int videoContainerRotation: 0
    property real videoFps: 30

    // Rotazione manuale (gradi orari, 0/90/180/270) impostata dal pulsante "ruota":
    // vale sia per foto che per video. Bruciata nel media solo al publish.
    property int userRotation: 0

    // Le dimensioni grezze (videoWidth/Height) vanno scambiate se l'orientamento
    // FINALE (tag contenitore + rotazione utente) è ruotato di un quarto dispari.
    readonly property bool dimsSwapped:
        isVideo && ((Math.round(videoContainerRotation / 90) + Math.round(userRotation / 90)) % 2) !== 0
    readonly property int finalVideoWidth: dimsSwapped ? videoHeight : videoWidth
    readonly property int finalVideoHeight: dimsSwapped ? videoWidth : videoHeight

    // ── Tela 9:16 (come Telegram Android, 21/12/2026) ──
    // Il contenuto sta su una tela verticale: «adatta» (zoom 1 = intero) o
    // ingrandito/spostato con le dita, su uno sfondo sfumato coi colori dominanti
    // o sfocato. Stessa geometria in C++ (VideoTranscoder::composePhotoStory /
    // composeVideoStory): zoom × adatta, centro a (0.5+offsetX, 0.5+offsetY).
    property string backgroundMode: "gradient"     // gradient | blur
    property real zoom: 1.0
    property real offsetX: 0
    property real offsetY: 0
    property color colorTop: "#202020"
    property color colorBottom: "#000000"
    // Immagine mostrata nella tela: la foto, o per i video il fotogramma della
    // copertina estratto da ffmpeg (gia' dritto secondo il tag del contenitore).
    property string framePath: ""
    readonly property string canvasSource: isVideo ? (framePath !== "" ? "file://" + framePath : "")
                                                   : (mediaPath !== "" ? "file://" + mediaPath : "")

    // ── Taglio, copertina e audio del video (secondi del video originale) ──
    readonly property int maxVideoDurationS: 60
    property real trimStart: 0
    property real trimEnd: 0
    property real coverTime: 0
    property bool muted: false
    readonly property real trimmedDuration: Math.max(0, trimEnd - trimStart)
    readonly property bool videoDurationKnown: !isVideo || videoDurationS > 0

    // compose | encoding | uploading
    property string phase: "compose"
    property real encodePercent: 0
    property real uploadPercent: 0
    property bool uploadDone: false
    property string postPath: ""         // file effettivamente postato (orig o transcodato)

    // Opzioni publish: bind iniziale ad AppSettings (sticky), modificabili in-page.
    // L'AppSettings viene aggiornato solo al momento del publish, così se l'utente
    // annulla la modifica non resta scritta.
    // Eccezione: privacyMode NON è sticky, parte sempre da "everyone" — la scelta
    // dell'audience per UNA storia non deve influenzare la successiva.
    property string privacyMode: "everyone"
    property bool allowScreenshots: appSettings.storyAllowScreenshots
    property bool postToProfile: appSettings.storyPostToProfile
    // "Selected contacts" è ephemeral: lista sempre vuota all'apertura,
    // l'utente la compone via picker ogni volta.
    property var selectedUserIds: []
    // "Custom audience" è persistente: rispecchio il valore di AppSettings così
    // il count "Custom audience (N)" si aggiorna live se l'utente lo modifica.
    property int customAudienceCount: appSettings.storyCustomAudienceUserIds().length

    readonly property bool canPublish: mediaPath !== "" && videoDurationKnown
                                       && (!isVideo || (trimmedDuration >= 1 && trimmedDuration <= maxVideoDurationS + 0.01))
                                       && !(privacyMode === "selected" && selectedUserIds.length === 0)
                                       && !(privacyMode === "customAudience" && customAudienceCount === 0)

    function fmtDuration(s) {
        var m = Math.floor(s / 60);
        var sec = Math.floor(s % 60);
        return m + ":" + (sec < 10 ? "0" : "") + sec;
    }

    function choosePhoto() {
        if (!appSettings.isPermissionGranted("pictures")) {
            appNotification.show(qsTr("Image access is turned off in RooTelegram settings."));
            return;
        }
        var picker = pageStack.push("Sailfish.Pickers.ImagePickerPage");
        picker.selectedContentPropertiesChanged.connect(function() {
            if (picker.selectedContentProperties && picker.selectedContentProperties.filePath) {
                composePage.isVideo = false;
                composePage.videoDurationS = 0;
                composePage.videoWidth = 0; composePage.videoHeight = 0;
                composePage.videoContainerRotation = 0;
                composePage.resetCanvas();
                composePage.framePath = "";
                composePage.mediaPath = picker.selectedContentProperties.filePath;
                composePage.updateColors();
            }
        });
    }

    function chooseVideo() {
        if (!appSettings.isPermissionGranted("videos")) {
            appNotification.show(qsTr("Video access is turned off in RooTelegram settings."));
            return;
        }
        var picker = pageStack.push("Sailfish.Pickers.VideoPickerPage");
        picker.selectedContentPropertiesChanged.connect(function() {
            if (picker.selectedContentProperties && picker.selectedContentProperties.filePath) {
                composePage.isVideo = true;
                composePage.videoDurationS = 0;
                composePage.videoWidth = 0; composePage.videoHeight = 0;
                composePage.videoContainerRotation = 0;
                composePage.resetCanvas();
                composePage.framePath = "";
                composePage.mediaPath = picker.selectedContentProperties.filePath;
                // Sonda C++ (ffmpeg `-i`, software) per i metadati; l'anteprima
                // nella tela e' il fotogramma della copertina (requestFrame).
                var info = videoTranscoder.probeVideo(composePage.mediaPath);
                if (info) {
                    composePage.videoDurationS = info.durationS ? info.durationS : 0;
                    composePage.videoWidth = info.width ? info.width : 0;
                    composePage.videoHeight = info.height ? info.height : 0;
                    composePage.videoContainerRotation = info.rotation ? info.rotation : 0;
                    composePage.videoFps = info.fps ? info.fps : 30;
                }
                composePage.trimStart = 0;
                composePage.trimEnd = Math.min(composePage.videoDurationS, composePage.maxVideoDurationS);
                composePage.coverTime = 0;
                composePage.muted = false;
                composePage.requestFrame();
            }
        });
    }

    function resetCanvas() {
        userRotation = 0;
        zoom = 1.0;
        offsetX = 0;
        offsetY = 0;
    }

    // Colori della sfumatura dalla foto o dal fotogramma, dopo la rotazione.
    function updateColors() {
        var src = isVideo ? framePath : mediaPath;
        if (src === "") return;
        // Il fotogramma e' gia' dritto per il tag del contenitore; la foto la
        // raddrizza l'EXIF in C++. Resta solo la rotazione dell'utente.
        var c = videoTranscoder.storyGradientColors(src, userRotation);
        if (c && c.length === 2) {
            colorTop = c[0];
            colorBottom = c[1];
        }
    }

    function requestFrame() {
        if (isVideo && mediaPath !== "")
            videoTranscoder.requestStoryFrame(mediaPath, coverTime, 720);
    }

    // Zoom che riempie tutta la tela (il contenuto deborda e si ritaglia).
    function fillZoom() {
        var cw = canvasContent.uprightWidth, ch = canvasContent.uprightHeight;
        if (cw <= 0 || ch <= 0) return 1.0;
        var fit = Math.min(9 / cw, 16 / ch);
        var fill = Math.max(9 / cw, 16 / ch);
        return fill / fit;
    }

    function canvasParams() {
        return {
            "rotation": userRotation,
            "background": backgroundMode,
            "colorTop": colorTop.toString(),
            "colorBottom": colorBottom.toString(),
            "zoom": zoom,
            "offsetX": offsetX,
            "offsetY": offsetY
        };
    }

    function openAudiencePicker() {
        // Mode "selected": picker ad-hoc, lista vuota all'apertura, niente persistenza.
        var dlg = pageStack.push(Qt.resolvedUrl("StoryAudiencePickerDialog.qml"),
                                 { mode: "selected" });
        dlg.accepted.connect(function() {
            composePage.selectedUserIds = dlg.selectedUserIds.slice();
        });
    }

    function openCustomAudienceEditor() {
        // Mode "custom": picker per il gruppo persistente; preselezione dai
        // membri salvati, salvataggio in AppSettings all'accept.
        var dlg = pageStack.push(Qt.resolvedUrl("StoryAudiencePickerDialog.qml"),
                                 { mode: "custom" });
        dlg.accepted.connect(function() {
            composePage.customAudienceCount = appSettings.storyCustomAudienceUserIds().length;
        });
    }

    function persistOptions() {
        // Persistenza sticky: scritta solo all'atto del publish.
        // privacyMode NON viene persistito: torna a "everyone" alla prossima
        // apertura della compose (vedi commento sulla property).
        appSettings.storyAllowScreenshots = allowScreenshots;
        appSettings.storyPostToProfile = postToProfile;
    }

    function publish() {
        if (!canPublish || phase !== "compose")
            return;
        var info = tdLibWrapper.getUserInformation();
        var selfId = info ? info.id : 0;
        if (!selfId) {
            appNotification.show(qsTr("Cannot determine your account."));
            return;
        }
        persistOptions();
        // A livello TDLib esistono solo "everyone" e "selected" (lista di user_ids).
        // "customAudience" è una scelta puramente UI: si traduce in "selected"
        // con gli id presi dal gruppo persistente.
        var tdMode = (privacyMode === "everyone") ? "everyone" : "selected";
        var ids = [];
        if (privacyMode === "selected") {
            ids = selectedUserIds;
        } else if (privacyMode === "customAudience") {
            ids = appSettings.storyCustomAudienceUserIds();
        }
        if (!isVideo) {
            // Foto: composta sulla tela 1080x1920 (sfondo, zoom, spostamento).
            var photoParams = canvasParams();
            photoParams.path = mediaPath;
            var photoPath = videoTranscoder.composePhotoStory(photoParams);
            if (photoPath === "") {
                appNotification.show(qsTr("Could not prepare the photo."));
                return;
            }
            tdLibWrapper.postStory(selfId.toString(), photoPath, captionField.text, 86400,
                                   tdMode, ids, allowScreenshots, postToProfile);
            appNotification.show(qsTr("Posting story…"));
            pageStack.pop();
            return;
        }
        // Video: sempre composto sulla tela 720x1280 H.264 (taglio, audio, sfondo).
        if (!videoTranscoder.available()) {
            appNotification.show(qsTr("Video conversion failed."));
            return;
        }
        var videoParams = canvasParams();
        videoParams.path = mediaPath;
        videoParams.width = finalVideoWidth;
        videoParams.height = finalVideoHeight;
        videoParams.fps = videoFps;
        videoParams.start = trimStart;
        videoParams.end = trimEnd;
        videoParams.mute = muted;
        phase = "encoding";
        encodePercent = 0;
        videoTranscoder.composeVideoStory(videoParams);
    }

    function startUpload(path) {
        var info = tdLibWrapper.getUserInformation();
        var selfId = info ? info.id : 0;
        if (!selfId) {
            appNotification.show(qsTr("Cannot determine your account."));
            phase = "compose";
            return;
        }
        postPath = path;
        phase = "uploading";
        uploadPercent = 0;
        uploadDone = false;
        var tdMode = (privacyMode === "everyone") ? "everyone" : "selected";
        var ids = [];
        if (privacyMode === "selected") {
            ids = selectedUserIds;
        } else if (privacyMode === "customAudience") {
            ids = appSettings.storyCustomAudienceUserIds();
        }
        // Durata e copertina riferite al video GIA' tagliato.
        tdLibWrapper.postVideoStory(selfId.toString(), path, trimmedDuration, captionField.text, 86400,
                                    tdMode, ids, allowScreenshots, postToProfile,
                                    Math.max(0, coverTime - trimStart));
    }

    // Annullamento (back gesture): se sta convertendo, ferma ffmpeg.
    Component.onDestruction: {
        if (phase === "encoding")
            videoTranscoder.cancel();
    }

    Connections {
        target: videoTranscoder
        onProgress: composePage.encodePercent = percent
        onFinished: composePage.startUpload(outputPath)
        onError: {
            appNotification.show(qsTr("Video conversion failed."));
            composePage.phase = "compose";
        }
        onStoryFrameReady: {
            composePage.framePath = framePath;
            composePage.updateColors();
        }
    }

    // Chiude la pagina poco dopo il completamento dell'upload (lascia un attimo
    // la barra al 100% per feedback). Timer perché dopo il 100% TDLib può inviare
    // altri updateFile (con uploaded_size azzerato) che NON devono resettare la UI.
    Timer {
        id: closeTimer
        interval: 1500
        onTriggered: {
            appNotification.show(qsTr("Story posted"));
            pageStack.pop();
        }
    }

    Connections {
        target: tdLibWrapper
        // Avanzamento upload: abbino il file in upload al path che abbiamo postato.
        onFileUpdated: {
            if (composePage.phase !== "uploading" || composePage.postPath === "" || composePage.uploadDone)
                return;
            if (!fileInformation.local || fileInformation.local.path !== composePage.postPath)
                return;
            var r = fileInformation.remote;
            var total = fileInformation.size || fileInformation.expected_size || 0;
            var up = (r && r.uploaded_size) ? r.uploaded_size : 0;
            if (total > 0) {
                var pct = Math.min(100, up / total * 100);
                if (pct > composePage.uploadPercent)   // monotonico: niente reset a 0
                    composePage.uploadPercent = pct;
            }
            // Chiudiamo quando i byte sono saliti al 100% (file caricato): le flag
            // is_uploading_completed/_active di TDLib non arrivano affidabili qui,
            // ma raggiungere il 100% è segnale sufficiente (la storia si finalizza
            // server-side subito dopo). Belt-and-suspenders con la flag se c'è.
            if (!composePage.uploadDone
                    && (composePage.uploadPercent >= 100 || (r && r.is_uploading_completed))) {
                composePage.uploadDone = true;
                composePage.uploadPercent = 100;
                closeTimer.start();
            }
        }
        // Errore server sul post (formato rifiutato, ecc.): instradato via @extra.
        onErrorReceived: {
            if (extra === "postStory" && composePage.phase === "uploading") {
                appNotification.show(message !== "" ? message : qsTr("Could not post story."));
                composePage.phase = "compose";
            }
        }
    }

    SilicaFlickable {
        anchors.fill: parent
        // Sulla tela il dito sposta il contenuto: la pagina non deve scorrere.
        interactive: !canvasDrag.pressed && !canvasPinch.pinch.active
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingMedium

            PageHeader {
                title: qsTr("New story")
            }

            // ---- Tela 9:16 (solo quando un media è scelto) ----
            // Un dito sposta, due dita ingrandiscono, doppio tocco alterna
            // «adatta» e «riempi». Cio' che si vede e' cio' che viene pubblicato.
            Item {
                id: canvasArea
                width: parent.width
                visible: composePage.mediaPath !== ""
                height: visible ? canvasFrame.height : 0

                Item {
                    id: canvasFrame
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: Math.min(composePage.height * 0.55,
                                     (canvasArea.width - 2 * Theme.horizontalPageMargin) * 16 / 9)
                    width: Math.round(height * 9 / 16)
                    clip: true

                    // Sfondo sfumato coi colori dominanti.
                    Rectangle {
                        anchors.fill: parent
                        visible: composePage.backgroundMode === "gradient"
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: composePage.colorTop }
                            GradientStop { position: 1.0; color: composePage.colorBottom }
                        }
                    }

                    // Sfondo sfocato: il contenuto stesso a tutta tela.
                    Item {
                        id: blurSource
                        anchors.fill: parent
                        visible: false
                        Image {
                            anchors.centerIn: parent
                            readonly property bool swapped: (composePage.userRotation % 180) !== 0
                            readonly property real coverScale: (implicitWidth > 0 && implicitHeight > 0)
                                ? Math.max(parent.width / (swapped ? implicitHeight : implicitWidth),
                                           parent.height / (swapped ? implicitWidth : implicitHeight))
                                : 1
                            width: implicitWidth * coverScale
                            height: implicitHeight * coverScale
                            rotation: composePage.userRotation
                            source: composePage.backgroundMode === "blur" ? composePage.canvasSource : ""
                            sourceSize.width: 256
                            sourceSize.height: 256
                            autoTransform: true
                            asynchronous: true
                            smooth: true
                        }
                    }
                    FastBlur {
                        anchors.fill: parent
                        visible: composePage.backgroundMode === "blur"
                        source: blurSource
                        radius: 64
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: composePage.backgroundMode === "blur"
                        color: Qt.rgba(0, 0, 0, 0.24)
                    }

                    // Il contenuto: dimensioni «dritte» (dopo EXIF e rotazione utente),
                    // scala = adatta × zoom, centro spostato di offset.
                    Image {
                        id: canvasContent
                        readonly property bool swapped: (composePage.userRotation % 180) !== 0
                        readonly property real uprightWidth: swapped ? implicitHeight : implicitWidth
                        readonly property real uprightHeight: swapped ? implicitWidth : implicitHeight
                        readonly property real fitScale: (uprightWidth > 0 && uprightHeight > 0)
                            ? Math.min(canvasFrame.width / uprightWidth, canvasFrame.height / uprightHeight) : 1
                        readonly property real displayScale: fitScale * composePage.zoom
                        width: implicitWidth * displayScale
                        height: implicitHeight * displayScale
                        x: canvasFrame.width * (0.5 + composePage.offsetX) - width / 2
                        y: canvasFrame.height * (0.5 + composePage.offsetY) - height / 2
                        rotation: composePage.userRotation
                        source: composePage.canvasSource
                        // La foto: EXIF applicato qui come in C++ (QImageReader autoTransform).
                        autoTransform: true
                        sourceSize.width: 1080
                        sourceSize.height: 1080
                        asynchronous: true
                        smooth: true
                    }

                    BusyIndicator {
                        anchors.centerIn: parent
                        size: BusyIndicatorSize.Medium
                        running: composePage.isVideo && composePage.framePath === ""
                    }

                    PinchArea {
                        id: canvasPinch
                        anchors.fill: parent
                        enabled: composePage.phase === "compose"
                        property real startZoom: 1
                        onPinchStarted: startZoom = composePage.zoom
                        onPinchUpdated: {
                            composePage.zoom = Math.max(0.3, Math.min(6, startZoom * pinch.scale));
                            composePage.offsetX += (pinch.center.x - pinch.previousCenter.x) / canvasFrame.width;
                            composePage.offsetY += (pinch.center.y - pinch.previousCenter.y) / canvasFrame.height;
                        }

                        MouseArea {
                            id: canvasDrag
                            anchors.fill: parent
                            preventStealing: true
                            property real lastX
                            property real lastY
                            onPressed: { lastX = mouse.x; lastY = mouse.y }
                            onPositionChanged: {
                                composePage.offsetX += (mouse.x - lastX) / canvasFrame.width;
                                composePage.offsetY += (mouse.y - lastY) / canvasFrame.height;
                                lastX = mouse.x;
                                lastY = mouse.y;
                            }
                            onDoubleClicked: {
                                var fill = composePage.fillZoom();
                                var isFit = Math.abs(composePage.zoom - 1) < 0.01
                                            && Math.abs(composePage.offsetX) < 0.001
                                            && Math.abs(composePage.offsetY) < 0.001;
                                composePage.zoom = isFit ? fill : 1;
                                composePage.offsetX = 0;
                                composePage.offsetY = 0;
                            }
                        }
                    }
                }
                Rectangle {
                    anchors.fill: canvasFrame
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.rgba(Theme.primaryColor, 0.3)
                }
            }

            // ---- Strumenti della tela ----
            Flow {
                id: canvasTools
                visible: composePage.mediaPath !== "" && composePage.phase === "compose"
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                spacing: Theme.paddingMedium

                Repeater {
                    model: [
                        { "key": "fit",      "label": qsTr("Fit") },
                        { "key": "fill",     "label": qsTr("Fill") },
                        { "key": "gradient", "label": qsTr("Gradient") },
                        { "key": "blur",     "label": qsTr("Blur") },
                        { "key": "rotate",   "label": qsTr("Rotate") },
                        { "key": "change",   "label": composePage.isVideo ? qsTr("Change video") : qsTr("Change photo") }
                    ]
                    delegate: BackgroundItem {
                        id: toolPill
                        readonly property bool active:
                            (modelData.key === "gradient" && composePage.backgroundMode === "gradient")
                            || (modelData.key === "blur" && composePage.backgroundMode === "blur")
                            || (modelData.key === "fit" && Math.abs(composePage.zoom - 1) < 0.01
                                && Math.abs(composePage.offsetX) < 0.001 && Math.abs(composePage.offsetY) < 0.001)
                            || (modelData.key === "fill" && Math.abs(composePage.zoom - composePage.fillZoom()) < 0.01
                                && Math.abs(composePage.zoom - 1) >= 0.01
                                && Math.abs(composePage.offsetX) < 0.001 && Math.abs(composePage.offsetY) < 0.001)
                        width: toolLabel.implicitWidth + 2 * Theme.paddingLarge
                        height: Theme.itemSizeExtraSmall * 0.8
                        onClicked: {
                            if (modelData.key === "fit") {
                                composePage.zoom = 1; composePage.offsetX = 0; composePage.offsetY = 0;
                            } else if (modelData.key === "fill") {
                                composePage.zoom = composePage.fillZoom(); composePage.offsetX = 0; composePage.offsetY = 0;
                            } else if (modelData.key === "gradient" || modelData.key === "blur") {
                                composePage.backgroundMode = modelData.key;
                            } else if (modelData.key === "rotate") {
                                composePage.userRotation = (composePage.userRotation + 90) % 360;
                                composePage.zoom = 1; composePage.offsetX = 0; composePage.offsetY = 0;
                                composePage.updateColors();
                            } else if (modelData.key === "change") {
                                if (composePage.isVideo) composePage.chooseVideo(); else composePage.choosePhoto();
                            }
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: toolPill.active ? Theme.rgba(Theme.highlightBackgroundColor, 0.5)
                                                   : Theme.rgba(Theme.highlightBackgroundColor, toolPill.highlighted ? 0.35 : 0.15)
                        }
                        Label {
                            id: toolLabel
                            anchors.centerIn: parent
                            text: modelData.label
                            font.pixelSize: Theme.fontSizeSmall
                            color: toolPill.active || toolPill.highlighted ? Theme.highlightColor : Theme.primaryColor
                        }
                    }
                }
            }

            // ---- Chooser foto/video (solo quando vuoto) ----
            Row {
                id: chooserRow
                visible: composePage.mediaPath === ""
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.paddingLarge * 2

                property real iconDim: Theme.iconSizeMedium * 2
                property real btnSize: iconDim + Theme.paddingMedium * 2

                BackgroundItem {
                    id: photoBtn
                    width: chooserRow.btnSize
                    height: width
                    onClicked: composePage.choosePhoto()
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.paddingMedium
                        color: Theme.rgba(Theme.highlightBackgroundColor, photoBtn.highlighted ? 0.4 : 0.18)
                    }
                    Image {
                        anchors.centerIn: parent
                        width: chooserRow.iconDim; height: width
                        sourceSize.width: width; sourceSize.height: width
                        source: "image://theme/icon-m-image?" + (photoBtn.highlighted ? Theme.highlightColor : Theme.primaryColor)
                    }
                }
                BackgroundItem {
                    id: videoBtn
                    width: chooserRow.btnSize
                    height: width
                    onClicked: composePage.chooseVideo()
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.paddingMedium
                        color: Theme.rgba(Theme.highlightBackgroundColor, videoBtn.highlighted ? 0.4 : 0.18)
                    }
                    Image {
                        anchors.centerIn: parent
                        width: chooserRow.iconDim; height: width
                        sourceSize.width: width; sourceSize.height: width
                        source: "image://theme/icon-m-video?" + (videoBtn.highlighted ? Theme.highlightColor : Theme.primaryColor)
                    }
                }
            }

            // ---- Taglio, copertina e audio del video ----
            // Barra della durata intera: le due maniglie delimitano la parte
            // pubblicata (al massimo 60 s). La copertina ha un cursore suo, sotto:
            // un pallino sulla stessa barra a 0:00 stava sopra la maniglia d'inizio
            // e non si vedeva (21/12).
            Column {
                id: videoTools
                visible: composePage.isVideo && composePage.mediaPath !== "" && composePage.phase === "compose"
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                spacing: Theme.paddingSmall

                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.secondaryColor
                    text: !composePage.videoDurationKnown
                          ? qsTr("Reading video…")
                          : qsTr("Trim: %1 – %2 (%3)")
                              .arg(composePage.fmtDuration(composePage.trimStart))
                              .arg(composePage.fmtDuration(composePage.trimEnd))
                              .arg(composePage.fmtDuration(composePage.trimmedDuration))
                }

                Item {
                    id: trimBar
                    width: parent.width
                    height: Theme.itemSizeSmall
                    visible: composePage.videoDurationKnown
                    readonly property real handleSize: Theme.paddingLarge * 1.5
                    readonly property real trackX: handleSize / 2
                    readonly property real trackWidth: width - handleSize
                    readonly property real total: Math.max(0.001, composePage.videoDurationS)
                    function xOf(t) { return trackX + trackWidth * t / total }
                    function tOf(x) { return Math.max(0, Math.min(total, (x - trackX) / trackWidth * total)) }

                    // Binario intero e parte selezionata.
                    Rectangle {
                        x: trimBar.trackX; width: trimBar.trackWidth
                        anchors.verticalCenter: parent.verticalCenter
                        height: Theme.paddingSmall
                        radius: height / 2
                        color: Theme.rgba(Theme.primaryColor, 0.2)
                    }
                    Rectangle {
                        x: trimBar.xOf(composePage.trimStart)
                        width: trimBar.xOf(composePage.trimEnd) - x
                        anchors.verticalCenter: parent.verticalCenter
                        height: Theme.paddingSmall
                        color: Theme.highlightColor
                    }

                    // Maniglie d'inizio e di fine. Il dito prende la piu' vicina.
                    Repeater {
                        model: ["start", "end"]
                        delegate: Rectangle {
                            readonly property real t: modelData === "start" ? composePage.trimStart
                                                                            : composePage.trimEnd
                            width: trimBar.handleSize * 0.45
                            height: trimBar.handleSize * 1.4
                            radius: width / 3
                            x: trimBar.xOf(t) - width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.highlightColor
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        preventStealing: true
                        property string dragging: ""
                        onPressed: {
                            var dStart = Math.abs(mouse.x - trimBar.xOf(composePage.trimStart));
                            var dEnd = Math.abs(mouse.x - trimBar.xOf(composePage.trimEnd));
                            dragging = dEnd < dStart ? "end" : "start";
                            move(mouse.x);
                        }
                        onPositionChanged: move(mouse.x)
                        onReleased: { dragging = ""; composePage.requestFrame() }
                        onCanceled: dragging = ""
                        function move(x) {
                            var t = trimBar.tOf(x);
                            var maxLen = composePage.maxVideoDurationS;
                            if (dragging === "start") {
                                composePage.trimStart = Math.max(composePage.trimEnd - maxLen,
                                                                 Math.min(t, composePage.trimEnd - 1));
                            } else if (dragging === "end") {
                                composePage.trimEnd = Math.min(composePage.trimStart + maxLen,
                                                               Math.max(t, composePage.trimStart + 1));
                            }
                            // La copertina resta dentro la parte pubblicata.
                            var c = Math.max(composePage.trimStart, Math.min(composePage.coverTime, composePage.trimEnd - 0.05));
                            if (c !== composePage.coverTime) composePage.coverTime = c;
                        }
                    }
                }

                Label {
                    width: parent.width
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: Theme.secondaryColor
                    visible: composePage.videoDurationKnown
                    text: qsTr("Drag the ends to trim (max %1)")
                          .arg(composePage.fmtDuration(composePage.maxVideoDurationS))
                }
            }

            // Copertina: un fotogramma della parte pubblicata, mostrato nella tela.
            Slider {
                id: coverSlider
                visible: composePage.isVideo && composePage.mediaPath !== ""
                         && composePage.phase === "compose" && composePage.videoDurationKnown
                width: parent.width
                label: qsTr("Cover")
                minimumValue: composePage.trimStart
                maximumValue: Math.max(composePage.trimStart + 0.1, composePage.trimEnd - 0.05)
                stepSize: 0.1
                value: composePage.coverTime
                valueText: composePage.fmtDuration(value)
                onValueChanged: {
                    if (Math.abs(value - composePage.coverTime) > 0.001) {
                        composePage.coverTime = value;
                        // Mentre si trascina: vale l'ultima richiesta (C++ scarta le intermedie).
                        composePage.requestFrame();
                    }
                }
            }

            TextSwitch {
                visible: composePage.isVideo && composePage.mediaPath !== "" && composePage.phase === "compose"
                width: parent.width
                text: qsTr("Mute")
                description: qsTr("Publish the video without sound")
                checked: composePage.muted
                onCheckedChanged: composePage.muted = checked
            }

            TextArea {
                id: captionField
                width: parent.width
                enabled: composePage.phase === "compose"
                label: qsTr("Caption")
                placeholderText: qsTr("Add a caption (optional)")
            }

            // ---- Audience + opzioni (solo in compose) ----
            Column {
                width: parent.width
                visible: composePage.phase === "compose"

                ComboBox {
                    id: privacyCombo
                    width: parent.width
                    label: qsTr("Audience")
                    currentIndex: composePage.privacyMode === "selected" ? 1
                                  : (composePage.privacyMode === "customAudience" ? 2 : 0)
                    menu: ContextMenu {
                        MenuItem { text: qsTr("Everyone") }
                        MenuItem { text: qsTr("Selected contacts") }
                        MenuItem { text: qsTr("Custom audience") }
                    }
                    onCurrentIndexChanged: {
                        composePage.privacyMode = (currentIndex === 1) ? "selected"
                                                : (currentIndex === 2 ? "customAudience" : "everyone");
                    }
                }

                // Riga riassunto + "Choose contacts" (solo se selected).
                BackgroundItem {
                    width: parent.width
                    height: Theme.itemSizeSmall
                    visible: composePage.privacyMode === "selected"
                    onClicked: composePage.openAudiencePicker()
                    Label {
                        anchors {
                            left: parent.left
                            leftMargin: Theme.horizontalPageMargin
                            right: chevron.left
                            rightMargin: Theme.paddingMedium
                            verticalCenter: parent.verticalCenter
                        }
                        text: composePage.selectedUserIds.length > 0
                              ? qsTr("%n contact(s) selected", "", composePage.selectedUserIds.length)
                              : qsTr("Choose contacts")
                        color: composePage.selectedUserIds.length > 0 ? Theme.primaryColor : Theme.highlightColor
                        truncationMode: TruncationMode.Fade
                    }
                    Icon {
                        id: chevron
                        source: "image://theme/icon-m-right?" + Theme.secondaryColor
                        width: Theme.iconSizeSmall
                        height: Theme.iconSizeSmall
                        anchors {
                            right: parent.right
                            rightMargin: Theme.horizontalPageMargin
                            verticalCenter: parent.verticalCenter
                        }
                    }
                }

                TextSwitch {
                    width: parent.width
                    text: qsTr("Allow screenshots")
                    description: qsTr("If off, the story is marked as protected: viewers cannot save or forward it. Blocking screenshots depends on the phone's system instead: Android allows apps to do it, Sailfish OS does not, because screenshots are taken by the system and not by the app.")
                    checked: composePage.allowScreenshots
                    onCheckedChanged: composePage.allowScreenshots = checked
                }

                TextSwitch {
                    width: parent.width
                    text: qsTr("Post to my profile")
                    description: qsTr("Keep the story visible on your profile after the 24h expiration.")
                    checked: composePage.postToProfile
                    onCheckedChanged: composePage.postToProfile = checked
                }

                // ---- Custom audience: gruppo persistente di destinatari ----
                // Visibile SOLO quando l'utente sceglie "Custom audience" come
                // mode: simmetrico con "Choose contacts" che appare solo per
                // "Selected contacts". Tap → picker (mode "custom") con i membri
                // ordinati in cima. Il count si aggiorna live dopo l'editing.
                BackgroundItem {
                    width: parent.width
                    visible: composePage.privacyMode === "customAudience"
                    height: visible ? Theme.itemSizeSmall : 0
                    onClicked: composePage.openCustomAudienceEditor()
                    Label {
                        anchors {
                            left: parent.left
                            leftMargin: Theme.horizontalPageMargin
                            right: customChevron.left
                            rightMargin: Theme.paddingMedium
                            verticalCenter: parent.verticalCenter
                        }
                        text: composePage.customAudienceCount > 0
                              ? qsTr("Custom audience (%1)").arg(composePage.customAudienceCount)
                              : qsTr("Custom audience")
                        color: Theme.primaryColor
                        truncationMode: TruncationMode.Fade
                    }
                    Icon {
                        id: customChevron
                        source: "image://theme/icon-m-right?" + Theme.secondaryColor
                        width: Theme.iconSizeSmall
                        height: Theme.iconSizeSmall
                        anchors {
                            right: parent.right
                            rightMargin: Theme.horizontalPageMargin
                            verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }

            // ---- Pulsante Pubblica (compose) ----
            NeonButton {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: composePage.phase === "compose"
                enabled: composePage.canPublish
                text: qsTr("Publish")
                onClicked: composePage.publish()
            }

            // ---- Avanzamento (sotto la caption): conversione + upload ----
            Column {
                width: parent.width - 2 * Theme.horizontalPageMargin
                x: Theme.horizontalPageMargin
                spacing: Theme.paddingSmall
                visible: composePage.phase !== "compose"

                ProgressBar {
                    width: parent.width
                    visible: composePage.phase === "encoding"
                    minimumValue: 0; maximumValue: 100
                    value: composePage.encodePercent
                    label: qsTr("Converting video") + " " + Math.round(composePage.encodePercent) + "%"
                }

                ProgressBar {
                    width: parent.width
                    visible: composePage.phase === "uploading"
                    minimumValue: 0; maximumValue: 100
                    value: composePage.uploadPercent
                    // Se non conosciamo ancora i byte, mostra indeterminato.
                    indeterminate: composePage.uploadPercent <= 0
                    label: qsTr("Uploading video") + (composePage.uploadPercent > 0 ? " " + Math.round(composePage.uploadPercent) + "%" : "")
                }
            }
        }

        VerticalScrollDecorator {}
    }
}
