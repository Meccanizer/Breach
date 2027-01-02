#include "voice_codec.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <vector>

using namespace godot;

PackedFloat32Array VoiceCodec::resample(const PackedVector2Array &frames, float rate) {
    std::vector<float> mono(frames.size()), made;
    for (int64_t i = 0; i < frames.size(); i++) {
        mono[i] = (frames[i].x + frames[i].y) * 0.5f;
    }
    resampler.push(mono.data(), mono.size(), rate, made);
    PackedFloat32Array out;
    out.resize(made.size());
    std::copy(made.begin(), made.end(), out.ptrw());
    return out;
}

PackedByteArray VoiceCodec::encode(const PackedFloat32Array &frame) {
    PackedByteArray out;
    if (frame.size() == core::VOICE_FRAME) {
        out.resize(core::VOICE_BYTES);
        core::voice_encode(frame.ptr(), state, out.ptrw());
    }
    return out;
}

PackedFloat32Array VoiceCodec::decode(const PackedByteArray &data) {
    PackedFloat32Array out;
    out.resize(core::VOICE_FRAME);
    if (!core::voice_decode(data.ptr(), size_t(data.size()), out.ptrw())) {
        out.clear();
    }
    return out;
}

void VoiceCodec::_bind_methods() {
    ClassDB::bind_method(D_METHOD("resample", "frames", "rate"), &VoiceCodec::resample);
    ClassDB::bind_method(D_METHOD("encode", "frame"), &VoiceCodec::encode);
    ClassDB::bind_static_method("VoiceCodec", D_METHOD("decode", "data"), &VoiceCodec::decode);
    ClassDB::bind_integer_constant(get_class_static(), "", "RATE", core::VOICE_RATE);
    ClassDB::bind_integer_constant(get_class_static(), "", "FRAME", core::VOICE_FRAME);
    ClassDB::bind_integer_constant(get_class_static(), "", "BYTES", core::VOICE_BYTES);
}
