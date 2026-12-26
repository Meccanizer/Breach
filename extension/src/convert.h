#pragma once
#include "core/types.h"

#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

inline core::Vec3 to_core(const godot::Vector3 &v) { return {float(v.x), float(v.y), float(v.z)}; }
inline godot::Vector3 to_godot(const core::Vec3 &v) { return {v.x, v.y, v.z}; }
inline godot::Vector2 to_godot(const core::Vec2 &v) { return {v.x, v.y}; }
