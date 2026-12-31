// Pure C++20 High-Speed 1v4 Asymmetric Arena Referee & Simulator
// Mirrors work/station3d/scripts/{rules.gd, roles.gd, bots.gd} (Map v2.1 + 5 Playable Roles + 12-Grid Deploy)
// Build: g++ -O3 -std=c++20 -Wall -Wextra -o sim_arena.exe sim_arena.cpp

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <queue>
#include <sstream>
#include <string>
#include <vector>

namespace arena {

constexpr int W = 56;
constexpr int H = 42;
constexpr float PI_F = 3.14159265358979323846f;
constexpr float TAU_F = PI_F * 2.0f;

constexpr int WALL_NONE = 0;
constexpr int WALL_BOLLARD = 1;
constexpr int WALL_HALF = 2;
constexpr int WALL_HIGH = 3;

enum class HunterRole { WaveWarden = 0, Cerberus = 1 };
enum class SurvRole { Revenant = 0, Rockwall = 1, Knight = 2, BaseRunner = 3 };
enum class SurvState { Healthy, Injured, Downed, Carried, Chaired, Escaped, Eliminated };
enum class PalletState { Upright, Dropped, Broken };
enum class ActionType { None, Decode, Gate, Rescue, Heal, VaultWindow, VaultPallet, BreakPallet, PlantStaff, CastWave };

struct Vec2 { float x = 0.0f; float y = 0.0f; };
inline float dist2d(float ax, float ay, float bx, float by) {
    float dx = bx - ax, dy = by - ay;
    return std::sqrt(dx * dx + dy * dy);
}
inline float step_angle(float a, float b) {
    float d = std::fmod(b - a + PI_F, TAU_F);
    if (d < 0.0f) d += TAU_F;
    return d - PI_F;
}

struct Machine {
    std::string id;
    int tx = 0, ty = 0;
    float x = 0, y = 0;
    float progress = 0.0f;
    bool done = false;
    int workers = 0;
    float worker_rate = 0.0f;
};

struct Gate {
    std::string id;
    int tx = 0, ty = 0;
    float x = 0, y = 0;
    float progress = 0.0f;
    bool open = false;
};

struct Chair {
    std::string id;
    int tx = 0, ty = 0;
    float x = 0, y = 0;
    bool basement = false;
    int vault = 0; // 0=surface, 1=nw, 2=se
    int occupant = -1; // survivor index 0..3 or -1
};

struct Pallet {
    int id = 0;
    int tx = 0, ty = 0;
    float x = 0, y = 0;
    bool orient_ns = false;
    int tier = 1; // 0=unsafe, 1=mindgame, 2=safe
    PalletState state = PalletState::Upright;
};

struct WindowDef {
    int id = 0;
    int tx = 0, ty = 0;
    float x = 0, y = 0;
    bool orient_ns = false;
};

struct Projectile {
    float x, y, vx, vy, dist_left, hit_r;
    int level;
    std::array<bool, 4> hit{};
};

struct ZoneWave {
    bool is_gate = false;
    int target_idx = 0;
    float x = 0, y = 0, radius = 2.9f, t_left = 10.0f;
    bool tier2_regress = false;
};

struct BurstWave {
    float x = 0, y = 0, telegraph = 0.35f, inner_r = 2.6f, outer_r = 5.0f;
};

struct CerberusHead {
    float x = 0, y = 0, facing = 0, t_left = 5.0f;
};

struct NecroStaff {
    int owner = 0;
    int chair_idx = -1;
    int occupant = -1;
    float x = 0, y = 0, elapsed = 0.0f, t_left = 5.0f;
    bool indestructible = true;
};

struct Bastion {
    int owner = 0;
    float x = 0, y = 0, t_left = 6.0f;
    std::vector<int> riders;
};

struct Hunter {
    HunterRole role = HunterRole::WaveWarden;
    float x = 27.5f, y = 8.5f, facing = -PI_F * 0.5f;
    float base_speed = 4.65f, basic_damage = 1.0f, hit_recovery = 3.5f;
    float recovery = 0.0f, stun_t = 0.0f;
    int carrying = -1;
    ActionType action = ActionType::None;
    int action_target = -1;
    float action_prog = 0.0f, action_dur = 0.0f;
    float cast_aim = 0.0f;
    int cast_level = 3;
    Vec2 vault_dest{};
    float presence = 0.0f;
    int presence_tier = 0;
    float silence_t = 0.0f, unstoppable_t = 0.0f;
    int knight_slash_hits = 0;
    float knight_slash_t = 0.0f, knight_stun_immune_t = 0.0f;
    // Wave Warden
    float qi = 2.0f, qi_max = 2.0f, wave_cd = 0.0f, zone_wave_cd = 0.0f, burst_cd = 0.0f;
    // Cerberus
    float dash_cd = 0.0f, mark_prog = 0.0f, head_cd = 0.0f;
    int mark_target = -1;
};

struct Survivor {
    int id = 0;
    SurvRole role = SurvRole::BaseRunner;
    float x = 10.5f, y = 20.5f, facing = 0.0f;
    SurvState state = SurvState::Healthy;
    float hp = 2.0f;
    float decode_mul = 1.0f, presence_given_mul = 1.0f, heal_received_mul = 1.0f;
    float boost = 0.0f, invuln = 0.0f, bleedout = 240.0f, heal_progress = 0.0f;
    float chair_time = 0.0f;
    int chair_count = 0;
    bool chair_half_passed = false;
    int chair_idx = -1;
    ActionType action = ActionType::None;
    int action_target = -1;
    int action_aux = -1;
    float action_prog = 0.0f, action_dur = 0.0f;
    float cast_aim = 0.0f;
    int cast_level = 3;
    Vec2 vault_dest{};
    bool on_bastion = false;
    float zone_kb_cd = 0.0f;
    // Revenant
    bool burrowed = false;
    float burrow_t = 0.0f, burrow_cd = 0.0f, staff_cd = 0.0f, self_revive_prog = 0.0f;
    int burrow_charges = 0, staff_charges = 0, self_revive_stacks = 0;
    // Rockwall
    float stomp_charges = 0.0f, stomp_min_cd = 0.0f, bastion_cd = 0.0f;
    // Knight
    float stamina = 0.0f, shield_t = 0.0f, shield_cd = 0.0f, slash_cd = 0.0f;
};

struct Input {
    float mx = 0.0f, my = 0.0f, aim = 0.0f;
    bool has_aim = false, attack = false, interact = false;
    bool skill1 = false, skill2 = false, skill3 = false;
};

struct StaticMap {
    std::array<std::string, H> grid;
    std::vector<Machine> machines;
    std::vector<Gate> gates;
    std::vector<Chair> surface_chairs;
    std::vector<Chair> basement_chairs;
    std::vector<Pallet> pallets;
    std::vector<WindowDef> windows;

    static bool is_wall_char(char c) { return c == '#' || c == '=' || c == 'o'; }
    static int wall_tier_char(char c) {
        if (c == '#') return WALL_HIGH;
        if (c == '=') return WALL_HALF;
        if (c == 'o') return WALL_BOLLARD;
        return WALL_NONE;
    }
    static bool is_basement_nw(int tx, int ty) {
        if (tx >= 1 && tx <= 5 && ty >= 1 && ty <= 4) return true;
        return (tx == 6 && ty == 4) || (tx == 7 && ty == 4) || (tx == 7 && ty == 5);
    }
    static bool is_basement_se(int tx, int ty) {
        if (tx >= 50 && tx <= 54 && ty >= 37 && ty <= 40) return true;
        return (tx == 49 && ty == 37) || (tx == 48 && ty == 37) || (tx == 48 && ty == 36);
    }

    void rect(int x1, int y1, int x2, int y2, char ch) {
        for (int x = x1; x <= x2; ++x) { grid[y1][x] = ch; grid[y2][x] = ch; }
        for (int y = y1; y <= y2; ++y) { grid[y][x1] = ch; grid[y][x2] = ch; }
    }
    void line(int x1, int y1, int x2, int y2, char ch) {
        if (x1 == x2) {
            for (int y = std::min(y1, y2); y <= std::max(y1, y2); ++y) grid[y][x1] = ch;
        } else {
            for (int x = std::min(x1, x2); x <= std::max(x1, x2); ++x) grid[y1][x] = ch;
        }
    }

    char tile_at(int tx, int ty) const {
        if (tx < 0 || ty < 0 || tx >= W || ty >= H) return '#';
        return grid[ty][tx];
    }

    int trace_sight(float x1, float y1, float x2, float y2) const {
        float dx = x2 - x1, dy = y2 - y1;
        float d = std::sqrt(dx * dx + dy * dy);
        if (d < 1e-6f) return WALL_NONE;
        int steps = std::max(1, (int)std::ceil(d / 0.14f));
        int max_b = WALL_NONE;
        for (int i = 1; i < steps; ++i) {
            float t = (float)i / (float)steps;
            int tx = (int)std::floor(x1 + dx * t);
            int ty = (int)std::floor(y1 + dy * t);
            int wt = wall_tier_char(tile_at(tx, ty));
            if (wt >= WALL_HIGH) return WALL_HIGH;
            if (wt == WALL_HALF && max_b < WALL_HALF) max_b = WALL_HALF;
        }
        return max_b;
    }

