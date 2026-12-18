import socket
import json
import struct
import os
import sys
import time

# PASTE YOUR NEW APPLICATION ID HERE
CLIENT_ID = "1496265192202567700" 

def log(msg):
    home = os.getenv("HOME")
    log_file = os.path.join(home, ".local/share/aniclist/logs/aniclist.log")
    os.makedirs(os.path.dirname(log_file), exist_ok=True)
    with open(log_file, "a") as f:
        f.write(f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] [discord-rpc] {msg}\n")

def get_ipc_path():
    runtime_dir = os.environ.get('XDG_RUNTIME_DIR', f'/run/user/{os.getuid()}')
    prefixes = [runtime_dir, '/tmp']
    for prefix in prefixes:
        for i in range(10):
            path = os.path.join(prefix, f'discord-ipc-{i}')
            if os.path.exists(path): return path
    return None

def main():
    if len(sys.argv) < 3: return
    details = sys.argv[2]
    state_text = sys.argv[3] if len(sys.argv) > 3 else ""
    start_time = int(sys.argv[4]) if (len(sys.argv) > 4 and sys.argv[4] != "") else int(time.time())
    
    path = get_ipc_path()
    if not path:
        log("Error: Discord IPC not found")
        return

    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(3)
        s.connect(path)
        
        # Handshake
        handshake = json.dumps({"v": 1, "client_id": CLIENT_ID}).encode('utf-8')
        s.sendall(struct.pack('<II', 0, len(handshake)) + handshake)
        s.recv(1024)

        # Set Activity
        activity = {
            "cmd": "SET_ACTIVITY",
            "args": {
                "pid": 0, 
                "activity": {
                    "details": details,
                    "state": state_text,
                    "timestamps": {"start": start_time},
                    "assets": {
                        "large_image": "anilist_logo", # This must match the name in Discord portal
                        "large_text": "AniList CLI"
                    }
                }
            },
            "nonce": str(time.time())
        }
        data = json.dumps(activity).encode('utf-8')
        s.sendall(struct.pack('<II', 1, len(data)) + data)
        
        log(f"Success: Updated Discord status to '{details}'")
        
        # Keep alive for 40s to ensure status persists until the next 30s refresh from Lua
        time.sleep(40)
        s.close()
    except Exception as e:
        log(f"Error: {e}")

if __name__ == "__main__":
    main()
