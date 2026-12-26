#import "SGSingCache.h"
#import "SGSingSeparator.h"

typedef struct {
    SGSingSong *song;
    double seconds;
    unsigned serial;
} SGSingPlace;
enum { kSGSingMostPlaces = 4 };

typedef struct SGSingMasks SGSingMasks;
SGSingMasks *SGSingMasksCreate(void);
void SGSingMasksDestroy(SGSingMasks *masks);
void SGSingMasksReset(SGSingMasks *masks);
int SGSingMasksTake(SGSingMasks *masks, const float *left, const float *right, int length, int64_t at, const SGSingPlace *places, int count);
enum { kSGSingHeardNothing, kSGSingHeardLittle, kSGSingHeardPlace };
int SGSingMasksHeard(const SGSingMasks *masks);
const float *SGSingMasksPart(SGSingMasks *masks, int part, int channel);
void SGSingMasksBegin(SGSingMasks *masks, const float *left, const float *right, int64_t at, int from, int to, const SGSingPlace *places, int count, int parts, bool open);
void SGSingMasksAdd(SGSingMasks *masks, int part, const float *left, const float *right);
void SGSingMasksKeep(SGSingMasks *masks);
