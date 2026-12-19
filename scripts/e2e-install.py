#!/usr/bin/env python3
"""Boot a live ISO in QEMU, install to a virtual disk, and boot the disk.

usage: e2e-install.py ISO OUTDIR [--timeout SECONDS] [--boot-timeout SECONDS] [--disk PATH]

Phase 1 boots the live ISO with an empty target disk, captures installer-step
screenshots (step-01-live-welcome.png, step-02-account-setup.png,
step-03-install-finished.png), and runs the live installer over D-Bus until
it powers off. Phase 2 boots the installed disk on its own, verifies that the
display manager starts, and captures step-04-disk-boot.png.

Environment:
  QEMU          QEMU binary (default: qemu-system-x86_64)
  QEMU_MEMORY   Guest RAM (default: 6G)
  QEMU_ARGS     Extra QEMU arguments
  OVMF_CODE     Path to UEFI code firmware (auto-detected if unset)
  OVMF_VARS     Path to UEFI vars template (auto-detected if unset)
"""
from __future__ import annotations

import argparse
import base64
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

DISK_SIZE = 40 * 1024**3  # sparse; the install writes ~14 GB
POLL_INTERVAL = 0.2

INSTALL_PREFIX = "e2e-install:"
INSTALL_EMERGENCY = f"{INSTALL_PREFIX} emergency mode"
INSTALL_PASS = f"{INSTALL_PREFIX} PASS"
INSTALL_FAIL = f"{INSTALL_PREFIX} FAIL"
INSTALL_END = f"{INSTALL_PREFIX} end"
INSTALL_STAGES = [
    ("live-welcome", "step-01-live-welcome.png"),
    ("account-setup", "step-02-account-setup.png"),
    ("install-finished", "step-03-install-finished.png"),
]

BOOT_PREFIX = "e2e-boot:"
BOOT_EMERGENCY = f"{BOOT_PREFIX} emergency mode"
BOOT_FAILED_UNITS = f"{BOOT_PREFIX} failed units"
BOOT_END = f"{BOOT_PREFIX} end"
BOOT_PASS = f"{BOOT_PREFIX} PASS"
BOOT_SHOT = "step-04-disk-boot.png"

FIRMWARE_PATHS = [
    ("/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_VARS_4M.fd"),
    ("/usr/share/OVMF/OVMF_CODE.fd", "/usr/share/OVMF/OVMF_VARS.fd"),
    ("/usr/share/edk2/ovmf/OVMF_CODE.fd", "/usr/share/edk2/ovmf/OVMF_VARS.fd"),
    ("/usr/share/qemu/edk2-x86_64-code.fd", "/usr/share/qemu/edk2-i386-vars.fd"),
]

