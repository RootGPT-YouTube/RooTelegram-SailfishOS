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
pragma Singleton
import QtQuick 2.6
import Sailfish.Silica 1.0

// Colori delle scritte AL NEON (marchio «R∞Telegram» della home nei temi Neon e
// Classic; titoli e voci luminose del tema Neon), secondo Impostazioni > Aspetto:
//  - «Abilita NEON» (enabled): spento, niente aloni/bagliori/luci/sfarfallio; le
//    scritte restano piatte nel colore del neon (plainColor);
//  - «Colore del NEON segue il tema» (followsTheme): acceso = colore
//    d'evidenziazione dell'ambience; spento = colore scelto, uno per ambience
//    scura e uno per chiara (scelte dell'utente, 21/12/2026).
// Chi decide SE un elemento e' al neon resta il tema (Neon, Classic): qui
// c'e' solo COME lo e'.
QtObject {
    readonly property bool enabled: appSettings.brandNeonEnabled
    readonly property bool followsTheme: appSettings.brandNeonFollowsTheme
    readonly property bool lightAmbience: Theme.colorScheme === Theme.DarkOnLight
    readonly property color hue: followsTheme ? Theme.highlightColor
        : (lightAmbience ? appSettings.brandNeonColorLight : appSettings.brandNeonColorDark)
    // L'arancio scelto su ambience scura riproduce ESATTAMENTE il neon storico
    // del tema Neon (le tre tinte tarate a mano).
    readonly property bool classicOrange: !followsTheme && !lightAmbience
        && appSettings.brandNeonColorDark.toLowerCase() === "#ff9a3d"

    function mixColor(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t,
                       a.b + (b.b - a.b) * t, 1.0)
    }

    // Sfumature ricavate dal colore, come le tre dell'arancio:
    //  - ambience scura: nucleo quasi bianco appena tinto, bagliore stretto nel
    //    colore pieno, alone largo piu' cupo;
    //  - ambience chiara: su fondo bianco un nucleo chiaro sparirebbe ⇒ nucleo
    //    scurito, bagliore schiarito, alone nel colore pieno.
    readonly property color coreColor: classicOrange ? "#fff3e6"
        : lightAmbience ? Qt.darker(hue, 1.35) : mixColor(Qt.rgba(1, 1, 1, 1), hue, 0.15)
    readonly property color coreGlowColor: classicOrange ? "#ff9a3d"
        : lightAmbience ? mixColor(hue, Qt.rgba(1, 1, 1, 1), 0.45) : hue
    readonly property color haloColor: classicOrange ? "#e65000"
        : lightAmbience ? hue : Qt.darker(hue, 1.25)
    // Luce proiettata sullo sfondo dietro il marchio.
    readonly property color backglowColor: classicOrange ? Qt.rgba(1, 0.34, 0.0, 1) : hue
    readonly property real backglowAlpha: lightAmbience ? 0.30 : 0.45
    // Neon spento: testo pieno. Il colore dell'ambience e' gia' pensato per il
    // suo fondo; un colore scelto su fondo chiaro va scurito.
    readonly property color plainColor: (lightAmbience && !followsTheme) ? Qt.darker(hue, 1.3) : hue
    // Nucleo di un titolo al neon: col neon spento resta piatto, nel colore.
    readonly property color titleColor: enabled ? coreColor : plainColor
}
