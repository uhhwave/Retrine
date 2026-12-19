#import "Shared/ShaderPort/SGPortHost.h"
#import "Redesigned/Player/SGRSpectrum.h"

uint64_t SGRShaderSound(uint64_t previous, float bands[SGPortBands], float spectrum[128], float wave[256]) {
    _Static_assert(SGPortBands == SGRSpectrumBands, "Shader and player band counts must match");
    uint64_t generation = SGRSpectrumRead(bands);
    if (generation > previous && spectrum) {
        for (NSUInteger i = 0; i < 128; i++)
            spectrum[i] = fmaxf(0, (bands[i * SGRSpectrumBands / 128] + 60) / 60);
        float samples[SGRSpectrumWaveformSamples];
        SGRSpectrumReadWaveform(samples);
        for (NSUInteger i = 0; i < 256; i++) wave[i] = samples[i * SGRSpectrumWaveformSamples / 256];
    }
    return generation;
}