GUEST_SCRIPT = """#!/usr/bin/python3
from __future__ import annotations

import os
import subprocess
import sys
import time

PREFIX = "e2e-install:"
BUS = "org.gnome.Installer1"
OBJECT = "/org/gnome/Installer"
LIVE_USER = "live"
SETUP_USER = "gnome-initial-setup"
SEAT = "seat0"
CLEANUP_MARKER = "/etc/dakota-live-cleanup-pending"


class Failed(Exception):
    pass


def say(text: str) -> None:
    print(f"{PREFIX} {text}", flush=True)


def output(*cmd: str) -> str:
    return subprocess.run(cmd, capture_output=True, text=True).stdout


def sessions() -> list[tuple[str, str, str]]:
    rows = []
    for line in output("loginctl", "list-sessions", "--no-legend").splitlines():
        fields = line.split()
        if len(fields) >= 4:
            rows.append((fields[0], fields[2], fields[3]))
    return rows


def on_seat(rows: list[tuple[str, str, str]], user: str) -> bool:
    return any(u == user and seat == SEAT for _, u, seat in rows)


def active_user() -> str:
    ident = output("loginctl", "show-seat", SEAT, "--property=ActiveSession", "--value").strip()
    return next((u for sid, u, _ in sessions() if sid == ident), "")


def wait(seconds: float, condition, every: float = 0.5):
    deadline = time.monotonic() + seconds
    while True:
        value = condition()
        if value or time.monotonic() >= deadline:
            return value
        time.sleep(every)


def installer():
    import dbus
    try:
        proxy = dbus.SystemBus().get_object(BUS, OBJECT)
        iface = dbus.Interface(proxy, dbus_interface=BUS)
        iface.GetStatus()
        return iface
    except dbus.DBusException:
        return None


def run_install() -> None:
    import dbus
    if not wait(300, lambda: on_seat(sessions(), LIVE_USER)):
        raise Failed("the live session did not start")
    daemon = wait(60, installer)
    if not daemon:
        raise Failed("the install daemon did not answer")

    time.sleep(8)
    say("STAGE live-welcome")
    time.sleep(3)

    offered = [disk for disk in daemon.GetDisks() if not disk[6]]
    if not offered:
        raise Failed("the installer offers no disk to install on")
    name, ident = str(offered[0][0]), str(offered[0][1])
    daemon.Install(
        name,
        ident,
        dbus.Dictionary({"encrypt": dbus.Boolean(False), "secure-boot": dbus.Boolean(False)}, signature="sv"),
    )
    say(f"installing on {name}")

    def state() -> str:
        return str(daemon.GetStatus()[0])

    wait(300, lambda: state() != "preparing", every=1)
    if state() != "installing":
        raise Failed(f"the install did not start: {state()} ({daemon.GetStatus()[5]})")

    daemon.HandOver()
    if not wait(120, lambda: not on_seat(sessions(), LIVE_USER), every=0.5):
        raise Failed("the live session did not hand over")
    if not wait(60, lambda: active_user() == SETUP_USER, every=0.5):
        raise Failed(f"screen went to {active_user() or 'nobody'}, not {SETUP_USER}")

    time.sleep(8)
    say("STAGE account-setup")
    time.sleep(3)

    step = ""
    deadline = time.monotonic() + 1800
    while state() == "installing":
        if time.monotonic() >= deadline:
            raise Failed(f"the install did not finish within 30 minutes (at: {step})")
        current = str(daemon.GetStatus()[1])
        if current != step:
            step = current
            say(f"progress {step}")
        time.sleep(5)

    if state() != "finished":
        raise Failed(f"install ended as {state()}: {daemon.GetStatus()[5]}")
    if not os.path.exists(CLEANUP_MARKER):
        raise Failed("install did not schedule live session cleanup")

    say("STAGE install-finished")
    time.sleep(5)
    say("PASS")


def main() -> int:
    try:
        run_install()
    except Failed as exc:
        say(f"FAIL {exc}")
    except Exception as exc:
        say(f"FAIL {type(exc).__name__}: {exc}")
    finally:
        say("end")
        subprocess.run(["sync"])
        subprocess.run(["systemctl", "poweroff"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
"""

INSTALL_UNIT = """[Unit]
Description=Install from the live ISO and report milestones on the serial port
After=display-manager.service dakota-installer.service

[Service]
Type=oneshot
TimeoutStartSec=infinity
StandardOutput=file:/dev/ttyS0
StandardError=file:/dev/ttyS0
LoadCredential=e2e-install-guest
ExecStart=/usr/bin/python3 %d/e2e-install-guest
"""

INSTALL_EMERGENCY_UNIT = f"""[Unit]
Description=Report emergency mode on the serial port
DefaultDependencies=no

[Service]
Type=oneshot
StandardOutput=file:/dev/ttyS0
ExecStart=/usr/bin/echo {INSTALL_EMERGENCY}
"""

BOOT_CHECK_UNIT = f"""[Unit]
Description=Report installed disk boot result on the serial port
Requires=display-manager.service
After=display-manager.service

[Service]
Type=oneshot
StandardOutput=file:/dev/ttyS0
ExecStartPre=/usr/bin/sleep 10
ExecStartPre=/usr/bin/systemctl is-active --quiet display-manager.service
ExecStart=/usr/bin/echo {BOOT_FAILED_UNITS}
ExecStart=-/usr/bin/systemctl list-units --failed --no-legend --plain
ExecStart=/usr/bin/echo {BOOT_END}
ExecStart=/usr/bin/echo {BOOT_PASS}
"""

BOOT_EMERGENCY_UNIT = f"""[Unit]
Description=Report emergency mode on the serial port
DefaultDependencies=no

[Service]
Type=oneshot
StandardOutput=file:/dev/ttyS0
ExecStart=/usr/bin/echo {BOOT_EMERGENCY}
"""


