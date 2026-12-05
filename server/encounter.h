#pragma once
// Simulation runs at 30 Hz in both the socket room and private solo process.
constexpr double step = 1.0 / 30.0;
constexpr double seal_x = 4.8;
struct Surface { double left, right, low, high; bool platform; };
constexpr Surface surfaces[] = {
    {-7,-4,1.1,1.1,true}, {-2.9,-0.6,2.15,2.15,true}, {1,3.4,1.25,1.25,true},
    {7,10,0,1.35,false}, {10,13,1.35,1.35,false}, {13,16,1.35,0,false},
    {16.8,20,1.15,1.15,true}
};
double floor_at(double x, double previous, bool platforms) {
    double result = 0;
    for (const auto& s : surfaces) {
        if (x < s.left || x > s.right) continue;
        if (s.platform && (!platforms || previous + 0.015 < s.low)) continue;
        result = (std::max)(result,s.low + (s.high-s.low)*(x-s.left)/(s.right-s.left));
    }
    return result;
}
struct Enemy {
    double x;
    int hp;
    bool boss;
    int facing = -1, windup = 0, cooldown = 24, swings = 0;
};
enum Phase { waiting, wave, intermission, guardian, won, lost };
struct Encounter {
    Phase phase = waiting;
    std::vector<Enemy> enemies;
    int delay = 0, bonus = 0;
};
double xpos(const Room& room, const Player& p) {
    constexpr double spawn[] = {-2.25,2.25,0};
    return spawn[&p-room.data()] + p.x*0.2;
}
void broadcast(Room& room, const std::string& line) {
    for (auto& p : room) if (connected(p) && p.combat) send_all(p.socket,line);
}
std::string world_state(const Room& room, const Encounter& e) {
    std::ostringstream out;
    out.precision(4);
    out << "WORLD " << e.phase << ' ' << e.bonus;
    for (const auto& p : room) out << ' ' << p.height << ':' << p.hp << ':' << p.facing;
    for (const auto& m : e.enemies)
        out << ' ' << m.x << ':' << floor_at(m.x,0,false) << ':' << m.hp << ':' << m.facing << ':' << m.swings << ':' << m.boss;
    return out.str()+"\n";
}
void send_level(Player& p) {
    std::ostringstream out;
    out << "LEVEL " << seal_x;
    for (const auto& s : surfaces)
        out << ' ' << s.left << ':' << s.right << ':' << s.low << ':' << s.high << ':' << s.platform;
    send_all(p.socket,out.str()+"\n");
}
void strike(Room& room, Player& p, Encounter& e) {
    auto now = std::chrono::steady_clock::now();
    if (p.hp <= 0 || now < p.next_attack) return;
    p.next_attack = now + std::chrono::milliseconds(380);
    broadcast(room,"ATK "+std::to_string(&p-room.data()+1)+" "+std::to_string(p.facing)+"\n");
    double nearest = p.role=='M' ? 5.0 : 1.85;
    Enemy* target = nullptr;
    for (auto& m : e.enemies) {
        double ahead = (m.x-xpos(room,p))*p.facing;
        if (m.hp<=0 || ahead < -0.12 || ahead > nearest ||
            std::abs(p.height-floor_at(m.x,0,false)) > (m.boss ? 2.1 : 1.45)) continue;
        nearest = ahead;
        target = &m;
    }
    if (target) target->hp = (std::max)(0,target->hp-25-e.bonus);
}
void simulate(Room& room, Encounter& e) {
    for (auto& p : room) {
        if (!connected(p) || !p.combat) continue;
        const double x = xpos(room,p);
        double ground = floor_at(x,p.height,true);
        p.vy -= 16*step;
        p.height += p.vy*step;
        p.grounded = p.height <= ground && p.vy <= 0;
        if (p.grounded) { p.height=ground; p.vy=0; }
        if (e.phase==waiting && p.hp>0 && std::abs(x-seal_x)<0.75 && p.height<0.7) {
            e.phase=wave;
            e.enemies={{7.7,50,false},{10.5,50,false}};
        }
    }
    if (e.phase==intermission && --e.delay<=0) {
        e.phase=guardian;
        e.enemies={{12,300,true}};
    }
    if (e.phase!=wave && e.phase!=guardian) return;
    bool alive=false;
    for (auto& m:e.enemies) {
        if (m.hp<=0) continue;
        alive=true;
        Player* target=nullptr;
        double closest=1000;
        for (auto& p:room) {
            if (!connected(p) || !p.combat || p.hp<=0) continue;
            double distance=std::abs(xpos(room,p)-m.x);
            if (distance<closest) { closest=distance; target=&p; }
        }
        if (!target) { e.phase=lost; return; }
        double reach=m.boss ? 1.75 : 1.05;
        if (m.windup>0) {
            if (--m.windup==0) {
                for (auto& p:room) {
                    if (!connected(p) || !p.combat || p.hp<=0) continue;
                    double ahead=(xpos(room,p)-m.x)*m.facing;
                    if (ahead>=-0.22 && ahead<=reach+0.15 && std::abs(p.height-floor_at(m.x,0,false))<1.35)
                        p.hp=(std::max)(0,p.hp-(m.boss ? 12 : 4));
                }
                m.cooldown=m.boss ? 36 : 42;
            }
        } else {
            m.facing=xpos(room,*target)>=m.x ? 1 : -1;
            if (m.cooldown>0) --m.cooldown;
            if (closest>reach*0.84) m.x+=m.facing*(m.boss ? 1.55 : 1.85)*step;
            else if (m.cooldown==0) { m.windup=m.boss ? 15 : 10; ++m.swings; }
        }
    }
    if (!alive && e.phase==wave) {
        e.bonus=5;
        for (auto& p:room) if (connected(p) && p.combat)
            broadcast(room,"REWARD "+std::to_string(&p-room.data()+1)+" 5\n");
        e.phase=intermission;
        e.delay=75;
    } else if (!alive) e.phase=won;
}
