#include <winsock2.h>
#include <algorithm>
#include <array>
#include <charconv>
#include <cstdio>
#include <string>
#include <string_view>

#pragma comment(lib, "Ws2_32.lib")

struct Player {
    SOCKET socket = INVALID_SOCKET;
    int x = 0;
    char role = 'W';
    bool wants_roster = false;
};
using Room = std::array<Player, 3>;

bool connected(const Player& player) {
    return player.socket != INVALID_SOCKET;
}

void leave(Player& player) {
    closesocket(player.socket);
    player = Player{};
}

bool send_all(SOCKET socket, std::string_view message) {
    while (!message.empty()) {
        int sent = send(socket, message.data(), static_cast<int>(message.size()), 0);
        if (sent <= 0) return false;
        message.remove_prefix(sent);
    }
    return true;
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
    bool lost_player;
    do {
        lost_player = false;
        const auto room = roster(players);
        const auto legacy = "STATE " + std::to_string(players[0].x) + " " +
                            std::to_string(players[1].x) + "\n";
        for (Player& player : players) {
            if (!connected(player) || (!player.wants_roster && !moved)) continue;
            if (!send_all(player.socket, player.wants_roster ? room : legacy)) {
                leave(player);
                lost_player = true;
            }
        }
        // Inform remaining roster subscribers if a send exposed a disconnect.
        moved = false;
    } while (lost_player);
}

void admit(SOCKET incoming, Room& players) {
    const DWORD send_timeout_ms = 1000;
    setsockopt(incoming, SOL_SOCKET, SO_SNDTIMEO,
               reinterpret_cast<const char*>(&send_timeout_ms), sizeof(send_timeout_ms));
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
    std::printf("Player %c joined\n", seat);
    publish(players);
}

void handle_command(Room& players, Player& sender, char command) {
    if (command == 'V') {
        // Opt in to the three-seat protocol after the existing seat handshake.
        sender.wants_roster = true;
        publish(players);
    } else if (command == 'W' || command == 'M') {
        sender.role = command;
        sender.wants_roster = true;
        publish(players);
    } else if (command == 'L' || command == 'R') {
        sender.x = std::clamp(sender.x + (command == 'R' ? 1 : -1), -100, 100);
        publish(players, true);
    }
}

bool run_room(SOCKET listener, Room& players, bool awaiting_host) {
    for (;;) {
        fd_set readable;
        FD_ZERO(&readable);
        FD_SET(listener, &readable);
        for (const Player& player : players) {
            if (connected(player)) FD_SET(player.socket, &readable);
        }
        // A room launched by the menu expires if its client never connects.
        timeval startup_limit{15, 0};
        const int count_ready = select(0, &readable, nullptr, nullptr, awaiting_host ? &startup_limit : nullptr);
        if (count_ready == SOCKET_ERROR) return false;
        if (count_ready == 0) return true;

        // Free disconnected seats before accepting a waiting replacement.
        for (Player& player : players) {
            if (!connected(player) || !FD_ISSET(player.socket, &readable)) continue;
            char commands[64];
            int count = recv(player.socket, commands, sizeof(commands), 0);
            if (count <= 0) {
                leave(player);
                publish(players);
                continue;
            }
            for (int i = 0; i < count && connected(player); ++i) {
                handle_command(players, player, commands[i]);
            }
        }
        if (FD_ISSET(listener, &readable)) {
            SOCKET incoming = accept(listener, nullptr, nullptr);
            if (incoming == INVALID_SOCKET) return false;
            admit(incoming, players);
            awaiting_host = false;
        }
        if (std::none_of(players.begin(), players.end(), connected)) return true;
    }
}

int main(int argc, char** argv) {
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
    WSADATA data{};
    if (WSAStartup(MAKEWORD(2, 2), &data) != 0) return 1;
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
        for (Player& player : players) if (connected(player)) leave(player);
    }
    if (!ok) std::fprintf(stderr, "Room socket error: %d\n", WSAGetLastError());
    if (listener != INVALID_SOCKET) closesocket(listener);
    WSACleanup();
    return ok ? 0 : 1;
}