def find_firmware() -> tuple[str, str]:
    """Locate OVMF code and vars firmware files."""
    env_code = os.environ.get("OVMF_CODE")
    env_vars = os.environ.get("OVMF_VARS")
    if env_code and env_vars:
        if Path(env_code).is_file() and Path(env_vars).is_file():
            return env_code, env_vars
        raise SystemExit(f"OVMF firmware not found at OVMF_CODE={env_code}, OVMF_VARS={env_vars}")
    for code, variables in FIRMWARE_PATHS:
        if Path(code).is_file() and Path(variables).is_file():
            return code, variables
    raise SystemExit("no OVMF/edk2 firmware found; install ovmf or edk2-ovmf")


def find_converter() -> str:
    """Locate ImageMagick convert/magick binary."""
    for cmd in ("magick", "convert"):
        found = shutil.which(cmd)
        if found:
            return found
    raise SystemExit("ImageMagick (magick or convert) is required")


def smbios_credentials(items: dict[str, str]) -> list[str]:
    """Encode systemd credentials as QEMU SMBIOS type-11 arguments."""
    args: list[str] = []
    for name, text in items.items():
        encoded = base64.b64encode(text.encode()).decode()
        args += ["-smbios", f"type=11,value=io.systemd.credential.binary:{name}={encoded}"]
    return args


def qemu_base_cmd(code: str, variables: Path, serial: Path, drives: list[str], creds: dict[str, str]) -> list[str]:
    """Build common QEMU command line for UEFI headless boot with monitor stdio."""
    qemu = os.environ.get("QEMU", "qemu-system-x86_64")
    if shutil.which(qemu) is None:
        raise SystemExit(f"QEMU binary not found: {qemu}")
    memory = os.environ.get("QEMU_MEMORY", "6G")
    if os.access("/dev/kvm", os.W_OK):
        accel = ["-machine", "q35,accel=kvm", "-cpu", "host"]
    else:
        accel = ["-machine", "q35", "-cpu", "max"]
    extra = shlex.split(os.environ.get("QEMU_ARGS", ""))
    return [
        qemu,
        *accel,
        "-smp", "4",
        "-m", memory,
        "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={code}",
        "-drive", f"if=pflash,format=raw,unit=1,file={variables}",
        *drives,
        *smbios_credentials(creds),
        "-nic", "none",
        "-display", "none",
        "-vga", "virtio",
        "-serial", f"file:{serial}",
        "-monitor", "stdio",
        "-no-reboot",
        *extra,
    ]


def capture_screenshot(proc: subprocess.Popen[bytes], png_path: Path, work: Path, converter: str) -> None:
    """Ask QEMU monitor for a screendump and convert it to PNG."""
    if proc.poll() is not None or proc.stdin is None:
        raise RuntimeError(f"cannot capture {png_path.name}: QEMU is not running")
    ppm_path = work / f"{png_path.stem}.ppm"
    ppm_path.unlink(missing_ok=True)
    proc.stdin.write(f"screendump {ppm_path}\n".encode())
    proc.stdin.flush()

    deadline = time.monotonic() + 10
    last_size = -1
    while time.monotonic() < deadline:
        if ppm_path.is_file():
            size = ppm_path.stat().st_size
            if size > 0 and size == last_size:
                break
            last_size = size
        time.sleep(0.05)

    if not ppm_path.is_file() or ppm_path.stat().st_size == 0:
        raise RuntimeError(f"QEMU produced no screenshot for {png_path.name}")

    subprocess.run([converter, str(ppm_path), str(png_path)], check=True)
    ppm_path.unlink(missing_ok=True)
    if not png_path.is_file() or png_path.stat().st_size == 0:
        raise RuntimeError(f"failed to convert screenshot {png_path.name}")
    print(f"==> {png_path.name}", flush=True)


def marker_line(line: str, prefix: str) -> str:
    """Drop console noise glued in front of a marker such as 'e2e-install:'."""
    line = line.strip()
    at = line.find(prefix)
    return line[at:] if at > 0 else line


