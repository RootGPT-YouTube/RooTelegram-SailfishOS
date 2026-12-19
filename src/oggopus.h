/*
    Copyright (C) 2026 RootGPT

    This file is part of RooTelegram.

    RooTelegram is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.
*/
#ifndef OGGOPUS_H
#define OGGOPUS_H

#include <string>

namespace OggOpus {

// Accoda a «base» l'audio di «segment» (due OGG/Opus registrati con le stesse
// impostazioni), senza ricodificare. Il risultato e' UN solo flusso logico: accostare
// i due file e basta darebbe un OGG concatenato, di cui molti client leggono solo la
// prima parte. Una coda di file tronca viene ignorata.
// false (e «out» vuoto) se uno dei due non e' un OGG/Opus valido o non ha audio.
bool append(const std::string &base, const std::string &segment, std::string &out);

}

#endif // OGGOPUS_H
