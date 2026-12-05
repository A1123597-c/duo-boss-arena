#ifdef _WIN32
#include <winsock2.h>
#include <windows.h>
#else
#include <unistd.h>
#include <sys/socket.h>
#include <sys/select.h>
#include <netinet/in.h>
#include <poll.h>
#include <csignal>
#include <cerrno>
using SOCKET = int;
constexpr int INVALID_SOCKET = -1, SOCKET_ERROR = -1;
inline void closesocket(SOCKET fd) { if (fd >= 0) close(fd); }
#endif
#include <vector>
#include <sstream>
#include <random>
#include <algorithm>
#include <array>
#include <charconv>
#include <cstdio>
#include <chrono>
#include <cmath>
#include <string>
#include <string_view>

#ifdef _WIN32
#pragma comment(lib, "Ws2_32.lib")
#endif

struct Player {
    SOCKET socket = INVALID_SOCKET;
    int x = 0;
    char role = 'W';
    bool wants_roster = false;
    bool combat = false;
    bool reading_chat = false, chat_too_long = false;
    std::string chat_hex;
    int hp = 100;
    bool local = false, grounded = true;
    double height = 0, vy = 0;
    int facing = 1;
    int skill_ready = 0;
    int dodge_ready = 0;
    int dodge_until = 0;
    bool invincible = false;
    std::chrono::steady_clock::time_point next_attack{};
    bool leaving = false;
    std::chrono::steady_clock::time_point heartbeat_deadline{};
};
using Room = std::array<Player, 3>;

bool connected(const Player& player) {
    return !player.leaving && (player.local || player.socket != INVALID_SOCKET);
}

void leave(Player& player) {
    closesocket(player.socket);
    player = Player{};
}

bool send_all(SOCKET socket, std::string_view message) {
    if (socket == INVALID_SOCKET) {
        return std::fwrite(message.data(),1,message.size(),stdout)==message.size() && std::fflush(stdout)==0;
    }
    while (!message.empty()) {
        int sent = send(socket, message.data(), static_cast<int>(message.size()), 0);
        if (sent <= 0) return false;
        message.remove_prefix(sent);
    }
    return true;
}

void send_to(Player& player, std::string_view message) {
    if (!player.leaving && !send_all(player.socket, message)) player.leaving = true;
}

// For each seat, publish either "-" or an authoritative class and position.
std::string roster(const Room& players) {
    std::string line = "ROOM";
    for (const Player& player : players) {
        line += ' ';
        if (connected(player)) {
            line += player.role;
            line += ':';
            line += std::to_string(player.x);
        } else {
            line += '-';
        }
    }
    return line + '\n';
}

void publish(Room& players, bool moved = false) {
    const auto room = roster(players);
    const auto legacy = "STATE " + std::to_string(players[0].x) + " " +
                        std::to_string(players[1].x) + "\n";
    for (Player& player : players) {
        if (connected(player) && (player.wants_roster || moved))
            send_to(player, player.wants_roster ? room : legacy);
    }
}

// Finish departures between dispatches. A roster write can uncover another dead peer.
void remove_departed(Room& players) {
    for (;;) {
        bool changed = false;
        for (Player& player : players) {
            if (!player.leaving) continue;
            leave(player);
            changed = true;
        }
        if (!changed) return;
        publish(players);
    }
}

