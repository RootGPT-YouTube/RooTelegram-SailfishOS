.pragma library

// Contenuto del popup "Novità" mostrato una-tantum dopo ogni aggiornamento.
// >>> AGGIORNARE A OGNI RELEASE <<< (fa parte della pipeline /rilascia).
//
// - version:       deve combaciare con RT_APP_VERSION nel .pro.
// - changelogByLang: oggetto { "<codice lingua>": [ ...stringhe... ] }.
// - messageByLang:   oggetto { "<codice lingua>": "<messaggio>" }; "" = nessuno.
//
// Il testo NON passa da qsTr (i .pragma library non hanno contesto di
// traduzione): è scritto direttamente qui, una voce per lingua. Il dialog
// sceglie la lingua dell'app (codice a 2 lettere da Qt.locale()) tramite i
// getter qui sotto, con FALLBACK a "en" se quella lingua non è presente.
// Scrivi almeno "it" + "en"; le altre lingue sono opzionali (mostrano "en").

var version = "4.4";

var changelogByLang = {
    "it": [
        "Videochiamate: se la tua immagine appare storta o capovolta, il nuovo pulsante «ruota» la gira di 90° a ogni tocco, nella tua anteprima e per chi ti vede. La scelta resta salvata per ciascuna fotocamera e vale anche per le chiamate successive.",
        "Videochiamate: i pulsanti hanno un nuovo ordine e «Specchia» è separato dal cambio di fotocamera. Specchia riguarda solo la tua anteprima: chi ti vede non nota differenze. Il vivavoce è ora in alto a sinistra."
    ],
    "en": [
        "Video calls: if your picture shows up sideways or upside down, the new rotate button turns it by 90° with each tap, in your preview and for the person you are calling. The choice is remembered for each camera and applies to your next calls too.",
        "Video calls: the buttons have a new order, and mirroring is now separate from switching cameras. Mirroring only affects your own preview, not what the other person sees. The loudspeaker button is now at the top left."
    ]
};

// Vuoto: il messaggio del popup sta DOPO l'elenco, e la cosa da leggere per prima
// (il tema Classic, nella 4.0) e' gia' la prima voce dell'elenco (richiesta dell'utente).
var messageByLang = {
    "it": "",
    "en": "",
};

// Restituisce il changelog/messaggio per la lingua data (codice a 2 lettere),
// con fallback a "en". Usati dal WhatsNewDialog.
function changelogFor(lang) {
    return changelogByLang[lang] || changelogByLang["en"];
}

function messageFor(lang) {
    return (lang in messageByLang) ? messageByLang[lang] : messageByLang["en"];
}
