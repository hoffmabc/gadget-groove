#import "AGTProtocol.h"
#include <string.h>

static uint8_t g_seq = 1;

static uint8_t nextSeq(void) {
    uint8_t s = g_seq++;
    while (g_seq == 0xF0 || g_seq == 0xF1 || g_seq == 0xF2) {
        g_seq++;
    }
    return s;
}

static size_t encodeVarint(uint32_t v, uint8_t *out) {
    size_t n = 0;
    while (v >= 0x80) {
        out[n++] = (uint8_t)((v & 0x7F) | 0x80);
        v >>= 7;
    }
    out[n++] = (uint8_t)v;
    return n;
}

static size_t buildAGTFrame(const uint8_t *payload, size_t plen, uint8_t *out) {
    uint8_t seq = nextSeq();
    uint32_t sum = 0x02 + 0x00;
    for (size_t i = 0; i < plen; i++) {
        sum += payload[i];
    }
    uint16_t csum = (uint16_t)(sum & 0xFFFF);

    size_t pos = 0;
    out[pos++] = 0xF0;
    out[pos++] = 0x02;
    out[pos++] = 0x00;
    out[pos++] = seq;

    for (size_t i = 0; i < plen; i++) {
        uint8_t b = payload[i];
        if (b == 0xF0 || b == 0xF1 || b == 0xF2) {
            out[pos++] = 0xF2;
            out[pos++] = (uint8_t)(b ^ 0xF2);
        } else {
            out[pos++] = b;
        }
    }

    uint8_t cs[2] = {
        (uint8_t)((csum >> 8) & 0xFF),
        (uint8_t)(csum & 0xFF)
    };
    for (int i = 0; i < 2; i++) {
        if (cs[i] == 0xF0 || cs[i] == 0xF1 || cs[i] == 0xF2) {
            out[pos++] = 0xF2;
            out[pos++] = (uint8_t)(cs[i] ^ 0xF2);
        } else {
            out[pos++] = cs[i];
        }
    }

    out[pos++] = 0xF1;
    return pos;
}

static const uint8_t PL_DISCOVER[] = {
    0x0a, 0x1d, 0x0a, 0x1b, 0x0a, 0x0f,
    'A','l','e','x','a','.','D','i','s','c','o','v','e','r','y',
    0x12, 0x08, 'D','i','s','c','o','v','e','r'
};

static const uint8_t PL_TIMER_ON[] = {
    0x0a, 0x3f, 0x0a, 0x29, 0x0a, 0x1a,
    'A','l','e','x','a','.','G','a','d','g','e','t','.','S','t','a','t','e','L','i','s','t','e','n','e','r',
    0x12, 0x0b, 'S','t','a','t','e','U','p','d','a','t','e',
    0x12, 0x12, 0x0a, 0x10, 0x0a, 0x06, 't','i','m','e','r','s', 0x12, 0x06, 'a','c','t','i','v','e'
};

static const uint8_t PL_TIMER_OFF[] = {
    0x0a, 0x40, 0x0a, 0x29, 0x0a, 0x1a,
    'A','l','e','x','a','.','G','a','d','g','e','t','.','S','t','a','t','e','L','i','s','t','e','n','e','r',
    0x12, 0x0b, 'S','t','a','t','e','U','p','d','a','t','e',
    0x12, 0x13, 0x0a, 0x11, 0x0a, 0x06, 't','i','m','e','r','s', 0x12, 0x07, 'c','l','e','a','r','e','d'
};

static const uint8_t PL_WAKEWORD_ON[] = {
    0x0a, 0x41, 0x0a, 0x29, 0x0a, 0x1a,
    'A','l','e','x','a','.','G','a','d','g','e','t','.','S','t','a','t','e','L','i','s','t','e','n','e','r',
    0x12, 0x0b, 'S','t','a','t','e','U','p','d','a','t','e',
    0x12, 0x14, 0x0a, 0x12, 0x0a, 0x08, 'w','a','k','e','w','o','r','d', 0x12, 0x06, 'a','c','t','i','v','e'
};

@implementation AGTProtocol

+ (NSData *)frameForPayload:(const uint8_t *)payload length:(size_t)length {
    uint8_t frame[512];
    if (length > 240) {
        length = 240;
    }
    size_t flen = buildAGTFrame(payload, length, frame);
    return [NSData dataWithBytes:frame length:flen];
}

+ (NSData *)discoverFrame {
    return [self frameForPayload:PL_DISCOVER length:sizeof(PL_DISCOVER)];
}

+ (NSData *)timerActiveFrame {
    return [self frameForPayload:PL_TIMER_ON length:sizeof(PL_TIMER_ON)];
}

+ (NSData *)timerClearedFrame {
    return [self frameForPayload:PL_TIMER_OFF length:sizeof(PL_TIMER_OFF)];
}

+ (NSData *)wakewordActiveFrame {
    return [self frameForPayload:PL_WAKEWORD_ON length:sizeof(PL_WAKEWORD_ON)];
}

