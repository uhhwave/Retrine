#pragma once
#include <stdlib.h>
#include <string.h>

enum { kDDCSectionSize = 5, kDDCNumbersPerRate = 64 * kDDCSectionSize };
typedef struct {
    double numbers[2][kDDCNumbersPerRate];
    int counts[2];
} SGDSPDDCTables;

// Import and engine loading must bound the same tables, including the unused rate.
static inline const char *SGDSPReadDDCTables(const char *text, SGDSPDDCTables *tables) {
    static const char *markers[] = {"SR_44100", "SR_48000"};
    const char *invalid = "Not a ViPER DDC file: it needs filters for SR_44100 and SR_48000, five numbers each";
    for (int s = 0; s < 2; s++) {
        const char *p = strstr(text, markers[s]);
        if (!p) return invalid;
        p += strlen(markers[s]);
        const char *to = strstr(p, "SR_");
        if (!to) to = p + strlen(p);
        int count = 0;
        while (p < to) {
            if (!strchr("0123456789+-.", *p)) {
                p++;
                continue;
            }
            char *end;
            double value = strtod(p, &end);
            if (end == p || end > to) {
                p++;
                continue;
            }
            if (count == kDDCNumbersPerRate) return "Too many DDC filters for one sample rate";
            tables->numbers[s][count++] = value;
            p = end;
        }
        if (!count || count % kDDCSectionSize) return invalid;
        tables->counts[s] = count / kDDCSectionSize;
    }
    return NULL;
}
