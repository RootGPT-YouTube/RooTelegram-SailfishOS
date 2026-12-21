/*
    Copyright (C) 2026 RooTelegram contributors

    This file is part of RooTelegram.

    RooTelegram is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.
*/

// Header di pagina in stile NEON ARANCIONE (brand RooTelegram): alone arancione
// + nucleo chiaro, corsivo, font heading. Stesso linguaggio del titolo home,
// dell'header chat e della lista topic. Espone `text` (titolo) e `description`
// (sottotitolo opzionale). Drop-in al posto di un PageHeader.
//
// Con il tema SILICA (appSettings.useNeonTheme == false) il titolo torna allo
// stile header Silica nativo: niente alone/glow, colore highlight, non corsivo
// (resta allineato a destra, come gli header Silica).

import QtQuick 2.6
import QtGraphicalEffects 1.0
import Sailfish.Silica 1.0
import "."

PageHeader {
    id: neonHeader
    property string text: ""
    property string description: ""
    readonly property bool neon: appSettings.useNeonTheme
    // Barbara: stesso corsivo serif del Neon, ma inchiostro del tema e alone solo
    // con ambience scura.
    readonly property bool barbara: BarbaraTheme.active

    title: ""
    height: Theme.itemSizeLarge

    // Tema Neon con «Abilita NEON» acceso (Impostazioni > Aspetto): titolo al
    // neon nei colori di NeonStyle. Spento: titolo piatto nel colore del neon.
    readonly property bool neonLit: neon && NeonStyle.enabled

    // Alone largo: solo col neon acceso.
    Label {
        id: neonHalo
        visible: neonHeader.neonLit
        anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; bottom: parent.verticalCenter }
        width: Math.min(implicitWidth, neonHeader.width - 2 * Theme.horizontalPageMargin)
        horizontalAlignment: Text.AlignRight
        text: neonCore.text
        textFormat: Text.StyledText
        font.pixelSize: Theme.fontSizeLarge
        font.family: Theme.fontFamilyHeading
        font.italic: true
        truncationMode: TruncationMode.Elide
        maximumLineCount: 1
        color: NeonStyle.haloColor
        layer.enabled: true
        layer.effect: Glow {
            color: NeonStyle.haloColor
            radius: 18
            samples: 37
            spread: 0.30
            transparentBorder: true
        }
    }
    // Nucleo: visibile in entrambi i temi, ma stile condizionale.
    Label {
        id: neonCore
        anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; bottom: parent.verticalCenter }
        width: Math.min(implicitWidth, neonHeader.width - 2 * Theme.horizontalPageMargin)
        horizontalAlignment: Text.AlignRight
        text: neonHeader.text
        textFormat: Text.StyledText
        font.pixelSize: Theme.fontSizeLarge
        font.family: neonHeader.barbara ? BarbaraTheme.fontFamilyTitle
                   : (neonHeader.neon ? Theme.fontFamilyHeading : Theme.fontFamily)
        font.italic: neonHeader.neon || (neonHeader.barbara && BarbaraTheme.titleItalic)
        font.bold: neonHeader.barbara && BarbaraTheme.titleBold
        truncationMode: TruncationMode.Elide
        maximumLineCount: 1
        color: neonHeader.barbara ? BarbaraTheme.ink
             : (neonHeader.neon ? NeonStyle.titleColor : Theme.highlightColor)
        // Alone: Neon col neon acceso, Barbara solo su ambience scura, Silica mai.
        layer.enabled: neonHeader.neonLit || (neonHeader.barbara && BarbaraTheme.glowTitles)
        layer.effect: Glow {
            color: neonHeader.barbara ? BarbaraTheme.accent : NeonStyle.coreGlowColor
            radius: neonHeader.barbara ? BarbaraTheme.glowRadius : 6
            samples: neonHeader.barbara ? BarbaraTheme.glowSamples : 13
            spread: neonHeader.barbara ? BarbaraTheme.glowSpread : 0.55
            transparentBorder: true
        }
    }
    Label {
        id: neonDesc
        visible: neonHeader.description !== ""
        anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; top: parent.verticalCenter; topMargin: Theme.paddingSmall / 2 }
        horizontalAlignment: Text.AlignRight
        text: neonHeader.description
        // Barbara: i sottotitoli sono metadati → monospace, inchiostro secondario.
        font.family: neonHeader.barbara ? BarbaraTheme.fontFamilyMono : Theme.fontFamily
        font.pixelSize: Theme.fontSizeSmall
        color: neonHeader.barbara ? BarbaraTheme.inkSecondary : Theme.secondaryColor
    }
}
