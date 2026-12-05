import base64
import hashlib
import json
import re
import struct
import threading
import uuid
from datetime import datetime, timedelta, timezone


def utc_time(delay=0):
    return (datetime.now(timezone.utc) + timedelta(seconds=delay)).isoformat(timespec="microseconds").replace("+00:00", "Z")


class Socket:
    def __init__(self, handler):
        self.handler = handler
        self.lock = threading.Lock()

    def send(self, payload, opcode=1):
        if not isinstance(payload, bytes):
            payload = json.dumps(payload).encode()
        length = len(payload)
        prefix = bytes([0x80 | opcode])
        if length < 126:
            prefix += bytes([length])
        elif length < 65536:
            prefix += bytes([126]) + struct.pack("!H", length)
        else:
            prefix += bytes([127]) + struct.pack("!Q", length)
        with self.lock:
            self.handler.wfile.write(prefix + payload)
            self.handler.wfile.flush()


class SyncPlayFixture:
    def __init__(self):
        self.time_offset = 0
        self.lock = threading.RLock()
        self.sockets = {}
        self.membership = {}
        self.groups = {}
        self.capabilities = {}

    def utc_time(self, delay=0):
        return utc_time(self.time_offset + delay)

    def device(self, handler, query):
        match = re.search(r'DeviceId=(?:"([^"]+)"|([^,\s]+))', handler.headers.get("Authorization", ""), re.IGNORECASE)
        return query.get("deviceid") or ((match.group(1) or match.group(2)) if match else "missing-device")

    def handle(self, handler, path, query, body):
        if path == "/socket":
            self.socket(handler, self.device(handler, query))
            return True
        if path == "/GetUtcTime":
            received = self.utc_time()
            handler.json_response({"RequestReceptionTime": received, "ResponseTransmissionTime": self.utc_time()})
            return True
        if path == "/Sessions/Capabilities/Full":
            with self.lock:
                self.capabilities[self.device(handler, query)] = body
            handler.empty_response()
            return True
        if not path.startswith("/SyncPlay/"):
            return False
        device = self.device(handler, query)
        with self.lock:
            self.request(handler, device, path.rsplit("/", 1)[1], body)
        return True

    def socket(self, handler, device):
        key = handler.headers.get("Sec-WebSocket-Key", "")
        if not key:
            handler.json_response({"Error": "WebSocket handshake required"}, 400)
            return
        accept = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        handler.send_response(101)
        handler.send_header("Upgrade", "websocket")
        handler.send_header("Connection", "Upgrade")
        handler.send_header("Sec-WebSocket-Accept", accept)
        handler.end_headers()
        socket = Socket(handler)
        with self.lock:
            self.sockets[device] = socket
        try:
            while True:
                prefix = handler.rfile.read(2)
                if len(prefix) != 2:
                    break
                opcode = prefix[0] & 15
                length = prefix[1] & 127
                if length == 126:
                    length = struct.unpack("!H", handler.rfile.read(2))[0]
                elif length == 127:
                    length = struct.unpack("!Q", handler.rfile.read(8))[0]
                mask = handler.rfile.read(4) if prefix[1] & 128 else None
                payload = handler.rfile.read(length)
                if mask:
                    payload = bytes(value ^ mask[index % 4] for index, value in enumerate(payload))
                if opcode == 8:
                    socket.send(payload, 8)
                    break
                if opcode == 9:
                    socket.send(payload, 10)
        except (OSError, ValueError, struct.error):
            pass
        finally:
            with self.lock:
                if self.sockets.get(device) is socket:
                    del self.sockets[device]
            handler.close_connection = True

    def info(self, group):
        state = "Idle" if group["stopped"] else "Playing" if group["playing"] else "Paused"
        return {"GroupId": group["id"], "GroupName": group["name"], "State": state, "Participants": list(group["members"]), "LastUpdatedAt": self.utc_time()}

    def emit(self, devices, message):
        for device in list(devices):
            socket = self.sockets.get(device)
            if socket:
                try:
                    socket.send(message)
                except OSError:
                    pass

    def update(self, group, devices=None):
        queue = {"Playlist": group["playlist"], "PlayingItemIndex": group["index"], "StartPositionTicks": group["position"], "IsPlaying": group["playing"], "LastUpdate": self.utc_time(), "Reason": "NewPlaylist", "RepeatMode": "RepeatNone", "ShuffleMode": "Sorted"}
        self.emit(devices if devices is not None else group["members"], {"MessageType": "SyncPlayGroupUpdate", "Data": {"GroupId": group["id"], "Type": "PlayQueue", "Data": queue}})

    def command(self, group, kind, delay=0.15):
        if not 0 <= group["index"] < len(group["playlist"]):
            return
        self.emit(group["members"], {"MessageType": "SyncPlayCommand", "Data": {"GroupId": group["id"], "PlaylistItemId": group["playlist"][group["index"]]["PlaylistItemId"], "Command": kind, "PositionTicks": group["position"], "When": self.utc_time(delay), "EmittedAt": self.utc_time()}})

    def request(self, handler, device, action, body):
        if action == "List":
            handler.json_response([self.info(group) for group in self.groups.values()])
            return
        if action == "New":
            group_id = uuid.uuid4().hex
            group = {"id": group_id, "name": body.get("GroupName", "Together"), "members": set(), "playlist": [], "index": -1, "position": 0, "playing": True, "ready": set(), "stopped": False}
            self.groups[group_id] = group
            handler.json_response(self.info(group))
            return
        if action == "Join":
            group = self.groups.get(body.get("GroupId"))
            if group is None:
                handler.json_response({"Error": "No such group"}, 404)
                return
            old = self.groups.get(self.membership.get(device))
            if old:
                old["members"].discard(device)
            self.membership[device] = group["id"]
            group["members"].add(device)
            group["ready"].discard(device)
            self.update(group, [device])
            handler.empty_response()
            return
        group = self.groups.get(self.membership.get(device))
        if group is None:
            handler.json_response({"Error": "Not in group"}, 403)
            return
        if group["stopped"] and action in ["Ready", "Buffering"]:
            self.command(group, "Stop")
            handler.empty_response()
            return
        if action == "Leave":
            group["members"].discard(device)
            group["ready"].discard(device)
            self.membership.pop(device, None)
        elif action == "SetNewQueue":
            group["stopped"] = False
            group["playlist"] = [{"ItemId": item, "PlaylistItemId": uuid.uuid4().hex} for item in body["PlayingQueue"]]
            group["index"] = body.get("PlayingItemPosition", 0)
            group["position"] = body.get("StartPositionTicks", 0)
            group["ready"].clear()
            self.update(group)
        elif action in ["NextItem", "PreviousItem"]:
            current = group["playlist"][group["index"]] if group["playlist"] else {}
            if body.get("PlaylistItemId") == current.get("PlaylistItemId"):
                index = group["index"] + (1 if action == "NextItem" else -1)
                if 0 <= index < len(group["playlist"]):
                    group["stopped"] = False
                    group["index"] = index
                    group["position"] = 0
                    group["ready"].clear()
                    self.update(group)
        elif action == "Seek":
            group["position"] = body["PositionTicks"]
            group["ready"].clear()
            self.command(group, "Seek")
        elif action == "Pause":
            group["playing"] = False
            self.command(group, "Pause")
        elif action == "Unpause":
            group["playing"] = True
            if group["members"] <= group["ready"]:
                self.command(group, "Unpause")
        elif action == "Buffering":
            group["ready"].discard(device)
            self.command(group, "Pause")
        elif action == "Ready":
            current = group["playlist"][group["index"]] if group["playlist"] else {}
            if body.get("PlaylistItemId") == current.get("PlaylistItemId"):
                group["ready"].add(device)
                if group["members"] <= group["ready"]:
                    self.command(group, "Unpause" if group["playing"] else "Pause")
        elif action == "Stop":
            group["stopped"] = True
            group["playing"] = False
            self.command(group, "Stop")
        elif action != "Ping":
            handler.json_response({"Error": "Unsupported SyncPlay endpoint"}, 404)
            return
        handler.empty_response()