    void build() {
        for (int y = 0; y < H; ++y) grid[y] = std::string(W, '.');
        for (int x = 0; x < W; ++x) { grid[0][x] = '#'; grid[H - 1][x] = '#'; }
        for (int y = 0; y < H; ++y) { grid[y][0] = '#'; grid[y][W - 1] = '#'; }

        // 1) strong_nw + NW Sunken VIP Basement
        rect(6, 6, 15, 13, '#');
        grid[6][9] = '.'; grid[6][7] = '.'; grid[10][15] = '.';
        grid[9][6] = 'W'; grid[6][12] = 'W'; grid[13][10] = 'W';
        line(9, 9, 10, 9, '='); line(12, 9, 13, 9, '='); line(13, 9, 13, 11, '=');
        grid[9][11] = 'P';
        line(17, 7, 17, 13, '#'); line(17, 7, 19, 7, '#'); grid[13][16] = 'P';
        line(8, 15, 13, 15, '#'); line(6, 15, 7, 15, '=');
        line(3, 6, 3, 10, '='); line(3, 10, 4, 10, '=');
        grid[4][10] = 'o'; line(12, 4, 15, 4, '#');
        line(1, 5, 6, 5, '#'); line(8, 1, 8, 5, '#'); line(6, 1, 6, 3, '#'); line(7, 1, 7, 3, '#');

        // 2) strong_se + SE Sunken VIP Basement
        rect(40, 28, 49, 35, '#');
        grid[35][46] = '.'; grid[35][48] = '.'; grid[31][40] = '.';
        grid[32][49] = 'W'; grid[35][43] = 'W'; grid[28][45] = 'W';
        line(42, 32, 43, 32, '='); line(42, 30, 42, 32, '='); line(45, 32, 46, 32, '=');
        grid[32][44] = 'P';
        line(38, 28, 38, 34, '#'); line(36, 34, 38, 34, '#'); grid[28][39] = 'P';
        line(42, 26, 47, 26, '#'); line(48, 26, 49, 26, '=');
        line(52, 31, 52, 34, '='); line(51, 31, 52, 31, '=');
        grid[37][45] = 'o';
        line(49, 36, 54, 36, '#'); line(47, 36, 47, 40, '#'); line(48, 38, 48, 40, '#'); line(49, 38, 49, 40, '#');

        // 3) mid_loop
        line(21, 15, 25, 15, '#'); line(21, 15, 21, 19, '#'); grid[17][21] = 'W';
        line(21, 21, 21, 23, '='); line(21, 23, 24, 23, '=');
        line(27, 15, 29, 15, '='); line(29, 15, 29, 16, '='); grid[15][26] = 'P';
        line(34, 15, 34, 19, '#'); line(34, 21, 34, 24, '#'); grid[20][34] = 'P';
        line(25, 26, 29, 26, '#'); grid[26][27] = 'W';
        line(31, 26, 33, 26, '='); grid[26][30] = 'P';
        line(24, 18, 25, 18, '='); line(29, 19, 29, 21, '=');
        grid[22][27] = 'o'; grid[18][29] = 'o'; grid[23][29] = 'o'; grid[16][35] = 'o'; grid[23][36] = 'o';

        // 4) east_loop
        line(37, 14, 37, 17, '#'); line(37, 19, 37, 23, '#'); line(37, 23, 39, 23, '#'); grid[18][37] = 'P';
        line(41, 15, 43, 15, '='); line(41, 15, 41, 16, '='); line(41, 18, 41, 20, '='); line(41, 20, 43, 20, '='); grid[17][41] = 'P';
        line(48, 14, 48, 20, '#'); line(48, 14, 51, 14, '#'); grid[17][48] = 'W';
        line(52, 16, 52, 20, '=');
        line(42, 23, 45, 23, '='); line(47, 23, 50, 23, '='); line(50, 22, 50, 23, '='); grid[23][46] = 'P';
        grid[15][45] = 'o'; grid[21][48] = 'o'; grid[24][43] = 'o';

        // 5) corner_w
        line(4, 19, 10, 19, '#'); line(4, 19, 4, 22, '#'); line(12, 19, 17, 19, '#'); line(17, 19, 17, 22, '#'); grid[19][11] = 'P';
        line(6, 17, 8, 17, '='); grid[17][15] = 'o';
        line(7, 22, 10, 22, '='); line(13, 22, 15, 22, '=');
        line(4, 25, 4, 29, '='); line(4, 29, 7, 29, '='); grid[27][4] = 'W';
        line(14, 25, 14, 26, '#'); line(14, 28, 14, 30, '#'); line(14, 30, 17, 30, '#'); grid[27][14] = 'P';
        line(18, 25, 18, 27, '='); grid[24][8] = 'o'; grid[28][10] = 'o';

        // 6) corner_ne
        line(38, 4, 38, 8, '#'); line(38, 4, 41, 4, '#'); grid[6][38] = 'W';
        line(41, 8, 43, 8, '='); line(45, 8, 47, 8, '='); line(47, 5, 47, 8, '='); grid[8][44] = 'P';
        line(44, 3, 48, 3, '=');
        line(51, 1, 51, 3, '#'); line(53, 3, 54, 3, '#'); grid[3][52] = 'P';
        grid[10][41] = 'o'; grid[5][50] = 'o';

        // 7) weak_north / weak_south
        line(21, 3, 21, 6, '#'); line(21, 3, 24, 3, '#');
        line(26, 5, 29, 5, '='); line(29, 5, 29, 7, '=');
        line(23, 9, 26, 9, '#'); line(23, 9, 23, 11, '#');
        line(31, 9, 34, 9, '='); line(34, 9, 34, 11, '=');
        line(31, 4, 35, 4, '#');
        line(26, 12, 27, 12, '='); line(29, 12, 30, 12, '='); grid[12][28] = 'P';
        grid[10][28] = 'o'; grid[12][32] = 'o'; grid[7][24] = 'o';

        line(1, 37, 3, 37, '#'); line(5, 37, 5, 40, '#'); grid[37][4] = 'P';
        line(7, 33, 10, 33, '='); line(7, 33, 7, 36, '=');
        line(13, 33, 15, 33, '#'); line(15, 33, 15, 37, '#');
        line(9, 39, 13, 39, '='); grid[35][10] = 'o';
        line(19, 37, 23, 37, '#'); line(19, 32, 19, 34, '#');
        line(22, 30, 25, 30, '='); line(22, 30, 22, 32, '=');
        grid[33][26] = 'o'; grid[33][28] = 'o'; grid[33][27] = 'P';
        line(31, 30, 35, 30, '#'); line(31, 30, 31, 35, '#'); line(31, 35, 34, 35, '#'); line(34, 37, 34, 40, '#');
        line(31, 38, 32, 38, '='); grid[36][34] = 'P';
        grid[30][28] = 'o'; grid[38][27] = 'o'; grid[36][24] = 'o'; grid[39][16] = 'o'; grid[29][36] = 'o';
        line(3, 14, 3, 16, '='); line(16, 2, 18, 2, '=');
        line(52, 24, 52, 27, '='); line(41, 38, 44, 38, '=');

        const std::pair<const char*, std::pair<int,int>> m_pts[] = {
            {"M1",{11,2}}, {"M2",{44,6}}, {"M3",{9,26}}, {"M4",{27,20}},
            {"M5",{45,17}}, {"M6",{11,35}}, {"M7",{34,32}}
        };
        for (auto& mp : m_pts) {
            grid[mp.second.second][mp.second.first] = 'M';
            machines.push_back({mp.first, mp.second.first, mp.second.second, mp.second.first + 0.5f, mp.second.second + 0.5f});
        }
        const std::pair<const char*, std::pair<int,int>> g_pts[] = {{"G1",{33,1}}, {"G2",{21,40}}};
        for (auto& gp : g_pts) {
            grid[gp.second.second][gp.second.first] = 'G';
            gates.push_back({gp.first, gp.second.first, gp.second.second, gp.second.first + 0.5f, gp.second.second + 0.5f});
        }
        const std::pair<const char*, std::pair<int,int>> c_pts[] = {
            {"C1",{3,12}}, {"C2",{18,4}}, {"C3",{28,7}}, {"C4",{49,7}}, {"C5",{11,24}},
            {"C6",{24,21}}, {"C7",{39,19}}, {"C8",{50,18}}, {"C9",{12,37}}, {"C10",{29,34}}
        };
        for (auto& cp : c_pts) {
            grid[cp.second.second][cp.second.first] = 'C';
            surface_chairs.push_back({cp.first, cp.second.first, cp.second.second, cp.second.first + 0.5f, cp.second.second + 0.5f, false, 0, -1});
        }
        const std::tuple<const char*, int, int, int> b_pts[] = {
            {"BN1",2,1,1}, {"BN2",4,1,1}, {"BN3",2,4,1}, {"BN4",4,4,1},
            {"BS1",51,37,2}, {"BS2",53,37,2}, {"BS3",51,40,2}, {"BS4",53,40,2}
        };
        for (auto& [id, bx, by, vlt] : b_pts) {
            grid[by][bx] = 'B';
            basement_chairs.push_back({id, bx, by, bx + 0.5f, by + 0.5f, true, vlt, -1});
        }
        for (int y = 0; y < H; ++y) {
            for (int x = 0; x < W; ++x) {
                char c = grid[y][x];
                if (c == 'W') {
                    bool ns = (y > 0 && y < H - 1 && is_wall_char(grid[y - 1][x]) && is_wall_char(grid[y + 1][x]));
                    windows.push_back({(int)windows.size(), x, y, x + 0.5f, y + 0.5f, ns});
                } else if (c == 'P') {
                    bool ns = (y > 0 && y < H - 1 && is_wall_char(grid[y - 1][x]) && is_wall_char(grid[y + 1][x]));
                    int t = 1;
                    if ((x == 16 && y == 13) || (x == 11 && y == 19) || (x == 39 && y == 28) || (x == 34 && y == 36)) t = 2;
                    else if ((x == 52 && y == 3) || (x == 4 && y == 37) || (x == 27 && y == 33)) t = 0;
                    pallets.push_back({(int)pallets.size(), x, y, x + 0.5f, y + 0.5f, ns, t, PalletState::Upright});
                }
            }
        }
    }
};

struct MatchState {
    const StaticMap* map = nullptr;
    int seed = 1;
    int active_basement = 1; // 1=nw, 2=se
    int tick = 0;
    float time = 0.0f;
    bool over = false;
    std::string result = "playing";
    std::string outcome_code = "";
    int machines_done = 0;
    bool gates_powered = false;
    int escaped = 0, eliminated = 0;
    int stat_hits = 0, stat_shocks = 0, stat_chairs = 0, stat_rescues = 0, stat_pallets = 0;

    std::vector<Machine> machines;
    std::vector<Gate> gates;
    std::vector<Chair> chairs;
    std::vector<Pallet> pallets;
    std::array<int, W * H> pallet_grid;

    Hunter hunter;
    std::array<Survivor, 4> survs;
    std::vector<Projectile> projectiles;
    std::vector<ZoneWave> zone_waves;
    std::vector<BurstWave> burst_waves;
    std::vector<CerberusHead> heads;
    std::vector<NecroStaff> staffs;
    std::vector<Bastion> bastions;

    bool is_basement_door_sealed(int tx, int ty) const {
        if (active_basement != 1 && tx == 7 && ty == 6) return true;
        if (active_basement != 2 && tx == 48 && ty == 35) return true;
        return false;
    }

    bool is_solid(int tx, int ty, bool ignore_windows = false) const {
        if (is_basement_door_sealed(tx, ty)) return true;
        char c = map->tile_at(tx, ty);
        if (StaticMap::is_wall_char(c) || c == 'M' || c == 'C' || c == 'B' || c == 'G') return true;
        if (c == 'W' && !ignore_windows) return true;
        if (c == 'P') {
            int pidx = pallet_grid[ty * W + tx];
            if (pidx >= 0 && pallets[pidx].state == PalletState::Dropped) return true;
        }
        return false;
    }

    bool can_stand(float x, float y, float r = 0.30f) const {
        if (x < 0.0f || y < 0.0f || x >= W || y >= H) return false;
        int x0 = (int)std::floor(x - r), x1 = (int)std::floor(x + r);
        int y0 = (int)std::floor(y - r), y1 = (int)std::floor(y + r);
        for (int ty = y0; ty <= y1; ++ty) {
            for (int tx = x0; tx <= x1; ++tx) {
                if (!is_solid(tx, ty)) continue;
                float cx = std::max((float)tx, std::min(x, (float)(tx + 1)));
                float cy = std::max((float)ty, std::min(y, (float)(ty + 1)));
                float dx = x - cx, dy = y - cy;
                if (dx * dx + dy * dy < r * r - 1e-6f) return false;
            }
        }
        return true;
    }

