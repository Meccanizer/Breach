#pragma once
#include "core/types.h"

// Every number that playtesting may change lives here.
namespace core::tuning {

inline constexpr float SMALL_PIECE = 0.0625f; // glass, wood, drywall
inline constexpr float LARGE_PIECE = 0.125f;  // brick, concrete
inline constexpr float SLAT = 0.03125f;       // blinds

inline constexpr Vec2 DOORWAY{1.0f, 2.1f}; // the least a blast opens; the ragged rim comes on top
inline constexpr Vec2 CRAWL_HOLE{1.0f, 1.0f};
inline constexpr float FLOOR_SNAP = 0.5f; // an opening this close to the bottom reaches it
inline constexpr float RAGGED = 0.26f;    // meters: how far the rim wanders out beyond that
// Slabs have no door axis. Use a square of the same area as the corresponding
// brick opening, then scale its radius and ragged edge together.
inline constexpr float SLAB_SCALE = 0.65f;
inline constexpr float SCORCH = 0.55f;    // meters around an opening that turn black

inline constexpr int BRICK_TOUGHNESS = 240; // hits wear a block down by the gun's wall_wear, and the ones beside it by half
inline constexpr float WEAKENED = 0.7f;     // blocks this far worn fall along with the one that breaks

inline constexpr float GLASS_HOLE = 1.6f;  // holes in glass are this much wider than in wood
inline constexpr float GLASS_HOLDS = 0.4f; // with less than this share of a pane left, the rest falls too
inline constexpr int DOOR_BREAK_PERCENT = 20; // with this share of a door leaf gone, wood or glass, the rest breaks too
inline constexpr float BUCKSHOT_BREACH_RADIUS = 0.30f; // meters on a soft wall at close range
inline constexpr float BUCKSHOT_BREACH_FULL = 2.0f;    // distance to the wall for the full radius
inline constexpr float BUCKSHOT_BREACH_END = 7.0f;     // beyond this, each pellet makes its ordinary hole

inline constexpr int MOST_DENTS = 160; // per wall; the oldest goes first
inline constexpr float BRICK_DENT = 0.06f; // meters, at most
inline constexpr float CONCRETE_DENT = 0.025f;

inline constexpr float PASS_DAMAGE = 0.5f; // share of damage kept after going through something
inline constexpr float PASS_SPEED = 0.7f;
inline constexpr float PASS_BLIND = 0.97f; // of both, through a blind
inline constexpr float PASS_BODY = 0.6f; // of both, through a person, for the guns that also go through brick
inline constexpr float BULLET_MAX_AGE = 1.5f; // seconds
inline constexpr float CURVE_PIECE = 2; // meters: a bullet that strays flies in straight pieces this long
inline constexpr float SPENT = 0.12f;         // a bullet this much slower than at the muzzle is gone


inline constexpr float SMOKE_THICK = 0.62f;     // one fresh puff hides 46% of what is right behind it, so it takes several to hide someone
inline constexpr float SMOKE_HIDES = 0.9f;      // when this much of the view is hidden, nobody can be seen through it
inline constexpr float SMOKE_SPREAD_TIME = 1.2f; // seconds until a puff has its full size
inline constexpr float SMOKE_FADE = 4.0f;       // seconds at the end of its life
inline constexpr float SMOKE_PRESSURE = 9.0f;   // m/s^2: how hard puffs push each other apart
inline constexpr float SMOKE_CUT = 0.5f;        // share of a puff one bullet blows away
inline constexpr float SMOKE_HEALS = 1.8f;      // seconds until it is whole again
inline constexpr float DUST_SINKS = 0.45f;      // m/s^2, against the air that holds it up
inline constexpr float DUST_HANGS = 0.8f;       // seconds it still billows before it begins to sink
inline constexpr float DUST_PRESSURE = 0.3f;    // of SMOKE_PRESSURE: it stays denser than smoke
inline constexpr float DUST_CUT = 0.06f;        // of SMOKE_CUT: a bullet raises more dust than it blows away

// What one shot raises from a wall or a thing. Explosions have their own, see World::blast_dust.
inline constexpr float SHOT_DUST_SIZE = 0.31f;  // meters: the cloud that lingers
inline constexpr float SHOT_DUST_THICK = 0.17f; // 0 to 1
inline constexpr float SHOT_DUST_LIFE = 1.9f;   // seconds
inline constexpr float SHOT_DUST_PUFFS = 0.17f;  // how thick the small quick clouds around it are
inline constexpr float HOLE_DUST_SIZE = 0.5f;  // more for a hole: times the root of its square meters
inline constexpr float HOLE_DUST_THICK = 0.7f;  // times its square meters
// Where dust hangs already, up to this much is added, so that firing on at one place hides it in the end.
inline constexpr float HEAP_DUST_SIZE = 0.3f;
inline constexpr float HEAP_DUST_THICK = 0.46f;
inline constexpr float HEAP_DUST_LIFE = 5.0f;
inline constexpr float DUST_HEAP = 3.5f;        // full clouds within reach at which it is all of that; higher takes more shots
inline constexpr float PELLET_DUST = 0.45f;     // one of many at once raises this share

// What a shot blows out of the barrel. BulletDef::smoke says how much; one or two magazines into one place hide it.
inline constexpr float GUN_SMOKE_DRAG = 5.0f;   // 1/s: it leaves fast and stands still soon
inline constexpr float GUN_SMOKE_NEAR = 1.6f, GUN_SMOKE_FAR = 3.0f; // meters from the muzzle where that is
inline constexpr float GUN_SMOKE_SIZE = 0.58f;  // meters once it has spread, and a little more for larger guns
inline constexpr float GUN_SMOKE_THICK = 0.5f;  // 0 to 1, for a rifle
inline constexpr float GUN_SMOKE_LIFE = 7.0f;   // seconds, up to two more
inline constexpr float GUN_SMOKE_GROWS = 1.4f;  // seconds until it has its full size
inline constexpr float GUN_SMOKE_RISES = 0.03f; // m/s^2
inline constexpr float GUN_SMOKE_PRESSURE = 0.25f; // of SMOKE_PRESSURE: it stays together where one fires
inline constexpr float GUN_SMOKE_CUT = 0.06f;   // of SMOKE_CUT: or each shot would clear away the smoke of the last
inline constexpr int GUN_PUFFS = 200;           // with more than this many in the air, they all fade sooner

inline constexpr float SKY_LIGHT = 0.42f;       // what smoke and dust get under the open sky, where no lamp is near
inline constexpr float SMOKE_BLAST = 9.0f;      // m/s next to an explosion
inline constexpr float BLAST_REACH = 4.5f;      // meters

inline constexpr float GRENADE_ARMS = 3.0f;     // meters it flies before it can go off
inline constexpr float GRENADE_MAX_AGE = 6.0f;  // seconds
inline constexpr float GRENADE_NEAR = 0.9f;     // meters: a wall this close to what it hit breaks too
inline constexpr int GRENADE_PUFFS = 14;

inline constexpr float CAN_FUSE = 1.0f;         // seconds until a thrown smoke can starts
inline constexpr float CAN_POURS = 2.4f;        // seconds
inline constexpr int CAN_PUFFS = 85;
inline constexpr float CAN_STAYS = 25;          // seconds until the empty can is taken away

inline constexpr float SOUND_PANE = 0.82f;      // openness through intact glass
inline constexpr float SOUND_NEAR = 0.25f, SOUND_WIDE = 0.85f, SOUND_OVER = 0.6f; // meters beside and above an obstruction where sound may get past
inline constexpr float SOUND_BENT = 0.82f, SOUND_BENT_FAR = 0.66f; // openness around its edge, and further around

inline constexpr float DOOR_OPEN = 1.75f; // radians: a door swings 100 degrees
inline constexpr float DOOR_SPEED = 4.5f; // radians per second, at most
inline constexpr float DOOR_FLUNG = 13.0f; // when it bursts open
inline constexpr float DOOR_CLOSE_UP = 3.0f, DOOR_FAR = 6.0f; // meters: a gun breaks doors fully up to here, and not at all from there
inline constexpr float DOOR_BURST = 900.0f; // joules on the wood around the lock
inline constexpr float LOCK_NEAR = 0.24f, LOCK_SHOT = 0.085f; // meters: how close to a padlock a blow has to land, and a bullet to pass
inline constexpr float LOCK_HARD = 3.0f;  // a blow does this many times as much to a lock as to its door
inline constexpr float BOARD_SNAPS = 150; // joules that break a plank across a door in two
inline constexpr float BOARD_HOLDS = 0.34f; // of its height has to be left all along, or it falls
inline constexpr float DOOR_EASE = 7.0f;  // higher stops it more suddenly at the end

} // namespace core::tuning