void admit(SOCKET incoming, Room& players) {
#ifdef _WIN32
    const DWORD send_timeout_ms = 1000;
    setsockopt(incoming, SOL_SOCKET, SO_SNDTIMEO,
               reinterpret_cast<const char*>(&send_timeout_ms), sizeof(send_timeout_ms));
#else
    if (incoming >= FD_SETSIZE) { close(incoming); return; }
    const timeval timeout{1, 0};
    setsockopt(incoming, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
#endif
    auto free_slot = std::find_if_not(players.begin(), players.end(), connected);
    if (free_slot == players.end()) {
        send_all(incoming, "0");
        closesocket(incoming);
        return;
    }
    const auto index = free_slot - players.begin();
    const char seat = static_cast<char>('1' + index);
    if (!send_all(incoming, std::string_view(&seat, 1))) {
        closesocket(incoming);
        return;
    }
    *free_slot = {incoming, 0, index == 1 ? 'M' : 'W', false};
    free_slot->facing = index==1 ? -1 : 1;
    std::printf("Player %c joined\n", seat);
    publish(players);
}

#include "encounter.h"

void handle_command(Room& players, Player& sender, char command, Encounter& encounter) {
    if (command == 'Q' && !sender.local) {
        sender.leaving = true;
    } else if (command == 'H' && sender.combat && !sender.local) {
        // Only clients that opt in must keep sending heartbeats, even when idle.
        sender.heartbeat_deadline = std::chrono::steady_clock::now() + std::chrono::seconds(15);
    } else if (command == 'C') {
        if (!sender.combat) {
            const auto seat = &sender - players.data();
            for (auto& effect : encounter.effects) effect.hit_players[seat] = false;
        }
        sender.combat = true;
        send_level(sender);
        send_to(sender,world_state(players,encounter));
    } else if (command == 'K' && sender.combat) {
        cast_skill(players, sender, encounter);
    } else if ((command == 'E' || command == '<' || command == '>') && sender.combat) {
        int direction = sender.facing;
        if (command == '<') direction = -1;
        if (command == '>') direction = 1;
        start_dodge(sender, direction, encounter);
    } else if (command == 'I' && sender.combat && sender.hp > 0) {
        sender.invincible = !sender.invincible;
    } else if (command == 'U' && sender.combat && sender.hp>0 && sender.grounded) {
        sender.vy=8.2;
        sender.grounded=false;
    } else if (command == 'J' && sender.combat) {
        strike(players,sender,encounter);
    } else if (command == 'V') {
        // Opt in to the three-seat protocol after the existing seat handshake.
        sender.wants_roster = true;
        publish(players);
    } else if (command == 'W' || command == 'M') {
        sender.role = command;
        sender.wants_roster = true;
        publish(players);
    } else if (command == 'L' || command == 'R') {
        if (sender.hp <= 0 || encounter.tick < sender.dodge_until) return;
        sender.facing = command == 'R' ? 1 : -1;
        sender.x = std::clamp(sender.x + (command == 'R' ? 1 : -1), -100, 100);
        publish(players, true);
    }
}

// T + hex-encoded UTF-8 + newline keeps arbitrary text out of the command stream.
bool valid_chat(std::string_view hex) {
    if (hex.empty() || hex.size()%2 != 0) return false;
    auto digit = [](char c) {
        if (c >= '0' && c <= '9') return c-'0';
        if (c >= 'a' && c <= 'f') return c-'a'+10;
        return -1;
    };
    std::string utf8;
    int characters = 0;
    bool has_text = false;
    for (size_t i=0; i<hex.size(); i+=2) {
        int hi=digit(hex[i]), lo=digit(hex[i+1]);
        if (hi<0 || lo<0) return false;
        unsigned char byte=static_cast<unsigned char>(hi*16+lo);
        if (byte<32 || byte==127) return false;
        if ((byte & 0xc0)!=0x80) ++characters;
        if (byte!=' ') has_text=true;
        utf8.push_back(static_cast<char>(byte));
    }
    if (!has_text || characters > 120) return false;
#ifdef _WIN32
    return MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,
        utf8.data(),static_cast<int>(utf8.size()),nullptr,0)>0;
#else
    const auto* data = reinterpret_cast<const unsigned char*>(utf8.data());
    for (size_t i = 0; i < utf8.size();) {
        const unsigned lead = data[i++];
        if (lead < 128) continue;
        if (lead < 0xc2 || lead > 0xf4) return false;
        const unsigned count = lead < 0xe0 ? 1 : (lead < 0xf0 ? 2 : 3);
        if (i + count > utf8.size()) return false;
        const unsigned second = data[i];
        if ((lead == 0xe0 && second < 0xa0) || (lead == 0xed && second >= 0xa0) ||
            (lead == 0xf0 && second < 0x90) || (lead == 0xf4 && second >= 0x90)) return false;
        for (unsigned j = 0; j < count; ++j)
            if ((data[i++] & 0xc0) != 0x80) return false;
    }
    return true;
#endif
}

void receive_byte(Room& players, Player& p, char byte, Encounter& encounter) {
    if (!p.reading_chat) {
        if (byte=='T' && p.combat) p.reading_chat=true;
        else handle_command(players,p,byte,encounter);
        return;
    }
    if (byte=='\n') {
        if (!p.chat_too_long && valid_chat(p.chat_hex)) {
            broadcast(players,"CHAT "+std::to_string(&p-players.data()+1)+" "+p.chat_hex+"\n");
        }
        p.reading_chat=false;
        p.chat_too_long=false;
        p.chat_hex.clear();
    } else if (p.chat_hex.size()<960) {
        p.chat_hex.push_back(byte);
    } else {
        p.chat_too_long=true;
    }
}

