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
import QtMultimedia 5.6
import QtSensors 5.0
import Sailfish.Silica 1.0

// 4.1 #5: scattare una foto dall'app e allegarla, come la fotocamera del menu
// allegati di Telegram per Android. Scatto ⇒ anteprima ⇒ «Usa foto» (emette
// photoTaken(path) e chiude) o «Riprova». Lo scatto sta nella cache dell'app
// (rootelegramUtils.newCameraCapturePath), mai nella home.
Page {
    id: cameraPage
    allowedOrientations: Orientation.Portrait
    backNavigation: true

    signal photoTaken(string path)

    property string capturedPath: ""
    property bool frontCamera: false
    // Selfie: «Specchia» mostra e poi salva la foto rovesciata, come nel mirino.
    property bool mirrorShot: false
    property bool shotWasFront: false

    // Orientamento dello scatto, come l'app Fotocamera di Jolla (CaptureOverlay.qml,
    // writeMetaData): il motore (gst-droid) raddrizza la foto se gli si passa
    // sensore ± rotazione del telefono in camera.metaData.orientation. Ruotarla a mano
    // con il solo camera.orientation era sbagliato: sul POCO il sensore posteriore
    // dichiara 270 e la foto usciva a testa in giu' (29/11).
    property int pictureRotation: 0
    readonly property int captureOrientation: frontCamera
                                              ? (720 + camera.orientation - pictureRotation) % 360
                                              : (720 + camera.orientation + pictureRotation) % 360

    OrientationSensor {
        active: Qt.application.active && cameraPage.status === PageStatus.Active
        onReadingChanged: {
            switch (reading.orientation) {
            case OrientationReading.TopUp: cameraPage.pictureRotation = 0; break
            case OrientationReading.TopDown: cameraPage.pictureRotation = 180; break
            case OrientationReading.LeftUp: cameraPage.pictureRotation = 270; break
            case OrientationReading.RightUp: cameraPage.pictureRotation = 90; break
            default: break   // a faccia in su/giu': resta l'ultimo valore
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    Camera {
        id: camera
        position: cameraPage.frontCamera ? Camera.FrontFace : Camera.BackFace
        captureMode: Camera.CaptureStillImage
        focus.focusMode: Camera.FocusContinuous
        flash.mode: Camera.FlashOff
        metaData.orientation: cameraPage.captureOrientation
        imageCapture {
            onImageSaved: {
                cameraPage.shotWasFront = cameraPage.frontCamera;
                cameraPage.mirrorShot = false;
                cameraPage.capturedPath = path;
            }
            onCaptureFailed: {
                //: Fotocamera dell'app: lo scatto non e' riuscito
                appNotification.show(qsTr("The photo couldn't be taken: %1").arg(message));
            }
        }
        onError: {
            //: Fotocamera dell'app: la fotocamera non si apre (p.es. usata da un'altra app)
            appNotification.show(qsTr("The camera couldn't be opened: %1").arg(errorString));
        }
    }

    VideoOutput {
        id: viewfinder
        anchors.fill: parent
        source: camera
        fillMode: VideoOutput.PreserveAspectCrop
        // Sulle fotocamere frontali l'anteprima a specchio, come nell'app Fotocamera.
        transform: Scale {
            origin.x: viewfinder.width / 2
            xScale: cameraPage.frontCamera ? -1 : 1
        }
        visible: cameraPage.capturedPath === ""
        MouseArea {
            anchors.fill: parent
            onClicked: camera.searchAndLock()
        }
    }

    Image {
        anchors.fill: parent
        visible: cameraPage.capturedPath !== ""
        source: cameraPage.capturedPath !== "" ? "file://" + cameraPage.capturedPath : ""
        fillMode: Image.PreserveAspectFit
        autoTransform: true
        asynchronous: true
        mirror: cameraPage.mirrorShot
    }

    // Comandi in basso
    Item {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Theme.itemSizeExtraLarge + Theme.paddingLarge * 2

        Rectangle {
            anchors.fill: parent
            color: Theme.rgba("#000000", 0.45)
        }

        // Scatto
        Row {
            visible: cameraPage.capturedPath === ""
            anchors.centerIn: parent
            spacing: Theme.paddingLarge * 3

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon.source: "image://theme/icon-m-cancel"
                onClicked: pageStack.pop()
            }
            // Pulsante di scatto: cerchio bianco
            MouseArea {
                id: shutter
                width: Theme.itemSizeLarge
                height: width
                anchors.verticalCenter: parent.verticalCenter
                enabled: camera.imageCapture.ready
                onClicked: camera.imageCapture.captureToLocation(rootelegramUtils.newCameraCapturePath())
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    border.width: Theme.paddingSmall
                    border.color: "white"
                    opacity: shutter.enabled ? 1 : 0.4
                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width - 3 * Theme.paddingSmall
                        height: width
                        radius: width / 2
                        color: shutter.pressed ? Theme.highlightColor : "white"
                    }
                }
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon.source: "image://theme/icon-m-sync"
                visible: QtMultimedia.availableCameras.length > 1
                onClicked: cameraPage.frontCamera = !cameraPage.frontCamera
            }
        }

        // Anteprima dello scatto: i pulsanti si dividono la larghezza (con la larghezza
        // standard di Silica, tre pulsanti uscivano dai bordi dello schermo).
        Row {
            id: previewButtons
            visible: cameraPage.capturedPath !== ""
            anchors.centerIn: parent
            spacing: Theme.paddingMedium
            readonly property int count: cameraPage.shotWasFront ? 3 : 2
            readonly property real buttonWidth: (cameraPage.width - 2 * Theme.horizontalPageMargin - (count - 1) * spacing) / count

            Button {
                width: previewButtons.buttonWidth
                visible: cameraPage.shotWasFront
                icon.source: "image://theme/icon-m-flip"
                //: Fotocamera dell'app: rovescia il selfie come allo specchio
                text: qsTr("Mirror")
                highlighted: cameraPage.mirrorShot
                onClicked: cameraPage.mirrorShot = !cameraPage.mirrorShot
            }
            Button {
                width: previewButtons.buttonWidth
                //: Fotocamera dell'app: scarta lo scatto e torna al mirino
                text: qsTr("Retake")
                onClicked: cameraPage.capturedPath = ""
            }
            Button {
                width: previewButtons.buttonWidth
                //: Fotocamera dell'app: allega lo scatto al messaggio
                text: qsTr("Use photo")
                onClicked: {
                    var path = cameraPage.capturedPath;
                    if (cameraPage.mirrorShot && !rootelegramUtils.mirrorCameraCapture(path)) {
                        //: Fotocamera dell'app: non si e' potuto specchiare il selfie
                        appNotification.show(qsTr("The photo couldn't be mirrored."));
                        return;
                    }
                    cameraPage.photoTaken(path);
                    pageStack.pop();
                }
            }
        }
    }
}
