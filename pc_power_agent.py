import ctypes
import hmac
import json
import os
import socket
import subprocess
import threading
import time

HOST = "0.0.0.0"
PORT = 9997
SECRET_TOKEN = "CHANGE_ME_SECRET_TOKEN"
LOG_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pc_power_agent.log")


class MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [
        ("dwLength", ctypes.c_ulong),
        ("dwMemoryLoad", ctypes.c_ulong),
        ("ullTotalPhys", ctypes.c_ulonglong),
        ("ullAvailPhys", ctypes.c_ulonglong),
        ("ullTotalPageFile", ctypes.c_ulonglong),
        ("ullAvailPageFile", ctypes.c_ulonglong),
        ("ullTotalVirtual", ctypes.c_ulonglong),
        ("ullAvailVirtual", ctypes.c_ulonglong),
        ("sullAvailExtendedVirtual", ctypes.c_ulonglong),
    ]


class FILETIME(ctypes.Structure):
    _fields_ = [("dwLowDateTime", ctypes.c_ulong), ("dwHighDateTime", ctypes.c_ulong)]


def _ft_to_int(ft: FILETIME) -> int:
    return (ft.dwHighDateTime << 32) | ft.dwLowDateTime


_prev_cpu = None


def get_cpu_load_percent() -> int:
    global _prev_cpu
    try:
        idle, kernel, user = FILETIME(), FILETIME(), FILETIME()
        ctypes.windll.kernel32.GetSystemTimes(
            ctypes.byref(idle), ctypes.byref(kernel), ctypes.byref(user)
        )
        i, k, u = _ft_to_int(idle), _ft_to_int(kernel), _ft_to_int(user)
        if _prev_cpu is None:
            _prev_cpu = (i, k, u)
            return 0
        pi, pk, pu = _prev_cpu
        _prev_cpu = (i, k, u)
        di = i - pi
        dk = k - pk
        du = u - pu
        total = dk + du
        if total <= 0:
            return 0
        busy = total - di
        return max(0, min(100, int(round((busy * 100.0) / total))))
    except Exception:
        return -1


def get_ram_percent() -> int:
    try:
        stat = MEMORYSTATUSEX()
        stat.dwLength = ctypes.sizeof(MEMORYSTATUSEX)
        ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(stat))
        return int(stat.dwMemoryLoad)
    except Exception:
        return -1


def get_gpu_stats() -> tuple[int, int, str]:
    try:
        out = subprocess.check_output(
            [
                "nvidia-smi",
                "--query-gpu=temperature.gpu,utilization.gpu,name",
                "--format=csv,noheader,nounits",
            ],
            timeout=2.0,
            creationflags=0x08000000,
        ).decode("utf-8", errors="ignore").strip()
        if out:
            line = out.splitlines()[0]
            parts = [p.strip() for p in line.split(",")]
            if len(parts) >= 3:
                return int(float(parts[0])), int(float(parts[1])), parts[2]
    except Exception:
        pass
    return -1, -1, ""


_cached_stats = {
    "ok": True,
    "gpuTemp": -1,
    "gpuLoad": -1,
    "gpuName": "",
    "cpuTemp": -1,
    "cpuLoad": 0,
    "ramPercent": -1,
}
_stats_lock = threading.Lock()


def stats_updater() -> None:
    global _cached_stats
    while True:
        gpu_temp, gpu_load, gpu_name = get_gpu_stats()
        ram_pct = get_ram_percent()
        cpu_load = get_cpu_load_percent()
        with _stats_lock:
            _cached_stats = {
                "ok": True,
                "gpuTemp": gpu_temp,
                "gpuLoad": gpu_load,
                "gpuName": gpu_name,
                "cpuTemp": -1,
                "cpuLoad": cpu_load,
                "ramPercent": ram_pct,
            }
        time.sleep(3)


def log(msg: str) -> None:
    try:
        ts = time.strftime("%Y-%m-%d %H:%M:%S")
        with open(LOG_FILE, "a", encoding="utf-8") as f:
            f.write(f"[{ts}] {msg}\n")
    except Exception:
        pass


def handle_client(conn: socket.socket, addr) -> None:
    try:
        conn.settimeout(4.0)
        data = conn.recv(1024)
        if not data:
            return
        req = json.loads(data.decode("utf-8", errors="ignore").strip())
        cmd = str(req.get("cmd", "")).lower().strip()
        token = str(req.get("token", "")).strip()

        if not hmac.compare_digest(token, SECRET_TOKEN):
            log(f"REJECTED invalid token from {addr[0]}:{addr[1]} (cmd={cmd})")
            conn.sendall(b'{"ok":false,"msg":"Sai ma bao mat (Token)"}\n')
            return

        if cmd == "ping":
            conn.sendall(b'{"ok":true,"msg":"pong"}\n')
        elif cmd == "stats":
            with _stats_lock:
                payload = json.dumps(_cached_stats, ensure_ascii=False) + "\n"
            conn.sendall(payload.encode("utf-8"))
        elif cmd == "restart":
            log(f"RESTART requested from {addr[0]}:{addr[1]}")
            conn.sendall(b'{"ok":true,"msg":"Dang khoi dong lai may sau 2 giay..."}\n')
            subprocess.Popen(["shutdown", "/r", "/t", "2", "/f"], creationflags=0x08000000)
        elif cmd == "shutdown":
            log(f"SHUTDOWN requested from {addr[0]}:{addr[1]}")
            conn.sendall(b'{"ok":true,"msg":"Dang tat may sau 2 giay..."}\n')
            subprocess.Popen(["shutdown", "/s", "/t", "2", "/f"], creationflags=0x08000000)
        else:
            conn.sendall(b'{"ok":false,"msg":"Lenh khong hop le"}\n')
    except Exception as e:
        log(f"ERROR handling {addr}: {e}")
    finally:
        try:
            conn.close()
        except Exception:
            pass


def main() -> None:
    log(f"PC Power Agent started on {HOST}:{PORT}")
    threading.Thread(target=stats_updater, daemon=True).start()
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((HOST, PORT))
    srv.listen(8)
    while True:
        conn, addr = srv.accept()
        threading.Thread(target=handle_client, args=(conn, addr), daemon=True).start()


if __name__ == "__main__":
    main()
