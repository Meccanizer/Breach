#pragma once
#include <cstddef>
#include <cstdint>
#include <vector>

// Voice chat sound: 16 kHz mono, sent as IMA ADPCM. Each packet starts with where the decoder stands, so a lost one
// costs only itself. 40 ms are 323 bytes, which is 64.6 kbit/s while somebody speaks.
namespace core {

constexpr int VOICE_RATE = 16000;
constexpr int VOICE_FRAME = 640; // samples, 40 ms
constexpr int VOICE_HEAD = 3; // bytes: the predicted sample and the step
constexpr int VOICE_BYTES = VOICE_HEAD + VOICE_FRAME / 2;

struct Adpcm {
    int predictor = 0;
    int index = 0;
};

// in: VOICE_FRAME samples from -1 to 1. out: VOICE_BYTES. state carries on from packet to packet.
void voice_encode(const float *in, Adpcm &state, uint8_t *out);
// out: VOICE_FRAME samples. False, and out untouched, when this is no packet.
bool voice_decode(const uint8_t *data, size_t size, float *out);

// Brings a microphone's rate down (or up) to VOICE_RATE, a piece at a time. Filters first what would fold back.
class VoiceResampler {
public:
    void push(const float *in, size_t count, float from_rate, std::vector<float> &out);

private:
    struct Biquad {
        float b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0, z1 = 0, z2 = 0;
        float run(float x);
    };
    Biquad low[2];
    float rate = 0;
    float before = 0; // the last filtered sample
    double at = 0; // of the next one to make, in input samples after before
};

} // namespace core
