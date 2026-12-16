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
import WerkWolf.RooTelegram 1.0
import "."

// Microfono / videocamera al posto della freccia di invio quando il composer e' vuoto,
// come Telegram per Android. Un tocco passa dall'uno all'altra. Tenendo premuto:
//  - microfono: registra; al rilascio invia. Verso sinistra annulla, verso l'alto blocca
//    la registrazione (il dito si puo' togliere; poi «Annulla» o il tasto di invio);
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

    // "" | "recording" | "finishing" (file in chiusura, poi parte l'invio)
    property string phase: ""
    property bool locked: false
    property string path: ""
    property double startedAt: 0
    property int seconds: 0
    property int finalDuration: 0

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
        seconds = 0;
        rootelegramUtils.startRecordingVoiceNote();
        path = rootelegramUtils.voiceNotePath();
        startedAt = Date.now();
        phase = "recording";
        recordingAction();
    }

    function finish() {
        if (phase !== "recording") {
            return;
        }
        var elapsed = Date.now() - startedAt;
        if (elapsed < 700) {
            cancel();
            showHint();
            return;
        }
        finalDuration = Math.max(1, Math.round(elapsed / 1000));
        phase = "finishing";
        locked = false;
        finishTimeout.restart();
        rootelegramUtils.stopRecordingVoiceNote();
    }

    function cancel() {
        if (phase !== "recording") {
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
        phase = "";
        voiceRecorded(path, finalDuration);
    }

    function showHint() {
        //: Un tocco troppo breve sul microfono del composer
        appNotification.show(qsTr("Hold to record, release to send"));
    }

    function timeText(total) {
        var s = total % 60;
        return Math.floor(total / 60) + ":" + (s < 10 ? "0" + s : s);
    }

    onVisibleChanged: if (!visible) cancel()
    Component.onDestruction: cancel()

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
            var now = Math.floor((Date.now() - recorder.startedAt) / 1000);
            // «sta registrando un vocale» scade dopo 5 s: va ripetuto.
            if (now !== recorder.seconds && now % 4 === 0) {
                recorder.recordingAction();
            }
            recorder.seconds = now;
        }
    }

    // Barra di registrazione, sopra la riga del composer.
    Rectangle {
        visible: recorder.recording
        x: -recorder.x
        y: recorder.height - height
        width: recorder.composerRow ? recorder.composerRow.width : recorder.width
        height: recorder.composerRow ? Math.max(recorder.composerRow.height, recorder.height) : recorder.height
        color: recorder.barbara ? BarbaraTheme.panel : Theme.overlayBackgroundColor

        MouseArea { anchors.fill: parent }

        Rectangle {
            id: dot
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
            anchors { left: dot.right; leftMargin: Theme.paddingMedium; verticalCenter: parent.verticalCenter }
            text: recorder.timeText(recorder.seconds)
            color: recorder.barbara ? BarbaraTheme.ink : Theme.primaryColor
            font.pixelSize: Theme.fontSizeSmall
        }
        Label {
            visible: !recorder.locked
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
        visible: recorder.barbara || recorder.recording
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
        source: recorder.locked ? Qt.resolvedUrl("../../images/icon-m-send-plane.svg")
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
                recorder.finish();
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