    Vec2 find_safe_pos(float tx, float ty, float r = 0.30f) const {
        if (can_stand(tx, ty, r)) return {tx, ty};
        static constexpr float rings[] = {0.35f, 0.70f, 1.05f, 1.45f, 1.90f, 2.50f, 3.20f};
        for (float rad : rings) {
            for (int k = 0; k < 16; ++k) {
                float ang = (float)k * (TAU_F / 16.0f);
                float cx = tx + std::cos(ang) * rad;
                float cy = ty + std::sin(ang) * rad;
                if (can_stand(cx, cy, r)) return {cx, cy};
            }
        }
        return {tx, ty};
    }

    bool can_body_stand_hunter(float nx, float ny) const {
        if (!can_stand(nx, ny, 0.30f)) return false;
        if (hunter.stun_t > 0.0f) return true;
        for (const auto& s : survs) {
            if ((s.state != SurvState::Healthy && s.state != SurvState::Injured) || s.invuln > 0.0f) continue;
            float nd = dist2d(nx, ny, s.x, s.y);
            if (nd < 0.60f && nd < dist2d(hunter.x, hunter.y, s.x, s.y) - 1e-4f) return false;
        }
        return true;
    }

    bool can_body_stand_surv(const Survivor& s, float nx, float ny) const {
        if (!can_stand(nx, ny, 0.30f)) return false;
        if ((s.state != SurvState::Healthy && s.state != SurvState::Injured) || s.invuln > 0.0f) return true;
        if (hunter.stun_t <= 0.0f) {
            float nd = dist2d(nx, ny, hunter.x, hunter.y);
            if (nd < 0.60f && nd < dist2d(s.x, s.y, hunter.x, hunter.y) - 1e-4f) return false;
        }
        for (const auto& hd : heads) {
            float nd = dist2d(nx, ny, hd.x, hd.y);
            if (nd < 0.60f && nd < dist2d(s.x, s.y, hd.x, hd.y) - 1e-4f) return false;
        }
        return true;
    }

    void add_presence(float raw) {
        if (raw <= 0.0f) return;
        hunter.presence = std::min(2500.0f, hunter.presence + raw);
        int nt = hunter.presence >= 2500.0f ? 2 : (hunter.presence >= 1000.0f ? 1 : 0);
        if (nt > hunter.presence_tier) {
            hunter.presence_tier = nt;
            if (hunter.role == HunterRole::WaveWarden) hunter.qi_max = 3.0f;
        }
    }