+ (NSData *)wakewordClearedFrame {
    static const uint8_t payload[] = {
        0x0a, 0x42, 0x0a, 0x29,
        0x0a, 0x1a, 'A','l','e','x','a','.','G','a','d','g','e','t','.','S','t','a','t','e','L','i','s','t','e','n','e','r',
        0x12, 0x0b, 'S','t','a','t','e','U','p','d','a','t','e',
        0x12, 0x15, 0x0a, 0x13,
        0x0a, 0x08, 'w','a','k','e','w','o','r','d',
        0x12, 0x07, 'c','l','e','a','r','e','d'
    };
    return [self frameForPayload:payload length:sizeof(payload)];
}

+ (NSData *)tempoFrameWithBPM:(NSInteger)bpm {
    if (bpm < 0) bpm = 0;
    if (bpm > 250) bpm = 250;

    uint8_t vbuf[4];
    size_t vlen = encodeVarint((uint32_t)bpm, vbuf);

    // TempoData: field 1 varint value=bpm, field 2 varint startOffset=0
    uint8_t td[16];
    size_t tdlen = 0;
    td[tdlen++] = 0x08;
    memcpy(td + tdlen, vbuf, vlen);
    tdlen += vlen;
    td[tdlen++] = 0x10;
    td[tdlen++] = 0x00;

    // TempoPayload: field 1 varint playerOffset=0, field 2 bytes TempoData
    uint8_t tp[32];
    size_t tplen = 0;
    tp[tplen++] = 0x08;
    tp[tplen++] = 0x00;
    tp[tplen++] = 0x12;
    tp[tplen++] = (uint8_t)tdlen;
    memcpy(tp + tplen, td, tdlen);
    tplen += tdlen;

    // Header: ns="Alexa.Gadget.MusicData" (22), name="Tempo" (5)
    static const uint8_t hdr[] = {
        0x0a, 0x16,
        'A','l','e','x','a','.','G','a','d','g','e','t','.','M','u','s','i','c','D','a','t','a',
        0x12, 0x05, 'T','e','m','p','o'
    };

    uint8_t dir[128];
    size_t dlen = 0;
    dir[dlen++] = 0x0a;
    dir[dlen++] = (uint8_t)sizeof(hdr);
    memcpy(dir + dlen, hdr, sizeof(hdr));
    dlen += sizeof(hdr);
    dir[dlen++] = 0x12;
    dir[dlen++] = (uint8_t)tplen;
    memcpy(dir + dlen, tp, tplen);
    dlen += tplen;

    uint8_t out[160];
    size_t pos = 0;
    out[pos++] = 0x0a;
    out[pos++] = (uint8_t)dlen;
    memcpy(out + pos, dir, dlen);
    pos += dlen;

    return [self frameForPayload:out length:pos];
}

+ (NSData *)speechmarksFrameWithChunk:(NSUInteger)chunkIndex {
    static const char *chunks[4][4] = {
        { "p", "a", "t", "sil" },
        { "o", "k", "e", "sil" },
        { "a", "s", "u", "sil" },
        { "e", "t", "o", "sil" }
    };
    NSUInteger idx = chunkIndex % 4;
    uint32_t baseOff = (uint32_t)(idx * 800);
    uint32_t relOffs[4] = { 80, 280, 480, 720 };

    uint8_t sp[128];
    size_t splen = 0;
    if (baseOff > 0) {
        // field 1: playerOffsetInMilliseconds (omit when 0 per proto3)
        sp[splen++] = 0x08;
        splen += encodeVarint(baseOff, sp + splen);
    }

    for (int i = 0; i < 4; i++) {
        uint8_t sm[32];
        size_t smlen = 0;
        const char *v = chunks[idx][i];
        size_t vslen = strlen(v);
        sm[smlen++] = 0x0a;
        sm[smlen++] = (uint8_t)vslen;
        memcpy(sm + smlen, v, vslen);
        smlen += vslen;
        sm[smlen++] = 0x12;
        sm[smlen++] = 0x06;
        memcpy(sm + smlen, "VISEME", 6);
        smlen += 6;
        sm[smlen++] = 0x18;
        smlen += encodeVarint(baseOff + relOffs[i], sm + smlen);

        sp[splen++] = 0x12;
        sp[splen++] = (uint8_t)smlen;
        memcpy(sp + splen, sm, smlen);
        splen += smlen;
    }

    static const uint8_t hdr[] = {
        0x0a, 0x17,
        'A','l','e','x','a','.','G','a','d','g','e','t','.','S','p','e','e','c','h','D','a','t','a',
        0x12, 0x0b, 'S','p','e','e','c','h','m','a','r','k','s'
    };

    uint8_t dir[180];
    size_t dlen = 0;
    dir[dlen++] = 0x0a;
    dir[dlen++] = (uint8_t)sizeof(hdr);
    memcpy(dir + dlen, hdr, sizeof(hdr));
    dlen += sizeof(hdr);
    dir[dlen++] = 0x12;
    dlen += encodeVarint((uint32_t)splen, dir + dlen);
    memcpy(dir + dlen, sp, splen);
    dlen += splen;

    uint8_t out[200];
    size_t pos = 0;
    out[pos++] = 0x0a;
    pos += encodeVarint((uint32_t)dlen, out + pos);
    memcpy(out + pos, dir, dlen);
    pos += dlen;

    return [self frameForPayload:out length:pos];
}

