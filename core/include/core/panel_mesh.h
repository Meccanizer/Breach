#pragma once
#include "core/panel_grid.h"

#include <vector>

namespace core {

// Covers the solid pieces with few blocks. Used for both the mesh and collision.
std::vector<Rect> solid_rects(const PanelGrid &g);

// The middle of the largest connected opening, in pieces from the lower-left corner. {0, 0} when nothing is open.
Vec2 largest_opening(const PanelGrid &g);

inline constexpr int LIGHT_TEXELS_PER_M = 16;

// Size of the panel's baked-light picture: front and back side by side, each with a one-texel border.
Cell lightmap_size(const PanelGrid &g);

// What has happened to a spot of the surface.
struct Wear {
    float clean = 1; // 0 is black with soot
    float bare = 0;  // 1 where the outer layer is gone and the core shows
};

struct MeshPart {
    std::vector<Vec3> pos, normal, tangent;
    std::vector<Vec2> uv;  // meters
    std::vector<Vec2> uv2; // place in the baked-light picture
    std::vector<Wear> wear;
    std::vector<int> index;
};

struct PanelMesh {
    MeshPart skin; // front and back
    MeshPart edge; // sides and broken edges
};

// Local space: x right, y up, z toward the front. The front face lies at z = 0, the back at -thickness.
// Whole stretches of wall are drawn as a few large rectangles. Only the pieces around holes and dents are drawn finely,
// with their outline smoothed and roughened so that no square blocks show.
PanelMesh build_mesh(const PanelGrid &g, Vec2 texture_offset = {});

// Whether anything has happened to it: pieces gone, dents or soot.
bool is_damaged(const PanelGrid &g);

// A corner post: an upright block with any convex outline, of which the grid is only the box around it. Its coats are what
// covers it, one for each look, with flat sides that stand upright or lie on top.
struct PostMesh {
    std::vector<MeshPart> coats; // what is left of each, where and with the texture and light it had
    MeshPart edge;               // broken edges
};
PostMesh build_post(const PanelGrid &g, const std::vector<MeshPart> &coats);

} // namespace core