    bool apply_damage(Survivor& s, float amount, bool is_melee, bool is_aoe, bool allow_shock, bool& shielded_out) {
        shielded_out = false;
        if (s.state != SurvState::Healthy && s.state != SurvState::Injured) return false;
        if (s.invuln > 0.0f) return false;
        if ((is_melee || is_aoe) && s.on_bastion) return false;
        float dmg = amount;
        if (!is_aoe && s.shield_t > 0.0f) {
            dmg = 0.5f;
            s.shield_t = 0.0f;
            shielded_out = true;
        }
        bool shock = false;
        if (allow_shock && !shielded_out && s.action != ActionType::None) {
            shock = true;
            dmg = s.hp;
        }
        float actual = std::min(s.hp, std::max(0.0f, dmg));
        float after = std::round(std::max(0.0f, s.hp - actual) * 2.0f) * 0.5f;
        s.hp = after;
        s.heal_progress = 0.0f;
        float pbase = shock ? 500.0f : std::min(actual, 1.0f) * 500.0f;
        add_presence(pbase * s.presence_given_mul);
        if (after <= 0.001f) {
            s.hp = 0.0f;
            s.state = SurvState::Downed;
            s.action = ActionType::None;
            s.on_bastion = false;
            if (shock) stat_shocks++;
        } else {
            s.state = SurvState::Injured;
            s.boost = 1.8f;
            s.invuln = 1.1f;
        }
        return true;
    }
};

// 12-Grid (4x3) First/Second-Pick Area Deploy
struct GridDeploy {
    std::array<int, 4> surv_cells{};
    int hunter_cell = 5;
    Vec2 hunter_pos{};
    std::array<Vec2, 4> surv_pos{};
};

static bool is_spawn_legal(const StaticMap& m, int tx, int ty) {
    if (tx <= 1 || tx >= W - 2 || ty <= 1 || ty >= H - 2) return false;
    if (m.tile_at(tx, ty) != '.') return false;
    if (tx >= 6 && tx <= 15 && ty >= 6 && ty <= 13) return false;
    if (tx >= 40 && tx <= 49 && ty >= 28 && ty <= 35) return false;
    if (StaticMap::is_basement_nw(tx, ty) || StaticMap::is_basement_se(tx, ty)) return false;
    if ((tx >= 51 && ty <= 3) || (tx <= 5 && ty >= 37)) return false;
    int adj = 0;
    const int dx[4] = {1,-1,0,0}, dy[4] = {0,0,1,-1};
    for (int k = 0; k < 4; ++k) if (m.tile_at(tx + dx[k], ty + dy[k]) == '.') adj++;
    return adj >= 2;
}

static std::vector<Vec2> cell_candidates(const StaticMap& m, int cell) {
    int cx = (cell % 4) * 14, cy = (cell / 4) * 14;
    std::vector<Vec2> out;
    for (int ty = cy; ty < cy + 14; ++ty)
        for (int tx = cx; tx < cx + 14; ++tx)
            if (is_spawn_legal(m, tx, ty)) out.push_back({tx + 0.5f, ty + 0.5f});
    return out;
}

static GridDeploy pick_grid_deploy(const StaticMap& m, int seed) {
    GridDeploy gd;
    static const int pools[4][3] = {{0,4,8},{1,5,9},{2,6,10},{3,7,11}};
    uint32_t h = (uint32_t)(std::abs(seed) * 2654435761u);
    for (int i = 0; i < 4; ++i) {
        const int* pl = pools[(i + (h % 4)) % 4];
        gd.surv_cells[i] = pl[((h >> (i * 3)) & 3) % 3];
    }
    float ax = 0, ay = 0;
    for (int sc : gd.surv_cells) { ax += (float)(sc % 4); ay += (float)(sc / 4); }
    ax *= 0.25f; ay *= 0.25f;
    float best_sc = -1e9f;
    for (int c = 0; c < 12; ++c) {
        if (std::find(gd.surv_cells.begin(), gd.surv_cells.end(), c) != gd.surv_cells.end()) continue;
        float d = dist2d((float)(c % 4), (float)(c / 4), ax, ay);
        float cb = (c == 1 || c == 2 || c == 5 || c == 6 || c == 9 || c == 10) ? 0.45f : 0.0f;
        float sc = -std::abs(d - 1.15f) + cb + (float)(((seed * 31 + c * 17) % 11 + 11) % 11) * 0.03f;
        if (sc > best_sc) { best_sc = sc; gd.hunter_cell = c; }
    }
    auto hc = cell_candidates(m, gd.hunter_cell);
    gd.hunter_pos = hc[((std::abs(seed) * 7 + gd.hunter_cell * 13) % (int)hc.size())];
    for (int i = 0; i < 4; ++i) {
        auto sc = cell_candidates(m, gd.surv_cells[i]);
        Vec2 bp = sc[0]; float bs = -1e9f;
        for (size_t j = 0; j < sc.size(); ++j) {
            int st = m.trace_sight(gd.hunter_pos.x, gd.hunter_pos.y, sc[j].x, sc[j].y);
            float dh = dist2d(gd.hunter_pos.x, gd.hunter_pos.y, sc[j].x, sc[j].y);
            float score = (st >= WALL_HIGH ? 100.0f : (st == WALL_HALF ? 20.0f : -50.0f)) + std::min(dh, 26.0f);
            if (score > bs) { bs = score; bp = sc[j]; }
        }
        gd.surv_pos[i] = bp;
    }
    return gd;
}

static MatchState create_match(const StaticMap& m, int seed, HunterRole hrole, std::array<SurvRole, 4> sroles) {
    MatchState st;
    st.map = &m;
    st.seed = seed;
    st.active_basement = (std::abs(seed) % 2 == 0) ? 1 : 2;
    st.machines = m.machines;
    st.gates = m.gates;
    st.chairs = m.surface_chairs;
    for (const auto& bc : m.basement_chairs)
        if (bc.vault == st.active_basement) st.chairs.push_back(bc);
    st.pallets = m.pallets;
    st.pallet_grid.fill(-1);
    for (size_t i = 0; i < st.pallets.size(); ++i)
        st.pallet_grid[st.pallets[i].ty * W + st.pallets[i].tx] = (int)i;

    GridDeploy gd = pick_grid_deploy(m, seed);
    st.hunter.role = hrole;
    st.hunter.x = gd.hunter_pos.x;
    st.hunter.y = gd.hunter_pos.y;
    if (hrole == HunterRole::Cerberus) {
        st.hunter.basic_damage = 1.5f;
        st.hunter.hit_recovery = 3.8f;
    }
    for (int i = 0; i < 4; ++i) {
        auto& s = st.survs[i];
        s.id = i;
        s.role = sroles[i];
        s.x = gd.surv_pos[i].x;
        s.y = gd.surv_pos[i].y;
        if (s.role == SurvRole::Revenant) {
            s.decode_mul = 0.78f; s.presence_given_mul = 0.50f; s.heal_received_mul = 2.0f;
            s.burrow_charges = 2; s.staff_charges = 2;
        } else if (s.role == SurvRole::Rockwall) {
            s.decode_mul = 0.80f; s.stomp_charges = 2.0f;
        } else if (s.role == SurvRole::Knight) {
            s.decode_mul = 0.85f; s.stamina = 3.0f;
        }
    }
    return st;
}

static void step_match(MatchState& st, const Input& h_in, const std::array<Input, 4>& s_in, float dt) {
    if (st.over) return;
    st.tick++;
    st.time += dt;
    for (auto& m : st.machines) { m.workers = 0; m.worker_rate = 0.0f; }

    auto& reg = st.hunter;
    // --- Regulator ---
    reg.stun_t = std::max(0.0f, reg.stun_t - dt);
    reg.silence_t = std::max(0.0f, reg.silence_t - dt);
    reg.unstoppable_t = std::max(0.0f, reg.unstoppable_t - dt);
    reg.knight_stun_immune_t = std::max(0.0f, reg.knight_stun_immune_t - dt);
    if (reg.knight_slash_t > 0.0f) {
        reg.knight_slash_t = std::max(0.0f, reg.knight_slash_t - dt);
        if (reg.knight_slash_t <= 0.0f) reg.knight_slash_hits = 0;
    }
    reg.wave_cd = std::max(0.0f, reg.wave_cd - dt);
    reg.zone_wave_cd = std::max(0.0f, reg.zone_wave_cd - dt);
    reg.burst_cd = std::max(0.0f, reg.burst_cd - dt);
    reg.dash_cd = std::max(0.0f, reg.dash_cd - dt);
    reg.head_cd = std::max(0.0f, reg.head_cd - dt);
    if (reg.role == HunterRole::WaveWarden) reg.qi = std::min(reg.qi_max, reg.qi + dt / 9.0f);
    if (reg.role == HunterRole::Cerberus && reg.mark_target >= 0) {
        auto& mt = st.survs[reg.mark_target];
        if ((mt.state != SurvState::Healthy && mt.state != SurvState::Injured) ||
            dist2d(reg.x, reg.y, mt.x, mt.y) > 14.0f ||
            st.map->trace_sight(reg.x, reg.y, mt.x, mt.y) >= WALL_HIGH) {
            reg.mark_target = -1; reg.mark_prog = 0.0f;
        } else {
            float cap = reg.presence_tier >= 2 ? 1.5f : 2.4f;
            reg.mark_prog = std::min(cap, reg.mark_prog + dt);
        }
    }

    if (reg.recovery > 0.0f) {
        reg.recovery = std::max(0.0f, reg.recovery - dt);
    } else if (reg.action != ActionType::None) {
        reg.action_prog += dt;
        if (reg.action_prog >= reg.action_dur) {
            if (reg.action == ActionType::BreakPallet && reg.action_target >= 0)
                st.pallets[reg.action_target].state = PalletState::Broken;
            else if (reg.action == ActionType::VaultWindow) {
                reg.x = reg.vault_dest.x; reg.y = reg.vault_dest.y;
            } else if (reg.action == ActionType::CastWave) {
                bool lv5 = reg.cast_level >= 5;
                float spd = lv5 ? 16.5f : 13.5f;
                float mdist = lv5 ? 12.0f : 7.5f;
                float hr = lv5 ? 0.96f : 0.72f;
                reg.recovery = 1.05f;
                st.projectiles.push_back({reg.x + std::cos(reg.cast_aim) * 0.55f, reg.y + std::sin(reg.cast_aim) * 0.55f,
                    std::cos(reg.cast_aim) * spd, std::sin(reg.cast_aim) * spd, mdist, hr, lv5 ? 5 : 3, {}});
            }
            reg.action = ActionType::None;
        }
    } else {
        if (h_in.has_aim) reg.facing = h_in.aim;
        bool acted = false;
        if (h_in.interact) {
            if (reg.carrying >= 0) {
                for (size_t ci = 0; ci < st.chairs.size(); ++ci) {
                    auto& c = st.chairs[ci];
                    if (c.occupant < 0 && dist2d(reg.x, reg.y, c.x, c.y) <= 2.1f) {
                        auto& v = st.survs[reg.carrying];
                        reg.carrying = -1;
                        v.chair_count++;
                        st.stat_chairs++;
                        if (v.chair_half_passed || v.chair_count >= 3) {
                            v.chair_time = 60.0f; v.chair_half_passed = true; v.state = SurvState::Eliminated;
                            v.chair_idx = -1; st.eliminated++;
                        } else {
                            if (v.chair_count == 2) { v.chair_time = std::max(v.chair_time, 30.0f); v.chair_half_passed = true; }
                            v.state = SurvState::Chaired; v.chair_idx = (int)ci; v.x = c.x; v.y = c.y; c.occupant = v.id;
                        }
                        acted = true; break;
                    }
                }
            } else {
                for (auto& s : st.survs) {
                    if (s.state == SurvState::Downed && !s.burrowed && dist2d(reg.x, reg.y, s.x, s.y) <= 1.75f) {
                        s.state = SurvState::Carried; s.action = ActionType::None; reg.carrying = s.id; acted = true; break;
                    }
                }
                if (!acted) {
                    for (size_t pi = 0; pi < st.pallets.size(); ++pi) {
                        if (st.pallets[pi].state == PalletState::Dropped && dist2d(reg.x, reg.y, st.pallets[pi].x, st.pallets[pi].y) <= 1.55f) {
                            reg.action = ActionType::BreakPallet; reg.action_target = (int)pi; reg.action_prog = 0.0f; reg.action_dur = 2.0f;
                            acted = true; break;
                        }
                    }
                }
            }
        }
        // Hunter skills
        if (!acted && reg.carrying < 0 && reg.silence_t <= 0.0f) {
            if (reg.role == HunterRole::WaveWarden) {
                if (h_in.skill1 && reg.wave_cd <= 0.0f && reg.qi >= 1.0f) {
                    reg.qi -= 1.0f; reg.wave_cd = 1.8f;
                    reg.action = ActionType::CastWave; reg.action_prog = 0.0f; reg.action_dur = 0.38f;
                    reg.cast_aim = reg.facing; reg.cast_level = reg.presence_tier >= 2 ? 5 : 3;
                    acted = true;
                } else if (h_in.skill2 && reg.presence_tier >= 1 && reg.zone_wave_cd <= 0.0f) {
                    int best_m = -1; float best_sc = -1e9f;
                    for (size_t mi = 0; mi < st.machines.size(); ++mi) {
                        if (st.machines[mi].done) continue;
                        float sc = (st.machines[mi].workers > 0 ? 40.0f : 0.0f) - dist2d(reg.x, reg.y, st.machines[mi].x, st.machines[mi].y) * 0.5f;
                        if (sc > best_sc) { best_sc = sc; best_m = (int)mi; }
                    }
                    if (best_m >= 0) {
                        reg.zone_wave_cd = 18.0f; reg.recovery = 0.90f;
                        st.zone_waves.clear();
                        st.zone_waves.push_back({false, best_m, st.machines[best_m].x, st.machines[best_m].y, 2.9f,
                            reg.presence_tier >= 2 ? 14.0f : 10.0f, reg.presence_tier >= 2});
                        acted = true;
                    }
                } else if (h_in.skill3 && reg.presence_tier >= 2 && reg.burst_cd <= 0.0f && reg.qi >= 2.0f) {
                    reg.qi -= 2.0f; reg.burst_cd = 14.0f; reg.recovery = 1.25f;
                    st.burst_waves.push_back({reg.x, reg.y, 0.38f, 2.6f, 5.0f});
                    acted = true;
                }
            } else { // Cerberus
                float need_mk = reg.presence_tier >= 2 ? 1.5f : 2.4f;
                if (h_in.skill1 && reg.dash_cd <= 0.0f) {
                    if (reg.mark_target >= 0 && reg.mark_prog >= need_mk) {
                        auto& mt = st.survs[reg.mark_target];
                        reg.mark_target = -1; reg.mark_prog = 0.0f; reg.dash_cd = 12.0f; reg.recovery = 0.55f;
                        float ang = std::atan2(mt.y - reg.y, mt.x - reg.x);
                        float dlen = std::min(5.5f, dist2d(reg.x, reg.y, mt.x, mt.y));
                        int steps = std::max(1, (int)std::ceil(dlen / 0.22f));
                        for (int k = 0; k < steps; ++k) {
                            float nx = reg.x + std::cos(ang) * (dlen / steps);
                            float ny = reg.y + std::sin(ang) * (dlen / steps);
                            if (!st.can_stand(nx, ny, 0.30f)) break;
                            reg.x = nx; reg.y = ny;
                            if (dist2d(reg.x, reg.y, mt.x, mt.y) <= 1.25f) {
                                bool sh = false; st.apply_damage(mt, 0.5f, false, false, false, sh);
                                if (sh) reg.recovery *= 0.60f;
                                break;
                            }
                        }
                        acted = true;
                    } else {
                        int best_s = -1; float bd = 12.0f;
                        for (auto& s : st.survs) {
                            if (s.state != SurvState::Healthy && s.state != SurvState::Injured) continue;
                            float d = dist2d(reg.x, reg.y, s.x, s.y);
                            if (d <= bd && st.map->trace_sight(reg.x, reg.y, s.x, s.y) < WALL_HIGH) { bd = d; best_s = s.id; }
                        }
                        if (best_s >= 0) { reg.mark_target = best_s; reg.mark_prog = 0.01f; acted = true; }
                    }
                } else if (h_in.skill2 && reg.presence_tier >= 1) {
                    if (!st.heads.empty()) {
                        auto hd = st.heads[0]; st.heads.clear();
                        for (int k = 0; k < 12; ++k) {
                            float nx = hd.x + std::cos(hd.facing) * 0.25f, ny = hd.y + std::sin(hd.facing) * 0.25f;
                            if (!st.can_stand(nx, ny, 0.28f)) break;
                            hd.x = nx; hd.y = ny;
                            bool hit = false;
                            for (auto& s : st.survs) {
                                if ((s.state == SurvState::Healthy || s.state == SurvState::Injured) && dist2d(hd.x, hd.y, s.x, s.y) <= 1.15f) {
                                    bool sh = false; st.apply_damage(s, 0.5f, false, false, false, sh); hit = true; break;
                                }
                            }
                            if (hit) break;
                        }
                        acted = true;
                    } else if (reg.head_cd <= 0.0f) {
                        Vec2 hp = st.find_safe_pos(reg.x + std::cos(reg.facing) * 2.2f, reg.y + std::sin(reg.facing) * 2.2f);
                        st.heads.clear();
                        st.heads.push_back({hp.x, hp.y, reg.facing, 5.0f});
                        reg.head_cd = reg.presence_tier >= 2 ? 11.0f : 16.0f;
                        acted = true;
                    }
                } else if (h_in.skill3 && reg.presence_tier >= 1 && !st.heads.empty()) {
                    auto hd = st.heads[0]; st.heads.clear();
                    bool hit = false;
                    for (auto& s : st.survs) {
                        if ((s.state == SurvState::Healthy || s.state == SurvState::Injured) && dist2d(hd.x, hd.y, s.x, s.y) <= 2.35f) {
                            bool sh = false; st.apply_damage(s, 1.0f, false, false, false, sh);
                            reg.recovery = reg.hit_recovery * (sh ? 0.60f : 1.0f); hit = true; break;
                        }
                    }
                    if (!hit) reg.recovery = 0.90f;
                    acted = true;
                }
            }
        }
        // Move & Basic Attack
        if (!acted) {
            float mag = std::sqrt(h_in.mx * h_in.mx + h_in.my * h_in.my);
            if (mag > 0.05f) {
                float mx = h_in.mx / mag, my = h_in.my / mag;
                float spd = reg.base_speed * (reg.carrying >= 0 ? 0.86f : 1.0f);
                float dx = mx * spd * dt, dy = my * spd * dt;
                if (st.can_body_stand_hunter(reg.x + dx, reg.y + dy)) { reg.x += dx; reg.y += dy; }
                else {
                    if (st.can_body_stand_hunter(reg.x + dx, reg.y)) reg.x += dx;
                    if (st.can_body_stand_hunter(reg.x, reg.y + dy)) reg.y += dy;
                }
                if (!h_in.has_aim) reg.facing = std::atan2(my, mx);
                if (reg.carrying >= 0) { st.survs[reg.carrying].x = reg.x; st.survs[reg.carrying].y = reg.y; }
            }
            if (h_in.attack && reg.carrying < 0) {
                int best_s = -1; float bd = 2.15f;
                for (auto& s : st.survs) {
                    if ((s.state != SurvState::Healthy && s.state != SurvState::Injured) || s.invuln > 0.0f || s.on_bastion) continue;
                    float d = dist2d(reg.x, reg.y, s.x, s.y);
                    if (d > bd) continue;
                    if (std::abs(step_angle(reg.facing, std::atan2(s.y - reg.y, s.x - reg.x))) > 55.0f * PI_F / 180.0f) continue;
                    if (st.map->trace_sight(reg.x, reg.y, s.x, s.y) >= WALL_HALF) continue;
                    bd = d; best_s = s.id;
                }
                if (best_s < 0) {
                    reg.recovery = 0.75f;
                } else {
                    st.stat_hits++;
                    bool sh = false;
                    st.apply_damage(st.survs[best_s], reg.basic_damage, true, false, true, sh);
                    reg.recovery = reg.hit_recovery * (sh ? 0.60f : 1.0f);
                }
            }
        }
    }

    // --- Survivors ---
    for (int i = 0; i < 4; ++i) {
        auto& s = st.survs[i];
        const auto& inp = s_in[i];
        s.zone_kb_cd = std::max(0.0f, s.zone_kb_cd - dt);
        s.burrow_cd = std::max(0.0f, s.burrow_cd - dt);
        s.staff_cd = std::max(0.0f, s.staff_cd - dt);
        s.stomp_min_cd = std::max(0.0f, s.stomp_min_cd - dt);
        s.bastion_cd = std::max(0.0f, s.bastion_cd - dt);
        s.shield_t = std::max(0.0f, s.shield_t - dt);
        s.shield_cd = std::max(0.0f, s.shield_cd - dt);
        s.slash_cd = std::max(0.0f, s.slash_cd - dt);
        if (s.role == SurvRole::Rockwall) s.stomp_charges = std::min(2.0f, s.stomp_charges + dt / 18.0f);
        if (s.role == SurvRole::Knight) s.stamina = std::min(3.0f, s.stamina + dt / 14.0f);
        if (s.state == SurvState::Escaped || s.state == SurvState::Eliminated || s.state == SurvState::Carried) continue;
        s.boost = std::max(0.0f, s.boost - dt);
        s.invuln = std::max(0.0f, s.invuln - dt);

        if (s.state == SurvState::Chaired) {
            s.chair_time += dt;
            if (s.chair_time >= 30.0f) s.chair_half_passed = true;
            if (s.chair_time >= 60.0f) {
                s.state = SurvState::Eliminated;
                if (s.chair_idx >= 0) st.chairs[s.chair_idx].occupant = -1;
                s.chair_idx = -1; st.eliminated++;
            }
            continue;
        }
        if (s.state == SurvState::Downed) {
            if (s.role == SurvRole::Revenant && inp.skill1) {
                if (s.burrowed) { s.burrowed = false; s.burrow_t = 0.0f; }
                else if (s.burrow_charges > 0 && s.burrow_cd <= 0.0f) {
                    s.burrow_charges--; s.burrow_cd = 45.0f; s.burrowed = true; s.burrow_t = 20.0f;
                }
            }
            s.bleedout -= dt * (s.burrowed ? 1.25f : 1.0f);
            if (s.bleedout <= 0.0f) {
                s.bleedout = 0.0f; s.burrowed = false; s.burrow_t = 0.0f;
                s.state = SurvState::Eliminated; st.eliminated++;
                continue;
            }
            if (s.role == SurvRole::Revenant) {
                if (s.burrowed) {
                    s.burrow_t = std::max(0.0f, s.burrow_t - dt);
                    if (s.burrow_t <= 0.0f) s.burrowed = false;
                } else {
                    float mul = std::max(0.50f, 1.0f - 0.10f * (float)std::min(s.self_revive_stacks, 5));
                    s.self_revive_prog += dt * mul;
                    if (s.self_revive_prog >= 20.0f) {
                        s.self_revive_prog = 0.0f; s.self_revive_stacks++;
                        s.state = SurvState::Injured; s.hp = 1.0f; s.invuln = 1.2f;
                    }
                }
            }
            continue;
        }
        s.burrowed = false; s.self_revive_prog = 0.0f;

        if (s.action == ActionType::PlantStaff) {
            s.action_prog += dt;
            if (s.action_prog >= s.action_dur) {
                s.staff_charges = std::max(0, s.staff_charges - 1);
                s.staff_cd = 25.0f;
                st.staffs.push_back({s.id, s.action_target, s.action_aux, s.x, s.y, 0.0f, 5.0f, true});
                s.action = ActionType::None;
            }
            continue;
        }

        // Survivor active skills
        if (s.role == SurvRole::Revenant && inp.skill2 && s.action == ActionType::None && s.staff_charges > 0 && s.staff_cd <= 0.0f) {
            for (size_t ci = 0; ci < st.chairs.size(); ++ci) {
                if (st.chairs[ci].occupant < 0) continue;
                bool dup = false;
                for (const auto& sf : st.staffs) if (sf.chair_idx == (int)ci) { dup = true; break; }
                if (dup) continue;
                float dc = dist2d(s.x, s.y, st.chairs[ci].x, st.chairs[ci].y);
                if (dc >= 3.2f && dc <= 9.2f) {
                    s.action = ActionType::PlantStaff; s.action_target = (int)ci; s.action_aux = st.chairs[ci].occupant;
                    s.action_prog = 0.0f; s.action_dur = 0.85f;
                    break;
                }
            }
            if (s.action == ActionType::PlantStaff) continue;
        } else if (s.role == SurvRole::Rockwall) {
            if (inp.skill1 && s.stomp_charges >= 1.0f && s.stomp_min_cd <= 0.0f) {
                s.stomp_charges -= 1.0f; s.stomp_min_cd = 2.5f;
                float d = dist2d(s.x, s.y, reg.x, reg.y);
                if (d <= 4.3f && reg.unstoppable_t <= 0.0f) {
                    float pd = reg.carrying >= 0 ? 1.4f : 3.2f;
                    float ang = d > 1e-4f ? std::atan2(reg.y - s.y, reg.x - s.x) : 0.0f;
                    Vec2 dst = st.find_safe_pos(reg.x + std::cos(ang) * pd, reg.y + std::sin(ang) * pd);
                    reg.x = dst.x; reg.y = dst.y;
                    if (reg.carrying >= 0) { st.survs[reg.carrying].x = dst.x; st.survs[reg.carrying].y = dst.y; }
                    else reg.recovery = std::max(reg.recovery, 0.75f);
                }
            } else if (inp.skill2 && !s.on_bastion && s.bastion_cd <= 0.0f) {
                bool ok = true;
                for (const auto& c : st.chairs) if (dist2d(s.x, s.y, c.x, c.y) < 3.5f) { ok = false; break; }
                for (const auto& g : st.gates) if (dist2d(s.x, s.y, g.x, g.y) < 2.2f) { ok = false; break; }
                if (ok) {
                    st.bastions.clear();
                    s.on_bastion = true; s.bastion_cd = 24.0f;
                    st.bastions.push_back({s.id, s.x, s.y, 6.0f, {s.id}});
                }
            }
        } else if (s.role == SurvRole::Knight) {
            if (inp.skill1 && s.stamina >= 1.0f && s.shield_cd <= 0.0f && s.shield_t <= 0.0f) {
                s.stamina -= 1.0f; s.shield_t = 1.6f; s.shield_cd = 5.0f;
            } else if (inp.skill2 && s.stamina >= 1.0f && s.slash_cd <= 0.0f) {
                s.stamina -= 1.0f; s.slash_cd = 2.2f;
                if (dist2d(s.x, s.y, reg.x, reg.y) <= 2.55f && st.map->trace_sight(s.x, s.y, reg.x, reg.y) < WALL_HALF) {
                    if (reg.knight_stun_immune_t <= 0.0f && reg.unstoppable_t <= 0.0f) {
                        reg.knight_slash_hits++; reg.knight_slash_t = 7.0f;
                        if (reg.knight_slash_hits >= 2) {
                            reg.knight_slash_hits = 0; reg.knight_slash_t = 0.0f;
                            reg.stun_t = std::max(reg.stun_t, 2.6f); reg.recovery = std::max(reg.recovery, 2.6f);
                            reg.action = ActionType::None; reg.knight_stun_immune_t = 8.0f;
                            if (reg.carrying >= 0) {
                                auto& fr = st.survs[reg.carrying]; reg.carrying = -1;
                                Vec2 sf = st.find_safe_pos(reg.x, reg.y);
                                fr.x = sf.x; fr.y = sf.y; fr.state = SurvState::Injured; fr.hp = 1.0f; fr.invuln = 2.0f; fr.boost = 1.8f;
                                st.stat_rescues++;
                            }
                        }
                    }
                }
            }
        }
        if (s.on_bastion) continue;

        if (st.gates_powered) {
            bool esc = false;
            for (const auto& g : st.gates) {
                if (g.open && dist2d(s.x, s.y, g.x, g.y) <= 1.75f) {
                    s.state = SurvState::Escaped; s.action = ActionType::None; st.escaped++; esc = true; break;
                }
            }
            if (esc) continue;
        }

        float mag = std::sqrt(inp.mx * inp.mx + inp.my * inp.my);
        bool moving = mag > 0.05f;
        if (inp.interact && !moving) {
            bool did = false;
            // Rescue
            for (size_t ci = 0; ci < st.chairs.size(); ++ci) {
                if (st.chairs[ci].occupant >= 0 && dist2d(s.x, s.y, st.chairs[ci].x, st.chairs[ci].y) <= 2.1f) {
                    if (s.action != ActionType::Rescue || s.action_target != (int)ci) {
                        s.action = ActionType::Rescue; s.action_target = (int)ci; s.action_prog = 0.0f; s.action_dur = 1.2f;
                    }
                    s.action_prog += dt;
                    if (s.action_prog >= s.action_dur) {
                        auto& sv = st.survs[st.chairs[ci].occupant]; st.chairs[ci].occupant = -1;
                        sv.state = SurvState::Injured; sv.hp = 1.0f; sv.chair_idx = -1; sv.invuln = 2.0f; sv.x = s.x; sv.y = s.y;
                        st.stat_rescues++; s.action = ActionType::None;
                    }
                    did = true; break;
                }
            }
            // Drop pallet
            if (!did) {
                for (size_t pi = 0; pi < st.pallets.size(); ++pi) {
                    if (st.pallets[pi].state == PalletState::Upright && dist2d(s.x, s.y, st.pallets[pi].x, st.pallets[pi].y) <= 1.55f) {
                        st.pallets[pi].state = PalletState::Dropped; st.stat_pallets++;
                        Vec2 sp = st.find_safe_pos(s.x, s.y); s.x = sp.x; s.y = sp.y;
                        if (dist2d(reg.x, reg.y, st.pallets[pi].x, st.pallets[pi].y) <= 1.50f) {
                            Vec2 rp = st.find_safe_pos(reg.x, reg.y); reg.x = rp.x; reg.y = rp.y;
                            reg.stun_t = 3.5f; reg.recovery = std::max(reg.recovery, 3.5f); reg.action = ActionType::None;
                            if (reg.carrying >= 0) {
                                auto& fr = st.survs[reg.carrying]; reg.carrying = -1;
                                fr.state = SurvState::Injured; fr.hp = 1.0f; fr.invuln = 2.0f; fr.boost = 1.8f; fr.x = s.x; fr.y = s.y;
                                st.stat_rescues++;
                            }
                        }
                        s.action = ActionType::None; did = true; break;
                    }
                }
            }
            // Gate
            if (!did && st.gates_powered) {
                for (size_t gi = 0; gi < st.gates.size(); ++gi) {
                    if (!st.gates[gi].open && dist2d(s.x, s.y, st.gates[gi].x, st.gates[gi].y) <= 2.15f) {
                        s.action = ActionType::Gate; st.gates[gi].progress += dt;
                        if (st.gates[gi].progress >= 18.0f) { st.gates[gi].open = true; s.action = ActionType::None; }
                        did = true; break;
                    }
                }
            }
            // Decode
            if (!did && !st.gates_powered) {
                for (size_t mi = 0; mi < st.machines.size(); ++mi) {
                    if (!st.machines[mi].done && dist2d(s.x, s.y, st.machines[mi].x, st.machines[mi].y) <= 1.85f) {
                        s.action = ActionType::Decode; st.machines[mi].workers++; st.machines[mi].worker_rate += s.decode_mul;
                        did = true; break;
                    }
                }
            }
            if (did) continue;
        }
        s.action = ActionType::None;
        if (moving) {
            float mx = inp.mx / mag, my = inp.my / mag;
            float spd = 4.4f * (s.state == SurvState::Injured ? 0.96f : 1.0f) * (s.boost > 0.0f ? 1.48f : 1.0f);
            float dx = mx * spd * dt, dy = my * spd * dt;
            if (st.can_body_stand_surv(s, s.x + dx, s.y + dy)) { s.x += dx; s.y += dy; }
            else {
                if (st.can_body_stand_surv(s, s.x + dx, s.y)) s.x += dx;
                if (st.can_body_stand_surv(s, s.x, s.y + dy)) s.y += dy;
            }
            s.facing = std::atan2(my, mx);
        }
    }

    // --- Step Skill Entities ---
    for (int i = (int)st.projectiles.size() - 1; i >= 0; --i) {
        auto& pr = st.projectiles[i];
        float nx = pr.x + pr.vx * dt, ny = pr.y + pr.vy * dt;
        pr.dist_left -= std::sqrt(pr.vx * pr.vx + pr.vy * pr.vy) * dt;
        if (pr.dist_left <= 0.0f || StaticMap::wall_tier_char(st.map->tile_at((int)std::floor(nx), (int)std::floor(ny))) >= WALL_HIGH) {
            st.projectiles.erase(st.projectiles.begin() + i); continue;
        }
        pr.x = nx; pr.y = ny;
        for (auto& s : st.survs) {
            if (!pr.hit[s.id] && (s.state == SurvState::Healthy || s.state == SurvState::Injured) && dist2d(nx, ny, s.x, s.y) <= pr.hit_r) {
                pr.hit[s.id] = true;
                bool sh = false;
                if (st.apply_damage(s, 1.0f, false, false, false, sh)) {
                    reg.recovery = std::max(reg.recovery, 3.00f * (sh ? 0.60f : 1.0f));
                }
            }
        }
    }
    for (int i = (int)st.zone_waves.size() - 1; i >= 0; --i) {
        auto& zw = st.zone_waves[i];
        zw.t_left -= dt;
        if (zw.t_left <= 0.0f) { st.zone_waves.erase(st.zone_waves.begin() + i); continue; }
        if (zw.tier2_regress && !zw.is_gate && !st.machines[zw.target_idx].done)
            st.machines[zw.target_idx].progress = std::max(0.0f, st.machines[zw.target_idx].progress - 70.0f * 0.014f * dt);
        for (auto& s : st.survs) {
            if ((s.state == SurvState::Healthy || s.state == SurvState::Injured) && s.zone_kb_cd <= 0.0f && dist2d(zw.x, zw.y, s.x, s.y) <= zw.radius) {
                s.zone_kb_cd = 1.5f; s.action = ActionType::None;
                float ang = std::atan2(s.y - zw.y, s.x - zw.x);
                Vec2 kd = st.find_safe_pos(zw.x + std::cos(ang) * (zw.radius + 0.9f), zw.y + std::sin(ang) * (zw.radius + 0.9f));
                s.x = kd.x; s.y = kd.y;
            }
        }
    }
    for (int i = (int)st.burst_waves.size() - 1; i >= 0; --i) {
        st.burst_waves[i].telegraph -= dt;
        if (st.burst_waves[i].telegraph <= 0.0f) {
            auto bw = st.burst_waves[i];
            bool bhit = false;
            for (auto& s : st.survs) {
                float d = dist2d(bw.x, bw.y, s.x, s.y);
                bool sh = false;
                if (d <= bw.inner_r) { if (st.apply_damage(s, 1.0f, false, true, false, sh)) bhit = true; }
                else if (d <= bw.outer_r) { if (st.apply_damage(s, 0.5f, false, true, false, sh)) bhit = true; }
            }
            if (bhit) reg.recovery = std::max(reg.recovery, 2.60f);
            st.burst_waves.erase(st.burst_waves.begin() + i);
        }
    }
    for (int i = (int)st.heads.size() - 1; i >= 0; --i) {
        st.heads[i].t_left -= dt;
        if (st.heads[i].t_left <= 0.0f) st.heads.erase(st.heads.begin() + i);
    }
    for (int i = (int)st.staffs.size() - 1; i >= 0; --i) {
        auto& sf = st.staffs[i];
        bool valid = sf.chair_idx >= 0 && st.chairs[sf.chair_idx].occupant == sf.occupant && st.survs[sf.occupant].state == SurvState::Chaired;
        if (!valid) {
            if (sf.elapsed < 1.0f) { st.survs[sf.owner].staff_charges++; st.survs[sf.owner].staff_cd = 0.0f; }
            else st.survs[sf.owner].staff_cd *= 0.5f;
            st.staffs.erase(st.staffs.begin() + i); continue;
        }
        sf.elapsed += dt; sf.t_left -= dt;
        if (sf.t_left <= 0.0f) {
            auto& v = st.survs[sf.occupant];
            st.chairs[sf.chair_idx].occupant = -1; v.chair_idx = -1;
            v.state = SurvState::Injured; v.hp = 1.0f; v.invuln = 2.0f; v.boost = 1.4f;
            Vec2 sr = st.find_safe_pos(st.chairs[sf.chair_idx].x, st.chairs[sf.chair_idx].y + 0.9f);
            v.x = sr.x; v.y = sr.y; st.stat_rescues++;
            st.staffs.erase(st.staffs.begin() + i);
        }
    }
    for (int i = (int)st.bastions.size() - 1; i >= 0; --i) {
        auto& b = st.bastions[i];
        float drain = b.riders.size() >= 2 ? 2.2f : 1.0f;
        b.t_left -= dt * drain;
        if (b.t_left <= 0.0f) {
            for (int rid : b.riders) {
                st.survs[rid].on_bastion = false;
                Vec2 sb = st.find_safe_pos(b.x + 1.0f, b.y);
                st.survs[rid].x = sb.x; st.survs[rid].y = sb.y;
            }
            st.bastions.erase(st.bastions.begin() + i);
        }
    }

    // --- Machine Progress ---
    static constexpr float muls[5] = {0.0f, 1.0f, 1.33f, 1.65f, 1.95f};
    for (auto& m : st.machines) {
        if (m.done || m.workers <= 0) continue;
        float eff = muls[std::min(m.workers, 4)] * (m.worker_rate / (float)m.workers);
        m.progress += dt * eff;
        if (m.progress >= 70.0f) {
            m.progress = 70.0f; m.done = true; st.machines_done++;
            if (st.machines_done >= 5) st.gates_powered = true;
        }
    }

    // --- All Remaining Chaired Instant Banish & Endgame ---
    bool can_rescue = false;
    int chaired_n = 0;
    for (const auto& s : st.survs) {
        if (s.state == SurvState::Escaped || s.state == SurvState::Eliminated) continue;
        if (s.state == SurvState::Chaired) chaired_n++;
        else can_rescue = true;
    }
    if (chaired_n > 0 && !can_rescue) {
        for (auto& s : st.survs) {
            if (s.state == SurvState::Chaired) {
                if (s.chair_idx >= 0) st.chairs[s.chair_idx].occupant = -1;
                s.chair_idx = -1; s.state = SurvState::Eliminated; st.eliminated++;
            }
        }
    }
    if (st.escaped + st.eliminated >= 4 || st.tick >= 60 * 600) {
        st.over = true;
        if (st.escaped >= 3) { st.result = "surveyors"; st.outcome_code = st.escaped == 4 ? "4_escape" : "3_escape"; }
        else if (st.eliminated >= 3) { st.result = "regulator"; st.outcome_code = st.eliminated == 4 ? "4k" : "3k"; }
        else if (st.escaped == 2 && st.eliminated == 2) { st.result = "tie"; st.outcome_code = "draw_2e2k"; }
        else if (st.escaped > st.eliminated) { st.result = "surveyors"; st.outcome_code = "timeout_surv_win"; }
        else if (st.escaped == st.eliminated) { st.result = "tie"; st.outcome_code = "timeout_draw"; }
        else { st.result = "regulator"; st.outcome_code = "timeout_reg_win"; }
    }
}

// Fast Grid BFS Bot Controller
struct BotMem {
    int patrol_idx = 0;
    int target_m = -1;
    std::vector<int> path;
    float path_t = 0.0f;
    int goal_x = -1, goal_y = -1;
    float flee_until = -99.0f;
};

static Vec2 bfs_dir(const MatchState& st, float sx, float sy, float gx, float gy, BotMem& mem, bool allow_dropped) {
    int stx = std::clamp((int)std::floor(sx), 0, W - 1);
    int sty = std::clamp((int)std::floor(sy), 0, H - 1);
    int gtx = std::clamp((int)std::floor(gx), 0, W - 1);
    int gty = std::clamp((int)std::floor(gy), 0, H - 1);
    if (stx == gtx && sty == gty) {
        float dx = gx - sx, dy = gy - sy, d = std::sqrt(dx * dx + dy * dy);
        return d > 0.05f ? Vec2{dx / d, dy / d} : Vec2{0, 0};
    }
    auto nav_ok = [&](int tx, int ty) {
        if (tx < 0 || ty < 0 || tx >= W || ty >= H) return false;
        if (st.is_basement_door_sealed(tx, ty)) return false;
        char c = st.map->tile_at(tx, ty);
        if (StaticMap::is_wall_char(c) || c == 'M' || c == 'C' || c == 'B' || c == 'G' || c == 'W') return false;
        if (c == 'P' && !allow_dropped) {
            int pid = st.pallet_grid[ty * W + tx];
            if (pid >= 0 && st.pallets[pid].state == PalletState::Dropped) return false;
        }
        return true;
    };
    if (!nav_ok(gtx, gty)) {
        const int ox[4] = {1,-1,0,0}, oy[4] = {0,0,1,-1};
        float bd = 1e9f; int bx = gtx, by = gty;
        for (int k = 0; k < 4; ++k) {
            if (nav_ok(gtx + ox[k], gty + oy[k])) {
                float d = dist2d(gtx + ox[k] + 0.5f, gty + oy[k] + 0.5f, sx, sy);
                if (d < bd) { bd = d; bx = gtx + ox[k]; by = gty + oy[k]; }
            }
        }
        gtx = bx; gty = by;
    }
    bool recalc = (st.time >= mem.path_t) || (!mem.path.empty() && dist2d((float)mem.goal_x, (float)mem.goal_y, (float)gtx, (float)gty) > 2.2f);
    if (recalc) {
        static std::array<int16_t, W * H> parent;
        static std::array<uint8_t, W * H> vis;
        static std::array<int16_t, W * H> q;
        vis.fill(0);
        int s_idx = sty * W + stx, g_idx = gty * W + gtx;
        vis[s_idx] = 1; parent[s_idx] = -1;
        int head = 0, tail = 0;
        q[tail++] = (int16_t)s_idx;
        bool found = false;
        const int ox[4] = {1,-1,0,0}, oy[4] = {0,0,1,-1};
        while (head < tail) {
            int cur = q[head++];
            if (cur == g_idx) { found = true; break; }
            int cx = cur % W, cy = cur / W;
            for (int k = 0; k < 4; ++k) {
                int nx = cx + ox[k], ny = cy + oy[k];
                if (nx < 0 || ny < 0 || nx >= W || ny >= H) continue;
                int ni = ny * W + nx;
                if (vis[ni]) continue;
                if (ni != g_idx && !nav_ok(nx, ny)) continue;
                vis[ni] = 1; parent[ni] = (int16_t)cur;
                q[tail++] = (int16_t)ni;
            }
        }
        mem.path.clear();
        if (found) {
            for (int p = g_idx; p != s_idx && p != -1; p = parent[p]) mem.path.push_back(p);
            std::reverse(mem.path.begin(), mem.path.end());
        }
        mem.goal_x = gtx; mem.goal_y = gty; mem.path_t = st.time + 0.55f;
    }
    while (!mem.path.empty()) {
        int wp = mem.path.front();
        float wx = (wp % W) + 0.5f, wy = (wp / W) + 0.5f;
        if (dist2d(sx, sy, wx, wy) < 0.48f) mem.path.erase(mem.path.begin());
        else {
            float dx = wx - sx, dy = wy - sy, l = std::sqrt(dx * dx + dy * dy);
            return l > 1e-4f ? Vec2{dx / l, dy / l} : Vec2{0, 0};
        }
    }
    return {0, 0};
}

static Input bot_hunter(const MatchState& st, BotMem& mem) {
    Input out;
    const auto& r = st.hunter;
    if (r.recovery > 0.0f || r.action != ActionType::None) return out;
    if (r.carrying >= 0) {
        int best_c = -1; float bd = 1e9f;
        for (size_t i = 0; i < st.chairs.size(); ++i) {
            if (st.chairs[i].occupant >= 0) continue;
            float d = dist2d(r.x, r.y, st.chairs[i].x, st.chairs[i].y);
            float ed = d - (st.chairs[i].basement && d <= 13.0f ? 3.5f : 0.0f);
            if (ed < bd) { bd = ed; best_c = (int)i; }
        }
        if (best_c >= 0) {
            if (dist2d(r.x, r.y, st.chairs[best_c].x, st.chairs[best_c].y) <= 1.85f) { out.interact = true; return out; }
            Vec2 d = bfs_dir(st, r.x, r.y, st.chairs[best_c].x, st.chairs[best_c].y, mem, true);
            out.mx = d.x; out.my = d.y; return out;
        }
    }
    for (const auto& p : st.pallets)
        if (p.state == PalletState::Dropped && dist2d(r.x, r.y, p.x, p.y) <= 1.45f) { out.interact = true; return out; }
    for (const auto& s : st.survs) {
        if (s.state == SurvState::Downed && !s.burrowed) {
            if (dist2d(r.x, r.y, s.x, s.y) <= 1.65f) { out.interact = true; return out; }
            Vec2 d = bfs_dir(st, r.x, r.y, s.x, s.y, mem, true);
            out.mx = d.x; out.my = d.y; return out;
        }
    }
    if (r.role == HunterRole::WaveWarden && r.presence_tier >= 1 && r.zone_wave_cd <= 0.0f) {
        for (const auto& m : st.machines) {
            if (!m.done && m.workers > 0) {
                out.aim = std::atan2(m.y - r.y, m.x - r.x); out.has_aim = true; out.skill2 = true; return out;
            }
        }
    }
    int best_s = -1; float bsc = 1e9f;
    for (const auto& s : st.survs) {
        if (s.state != SurvState::Healthy && s.state != SurvState::Injured) continue;
        int sight = st.map->trace_sight(r.x, r.y, s.x, s.y);
        if (sight >= WALL_HIGH) continue;
        float sc = dist2d(r.x, r.y, s.x, s.y) - (s.state == SurvState::Injured ? 5.0f : 0.0f) + (sight == WALL_HALF ? 3.5f : 0.0f);
        if (sc < bsc) { bsc = sc; best_s = s.id; }
    }
    if (best_s >= 0) {
        const auto& t = st.survs[best_s];
        float d = dist2d(r.x, r.y, t.x, t.y);
        out.aim = std::atan2(t.y - r.y, t.x - r.x); out.has_aim = true;
        if (r.role == HunterRole::WaveWarden) {
            if (r.presence_tier >= 2 && d <= 4.6f && r.burst_cd <= 0.0f && r.qi >= 2.0f) { out.skill3 = true; return out; }
            float max_wd = r.presence_tier >= 2 ? 11.2f : 7.0f;
            if (d > 2.3f && d <= max_wd && r.wave_cd <= 0.0f && r.qi >= 1.0f) { out.skill1 = true; return out; }
        } else {
            if (!st.heads.empty()) {
                float dh = dist2d(st.heads[0].x, st.heads[0].y, t.x, t.y);
                if (dh <= 2.25f) { out.skill3 = true; return out; }
                if (dh <= 4.0f) { out.skill2 = true; return out; }
            } else if (r.presence_tier >= 1 && d <= 4.2f && r.head_cd <= 0.0f) { out.skill2 = true; return out; }
            float mk_need = r.presence_tier >= 2 ? 1.5f : 2.4f;
            if (r.dash_cd <= 0.0f && ((r.mark_target >= 0 && r.mark_prog >= mk_need && d <= 6.0f) || (r.mark_target < 0 && d <= 11.0f))) {
                out.skill1 = true; return out;
            }
        }
        if (d <= 1.95f && st.map->trace_sight(r.x, r.y, t.x, t.y) < WALL_HALF) { out.attack = true; return out; }
        Vec2 mv = bfs_dir(st, r.x, r.y, t.x, t.y, mem, false);
        out.mx = mv.x; out.my = mv.y; return out;
    }
    Vec2 goal{27.5f, 20.5f};
    if (st.gates_powered) {
        int gi = mem.patrol_idx % (int)st.gates.size();
        goal = {st.gates[gi].x, st.gates[gi].y};
        if (dist2d(r.x, r.y, goal.x, goal.y) < 3.0f) mem.patrol_idx++;
    } else {
        int pick = -1;
        for (size_t i = 0; i < st.machines.size(); ++i)
            if (!st.machines[i].done && st.machines[i].workers > 0) { pick = (int)i; break; }
        if (pick < 0) {
            for (size_t k = 0; k < st.machines.size(); ++k) {
                int idx = (mem.patrol_idx + (int)k) % (int)st.machines.size();
                if (!st.machines[idx].done) { pick = idx; break; }
            }
        }
        if (pick >= 0) {
            goal = {st.machines[pick].x, st.machines[pick].y};
            if (dist2d(r.x, r.y, goal.x, goal.y) < 3.5f) mem.patrol_idx++;
        }
    }
    Vec2 mv = bfs_dir(st, r.x, r.y, goal.x, goal.y, mem, false);
    out.mx = mv.x; out.my = mv.y; return out;
}

static Input bot_surv(const MatchState& st, int idx, BotMem& mem) {
    Input out;
    const auto& s = st.survs[idx];
    const auto& r = st.hunter;
    float dreg = dist2d(s.x, s.y, r.x, r.y);
    if (s.state == SurvState::Downed) {
        if (s.role == SurvRole::Revenant && !s.burrowed && s.burrow_charges > 0 && s.burrow_cd <= 0.0f && dreg <= 4.5f) out.skill1 = true;
        return out;
    }
    if ((s.state != SurvState::Healthy && s.state != SurvState::Injured) || s.on_bastion || s.action == ActionType::PlantStaff) return out;

    if (s.role == SurvRole::Rockwall) {
        if (dreg <= 3.8f && s.stomp_charges >= 1.0f && s.stomp_min_cd <= 0.0f) { out.skill1 = true; return out; }
        if (s.state == SurvState::Injured && dreg <= 3.6f && s.bastion_cd <= 0.0f) { out.skill2 = true; return out; }
    } else if (s.role == SurvRole::Knight) {
        if (r.carrying >= 0 && dreg <= 2.45f && s.stamina >= 1.0f && s.slash_cd <= 0.0f) { out.skill2 = true; return out; }
        if (dreg <= 2.7f && r.recovery <= 0.0f && s.stamina >= 1.0f) {
            if (s.shield_cd <= 0.0f && s.shield_t <= 0.0f && s.state == SurvState::Healthy) { out.skill1 = true; return out; }
            if (s.slash_cd <= 0.0f) { out.skill2 = true; return out; }
        }
    }
    // Brave anti-camping rescue override BEFORE flee!
    int occ_c0 = -1; float bdc0 = 1e9f;
    for (size_t ci = 0; ci < st.chairs.size(); ++ci) {
        if (st.chairs[ci].occupant >= 0) {
            bool has_stf = false;
            for (const auto& sf : st.staffs) if (sf.chair_idx == (int)ci) { has_stf = true; break; }
            if (has_stf) continue;
            float d = dist2d(s.x, s.y, st.chairs[ci].x, st.chairs[ci].y);
            if (d < bdc0) { bdc0 = d; occ_c0 = (int)ci; }
        }
    }
    if (occ_c0 >= 0) {
        int best_r = -1; float brd = 1e9f;
        for (const auto& sv : st.survs) {
            if (sv.state != SurvState::Healthy && sv.state != SurvState::Injured) continue;
            float d = dist2d(sv.x, sv.y, st.chairs[occ_c0].x, st.chairs[occ_c0].y);
            if (sv.role == SurvRole::Revenant) d -= (sv.staff_charges > 0 ? 18.0f : 12.0f);
            else if (sv.role == SurvRole::Rockwall) d -= 8.0f;
            else if (sv.role == SurvRole::Knight) d -= 5.0f;
            if (sv.state == SurvState::Injured) d += (sv.role == SurvRole::Revenant && sv.staff_charges > 0 ? 3.0f : 9.0f);
            if (d < brd) { brd = d; best_r = sv.id; }
        }
        bool brave = (s.state == SurvState::Healthy) || (s.role == SurvRole::Revenant && (s.staff_charges > 0 || s.hp >= 1.0f))
                   || (r.recovery > 0.5f) || (r.stun_t > 0.5f) || (s.invuln > 0.15f);
        if (best_r == idx && brave) {
            if (s.role == SurvRole::Revenant && s.staff_charges > 0 && s.staff_cd <= 0.0f && bdc0 >= 3.4f && bdc0 <= 8.9f) {
                if (dreg > 2.4f || r.recovery > 0.6f || r.stun_t > 0.6f || s.invuln > 0.15f) { out.skill2 = true; return out; }
            }
            if (s.role == SurvRole::Rockwall && dreg <= 3.6f && s.stomp_charges >= 1.0f && s.stomp_min_cd <= 0.0f) { out.skill1 = true; return out; }
            if (s.role == SurvRole::Knight && dreg <= 2.6f && r.recovery <= 0.0f && s.stamina >= 1.0f && s.shield_cd <= 0.0f && s.shield_t <= 0.0f) { out.skill1 = true; return out; }
            if (bdc0 <= 1.85f) { out.interact = true; return out; }
            Vec2 mv = bfs_dir(st, s.x, s.y, st.chairs[occ_c0].x, st.chairs[occ_c0].y, mem, false);
            out.mx = mv.x; out.my = mv.y; return out;
        }
    }

    if (st.gates_powered) {
        for (const auto& g : st.gates) {
            if (g.open && dist2d(s.x, s.y, g.x, g.y) <= 6.5f) {
                Vec2 mv = bfs_dir(st, s.x, s.y, g.x, g.y, mem, false);
                out.mx = mv.x; out.my = mv.y; return out;
            }
        }
    }
    bool clear_r = dreg <= 14.0f && st.map->trace_sight(s.x, s.y, r.x, r.y) < WALL_HALF;
    if ((clear_r && dreg < 11.5f) || dreg < 6.0f) mem.flee_until = st.time + 1.6f;
    if (st.time < mem.flee_until && dreg < 14.0f) {
        for (const auto& p : st.pallets)
            if (p.state == PalletState::Upright && dist2d(s.x, s.y, p.x, p.y) <= 1.55f && dist2d(r.x, r.y, p.x, p.y) < 2.2f) {
                out.interact = true; return out;
            }
        float ax = s.x - r.x, ay = s.y - r.y, al = std::sqrt(ax * ax + ay * ay);
        if (al < 0.01f) { ax = 1; ay = 0; al = 1; }
        Vec2 eg = st.find_safe_pos(std::clamp(s.x + ax / al * 10.0f, 2.5f, W - 2.5f), std::clamp(s.y + ay / al * 10.0f, 2.5f, H - 2.5f));
        Vec2 mv = bfs_dir(st, s.x, s.y, eg.x, eg.y, mem, false);
        out.mx = mv.x; out.my = mv.y; return out;
    }
    if (st.gates_powered) {
        int bg = 0; float bsc = 1e9f;
        for (size_t gi = 0; gi < st.gates.size(); ++gi) {
            float sc = dist2d(s.x, s.y, st.gates[gi].x, st.gates[gi].y) - (st.gates[gi].open ? 14.0f : 0.0f)
                     + (dist2d(r.x, r.y, st.gates[gi].x, st.gates[gi].y) < 9.0f ? 18.0f : 0.0f);
            if (sc < bsc) { bsc = sc; bg = (int)gi; }
        }
        const auto& g = st.gates[bg];
        if (!g.open && dist2d(s.x, s.y, g.x, g.y) <= 1.95f) { out.interact = true; return out; }
        Vec2 mv = bfs_dir(st, s.x, s.y, g.x, g.y, mem, false);
        out.mx = mv.x; out.my = mv.y; return out;
    }
    // Rescue
    int occ_c = -1; float bdc = 1e9f;
    for (size_t ci = 0; ci < st.chairs.size(); ++ci) {
        if (st.chairs[ci].occupant >= 0) {
            float d = dist2d(s.x, s.y, st.chairs[ci].x, st.chairs[ci].y);
            if (d < bdc) { bdc = d; occ_c = (int)ci; }
        }
    }
    if (occ_c >= 0) {
        int best_rescuer = -1; float brd = 1e9f;
        for (const auto& sv : st.survs) {
            if (sv.state != SurvState::Healthy && sv.state != SurvState::Injured) continue;
            float d = dist2d(sv.x, sv.y, st.chairs[occ_c].x, st.chairs[occ_c].y) + (sv.state == SurvState::Injured ? 8.0f : 0.0f);
            if (d < brd) { brd = d; best_rescuer = sv.id; }
        }
        if (best_rescuer == idx) {
            if (s.role == SurvRole::Revenant && s.staff_charges > 0 && s.staff_cd <= 0.0f && bdc >= 3.6f && bdc <= 8.8f) {
                out.skill2 = true; return out;
            }
            if (bdc <= 1.85f) { out.interact = true; return out; }
            Vec2 mv = bfs_dir(st, s.x, s.y, st.chairs[occ_c].x, st.chairs[occ_c].y, mem, false);
            out.mx = mv.x; out.my = mv.y; return out;
        }
    }
    // Decode
    if (mem.target_m < 0 || st.machines[mem.target_m].done) {
        float bm = 1e9f; mem.target_m = -1;
        for (size_t mi = 0; mi < st.machines.size(); ++mi) {
            if (st.machines[mi].done) continue;
            float sc = dist2d(s.x, s.y, st.machines[mi].x, st.machines[mi].y) + std::abs((int)(mi % 4) - idx) * 2.5f;
            if (sc < bm) { bm = sc; mem.target_m = (int)mi; }
        }
    }
    if (mem.target_m >= 0) {
        const auto& m = st.machines[mem.target_m];
        if (dist2d(s.x, s.y, m.x, m.y) <= 1.78f) { out.interact = true; return out; }
        Vec2 mv = bfs_dir(st, s.x, s.y, m.x, m.y, mem, false);
        out.mx = mv.x; out.my = mv.y; return out;
    }
    return out;
}

} // namespace arena