def stop_qemu(proc: subprocess.Popen[bytes]) -> None:
    """Gracefully stop QEMU through its monitor, then terminate if needed."""
    if proc.poll() is None and proc.stdin is not None:
        try:
            proc.stdin.write(b"quit\n")
            proc.stdin.flush()
            proc.wait(timeout=20)
            return
        except (BrokenPipeError, OSError, subprocess.TimeoutExpired):
            pass
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=15)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=5)


def install_and_capture(
    iso: Path,
    disk: Path,
    out: Path,
    work: Path,
    code: str,
    vars_template: Path,
    converter: str,
    timeout: int,
) -> None:
    """Boot the live ISO, capture installer screenshots, and install onto disk."""
    variables = work / "install-vars.fd"
    shutil.copyfile(vars_template, variables)
    serial = out / "install-serial.log"
    serial.write_text("")
    qemu_log = out / "install-qemu.log"

    drives = [
        "-drive", f"if=none,id=iso,format=raw,readonly=on,file={iso}",
        "-device", "virtio-blk-pci,drive=iso,bootindex=1",
        "-drive", f"if=none,id=target,format=raw,file={disk}",
        "-device", "virtio-blk-pci,drive=target,serial=e2e-install-target,bootindex=2",
    ]
    creds = {
        "systemd.extra-unit.e2e-install.service": INSTALL_UNIT,
        "systemd.extra-unit.e2e-emergency.service": INSTALL_EMERGENCY_UNIT,
        "systemd.unit-dropin.graphical.target": "[Unit]\nWants=e2e-install.service\n",
        "systemd.unit-dropin.emergency.target": "[Unit]\nWants=e2e-emergency.service\n",
        "e2e-install-guest": GUEST_SCRIPT,
    }
    cmd = qemu_base_cmd(code, variables, serial, drives, creds)

    stage_files = dict(INSTALL_STAGES)
    captured: set[str] = set()
    seen_lines = 0
    outcome: tuple[bool, str] | None = None

    def consume_serial() -> None:
        nonlocal seen_lines, outcome
        text = serial.read_text(errors="replace")
        complete = text[: text.rfind("\n") + 1]  # a half-written last line waits
        lines = [marker_line(ln, INSTALL_PREFIX) for ln in complete.splitlines()]
        for line in lines[seen_lines:]:
            if line == INSTALL_EMERGENCY:
                outcome = (False, "live ISO dropped to emergency mode")
                break
            if line.startswith(f"{INSTALL_PREFIX} STAGE "):
                stage = line.split(" STAGE ", 1)[1].strip()
                if stage in stage_files and stage not in captured:
                    capture_screenshot(proc, out / stage_files[stage], work, converter)
                    captured.add(stage)
            elif line.startswith(f"{INSTALL_PREFIX} progress "):
                print(f"    {line}", flush=True)
            elif line == INSTALL_PASS:
                outcome = (True, "")
                break
            elif line.startswith(f"{INSTALL_FAIL} "):
                outcome = (False, line[len(INSTALL_FAIL) + 1:].strip())
                break
        seen_lines = len(lines)

    with qemu_log.open("w") as qlog:
        proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=qlog)
        try:
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                consume_serial()
                if outcome is not None:
                    break
                if proc.poll() is not None:
                    consume_serial()
                    if outcome is None:
                        outcome = (False, f"QEMU exited with status {proc.returncode} during install")
                    break
                time.sleep(POLL_INTERVAL)

            if outcome is None:
                outcome = (False, f"install did not finish within {timeout} seconds")
            elif outcome[0]:
                try:
                    proc.wait(timeout=120)
                except subprocess.TimeoutExpired:
                    outcome = (False, "guest did not power off after install")
        finally:
            stop_qemu(proc)

    if not outcome[0]:
        tail = serial.read_text(errors="replace")[-3000:].strip()
        if tail:
            print(tail, file=sys.stderr)
        raise RuntimeError(f"install phase failed: {outcome[1]}")
    missing = [fname for stage, fname in INSTALL_STAGES if stage not in captured or not (out / fname).is_file()]
    if missing:
        raise RuntimeError(f"missing installer screenshots: {', '.join(missing)}")


