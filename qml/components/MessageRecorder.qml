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
import QtMultimedia 5.6
import Sailfish.Silica 1.0
import WerkWolf.RooTelegram 1.0
import "."

// Microfono / videocamera al posto della freccia di invio quando il composer e' vuoto,
// come Telegram per Android. Un tocco passa dall'uno all'altra. Tenendo premuto:
//  - microfono: registra; al rilascio invia. Verso sinistra annulla, verso l'alto blocca
//    la registrazione (il dito si puo' togliere; poi «Annulla», il tasto di invio, oppure
//    Stop per riascoltare il vocale prima di inviarlo o buttarlo, o per riprendere
//    a registrare da dove ci si era fermati);
//  - videocamera: cameraRequested(), la ChatPage fa scegliere la fotocamera.
Item {
    id: recorder

    property bool canVoice: true
    property bool canVideo: true
    // La riga del composer, che la barra di registrazione copre.
    property Item composerRow
    readonly property bool videoMode: canVideo && (!canVoice || appWindow.recordVideoMode)
    readonly property bool recording: phase === "recording"
    readonly property bool barbara: BarbaraTheme.active
    readonly property bool classic: BarbaraTheme.classic

    // "" | "recording" | "finishing" (file in chiusura, poi invio o ascolto) | "review"
    property string phase: ""
    property bool reviewAfterFinish: false
    property bool locked: false
    property string path: ""
    property double startedAt: 0
    property int seconds: 0
    property int finalDuration: 0
    // Registrazione ripresa: il vocale fatto finora. «path» e' allora il nuovo spezzone,
    // che alla fine gli viene accodato.
    property string basePath: ""
    property int baseMs: 0
    property int recordedMs: 0
    property bool dropSegment: false

    signal voiceRecorded(string path, int duration)
    signal cameraRequested()
    signal recordingAction()

    width: Theme.itemSizeSmall
    height: Theme.itemSizeSmall

    function start() {
        if (!appSettings.isPermissionGranted("microphone")) {
            appNotification.show(qsTranslate("ChatPage", "Microphone is turned off in RooTelegram settings."));
            return;
        }
        locked = false;
        basePath = "";
        baseMs = 0;
        begin();
    }

    // Dall'ascolto: si continua a registrare, senza tenere il dito premuto.
    function resume() {
        if (phase !== "review") {
            return;
        }
        basePath = path;
        baseMs = recordedMs;
        locked = true;
        begin();
    }

    function begin() {
        dropSegment = false;
        seconds = Math.floor(baseMs / 1000);
        rootelegramUtils.startRecordingVoiceNote();
        path = rootelegramUtils.voiceNotePath();
        startedAt = Date.now();
        phase = "recording";
        recordingAction();
    }

    // review: invece di inviare, fermarsi sull'ascolto.
    function finish(review) {
        if (phase !== "recording") {
            return;
        }
        var elapsed = Date.now() - startedAt;
        if (elapsed < 700 && basePath === "") {
            cancel();
            showHint();
            return;
        }
        reviewAfterFinish = review === true;
        recordedMs = baseMs + elapsed;
        phase = "finishing";
        locked = false;
        finishTimeout.restart();
        rootelegramUtils.stopRecordingVoiceNote();
    }

    // A registrazione ripresa si annulla solo l'aggiunta: il vocale di prima resta in ascolto.
    function cancel() {
        if (phase !== "recording") {
            return;
        }
        if (basePath !== "") {
            dropSegment = true;
            finish(true);
            return;
        }
        phase = "";
        locked = false;
        rootelegramUtils.stopRecordingVoiceNote();
        rootelegramUtils.discardRecordingLater(path);
    }

    function deliver() {
        if (phase !== "finishing") {
            return;
        }
        finishTimeout.stop();
        if (basePath !== "") {
            if (dropSegment) {
                recordedMs = baseMs;
            } else if (!rootelegramUtils.appendVoiceNote(basePath, path)) {
                // Uno spezzone brevissimo puo' non contenere audio: li' non c'e' nulla da dire.
                if (recordedMs - baseMs >= 700) {
                    //: Vocale ripreso dopo una pausa: la parte nuova non si e' potuta unire
                    appNotification.show(qsTr("The last part of the recording couldn't be added."));
                    reviewAfterFinish = true;   // si decide sapendo che manca un pezzo
                }
                recordedMs = baseMs;
            }
            rootelegramUtils.discardRecordingLater(path);
            path = basePath;
            basePath = "";
        }
        finalDuration = Math.max(1, Math.round(recordedMs / 1000));
        if (reviewAfterFinish) {
            phase = "review";
            return;
        }
        phase = "";
        voiceRecorded(path, finalDuration);
    }

    function sendReviewed() {
        if (phase !== "review") {
            return;
        }
        phase = "";   // chiude anche il player
        voiceRecorded(path, finalDuration);
    }

    function discardReviewed() {
        if (phase !== "review") {
            return;
        }
        phase = "";
        rootelegramUtils.discardRecordingLater(path);
    }

    function pauseReview() {
        if (playerLoader.item) {
            playerLoader.item.pause();
        }
    }

    function showHint() {
        //: Un tocco troppo breve sul microfono del composer
        appNotification.show(qsTr("Hold to record, release to send"));
    }

    function timeText(total) {
        var s = total % 60;
        return Math.floor(total / 60) + ":" + (s < 10 ? "0" + s : s);
    }

    // Un vocale gia' registrato e in ascolto non si butta se il pulsante sparisce per un po'
    // (altra pagina sopra, modifica di un messaggio): si ritrova al ritorno.
    onVisibleChanged: {
        if (!visible) {
            if (basePath !== "") {
                finish(true);
            } else {
                cancel();
            }
            pauseReview();
        }
    }
    Component.onDestruction: {
        if (basePath !== "") {
            rootelegramUtils.discardRecordingLater(basePath);
            basePath = "";
        }
        cancel();
        discardReviewed();
    }

    Loader {
        id: playerLoader
        active: recorder.phase === "review"
        sourceComponent: Component {
            Audio {
                id: player
                readonly property bool playing: playbackState === Audio.PlayingState
                readonly property real total: duration > 0 ? duration : recorder.finalDuration * 1000
                property real pendingSeek: -1

                function toggle() {
                    if (playing) {
                        pause();
                    } else {
                        appWindow.sharedAudio.pause();
                        play();
                    }
                }
                function seekTo(fraction) {
                    var target = Math.floor(Math.max(0, Math.min(1, fraction)) * total);
                    if (playbackState === Audio.StoppedState) {
                        toggle();
                    }
                    if (seekable) {
                        seek(target);
                    } else {
                        pendingSeek = target;
                    }
                }

                source: "file://" + recorder.path
                autoPlay: false
                onSeekableChanged: {
                    if (seekable && pendingSeek >= 0) {
                        seek(pendingSeek);
                        pendingSeek = -1;
                    }
                }
                onErrorChanged: {
                    if (error !== Audio.NoError) {
                        console.warn("[VOICENOTE] player", error, errorString);
                    }
                }
            }
        }
    }
    Connections {
        target: recorder.phase === "review" ? Qt.application : null
        onActiveChanged: if (!Qt.application.active) recorder.pauseReview()
    }
    Connections {
        target: recorder.phase === "review" ? appWindow.sharedAudio : null
        onPlaybackStateChanged: {
            if (appWindow.sharedAudio.playbackState === Audio.PlayingState) {
                recorder.pauseReview();
            }
        }
    }

    Connections {
        target: recorder.phase === "finishing" ? rootelegramUtils : null
        onVoiceNoteRecordingStateChanged: {
            if (state === RooTelegramUtilities.Ready || state === RooTelegramUtilities.Unavailable) {
                recorder.deliver();
            }
        }
    }
    // Se il registratore non annuncia la chiusura del file si invia lo stesso.
    Timer {
        id: finishTimeout
        interval: 3000
        onTriggered: recorder.deliver()
    }
    Timer {
        interval: 250
        repeat: true
        running: recorder.recording
        onTriggered: {
            var now = Math.floor((recorder.baseMs + Date.now() - recorder.startedAt) / 1000);
            // «sta registrando un vocale» scade dopo 5 s: va ripetuto.
            if (now !== recorder.seconds && now % 4 === 0) {
                recorder.recordingAction();
            }
            recorder.seconds = now;
        }
    }

    // Barra di registrazione, sopra la riga del composer.
    Rectangle {
        visible: recorder.phase !== ""
        x: -recorder.x
        y: recorder.height - height
        width: recorder.composerRow ? recorder.composerRow.width : recorder.width
        height: recorder.composerRow ? Math.max(recorder.composerRow.height, recorder.height) : recorder.height
        color: recorder.barbara ? BarbaraTheme.panel : Theme.overlayBackgroundColor

        MouseArea { anchors.fill: parent }

        Rectangle {
            id: dot
            visible: recorder.recording
            x: Theme.horizontalPageMargin
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.paddingLarge
            height: width
            radius: width / 2
            color: "#e53935"
            SequentialAnimation on opacity {
                running: recorder.recording
                loops: Animation.Infinite
                NumberAnimation { to: 0.2; duration: 600 }
                NumberAnimation { to: 1.0; duration: 600 }
            }
        }
        Label {
            id: timeLabel
            visible: recorder.recording
            anchors { left: dot.right; leftMargin: Theme.paddingMedium; verticalCenter: parent.verticalCenter }
            text: recorder.timeText(recorder.seconds)
            color: recorder.barbara ? BarbaraTheme.ink : Theme.primaryColor
            font.pixelSize: Theme.fontSizeSmall
        }
        Label {
            visible: recorder.recording && !recorder.locked
            anchors {
                left: timeLabel.right; leftMargin: Theme.paddingLarge
                right: parent.right; rightMargin: recorder.width + Theme.paddingMedium
                verticalCenter: parent.verticalCenter
            }
            horizontalAlignment: Text.AlignHCenter
            truncationMode: TruncationMode.Fade
            //: Registrazione di un vocale: trascinare il dito a sinistra per annullare
            text: "‹ " + qsTr("Slide to cancel")
            color: recorder.barbara ? BarbaraTheme.inkSecondary : Theme.secondaryColor
            font.pixelSize: Theme.fontSizeSmall
        }
        BackgroundItem {
            visible: recorder.locked
            anchors.centerIn: parent
            width: cancelLabel.implicitWidth + 2 * Theme.paddingLarge
            height: parent.height
            onClicked: recorder.cancel()
            Label {
                id: cancelLabel
                anchors.centerIn: parent
                text: qsTranslate("DeleteMessagesChoiceDialog", "Cancel")
                color: recorder.barbara ? BarbaraTheme.accent : Theme.highlightColor
                font.pixelSize: Theme.fontSizeSmall
            }
        }
        // Stop: ferma la registrazione e passa all'ascolto.
        MouseArea {
            visible: recorder.locked
            anchors {
                right: parent.right; rightMargin: recorder.width
                verticalCenter: parent.verticalCenter
            }
            width: Theme.itemSizeSmall
            height: parent.height
            opacity: pressed ? 0.6 : 1.0
            onClicked: recorder.finish(true)
            Rectangle {
                anchors.centerIn: parent
                width: Theme.iconSizeMedium
                height: width
                radius: width / 2
                color: "transparent"
                border.width: Math.max(2, Math.round(Theme.paddingSmall / 3))
                border.color: "#e53935"
                Rectangle {
                    anchors.centerIn: parent
                    width: Math.round(parent.width * 0.36)
                    height: width
                    radius: Theme.paddingSmall / 3
                    color: "#e53935"
                }
            }
        }

        // Ascolto: Cestino, Play/Pausa, avanzamento (si tocca o si trascina), tempo e
        // microfono per riprendere a registrare (dove prima c'era Stop).
        // L'invio resta il pulsante di sempre, a destra.
        Item {
            id: reviewBar
            readonly property var player: playerLoader.item
            readonly property bool playing: !!player && player.playing
            // Finito l'ascolto si torna all'inizio.
            readonly property real position: (player && player.playbackState !== Audio.StoppedState) ? player.position : 0
            readonly property color ink: recorder.barbara ? BarbaraTheme.ink : Theme.primaryColor
            readonly property color accent: recorder.barbara ? BarbaraTheme.accent : Theme.highlightColor
            visible: recorder.phase === "review"
            anchors { fill: parent; rightMargin: recorder.width }

            IconButton {
                id: trashButton
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: Theme.itemSizeSmall
                height: Theme.itemSizeSmall
                icon.source: "image://theme/icon-m-delete"
                icon.color: "#e53935"
                onClicked: recorder.discardReviewed()
            }
            IconButton {
                id: playButton
                anchors { left: trashButton.right; verticalCenter: parent.verticalCenter }
                width: Theme.itemSizeSmall
                height: Theme.itemSizeSmall
                icon.source: reviewBar.playing ? "image://theme/icon-m-pause" : "image://theme/icon-m-play"
                icon.color: reviewBar.ink
                onClicked: reviewBar.player.toggle()
            }
            MouseArea {
                id: seekArea
                readonly property real fraction: pressed ? Math.max(0, Math.min(1, mouseX / width))
                    : reviewBar.player ? Math.min(1, reviewBar.position / reviewBar.player.total) : 0
                anchors {
                    left: playButton.right; leftMargin: Theme.paddingSmall
                    right: reviewTime.left; rightMargin: Theme.paddingMedium
                    top: parent.top; bottom: parent.bottom
                }
                preventStealing: true
                onReleased: reviewBar.player.seekTo(mouse.x / width)

                Rectangle {
                    id: track
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: Math.max(4, Math.round(Theme.paddingSmall / 2))
                    radius: height / 2
                    color: reviewBar.ink
                    opacity: 0.25
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.round(parent.width * seekArea.fraction)
                    height: track.height
                    radius: height / 2
                    color: reviewBar.accent
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.round((parent.width - width) * seekArea.fraction)
                    width: Theme.paddingLarge
                    height: width
                    radius: width / 2
                    color: reviewBar.accent
                }
            }
            Label {
                id: reviewTime
                anchors { right: resumeButton.left; verticalCenter: parent.verticalCenter }
                text: recorder.timeText(reviewBar.position > 0 ? Math.floor(reviewBar.position / 1000) : recorder.finalDuration)
                color: reviewBar.ink
                font.pixelSize: Theme.fontSizeSmall
            }
            IconButton {
                id: resumeButton
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: Theme.itemSizeSmall
                height: Theme.itemSizeSmall
                icon.source: "image://theme/icon-m-mic"
                icon.color: "#e53935"
                onClicked: recorder.resume()
            }
        }
    }

    // Il lucchetto sopra il pulsante: trascinare fin li' blocca la registrazione.
    Rectangle {
        visible: recorder.recording && !recorder.locked
        anchors.horizontalCenter: parent.horizontalCenter
        y: -Theme.itemSizeLarge
        width: Theme.itemSizeExtraSmall
        height: width
        radius: width / 2
        color: recorder.barbara ? BarbaraTheme.panel : Theme.overlayBackgroundColor
        Icon {
            anchors.centerIn: parent
            source: "image://theme/icon-s-secure"
            color: recorder.barbara ? BarbaraTheme.ink : Theme.primaryColor
        }
    }

    Rectangle {
        visible: recorder.barbara || recorder.phase !== ""
        anchors.centerIn: parent
        width: Math.round(Theme.iconSizeMedium * (recorder.classic ? 1.45 : 1.15))
        height: width
        radius: (recorder.classic || !recorder.barbara) ? width / 2 : BarbaraTheme.radiusAvatar
        color: recorder.barbara ? BarbaraTheme.accent : Theme.highlightBackgroundColor
        scale: recorder.recording && !recorder.locked ? 1.3 : 1.0
        Behavior on scale { NumberAnimation { duration: 150 } }
    }
    Icon {
        anchors.centerIn: parent
        width: Math.round(Theme.iconSizeMedium * (recorder.barbara ? 0.8 : 1.0))
        height: width
        sourceSize: Qt.size(width, height)
        source: (recorder.locked || recorder.phase === "finishing" || recorder.phase === "review") ? Qt.resolvedUrl("../../images/icon-m-send-plane.svg")
              : recorder.videoMode ? "image://theme/icon-m-video" : "image://theme/icon-m-mic"
        color: recorder.classic ? "#ffffff" : (recorder.barbara ? BarbaraTheme.onAccent : Theme.primaryColor)
    }

    Timer {
        id: holdTimer
        interval: 300
        onTriggered: {
            if (recorder.videoMode) {
                recorder.cameraRequested();
            } else {
                recorder.start();
            }
        }
    }

    MouseArea {
        id: touch
        property real startX
        property real startY
        property bool held: false
        anchors.fill: parent
        preventStealing: true
        onPressed: {
            startX = mouse.x;
            startY = mouse.y;
            held = false;
            if (recorder.phase === "") {
                holdTimer.restart();
            }
        }
        onPositionChanged: {
            if (!recorder.recording || recorder.locked) {
                return;
            }
            if (mouse.x - startX < -Theme.itemSizeHuge) {
                recorder.cancel();
            } else if (mouse.y - startY < -Theme.itemSizeMedium) {
                recorder.locked = true;
                held = true;
            }
        }
        onReleased: {
            if (holdTimer.running) {
                holdTimer.stop();
                if (recorder.canVoice && recorder.canVideo) {
                    appWindow.recordVideoMode = !appWindow.recordVideoMode;
                } else if (recorder.canVoice) {
                    recorder.showHint();
                }
            } else if (recorder.recording && !held) {
                // Rilascio dopo la pressione, o tocco su «invia» a registrazione bloccata.
                recorder.finish(false);
            } else if (recorder.phase === "review" && !held && containsMouse) {
                recorder.sendReviewed();
            }
        }
        onCanceled: {
            holdTimer.stop();
            // Dito portato via dal sistema: non si butta cio' che e' gia' registrato.
            if (recorder.recording) {
                recorder.locked = true;
            }
        }
    }
}