namespace core {

inline constexpr float TICK = 1.0f / 60.0f;

// Joules a thrown thing needs to break a wall of this kind. A full bottle at 6 m/s has about 14. Brick and concrete hold.
inline constexpr float STRIKE_GLASS = 3, STRIKE_DRYWALL = 60, STRIKE_WOOD = 140;

struct BulletDef {
    float speed;      // m/s
    float damage;
    float drop;       // m/s^2
    float drag;       // air drag: the speed falls to 37% after 1 / drag meters, in an exponential curve
    float full_to;    // full damage up to this many meters
    float half_at;    // half damage from here on
    int wall_wear;    // how fast it digs through brick, see BRICK_TOUGHNESS
    float hole;       // meters: radius of the hole it tears in wood and drywall; glass gives way further
    bool through_brick;
    int pellets = 1;   // that leave the barrel at once; damage is for each
    float spread = 0;  // meters they may be apart from the middle after 10 m, in a straight line
    float door = 0;    // how much of what holds a shut door each one breaks up close, hole or no hole; at 1 in all it bursts open
    float smoke = 1;   // from the muzzle, compared with a rifle
    bool bursts = false; // explodes at the first thing it hits
};

// Slow bullets lose their force early: those guns are for close up. Fast ones keep it across the whole map.
inline constexpr BulletDef PISTOL{250, 42, 10, 0.040f, 10, 24, 8, 0.040f, false, 1, 0, 0, 0.45f};        // M1911, .45
inline constexpr BulletDef SMG{290, 27, 10, 0.036f, 9, 20, 7, 0.035f, false, 1, 0, 0, 0.7f};            // UZI, 9 mm
inline constexpr BulletDef RIFLE{600, 44, 9, 0.022f, 25, 55, 20, 0.070f, false};                        // AKM, 7.62x39
inline constexpr BulletDef CARBINE{720, 37, 9, 0.018f, 30, 65, 18, 0.065f, false, 1, 0, 0, 0.85f};      // M4A1, 5.56
inline constexpr BulletDef SNIPER{1000, 125, 6, 0.006f, 80, 160, 120, 0.12f, true, 1, 0, 0, 2.4f};      // M24, .308
inline constexpr BulletDef SHOTGUN{280, 24.8f, 10, 0.048f, 5, 14, 14, 0.05f, false, 8, 0.40f, 0.2f, 2.4f}; // 870, buckshot
inline constexpr BulletDef GLOCK{320, 33, 10, 0.036f, 12, 28, 7, 0.035f, false, 1, 0, 0, 0.5f};         // 10 mm
inline constexpr BulletDef DEAGLE{400, 68, 9, 0.030f, 18, 40, 24, 0.070f, false, 1, 0, 0, 1.0f};        // .50 AE
inline constexpr BulletDef MP5{330, 28, 10, 0.034f, 12, 26, 8, 0.035f, false, 1, 0, 0, 0.7f};           // 9 mm
inline constexpr BulletDef DMR{850, 78, 7, 0.010f, 55, 120, 60, 0.09f, false, 1, 0, 0, 1.5f};           // SVD, 7.62x54R
inline constexpr BulletDef LMG{700, 36, 9, 0.020f, 30, 60, 26, 0.080f, false, 1, 0, 0, 1.3f};           // M249, 5.56
inline constexpr BulletDef LAUNCHER{60, 40, 10, 0.002f, 100, 200, 0, 0.04f, false, 1, 0, 0, 2.4f, true}; // M79, 40 mm grenade
inline constexpr BulletDef RPK{745, 44, 9, 0.019f, 30, 64, 24, 0.075f, false, 1, 0, 0, 1.25f};         // 7.62x39, a longer barrel than the AKM
inline constexpr BulletDef BIZON{340, 24, 10, 0.038f, 10, 22, 6, 0.035f, false, 1, 0, 0, 0.6f};         // PP-19, 9x18
inline constexpr BulletDef G36C{690, 35, 9, 0.019f, 26, 58, 17, 0.065f, false, 1, 0, 0, 0.9f};          // 5.56, short barrel
inline constexpr BulletDef GUNS[] = {PISTOL, SMG, RIFLE, CARBINE, SNIPER, SHOTGUN, GLOCK, DEAGLE, MP5, DMR, LMG, LAUNCHER, RPK, BIZON, G36C};
inline constexpr int GUN_COUNT = 15;
static_assert(sizeof(GUNS) / sizeof(GUNS[0]) == GUN_COUNT);

// Hitting with the bare hand or the butt of a gun.
struct BlowDef {
    float damage;
    float energy; // joules, for walls: see STRIKE_ above
    float door;   // share of what holds a shut door
    int kind;     // goes on after GUNS
};
inline constexpr BlowDef FIST{15, 75, 0.2f, GUN_COUNT};
inline constexpr BlowDef BUTT{35, 190, 0.34f, GUN_COUNT + 1};
inline constexpr BlowDef BLOWS[] = {FIST, BUTT};
inline constexpr int KIND_COUNT = GUN_COUNT + 2; // of everything that hurts, blasts aside
inline constexpr float BLOW_REACH = 2.0f;        // meters from the eye
inline constexpr float BLOW_HOLE_SCALE = 2.0f;   // wall and frame hole radius

} // namespace core
