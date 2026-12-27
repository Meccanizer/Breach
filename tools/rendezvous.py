"""Optional Breach UDP introduction service. No game traffic or player names."""
import argparse
import socket
import time

TTL = 15
MAX_ROOMS = 4096


def serve(bind, port):
    rooms = {}
    sweep = 0
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
        udp.bind((bind, port))
        while True:
            packet, sender = udp.recvfrom(64)
            if len(packet) != 12:
                continue
            now = time.monotonic()
            if now >= sweep:
                rooms = {key: value for key, value in rooms.items() if value[1] > now}
                sweep = now + 2
            opcode, room = packet[:4], packet[4:]
            entry = rooms.get(room)
            if opcode == b"BRH1":
                if entry and entry[0] == sender:
                    entry[1] = now + TTL
                elif not entry and len(rooms) < MAX_ROOMS:
                    rooms[room] = [sender, now + TTL, 0]
            elif opcode == b"BRJ1" and entry and entry[1] > now and entry[2] <= now:
                entry[2] = now + 0.03
                # Only forward the observed source, never a client-supplied destination.
                udp.sendto(room + socket.inet_aton(sender[0]) + sender[1].to_bytes(2, "big"), entry[0])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bind", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=24580)
    args = parser.parse_args()
    serve(args.bind, args.port)