int main(int argc, char** argv) {
    using namespace arena;
    int matches_per_hunter = 50;
    if (argc >= 2) matches_per_hunter = std::max(1, std::atoi(argv[1]));

    StaticMap smap;
    smap.build();
    std::cout << "[C++20 Arena Sim] Map v2.1 parity check: "
              << "M=" << smap.machines.size() << " G=" << smap.gates.size()
              << " C_surf=" << smap.surface_chairs.size() << " C_vip=" << smap.basement_chairs.size()
              << " P=" << smap.pallets.size() << " W=" << smap.windows.size() << "\n";
    if (smap.machines.size() != 7 || smap.gates.size() != 2 || smap.surface_chairs.size() != 10 ||
        smap.basement_chairs.size() != 8 || smap.pallets.size() != 18 || smap.windows.size() != 11) {
        std::cerr << "Map parity mismatch!\n";
        return 1;
    }

    const std::array<SurvRole, 4> squad = {SurvRole::Revenant, SurvRole::Rockwall, SurvRole::Knight, SurvRole::BaseRunner};
    auto t_all_0 = std::chrono::steady_clock::now();
    uint64_t total_ticks = 0;

    for (int hi = 0; hi < 2; ++hi) {
        HunterRole hrole = (hi == 0) ? HunterRole::WaveWarden : HunterRole::Cerberus;
        const char* hname = (hi == 0) ? "WaveWarden(波紋司)" : "Cerberus(三頭犬)";
        int h_win = 0, s_win = 0, tie = 0, timeouts = 0;
        double sum_t = 0, sum_elim = 0, sum_esc = 0, sum_res = 0;
        auto t0 = std::chrono::steady_clock::now();
        uint64_t ticks_h = 0;

        for (int m_idx = 0; m_idx < matches_per_hunter; ++m_idx) {
            int seed = 1001 + m_idx * 17 + hi * 997;
            MatchState st = create_match(smap, seed, hrole, squad);
            BotMem hmem;
            std::array<BotMem, 4> smem;
            while (!st.over && st.tick < 60 * 600 + 5) {
                Input hin = bot_hunter(st, hmem);
                std::array<Input, 4> sin;
                for (int i = 0; i < 4; ++i) sin[i] = bot_surv(st, i, smem[i]);
                step_match(st, hin, sin, 1.0f / 60.0f);
                ticks_h++;
            }
            if (st.result == "regulator") h_win++;
            else if (st.result == "surveyors") s_win++;
            else tie++;
            if (st.outcome_code == "timeout_reg_win") timeouts++;
            sum_t += st.time; sum_elim += st.eliminated; sum_esc += st.escaped; sum_res += st.stat_rescues;
        }
        double sec = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
        total_ticks += ticks_h;
        std::cout << std::fixed << std::setprecision(2)
                  << "=== " << hname << " (" << matches_per_hunter << " matches in " << sec << "s, "
                  << (int)(ticks_h / std::max(sec, 1e-6)) << " TPS = "
                  << (ticks_h / std::max(sec, 1e-6) / 60.0) << "x realtime) ===\n"
                  << "  HunterWin=" << h_win << " Tie=" << tie << " SurvWin=" << s_win << " (Timeouts=" << timeouts << ")\n"
                  << "  AvgTime=" << (sum_t / matches_per_hunter) << "s | AvgElim=" << (sum_elim / matches_per_hunter)
                  << " | AvgEsc=" << (sum_esc / matches_per_hunter) << " | AvgRescues=" << (sum_res / matches_per_hunter) << "\n";
    }
    double total_sec = std::chrono::duration<double>(std::chrono::steady_clock::now() - t_all_0).count();
    std::cout << std::fixed << std::setprecision(2)
              << "\n[TOTAL] " << (matches_per_hunter * 2) << " full 1v4 matches (" << total_ticks
              << " ticks) completed in " << total_sec << "s -> "
              << (int)(total_ticks / std::max(total_sec, 1e-6)) << " TPS ("
              << (total_ticks / std::max(total_sec, 1e-6) / 60.0) << "x realtime, "
              << ((matches_per_hunter * 2) / std::max(total_sec, 1e-6)) << " matches/sec)!\n";
    return 0;
}