+ (NSData *)singleVisemeFrame:(NSString *)viseme {
    // Exact Test 4 wire format: single VISEME directive, playerOffset omitted, startOffset=0
    const char *v = [viseme UTF8String];
    size_t vlen = strlen(v);
    uint8_t sm[32];
    size_t smlen = 0;
    sm[smlen++] = 0x0a;
    sm[smlen++] = (uint8_t)vlen;
    memcpy(sm + smlen, v, vlen);
    smlen += vlen;
    sm[smlen++] = 0x12;
    sm[smlen++] = 0x06;
    memcpy(sm + smlen, "VISEME", 6);
    smlen += 6;
    sm[smlen++] = 0x18;
    sm[smlen++] = 0x00;

    uint8_t sp[40];
    size_t splen = 0;
    sp[splen++] = 0x12;
    sp[splen++] = (uint8_t)smlen;
    memcpy(sp + splen, sm, smlen);
    splen += smlen;

    static const uint8_t hdr[] = {
        0x0a, 0x17,
        'A','l','e','x','a','.','G','a','d','g','e','t','.','S','p','e','e','c','h','D','a','t','a',
        0x12, 0x0b, 'S','p','e','e','c','h','m','a','r','k','s'
    };

    uint8_t dir[96];
    size_t dlen = 0;
    dir[dlen++] = 0x0a;
    dir[dlen++] = (uint8_t)sizeof(hdr);
    memcpy(dir + dlen, hdr, sizeof(hdr));
    dlen += sizeof(hdr);
    dir[dlen++] = 0x12;
    dir[dlen++] = (uint8_t)splen;
    memcpy(dir + dlen, sp, splen);
    dlen += splen;

    uint8_t out[112];
    size_t pos = 0;
    out[pos++] = 0x0a;
    out[pos++] = (uint8_t)dlen;
    memcpy(out + pos, dir, dlen);
    pos += dlen;

    return [self frameForPayload:out length:pos];
}

+ (NSData *)speechmarksTalkFrame {
    // Compact Speechmarks directive (4 visemes over ~800ms) kept <= 115 bytes
    // so the entire AGT frame fits cleanly inside RFCOMM MTU 123.
    static const char *visemes[4] = { "a", "sil", "o", "sil" };
    static const uint32_t offsets[4] = { 100, 350, 600, 900 };

    uint8_t sp[128];
    size_t splen = 0;
    // Omit playerOffsetInMilliSeconds=0 (proto3 default, matching real Echo)

    for (int i = 0; i < 4; i++) {
        uint8_t sm[32];
        size_t smlen = 0;
        size_t vslen = strlen(visemes[i]);
        // field 1: value (string)
        sm[smlen++] = 0x0a;
        sm[smlen++] = (uint8_t)vslen;
        memcpy(sm + smlen, visemes[i], vslen);
        smlen += vslen;
        // field 2: type = "VISEME" (real Echo casing)
        sm[smlen++] = 0x12;
        sm[smlen++] = 0x06;
        memcpy(sm + smlen, "VISEME", 6);
        smlen += 6;
        // field 3: startOffsetInMilliSeconds (varint)
        sm[smlen++] = 0x18;
        smlen += encodeVarint(offsets[i], sm + smlen);

        sp[splen++] = 0x12;
        sp[splen++] = (uint8_t)smlen;
        memcpy(sp + splen, sm, smlen);
        splen += smlen;
    }

    static const uint8_t hdr[] = {
        0x0a, 0x17,
        'A','l','e','x','a','.','G','a','d','g','e','t','.','S','p','e','e','c','h','D','a','t','a',
        0x12, 0x0b, 'S','p','e','e','c','h','m','a','r','k','s'
    };

    uint8_t dir[180];
    size_t dlen = 0;
    dir[dlen++] = 0x0a;
    dir[dlen++] = (uint8_t)sizeof(hdr);
    memcpy(dir + dlen, hdr, sizeof(hdr));
    dlen += sizeof(hdr);
    dir[dlen++] = 0x12;
    dlen += encodeVarint((uint32_t)splen, dir + dlen);
    memcpy(dir + dlen, sp, splen);
    dlen += splen;

    uint8_t out[200];
    size_t pos = 0;
    out[pos++] = 0x0a;
    pos += encodeVarint((uint32_t)dlen, out + pos);
    memcpy(out + pos, dir, dlen);
    pos += dlen;

    return [self frameForPayload:out length:pos];
}

@end
