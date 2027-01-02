#include "doctest.h"

#include "core/voice.h"

#include <algorithm>
#include <cmath>
#include <vector>

using namespace core;

namespace {

// Signal to noise in decibels after a round trip of a second of two tones.
float round_trip(float loud) {
    Adpcm state;
    double signal = 0, noise = 0;
    for (int f = 0; f < 25; f++) {
        float in[VOICE_FRAME], out[VOICE_FRAME];
        uint8_t packet[VOICE_BYTES];
        for (int i = 0; i < VOICE_FRAME; i++) {
            const float t = float(f * VOICE_FRAME + i) / VOICE_RATE;
            in[i] = loud * (0.7f * std::sin(6.2831853f * 220 * t) + 0.3f * std::sin(6.2831853f * 1300 * t));
        }
        voice_encode(in, state, packet);
        REQUIRE(voice_decode(packet, VOICE_BYTES, out));
        for (int i = 0; i < VOICE_FRAME && f; i++) { // the first one finds its step
            signal += in[i] * in[i];
            noise += (in[i] - out[i]) * (in[i] - out[i]);
        }
    }
    return float(10 * std::log10(signal / noise));
}

float level(const std::vector<float> &wave) {
    double sum = 0;
    for (size_t i = wave.size() / 4; i < wave.size(); i++) {
        sum += wave[i] * wave[i];
    }
    return float(std::sqrt(sum / (wave.size() - wave.size() / 4)));
}

} // namespace

TEST_CASE("a voice comes through the codec") {
    CHECK(round_trip(0.5f) > 24);
    CHECK(round_trip(0.03f) > 20);
}

TEST_CASE("each packet stands alone") {
    Adpcm state;
    float in[VOICE_FRAME], all[VOICE_FRAME], alone[VOICE_FRAME];
    uint8_t first[VOICE_BYTES], second[VOICE_BYTES];
    for (int i = 0; i < VOICE_FRAME; i++) {
        in[i] = 0.4f * std::sin(i * 0.1f);
    }
    voice_encode(in, state, first);
    voice_encode(in, state, second);
    REQUIRE(voice_decode(second, VOICE_BYTES, alone));
    REQUIRE(voice_decode(first, VOICE_BYTES, all));
    REQUIRE(voice_decode(second, VOICE_BYTES, all));
    for (int i = 0; i < VOICE_FRAME; i++) {
        CHECK(alone[i] == all[i]);
    }
}

TEST_CASE("what is no packet is refused") {
    uint8_t data[VOICE_BYTES] = {};
    float out[VOICE_FRAME];
    CHECK(voice_decode(data, VOICE_BYTES, out));
    CHECK_FALSE(voice_decode(data, VOICE_BYTES - 1, out));
    CHECK_FALSE(voice_decode(data, 0, out));
    data[2] = 89;
    CHECK_FALSE(voice_decode(data, VOICE_BYTES, out));
}

TEST_CASE("a microphone's rate is brought to the voice's") {
    for (float rate : {44100.0f, 48000.0f, 16000.0f}) {
        std::vector<float> in(size_t(rate), 0.0f), out, high;
        VoiceResampler a, b;
        for (size_t i = 0; i < in.size(); i++) {
            in[i] = 0.5f * std::sin(6.2831853f * 440 * i / rate);
        }
        for (size_t i = 0; i < in.size(); i += 441) { // in pieces
            a.push(in.data() + i, std::min<size_t>(441, in.size() - i), rate, out);
        }
        CHECK(std::abs(int(out.size()) - VOICE_RATE) <= 2);
        CHECK(level(out) == doctest::Approx(0.3536).epsilon(0.02));
        if (rate > 16000) { // would be heard as 4 kHz
            for (size_t i = 0; i < in.size(); i++) {
                in[i] = 0.5f * std::sin(6.2831853f * 12000 * i / rate);
            }
            b.push(in.data(), in.size(), rate, high);
            CHECK(level(high) < 0.04);
        }
    }
}
