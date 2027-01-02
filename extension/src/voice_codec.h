#pragma once
#include "core/voice.h"

#include <godot_cpp/classes/ref_counted.hpp>

// Microphone sound to packets and back. The codec is in core/voice.h.
class VoiceCodec : public godot::RefCounted {
    GDCLASS(VoiceCodec, godot::RefCounted)

public:
    godot::PackedFloat32Array resample(const godot::PackedVector2Array &frames, float rate); // to mono at RATE
    godot::PackedByteArray encode(const godot::PackedFloat32Array &frame); // empty unless it has FRAME samples
    static godot::PackedFloat32Array decode(const godot::PackedByteArray &data); // empty unless it is a packet

protected:
    static void _bind_methods();

private:
    core::VoiceResampler resampler;
    core::Adpcm state;
};