bool run_room(SOCKET listener, Room& players, bool awaiting_host) {
    Encounter encounter;
    bool had_player=false;
    using Clock=std::chrono::steady_clock;
    auto next=Clock::now();
    for (;;) {
        // A room launched by the menu expires if its client never connects.
        const bool tick = std::any_of(players.begin(),players.end(),[](const Player& p){return connected(p) && p.combat;});
        auto now=Clock::now();
        if (!tick) next=now;
        if (tick && now>=next) {
            simulate(players,encounter);
            broadcast(players,world_state(players,encounter));
            next=now+std::chrono::microseconds(33333);
        }
        remove_departed(players);
        if (had_player && std::none_of(players.begin(), players.end(), connected)) return true;
        fd_set readable;
        FD_ZERO(&readable);
        FD_SET(listener, &readable);
        for (const Player& player : players) {
            if (connected(player)) FD_SET(player.socket, &readable);
        }
        timeval tick_wait{0,static_cast<long>(std::clamp<long long>(
            std::chrono::duration_cast<std::chrono::microseconds>(next-Clock::now()).count(),0,33333))};
        timeval startup_limit{15, 0};
        int nfds = 0;
#ifndef _WIN32
        nfds = listener + 1;
        for (const auto& p : players) nfds = std::max(nfds, p.socket + 1);
#endif
        const int count_ready = select(nfds, &readable, nullptr, nullptr, tick ? &tick_wait : (awaiting_host ? &startup_limit : nullptr));
        if (count_ready == SOCKET_ERROR) return false;
        if (count_ready == 0 && awaiting_host) return true;

        // Free disconnected seats before accepting a waiting replacement.
        for (Player& player : players) {
            if (!connected(player) || !FD_ISSET(player.socket, &readable)) continue;
            char commands[64];
            int count = recv(player.socket, commands, sizeof(commands), 0);
            if (count <= 0) {
                player.leaving = true;
                continue;
            }
            for (int i = 0; i < count && connected(player); ++i) {
                receive_byte(players, player, commands[i],encounter);
            }
        }
        now = Clock::now();
        for (Player& player : players) {
            if (player.heartbeat_deadline != Clock::time_point{} && now >= player.heartbeat_deadline)
                player.leaving = true;
        }
        remove_departed(players);
        if (FD_ISSET(listener, &readable)) {
            SOCKET incoming = accept(listener, nullptr, nullptr);
            if (incoming == INVALID_SOCKET) return false;
            admit(incoming, players);
            awaiting_host = false;
            had_player=true;
        }
        if (had_player && std::none_of(players.begin(), players.end(), connected)) return true;
    }
}

// A private game uses the same simulation with anonymous pipes and no TCP listener.
int solo() {
    Room players{};
    auto& p=players.front();
    p.local=true;
    Encounter encounter;
#ifdef _WIN32
    HANDLE input=GetStdHandle(STD_INPUT_HANDLE);
#endif
    send_all(INVALID_SOCKET,"1");
    for (;;) {
#ifdef _WIN32
        DWORD available=0;
        if (!PeekNamedPipe(input,nullptr,0,nullptr,&available,nullptr)) break;
        if (available) {
            char buf[64];
            DWORD read=0;
            if (!ReadFile(input,buf,(std::min)(available,DWORD(sizeof(buf))),&read,nullptr) || !read) break;
            for (DWORD i=0;i<read;++i) receive_byte(players,p,buf[i],encounter);
        }
#else
        pollfd input{STDIN_FILENO, POLLIN, 0};
        if (poll(&input, 1, 0) > 0) {
            char buf[64];
            const auto count = read(STDIN_FILENO, buf, sizeof(buf));
            if (count <= 0) break;
            for (int i=0; i<count; ++i) receive_byte(players,p,buf[i],encounter);
        }
#endif
        if (p.combat) {
            simulate(players,encounter);
            if (!send_all(INVALID_SOCKET,world_state(players,encounter))) break;
        }
#ifdef _WIN32
        Sleep(33);
#else
        usleep(33000);
#endif
    }
    return 0;
}

int main(int argc, char** argv) {
#ifndef _WIN32
    signal(SIGPIPE, SIG_IGN);
#endif
    if (argc==2 && std::string_view(argv[1])=="--solo") return solo();
    unsigned short port = 19740;
    bool lan = false;
    bool hosted = false;
    for (int i = 1; i < argc; ++i) {
        std::string_view option = argv[i];
        if (option == "--lan") {
            lan = true;
        } else if (option == "--hosted") {
            hosted = true;
        } else if (option == "--port" && i + 1 < argc) {
            std::string_view value = argv[++i];
            auto parsed = std::from_chars(value.data(), value.data() + value.size(), port);
            if (parsed.ec != std::errc{} || parsed.ptr != value.data() + value.size() || port == 0) {
                std::fputs("Invalid port (1-65535)\n", stderr);
                return 2;
            }
        } else {
            std::fputs("Usage: room.exe [--lan] [--port number] [--hosted]\n", stderr);
            return 2;
        }
    }
#ifdef _WIN32
    WSADATA data{};
    if (WSAStartup(MAKEWORD(2, 2), &data) != 0) return 1;
#endif
    SOCKET listener = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(lan ? INADDR_ANY : INADDR_LOOPBACK);
    address.sin_port = htons(port);
    bool ok = false;
    if (listener != INVALID_SOCKET &&
        bind(listener, reinterpret_cast<sockaddr*>(&address), sizeof(address)) == 0 &&
        listen(listener, SOMAXCONN) == 0) {
        std::printf("Waiting for players on %s:%u (3 seats)\n", lan ? "0.0.0.0" : "127.0.0.1",
                    static_cast<unsigned>(port));
        std::fflush(stdout);  // The local launcher waits for this readiness line.
        Room players{};
        ok = run_room(listener, players, hosted);
        for (Player& player : players) if (player.socket != INVALID_SOCKET) leave(player);
    }
#ifdef _WIN32
    if (!ok) std::fprintf(stderr, "Room socket error: %d\n", WSAGetLastError());
    if (listener != INVALID_SOCKET) closesocket(listener);
    WSACleanup();
#else
    if (!ok) std::perror("Room socket");
    closesocket(listener);
#endif
    return ok ? 0 : 1;
}
