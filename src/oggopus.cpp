/*
    Copyright (C) 2026 RootGPT

    This file is part of RooTelegram.

    RooTelegram is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.
*/

// Formato: RFC 3533 (pagine Ogg) e RFC 7845 (Opus in Ogg).

#include "oggopus.h"

#include <cstdint>
#include <vector>

namespace {

const size_t HEADER_SIZE = 27;
const uint8_t FLAG_FIRST = 0x02;
const uint8_t FLAG_LAST = 0x04;

uint64_t readLe(const std::string &data, size_t offset, int bytes)
{
    uint64_t value = 0;
    for (int i = bytes - 1; i >= 0; i--) {
        value = (value << 8) | (uint8_t)data[offset + i];
    }
    return value;
}

void writeLe(std::string &data, size_t offset, int bytes, uint64_t value)
{
    for (int i = 0; i < bytes; i++) {
        data[offset + i] = (char)(uint8_t)(value >> (8 * i));
    }
}

uint32_t checksum(const std::string &page)
{
    uint32_t crc = 0;
    for (size_t i = 0; i < page.size(); i++) {
        crc ^= (uint32_t)(uint8_t)page[i] << 24;
        for (int bit = 0; bit < 8; bit++) {
            crc = (crc & 0x80000000u) ? (crc << 1) ^ 0x04c11db7u : crc << 1;
        }
    }
    return crc;
}

// Durata di un pacchetto Opus in campioni a 48 kHz (RFC 6716, 3.1).
int packetSamples(const std::string &packet)
{
    if (packet.empty()) {
        return 0;
    }
    const uint8_t toc = (uint8_t)packet[0];
    const int config = toc >> 3;
    int frame;
    if (config < 12) {
        const int sizes[] = { 480, 960, 1920, 2880 };
        frame = sizes[config & 3];
    } else if (config < 16) {
        frame = (config & 1) ? 960 : 480;
    } else {
        frame = 120 << (config & 3);
    }
    switch (toc & 3) {
    case 0: return frame;
    case 1:
    case 2: return frame * 2;
    default: return packet.size() > 1 ? frame * ((uint8_t)packet[1] & 0x3f) : 0;
    }
}

struct Stream
{
    uint32_t serial = 0;
    std::string head;                // pacchetto OpusHead
    std::vector<std::string> header; // pagine di OpusHead e OpusTags
    std::vector<std::string> audio;
    int64_t samples = 0;             // durata piena dei pacchetti, senza il taglio finale
};

bool parse(const std::string &data, Stream &stream)
{
    size_t offset = 0;
    int packets = 0;
    std::string packet;
    while (offset + HEADER_SIZE <= data.size() && data.compare(offset, 4, "OggS") == 0) {
        const size_t segments = (uint8_t)data[offset + 26];
        const size_t body = offset + HEADER_SIZE + segments;
        if (body > data.size()) {
            break;
        }
        size_t bodySize = 0;
        for (size_t i = 0; i < segments; i++) {
            bodySize += (uint8_t)data[offset + HEADER_SIZE + i];
        }
        if (body + bodySize > data.size()) {
            break;
        }
        const uint32_t serial = (uint32_t)readLe(data, offset + 14, 4);
        if (offset == 0) {
            stream.serial = serial;
        } else if (serial != stream.serial) {
            return false;
        }

        const bool isHeader = packets < 2;
        size_t position = body;
        for (size_t i = 0; i < segments; i++) {
            const size_t size = (uint8_t)data[offset + HEADER_SIZE + i];
            packet.append(data, position, size);
            position += size;
            if (size < 255) {
                if (packets == 0) {
                    stream.head = packet;
                } else if (packets >= 2) {
                    stream.samples += packetSamples(packet);
                }
                packets++;
                packet.clear();
            }
        }
        (isHeader ? stream.header : stream.audio).push_back(data.substr(offset, body + bodySize - offset));
        offset = body + bodySize;
    }
    return stream.head.size() >= 19 && stream.head.compare(0, 8, "OpusHead") == 0
            && packets > 2 && !stream.audio.empty() && stream.samples > 0;
}

}

bool OggOpus::append(const std::string &base, const std::string &segment, std::string &out)
{
    out.clear();
    Stream first;
    Stream second;
    // Byte 9 di OpusHead: numero di canali.
    if (!parse(base, first) || !parse(segment, second) || first.head[9] != second.head[9]) {
        return false;
    }

    std::vector<std::string> pages(first.header);
    pages.insert(pages.end(), first.audio.begin(), first.audio.end());
    // L'ultima pagina puo' dichiarare meno campioni di quanti ne contiene (taglio del
    // riempimento): vale solo a fine flusso, e qui non e' piu' la fine.
    writeLe(pages.back(), 6, 8, (uint64_t)first.samples);
    for (std::string page : second.audio) {
        const uint64_t granule = readLe(page, 6, 8);
        if (granule != UINT64_MAX) { // -1: nessun pacchetto finisce in questa pagina
            writeLe(page, 6, 8, granule + (uint64_t)first.samples);
        }
        pages.push_back(page);
    }

    out.reserve(base.size() + segment.size());
    for (size_t i = 0; i < pages.size(); i++) {
        std::string &page = pages[i];
        uint8_t flags = (uint8_t)page[5] & ~(FLAG_FIRST | FLAG_LAST);
        if (i == 0) {
            flags |= FLAG_FIRST;
        }
        if (i == pages.size() - 1) {
            flags |= FLAG_LAST;
        }
        page[5] = (char)flags;
        writeLe(page, 14, 4, first.serial);
        writeLe(page, 18, 4, i);
        writeLe(page, 22, 4, 0);
        writeLe(page, 22, 4, checksum(page));
        out += page;
    }
    return true;
}
