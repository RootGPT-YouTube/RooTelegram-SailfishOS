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
import QtSensors 5.0
import Sailfish.Silica 1.0
import "."

// Videomessaggio tondo: si apre gia' scelta la fotocamera e registra appena questa e'
// pronta. Stop ⇒ il video viene ritagliato quadrato ⇒ Play / Invia / Cestino.
Item {
    id: overlay
    anchors.fill: parent
    visible: phase !== ""
    z: 1100

    // "" | "starting" | "recording" | "stopping" | "converting" | "ready"
    property string phase: ""
    property string deviceId: ""
    property bool frontCamera: true
    property string rawPath: ""
    property string notePath: ""
    property double startedAt: 0
    property real seconds: 0
    property bool playing: false
    // Se a 1280x720 la registrazione non parte, si riprova con la risoluzione del telefono.
    property bool defaultResolution: false
    // Rotazioni scelte col tasto, ricordate per fotocamera. Durante la ripresa gira il
    // mirino e con lui il video; nell'anteprima solo il video (il mirino era gia' giusto).
    property int viewRotation: 0
    property int fileRotation: 0
    readonly property int maxSeconds: 60
    readonly property bool barbara: BarbaraTheme.active
    readonly property color backgroundColor: barbara ? BarbaraTheme.surface
                                                     : (Theme.colorScheme === Theme.LightOnDark ? "#000000" : "#ffffff")

    signal sendRequested(string path, int duration)
    signal recordingAction()

    function open(camera) {
        if (phase !== "") {
            return;
        }
        deviceId = camera.deviceId;
        frontCamera = camera.position === Camera.FrontFace;
        rawPath = rootelegramUtils.newVideoCapturePath();
        notePath = "";
        viewRotation = appSettings.videoNoteRotation(deviceId + "/view");
        fileRotation = appSettings.videoNoteRotation(deviceId + "/file");
        seconds = 0;
        playing = false;
        defaultResolution = false;
        phase = "starting";
        startTimeout.restart();
    }

    function startFailed() {
        if (phase !== "starting") {
            return;
        }
        if (!defaultResolution) {
            console.warn("[VIDEONOTE] 1280x720 non parte: risoluzione predefinita");
            cameraLoader.active = false;
            defaultResolution = true;
            cameraLoader.active = true;
            startTimeout.restart();
            return;
        }
        //: La fotocamera non e' partita in tempo
        fail(qsTr("The camera couldn't start recording."));
    }

    function stop() {
        if (phase !== "recording") {
            return;
        }
        phase = "stopping";
        stopTimeout.restart();
        cameraLoader.item.recorder.stop();
    }

    function recorded() {
        if (phase !== "stopping") {
            return;
        }
        stopTimeout.stop();
        convert();
    }

    function convert() {
        playing = false;
        phase = "converting";   // spegne la fotocamera
        // Il mirino della frontale e' a specchio, il file no: li' il giro e' al contrario.
        videoTranscoder.convertVideoNote(rawPath, (frontCamera ? -viewRotation : viewRotation) + fileRotation);
    }

    function rotate() {
        if (phase === "ready") {
            fileRotation = (fileRotation + 90) % 360;
            appSettings.setVideoNoteRotation(deviceId + "/file", fileRotation);
            convert();
        } else {
            viewRotation = (viewRotation + 90) % 360;
            appSettings.setVideoNoteRotation(deviceId + "/view", viewRotation);
        }
    }

    function fail(message) {
        discard();
        appNotification.show(message);
    }

    // Chiude ed elimina i file (cestino, errore, uscita dalla chat).
    function discard() {
        if (phase === "") {
            return;
        }
        if (rawPath !== "") {
            rootelegramUtils.discardRecordingLater(rawPath);
        }
        if (notePath !== "") {
            rootelegramUtils.discardRecordingLater(notePath);
        }
        close();
    }

    function close() {
        startTimeout.stop();
        stopTimeout.stop();
        playing = false;
        phase = "";
        rawPath = "";
        notePath = "";
    }

    function send() {
        var path = notePath;
        var duration = Math.max(1, Math.round(seconds));
        rootelegramUtils.discardRecordingLater(rawPath);
        close();
        sendRequested(path, duration);   // il file resta: TDLib lo sta caricando
    }

    Component.onDestruction: discard()

    Connections {
        target: overlay.phase === "converting" ? videoTranscoder : null
        onVideoNoteReady: {
            if (inputPath === overlay.rawPath) {
                // L'originale resta fino all'invio: serve se si ruota ancora.
                if (overlay.notePath !== "") {
                    rootelegramUtils.discardRecordingLater(overlay.notePath);
                }
                overlay.notePath = outputPath;
                overlay.phase = "ready";
            }
        }
        onVideoNoteFailed: {
            if (inputPath === overlay.rawPath) {
                //: Videomessaggio registrato ma non convertito
                overlay.fail(qsTr("The video message couldn't be prepared."));
            }
        }
    }
    Connections {
        target: Qt.application
        onActiveChanged: {
            if (!Qt.application.active) {
                overlay.playing = false;
                if (overlay.phase === "recording") {
                    overlay.stop();
                } else if (overlay.phase === "starting") {
                    overlay.discard();
                }
            }
        }
    }

    Timer {
        id: startTimeout
        interval: 7000
        onTriggered: overlay.startFailed()
    }
    Timer {
        id: stopTimeout
        interval: 5000
        onTriggered: overlay.recorded()
    }
    Timer {
        property int tick: 0
        interval: 250
        repeat: true
        running: overlay.phase === "recording"
        onTriggered: {
            overlay.seconds = (Date.now() - overlay.startedAt) / 1000;
            if (tick++ % 16 === 0) {
                overlay.recordingAction();
            }
            if (overlay.seconds >= overlay.maxSeconds) {
                overlay.stop();
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: overlay.backgroundColor
        MouseArea { anchors.fill: parent }
    }

    // Ricreato a ogni registrazione: Silica anima il cerchio a partire dal valore vecchio.
    Loader {
        z: 1
        anchors.centerIn: circle
        width: circle.width + Theme.paddingLarge * 2
        height: width
        active: overlay.phase === "recording" || overlay.phase === "stopping"
        sourceComponent: Component {
            ProgressCircle {
                value: Math.min(1, overlay.seconds / overlay.maxSeconds)
            }
        }
    }

    Item {
        id: circle
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(Theme.itemSizeLarge, (parent.height - height) / 2 - Theme.itemSizeLarge)
        width: Math.round(Math.min(parent.width * 0.8, parent.height * 0.5))
        height: width
        clip: true

        Rectangle {
            anchors.fill: parent
            color: "#000000"
        }

        Loader {
            id: cameraLoader
            anchors.fill: parent
            readonly property bool needed: overlay.phase === "starting" || overlay.phase === "recording" || overlay.phase === "stopping"
            active: false
            onNeededChanged: active = needed
            sourceComponent: Component {
                Item {
                    id: cameraItem
                    property alias recorder: camera.videoRecorder
                    // Come CameraCapturePage: il motore raddrizza con sensore ± telefono.
                    property int deviceRotation: 0

                    OrientationSensor {
                        active: true
                        onReadingChanged: {
                            if (overlay.phase !== "starting") {
                                return;   // a registrazione avviata il verso non cambia piu'
                            }
                            switch (reading.orientation) {
                            case OrientationReading.TopUp: cameraItem.deviceRotation = 0; break
                            case OrientationReading.TopDown: cameraItem.deviceRotation = 180; break
                            case OrientationReading.LeftUp: cameraItem.deviceRotation = 270; break
                            case OrientationReading.RightUp: cameraItem.deviceRotation = 90; break
                            default: break
                            }
                        }
                    }

                    // ⛔ Non registrare nell'istante in cui la fotocamera e' attiva: il mirino
                    // restava a 0-10 immagini al secondo (il file no). Lasciandolo prima
                    // avviare ne riceve 26-30. Misurato sul POCO con 0,4 / 0,8 / 1,2 / 2 s.
                    Timer {
                        id: recordDelay
                        interval: 800
                        onTriggered: {
                            if (overlay.phase === "starting") {
                                camera.videoRecorder.outputLocation = overlay.rawPath;
                                camera.videoRecorder.record();
                            }
                        }
                    }
                    Camera {
                        id: camera
                        deviceId: overlay.deviceId
                        captureMode: Camera.CaptureVideo
                        focus.focusMode: Camera.FocusContinuous
                        flash.mode: Camera.FlashOff
                        // 1280x720 a 30 fps: a 640x480 la fotocamera del POCO dava solo 12 (frontale)
                        // o 20 (posteriore) immagini al secondo, e il mirino andava a scatti.
                        viewfinder.resolution: overlay.defaultResolution ? Qt.size(-1, -1) : Qt.size(1280, 720)
                        viewfinder.minimumFrameRate: overlay.defaultResolution ? 0 : 30
                        viewfinder.maximumFrameRate: overlay.defaultResolution ? 0 : 30
                        metaData.orientation: overlay.frontCamera
                                              ? (720 + camera.orientation - cameraItem.deviceRotation) % 360
                                              : (720 + camera.orientation + cameraItem.deviceRotation) % 360
                        videoRecorder {
                            resolution: overlay.defaultResolution ? Qt.size(-1, -1) : Qt.size(1280, 720)
                            frameRate: overlay.defaultResolution ? 0 : 30
                            videoCodec: "video/x-h264"
                            videoEncodingMode: CameraRecorder.AverageBitRateEncoding
                            videoBitRate: 5000000
                            audioCodec: "audio/mpeg, mpegversion=(int)4"
                            audioChannels: 1
                            audioSampleRate: 48000
                            audioBitRate: 96000
                            mediaContainer: "video/quicktime, variant=(string)iso"
                            onRecorderStatusChanged: {
                                var status = camera.videoRecorder.recorderStatus;
                                if (status === CameraRecorder.RecordingStatus && overlay.phase === "starting") {
                                    startTimeout.stop();
                                    overlay.startedAt = Date.now();
                                    overlay.phase = "recording";
                                } else if (overlay.phase === "stopping"
                                           && (status === CameraRecorder.LoadedStatus || status === CameraRecorder.UnloadedStatus)) {
                                    overlay.recorded();
                                }
                            }
                            onErrorCodeChanged: {
                                if (camera.videoRecorder.errorCode !== CameraRecorder.NoError) {
                                    console.warn("[VIDEONOTE] recorder", camera.videoRecorder.errorCode, camera.videoRecorder.errorString);
                                }
                            }
                        }
                        property bool asked: false
                        onCameraStatusChanged: {
                            if (cameraStatus === Camera.ActiveStatus && !asked && overlay.phase === "starting") {
                                asked = true;
                                recordDelay.start();
                            }
                        }
                        onError: {
                            console.warn("[VIDEONOTE] camera", errorCode, errorString);
                            overlay.fail(qsTranslate("CameraCapturePage", "The camera couldn't be opened: %1").arg(errorString));
                        }
                    }
                    // PreserveAspectCrop qui lasciava due bande nere: si ingrandisce a mano
                    // l'immagine intera finche' copre il quadrato.
                    Item {
                        anchors.fill: parent
                        rotation: overlay.viewRotation
                        VideoOutput {
                            id: viewfinder
                            readonly property real cover: (contentRect.width > 0 && contentRect.height > 0)
                                ? Math.max(width / contentRect.width, height / contentRect.height) : 1
                            anchors.fill: parent
                            source: camera
                            fillMode: VideoOutput.PreserveAspectFit
                            transform: Scale {
                                origin.x: viewfinder.width / 2
                                origin.y: viewfinder.height / 2
                                xScale: overlay.frontCamera ? -viewfinder.cover : viewfinder.cover
                                yScale: viewfinder.cover
                            }
                        }
                    }
                }
            }
        }

        // Anteprima: il player nasce a ogni Play e muore alla fine (niente seek, che sul
        // decoder droid puo' bloccare l'app: vedi MessageVideo).
        Loader {
            anchors.fill: parent
            active: overlay.phase === "ready" && overlay.playing
            sourceComponent: Component {
                Video {
                    source: overlay.notePath !== "" ? "file://" + overlay.notePath : ""
                    autoPlay: true
                    fillMode: VideoOutput.PreserveAspectCrop
                    onStopped: overlay.playing = false
                    onErrorChanged: {
                        if (error !== MediaPlayer.NoError) {
                            console.warn("[VIDEONOTE] player", error, errorString);
                            overlay.playing = false;
                        }
                    }
                }
            }
        }
        Image {
            anchors.fill: parent
            visible: overlay.phase === "ready" && !overlay.playing
            source: overlay.phase === "ready" ? "file://" + videoTranscoder.videoNoteThumbnailPath(overlay.notePath) : ""
            fillMode: Image.PreserveAspectCrop
            cache: false
        }

        // Maschera: un anello del colore di fondo lascia scoperto solo il cerchio.
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * 1.5 + 2
            height: width
            radius: width / 2
            color: "transparent"
            border.width: parent.width / 4 + 1
            border.color: overlay.backgroundColor
        }
    }

    BusyIndicator {
        anchors.centerIn: circle
        size: BusyIndicatorSize.Large
        running: overlay.phase === "starting" || overlay.phase === "stopping" || overlay.phase === "converting"
    }

    Label {
        id: timeLabel
        anchors { top: circle.bottom; topMargin: Theme.paddingLarge * 1.5; horizontalCenter: parent.horizontalCenter }
        text: {
            var total = Math.floor(overlay.seconds);
            return Math.floor(total / 60) + ":" + (total % 60 < 10 ? "0" : "") + (total % 60);
        }
        color: overlay.barbara ? BarbaraTheme.ink : Theme.primaryColor
        font.pixelSize: Theme.fontSizeLarge
    }

    // Il pallino della registrazione. ⛔ Non e' solo estetica: senza un'animazione continua
    // la finestra si ridisegnava a raffiche, con pause fino a mezzo secondo (POCO).
    Rectangle {
        visible: cameraLoader.needed
        anchors { right: timeLabel.left; rightMargin: Theme.paddingLarge; verticalCenter: timeLabel.verticalCenter }
        width: Theme.paddingLarge
        height: width
        radius: width / 2
        color: "#e53935"
        SequentialAnimation on opacity {
            running: cameraLoader.needed
            loops: Animation.Infinite
            NumberAnimation { to: 0.2; duration: 700 }
            NumberAnimation { to: 1.0; duration: 700 }
        }
    }

    IconButton {
        visible: overlay.phase === "recording" || overlay.phase === "ready"
        anchors { left: timeLabel.right; leftMargin: Theme.paddingLarge; verticalCenter: timeLabel.verticalCenter }
        icon.source: "image://theme/icon-m-rotate-right"
        icon.color: overlay.barbara ? BarbaraTheme.ink : Theme.primaryColor
        onClicked: overlay.rotate()
    }

    // Stop mentre registra; poi Cestino, Play, Invia.
    Row {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.itemSizeMedium }
        spacing: Theme.itemSizeSmall

        Repeater {
            model: ["trash", "stop", "play", "send"]
            delegate: MouseArea {
                id: button
                readonly property bool main: modelData === "stop" || modelData === "send"
                visible: modelData === "stop" ? (overlay.phase === "starting" || overlay.phase === "recording" || overlay.phase === "stopping")
                       : modelData === "trash" ? overlay.phase !== "recording" && overlay.phase !== "stopping"
                       : overlay.phase === "ready"
                enabled: modelData !== "stop" || overlay.phase === "recording"
                opacity: enabled ? (pressed ? 0.6 : 1.0) : 0.4
                width: Theme.itemSizeLarge
                height: width
                onClicked: {
                    switch (modelData) {
                    case "stop": overlay.stop(); break
                    case "trash": overlay.discard(); break
                    case "play": overlay.playing = !overlay.playing; break
                    case "send": overlay.send(); break
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: modelData === "stop" || modelData === "trash" ? "#e53935"
                         : modelData === "send" ? (overlay.barbara ? BarbaraTheme.accent : Theme.highlightBackgroundColor)
                         : (overlay.barbara ? BarbaraTheme.glass : Theme.rgba(Theme.primaryColor, 0.2))
                }
                Rectangle {
                    visible: modelData === "stop"
                    anchors.centerIn: parent
                    width: Theme.iconSizeSmall
                    height: width
                    radius: Theme.paddingSmall / 2
                    color: "#ffffff"
                }
                Icon {
                    visible: modelData !== "stop"
                    anchors.centerIn: parent
                    width: Theme.iconSizeMedium
                    height: width
                    sourceSize: Qt.size(width, height)
                    source: modelData === "trash" ? "image://theme/icon-m-delete"
                          : modelData === "send" ? Qt.resolvedUrl("../../images/icon-m-send-plane.svg")
                          : overlay.playing ? "image://theme/icon-m-pause" : "image://theme/icon-m-play"
                    color: modelData === "play" ? (overlay.barbara ? BarbaraTheme.ink : Theme.primaryColor) : "#ffffff"
                }
            }
        }
    }
}
