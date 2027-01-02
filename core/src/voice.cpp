#include "core/voice.h"

#include <algorithm>
#include <cmath>

namespace core {
namespace {

constexpr int STEPS[89] = {7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88,
        97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963,
        1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484,
        7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767};
constexpr int TURNS[8] = {-1, -1, -1, -1, 2, 4, 6, 8};
constexpr float LOW_PASS = 7000; // hertz, just under half of VOICE_RATE

// What both ends do with one nibble.
void take(Adpcm &state, int nibble) {
    const int step = STEPS[state.index];
    int change = step >> 3;
    if (nibble & 4) {
        change += step;
    }
    if (nibble & 2) {
        change += step >> 1;
    }
    if (nibble & 1) {
        change += step >> 2;
    }
    state.predictor = std::clamp(state.predictor + (nibble & 8 ? -change : change), -32768, 32767);
    state.index = std::clamp(state.index + TURNS[nibble & 7], 0, 88);
}

} // namespace

void voice_encode(const float *in, Adpcm &state, uint8_t *out) {
    out[0] = uint8_t(state.predictor & 0xff);
    out[1] = uint8_t((state.predictor >> 8) & 0xff);
    out[2] = uint8_t(state.index);
    for (int i = 0; i < VOICE_FRAME; i++) {
        const float value = std::isfinite(in[i]) ? std::clamp(in[i], -1.0f, 1.0f) : 0.0f;
        int off = int(std::lround(value * 32767)) - state.predictor;
        int nibble = off < 0 ? 8 : 0;
        off = std::abs(off);
        int step = STEPS[state.index];
        for (int bit = 4; bit; bit >>= 1, step >>= 1) {
            if (off >= step) {
                nibble |= bit;
                off -= step;
            }
        }
        take(state, nibble);
        uint8_t &to = out[VOICE_HEAD + i / 2];
        to = i % 2 ? uint8_t(to | (nibble << 4)) : uint8_t(nibble);
    }
}

bool voice_decode(const uint8_t *data, size_t size, float *out) {
    if (size != size_t(VOICE_BYTES) || data[2] > 88) {
        return false;
    }
    Adpcm state;
    state.predictor = int16_t(data[0] | (data[1] << 8));
    state.index = data[2];
    for (int i = 0; i < VOICE_FRAME; i++) {
        take(state, (data[VOICE_HEAD + i / 2] >> (i % 2 * 4)) & 15);
        out[i] = state.predictor / 32768.0f;
    }
    return true;
}

float VoiceResampler::Biquad::run(float x) {
    const float y = b0 * x + z1;
    z1 = b1 * x - a1 * y + z2;
    z2 = b2 * x - a2 * y;
    return y;
}

void VoiceResampler::push(const float *in, size_t count, float from_rate, std::vector<float> &out) {
    if (!(from_rate >= 8000 && from_rate <= 384000)) {
        return;
    }
    if (from_rate != rate) {
        rate = from_rate;
        before = 0;
        at = 0;
        // two halves of a fourth order Butterworth filter
        const float q[2] = {0.5412f, 1.3066f};
        for (int i = 0; i < 2; i++) {
            low[i] = Biquad();
            if (from_rate <= VOICE_RATE) {
                continue;
            }
            const float turn = 6.2831853f * LOW_PASS / from_rate;
            const float alpha = std::sin(turn) / (2 * q[i]);
            const float cosine = std::cos(turn);
            low[i].b0 = (1 - cosine) / 2 / (1 + alpha);
            low[i].b1 = (1 - cosine) / (1 + alpha);
            low[i].b2 = low[i].b0;
            low[i].a1 = -2 * cosine / (1 + alpha);
            low[i].a2 = (1 - alpha) / (1 + alpha);
        }
    }
    const double step = double(from_rate) / VOICE_RATE;
    for (size_t i = 0; i < count; i++) {
        const float now = low[1].run(low[0].run(std::isfinite(in[i]) ? in[i] : 0.0f));
        for (; at < 1; at += step) {
            out.push_back(before + (now - before) * float(at));
        }
        at -= 1;
        before = now;
    }
}

} // namespace core
