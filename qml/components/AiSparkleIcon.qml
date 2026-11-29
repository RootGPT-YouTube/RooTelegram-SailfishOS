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

// 4.1 #6: icona del pulsante dell'Editor IA, disegnata sul modello di quella di
// Telegram per Android (non e' la loro immagine): «Ai» sottile con due stelline a
// quattro punte in alto a sinistra. Le stelline sono disegnate, non caratteri, cosi'
// non dipendono dai font del sistema.
Item {
    id: icon
    property color color: Theme.primaryColor
    // Altezza della «A»: tutto il resto si proporziona su questa.
    property real size: Theme.iconSizeSmall

    implicitWidth: size * 1.55
    implicitHeight: size * 1.25

    onColorChanged: sparkles.requestPaint()

    Canvas {
        id: sparkles
        x: 0
        y: 0
        width: icon.size * 0.62
        height: icon.size * 0.62
        onWidthChanged: requestPaint()
        // Stella a quattro punte con i lati incurvati verso l'interno.
        function star(ctx, cx, cy, r) {
            var k = r * 0.22;
            ctx.beginPath();
            ctx.moveTo(cx, cy - r);
            ctx.quadraticCurveTo(cx + k, cy - k, cx + r, cy);
            ctx.quadraticCurveTo(cx + k, cy + k, cx, cy + r);
            ctx.quadraticCurveTo(cx - k, cy + k, cx - r, cy);
            ctx.quadraticCurveTo(cx - k, cy - k, cx, cy - r);
            ctx.closePath();
            ctx.fill();
        }
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            ctx.fillStyle = icon.color;
            // La grande in basso a destra della coppia, la piccola in alto a sinistra.
            star(ctx, width * 0.62, height * 0.6, width * 0.36);
            star(ctx, width * 0.2, height * 0.2, width * 0.18);
        }
    }

    Label {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        text: "Ai"
        color: icon.color
        font.pixelSize: icon.size * 1.05
        font.weight: Font.Light
    }
}
