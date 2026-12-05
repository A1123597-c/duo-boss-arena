#pragma once

// Durations are simulation ticks (30 per second) in both solo and TCP rooms.
constexpr int blade_ticks = 24;
constexpr int sigil_ticks = 90;
constexpr int sigil_period = 15;
constexpr int scout_root_ticks = 30;
constexpr int scout_stagger_ticks = 6;
constexpr double sigil_reach = 8.0;

int ticks_left(int deadline, const Encounter& e) {
    return (std::max)(0, deadline - e.tick);
}

void damage_player(Player& player, int amount, const Encounter& e) {
    if (!player.invincible && e.tick >= player.dodge_until)
        player.hp = (std::max)(0, player.hp - amount);
}

void start_dodge(Player& player, int direction, const Encounter& e) {
    if (player.hp <= 0 || e.tick < player.dodge_ready) return;
    player.facing = direction;
    player.dodge_until = e.tick + 8;
    player.dodge_ready = e.tick + 36;
}

SkillEffect& spawn_effect(Encounter& e, EffectKind kind, double x, double y, int damage, int lifetime, double range) {
    e.effects.push_back({e.next_effect_id++, kind, e.phase, x, y, damage, lifetime, range});
    return e.effects.back();
}

double sigil_height(const Enemy& target) {
    return floor_at(target.x, 0, false) + (target.boss ? 3.25 : 2.30);
}

void cast_skill(Room& room, Player& player, Encounter& e) {
    if (player.hp <= 0 || e.tick < player.skill_ready || e.tick < player.dodge_until) return;
    if (e.phase == won || e.phase == lost) return;
    const double x = xpos(room, player);
    if (player.role == 'W') {
        auto& blade = spawn_effect(e, EffectKind::blade, x, player.height + 1.08,
                                   40 + e.bonus, blade_ticks, 8.4);
        blade.direction = player.facing;
        player.skill_ready = e.tick + 90;
    } else {
        int nearest = -1;
        double best = sigil_reach;
        for (size_t i = 0; i < e.enemies.size(); ++i) {
            const auto& enemy = e.enemies[i];
            const double distance = std::hypot(enemy.x - x, floor_at(enemy.x, 0, false) - player.height);
            if (enemy.hp > 0 && distance <= best) {
                nearest = static_cast<int>(i);
                best = distance;
            }
        }
        if (nearest < 0) {
            send_all(player.socket, "NO_TARGET\n");
            return;
        }
        const auto& enemy = e.enemies[nearest];
        auto& sigil = spawn_effect(e, EffectKind::sigil, enemy.x, sigil_height(enemy),
                                   10 + e.bonus, sigil_ticks, 1.45);
        sigil.target_index = nearest;
        player.skill_ready = e.tick + 150;
    }
    broadcast(room, "CAST " + std::to_string(&player - room.data() + 1) + " " + player.role
                    + " " + std::to_string(player.facing) + "\n");
}

void advance_blade(SkillEffect& fx, Encounter& e) {
    const double previous_x = fx.x;
    fx.x += fx.direction * fx.range / fx.lifetime;
    fx.y += floor_at(fx.x, 0, false) - floor_at(previous_x, 0, false);
    if (fx.cast_phase != e.phase) return;
    // Sweep the segment travelled this tick so a fast wave cannot skip a target.
    for (size_t i = 0; i < e.enemies.size(); ++i) {
        auto& enemy = e.enemies[i];
        if (enemy.hp <= 0 || enemy.x < (std::min)(previous_x, fx.x) - 0.12 ||
            enemy.x > (std::max)(previous_x, fx.x) + 0.12) continue;
        if (std::find(fx.hit_enemies.begin(), fx.hit_enemies.end(), i) != fx.hit_enemies.end()) continue;
        const double relative_y = fx.y - floor_at(enemy.x, 0, false);
        if (relative_y < -0.15 || relative_y > (enemy.boss ? 3.0 : 2.15)) continue;
        fx.hit_enemies.push_back(i);
        enemy.hp = (std::max)(0, enemy.hp - fx.damage);
        if (!enemy.boss && enemy.hp > 0) {
            enemy.stagger_ticks = scout_stagger_ticks;
            enemy.windup = 0;  // An interrupted swing must telegraph again before dealing damage.
        }
    }
}

void advance_sigil(SkillEffect& fx, Encounter& e) {
    if (fx.cast_phase != e.phase) return;
    const auto& target = e.enemies[fx.target_index];
    if (target.hp > 0) {
        fx.x = target.x;
        fx.y = sigil_height(target);
    }
    if (fx.age % sigil_period != 0) return;
    for (auto& enemy : e.enemies) {
        if (enemy.hp <= 0 || std::abs(enemy.x - fx.x) > fx.range) continue;
        enemy.hp = (std::max)(0, enemy.hp - fx.damage);
        if (fx.age == sigil_period && !enemy.boss && enemy.hp > 0)
            enemy.root_ticks = scout_root_ticks;
    }
}

double shock_radius(const Enemy& enemy) {
    return enemy.boss ? 5.0 : 3.7;
}

void begin_enemy_attack(Enemy& enemy, Encounter& e) {
    enemy.shock = enemy.next_shock;
    // First attack is a swing. Shuffle one shock into each following group of four.
    const int slot = enemy.swings % 4;
    if (slot == 0) {
        std::uniform_int_distribution<int> choose(enemy.shock ? 1 : 0, 3);
        enemy.shock_slot = choose(e.random);
    }
    enemy.next_shock = slot == enemy.shock_slot;
    ++enemy.swings;
    if (enemy.shock) enemy.windup = enemy.boss ? 24 : 20;
    else enemy.windup = enemy.boss ? 15 : 10;
}

void advance_shock(SkillEffect& fx, Room& room, const Encounter& e) {
    if (fx.cast_phase != e.phase) return;
    const double radius = fx.range * fx.age / fx.lifetime;
    const double previous_radius = fx.range * (fx.age - 1) / fx.lifetime;
    for (size_t i = 0; i < room.size(); ++i) {
        auto& player = room[i];
        if (!connected(player) || !player.combat || player.hp <= 0 || fx.hit_players[i]) continue;
        const double x = xpos(room, player);
        const double distance = std::abs(x - fx.x);
        if (distance < previous_radius - 0.22 || distance > radius + 0.22) continue;
        if (player.height - floor_at(x, 0, false) > 0.9) continue;
        fx.hit_players[i] = true;
        damage_player(player, fx.damage, e);
    }
}

void advance_effects(Room& room, Encounter& e) {
    auto& effects = e.effects;
    effects.erase(std::remove_if(effects.begin(), effects.end(), [](const SkillEffect& fx) {
        return fx.age >= fx.lifetime;
    }), effects.end());
    for (auto& fx : effects) {
        ++fx.age;
        switch (fx.kind) {
            case EffectKind::blade: advance_blade(fx, e); break;
            case EffectKind::sigil: advance_sigil(fx, e); break;
            case EffectKind::shock: advance_shock(fx, room, e); break;
        }
    }
}
