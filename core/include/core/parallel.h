#pragma once
#include <algorithm>
#include <functional>

namespace core {

// Calls do_part(i) for every i below parts, in any order and possibly at the same time, and returns when all are done.
// Empty: one after the other. The game hands its worker threads in here; the results are the same either way.
using Workers = std::function<void(int parts, const std::function<void(int)> &do_part)>;

// For work on many things of which none looks at another.
template <typename Each>
void for_each(const Workers &workers, int count, Each each) {
    constexpr int PART = 96; // fewer than two of these aren't worth waking anybody
    if (!workers || count < 2 * PART) {
        for (int i = 0; i < count; i++) each(i);
        return;
    }
    workers((count + PART - 1) / PART, [&](int part) {
        for (int i = part * PART; i < std::min(count, (part + 1) * PART); i++) each(i);
    });
}

} // namespace core