def failed_units(console: str) -> list[str]:
    """Extract failed systemd unit names from disk boot serial log."""
    if BOOT_FAILED_UNITS not in console or BOOT_END not in console:
        return []
    listing = console.split(BOOT_FAILED_UNITS, 1)[1].split(BOOT_END, 1)[0]
    return [line.split()[0] for line in listing.splitlines() if line.strip()]


def boot_disk_and_capture(
    disk: Path,
    out: Path,
    work: Path,
    code: str,
    vars_template: Path,
    converter: str,
    timeout: int,
) -> None:
    """Boot the installed disk image and capture the boot screenshot."""
    variables = work / "boot-vars.fd"
    shutil.copyfile(vars_template, variables)
    serial = out / "disk-serial.log"
    serial.write_text("")
    qemu_log = out / "disk-qemu.log"

    drives = [
        "-drive", f"if=none,id=disk,format=raw,snapshot=on,file={disk}",
        "-device", "virtio-blk-pci,drive=disk,bootindex=1",
    ]
    creds = {
        "systemd.extra-unit.e2e-boot-check.service": BOOT_CHECK_UNIT,
        "systemd.extra-unit.e2e-boot-emergency.service": BOOT_EMERGENCY_UNIT,
        "systemd.unit-dropin.graphical.target": "[Unit]\nWants=e2e-boot-check.service\n",
        "systemd.unit-dropin.emergency.target": "[Unit]\nWants=e2e-boot-emergency.service\n",
    }
    cmd = qemu_base_cmd(code, variables, serial, drives, creds)

    outcome: tuple[bool, str] | None = None
    with qemu_log.open("w") as qlog:
        proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=qlog)
        try:
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                lines = [marker_line(ln, BOOT_PREFIX) for ln in serial.read_text(errors="replace").splitlines()]
                if BOOT_EMERGENCY in lines:
                    outcome = (False, "installed disk dropped to emergency mode")
                    break
                if BOOT_PASS in lines:
                    capture_screenshot(proc, out / BOOT_SHOT, work, converter)
                    outcome = (True, "")
                    break
                if proc.poll() is not None:
                    outcome = (False, f"QEMU exited with status {proc.returncode} during disk boot")
                    break
                time.sleep(POLL_INTERVAL)
            if outcome is None:
                outcome = (False, f"installed disk did not reach display manager within {timeout} seconds")
        finally:
            stop_qemu(proc)

    for unit in failed_units(serial.read_text(errors="replace")):
        print(f"::warning::installed disk: {unit} failed during boot", file=sys.stderr)
    if not outcome[0]:
        tail = serial.read_text(errors="replace")[-3000:].strip()
        if tail:
            print(tail, file=sys.stderr)
        raise RuntimeError(f"disk boot failed: {outcome[1]}")
    if not (out / BOOT_SHOT).is_file():
        raise RuntimeError(f"missing disk boot screenshot: {BOOT_SHOT}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("iso", type=Path, help="Live ISO path")
    parser.add_argument("outdir", type=Path, help="Output directory for screenshots and serial logs")
    parser.add_argument("--timeout", type=int, default=1800, help="Install timeout in seconds (default: 1800)")
    parser.add_argument("--boot-timeout", type=int, default=300, help="Disk boot timeout in seconds (default: 300)")
    parser.add_argument("--disk", type=Path, help="Path for the installed raw disk (default: temporary file)")
    args = parser.parse_args()

    if not args.iso.is_file():
        print(f"ERROR: no such ISO: {args.iso}", file=sys.stderr)
        return 1

    code, vars_file = find_firmware()
    converter = find_converter()
    out = args.outdir.resolve()
    out.mkdir(parents=True, exist_ok=True)
    temp_root = os.environ.get("RUNNER_TEMP") or None

    with tempfile.TemporaryDirectory(dir=temp_root) as tmp:
        work = Path(tmp)
        disk = args.disk.resolve() if args.disk else (work / "installed.raw")
        disk.parent.mkdir(parents=True, exist_ok=True)
        with disk.open("wb") as fh:
            fh.truncate(DISK_SIZE)

        try:
            install_and_capture(args.iso.resolve(), disk, out, work, code, Path(vars_file), converter, args.timeout)
            boot_disk_and_capture(disk, out, work, code, Path(vars_file), converter, args.boot_timeout)
        except Exception as exc:
            print(f"ERROR: {exc}", file=sys.stderr)
            return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
