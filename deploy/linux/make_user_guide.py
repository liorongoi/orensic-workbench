"""Write docs/linux-user-install.pdf: installing Lucida on a Linux server WITHOUT root, with
install-user.sh (one script that fetches, builds, configures and starts everything in the
user's home folder), for a server with an NVIDIA L40S.

    python deploy/linux/make_user_guide.py [--out docs/linux-user-install.pdf]

It shares its layout with make_install_guide.py (the full guide for an installation as root).
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from reportlab.platypus import CondPageBreak  # noqa: E402

from make_install_guide import (A4, ACCENT, PKG, REPO, VERSION, Doc, Image, P, PageBreak,  # noqa: E402
                                ParagraphStyle, Rule, Spacer, box, bullets, checklist, code, h1, mm,
                                section, small, step, sub, table)

TITLE = f"Lucida {VERSION}: installing on Linux without root"
C = "<font face='Courier'>{}</font>".format


def on_page(canvas, doc):
    canvas.saveState()
    if doc.page > 1:
        from make_install_guide import GREY, MINT
        canvas.setFont("Helvetica", 8)
        canvas.setFillColor(GREY)
        canvas.drawString(18 * mm, 12 * mm, TITLE)
        canvas.drawRightString(A4[0] - 18 * mm, 12 * mm, f"Page {doc.page}")
        canvas.setStrokeColor(MINT)
        canvas.setLineWidth(0.8)
        canvas.line(18 * mm, 16 * mm, A4[0] - 18 * mm, 16 * mm)
    canvas.restoreState()


def story():
    s = [Spacer(1, 22 * mm)]
    icon = REPO / "brand" / "lucida-icon-256.png"
    if icon.is_file():
        s += [Image(str(icon), width=22 * mm, height=22 * mm, hAlign="LEFT"), Spacer(1, 6 * mm)]
    s += [
        P("Lucida", ParagraphStyle("t0", parent=h1, fontSize=28, leading=34)),
        P("Installing on a Linux server without root", ParagraphStyle("t1", parent=h1, fontSize=18, leading=24,
                                                                      textColor=ACCENT)),
        Spacer(1, 3 * mm), Rule(thickness=2), Spacer(1, 5 * mm),
        P("One script, <b>install-user.sh</b>, installs Lucida completely under your own account: no "
          f"{C('sudo')}, no system packages, no files outside your home folder. It fetches and builds "
          "everything Lucida needs (a private Python, every library, the NVIDIA CUDA 12 and cuDNN 9 libraries, "
          "FFmpeg, the web interface; the AI models come with Lucida), writes the settings, starts Lucida, and "
          "runs the acceptance self-test. Examiners then use Lucida in Chrome on their own PCs, exactly as with "
          "the installation as root."),
        P("What only an administrator can do (the NVIDIA driver, the firewall, starting at boot) the script "
          "<b>checks and reports</b>, and never tries. Page 2 lists those items, so you can ask for them in one go."),
        Spacer(1, 3 * mm),
    ]
    s += table([["This guide assumes", ""],
                ["Server", "x86_64, 64 GB RAM, NVIDIA L40S (48 GB), Ubuntu 22.04 / 24.04 LTS or Red Hat Enterprise "
                 "Linux 9 (also Rocky, Alma 9), on the network"],
                ["Your account", "An ordinary user account (no sudo needed), logged in with SSH or at the console"],
                ["Disk", "About 5 GB for the programs in your home folder, plus up to 10 GB more while it builds; "
                 "case data needs its own room (hundreds of GB for video)"],
                ["Internet", "For the full install: github.com, pypi.org, files.pythonhosted.org, nodejs.org "
                 "(through your proxy is fine), with --online. Without internet: the offline package (step 3, option B; the installer is offline by default and never connects without --online)"],
                ["Time", "15 to 30 minutes, most of it downloading (about 4 GB)"],
                ["Examiner PCs", "Google Chrome; administrator rights once, to trust the server's certificate"]],
               [36 * mm, 136 * mm])
    s += [P("Grey boxes are commands: type them on the server unless the box title says otherwise. Green boxes say "
            "what you should see. Orange boxes matter for security or evidence. Lines starting with # are "
            "comments.", small), PageBreak()]

    # ------------------------------------------------------------------------------------------
    s += section("What needs an administrator")
    s += [P("Lucida installs and runs without any of these; what changes is noted in the last column. Check them "
            "yourself with the commands below (none needs root), and send the list of what is missing to your "
            "administrator. The installer prints the same items, marked <b>ADMIN</b>, at the end.")]
    s += table([["Item", "Check it yourself", "Ask the administrator for", "Without it"],
                ["NVIDIA driver R525 or newer (550+ recommended for the L40S)", C("nvidia-smi"),
                 "Install the NVIDIA data-centre driver (the root guide, step 2). Not the CUDA toolkit: Lucida "
                 "brings its own CUDA libraries", "Models run on the CPU (slower)"],
                ["The card's device files exist and you may open them",
                 C("ls -l /dev/nvidia*"),
                 C("sudo systemctl enable --now nvidia-persistenced") + " (creates them at boot); if you lack "
                 "access: " + C("sudo usermod -aG video,render &lt;you&gt;"),
                 "Models run on the CPU"],
                ["Port 8443 open in the server's firewall",
                 C("firewall-cmd --list-ports") + " (Red Hat) or ask",
                 C("sudo firewall-cmd --permanent --add-port=8443/tcp; sudo firewall-cmd --reload") + " (Red Hat), "
                 + C("sudo ufw allow 8443/tcp") + " (Ubuntu, if ufw is on)",
                 "Only the server itself can open Lucida"],
                ["Lingering for your account", C("loginctl show-user $USER -p Linger"),
                 C("sudo loginctl enable-linger &lt;you&gt;") + " (the installer first tries this itself; many "
                 "servers allow it)",
                 "Lucida stops when you log out, and does not start after a reboot"]],
               [36 * mm, 34 * mm, 62 * mm, 40 * mm])
    s += [box("Everything else the root installation does is done here under your account: Lucida runs as "
              "<b>you</b>, so the case data folder belongs to you and is readable by you only (mode 700). Use a "
              "dedicated account (for example <i>lucida</i>) if several people administer the server, so the "
              "evidence does not live in one person's home folder.", "warn")]

    # 1 ---------------------------------------------------------------------------------------
    s += step(1, "Check the server")
    s += [code("grep -E '^(NAME|VERSION_ID)=' /etc/os-release\nuname -m\nldd --version | head -1\n"
               "nvidia-smi\nls -l /dev/nvidia*\ndf -h ~")]
    s += [box(f"Ubuntu 22.04 / 24.04 or Red Hat (Rocky, Alma) 9; {C('x86_64')}; glibc 2.34 or newer; "
              f"{C('nvidia-smi')} showing <i>NVIDIA L40S</i>, about 46068 MiB, driver 525 or higher; "
              f"{C('/dev/nvidia0')}, {C('/dev/nvidiactl')} and {C('/dev/nvidia-uvm')} with "
              f"{C('crw-rw-rw-')} (or a group you are in); at least 15 GB free in your home folder.", "check")]
    s += [P("Anything missing from that list goes to your administrator (page 2). You can carry on meanwhile: "
            "Lucida works on the CPU, and uses the L40S as soon as the driver is there (then type "
            f"{C('lucida restart')}).")]

    # 2 ---------------------------------------------------------------------------------------
    s += step(2, "Copy the installer to the server")
    s += [P("Copy <b>install-user.sh</b> (from the project's <i>linux</i> folder, or "
            f"{C('deploy/linux/install-user.sh')} in the repository) to your home folder on the server:")]
    s += [code("scp install-user.sh <your user>@<server address>:~/", "On your PC (PowerShell or Terminal)")]
    s += [P("Or, on a server with internet, download it straight from GitHub:")]
    s += [code("curl -fLO https://raw.githubusercontent.com/liorongoi/\\\n"
               "orensic-workbench/main/deploy/linux/install-user.sh")]

    # 3 ---------------------------------------------------------------------------------------
    s += step(3, "Run it")
    s += [sub("Option A: a server WITH internet (builds everything; add --online)")]
    s += [code("cd ~\nbash install-user.sh --online")]
    s += [P("It checks the server, then, all as you and all inside your home folder:")]
    s += bullets(
        f"downloads the Lucida source, including the AI models (each pinned by SHA-256);",
        f"installs a private Python {C('3.12')} with uv (checked against its published SHA-256), every "
        "Python library, and <b>ONNX Runtime 1.26 for CUDA 12 with the CUDA 12 and cuDNN 9 libraries</b>: the "
        "build that runs Lucida's models on the L40S (Ada architecture) with only the driver installed;",
        "downloads a static FFmpeg, and a temporary Node.js to build the web interface (removed afterwards);",
        f"installs it all in {C('~/.local/opt/lucida')}, the command {C('lucida')} in {C('~/.local/bin')}, "
        f"the settings in {C('~/.config/lucida/workbench.ini')} (sized for this server: on a 64 GB L40S server, "
        f"two GPU jobs at once) and the case data in {C('~/.local/share/lucida')};",
        "sets up a <b>systemd user service</b> (or, where there is none, a background process with a "
        f"{C('@reboot')} entry in your crontab), starts Lucida on HTTPS port 8443 with sign-in, and runs the "
        "self-test and the GPU check.")
    s += [P(f"If it asks <i>Some items need an administrator... Continue?</i>, press Enter: Lucida installs and "
            f"works, and the items are listed again at the end. Add {C('--yes')} to skip that question.")]
    s += [sub("Option B: no internet on the server (offline package)")]
    s += [P(f"Copy the offline package {C(PKG + '.tar.gz')} and its {C('.sha256')} to the server (see the "
            "quick guide, step 3, for where to download it). It contains install-user.sh too:")]
    s += [code(f"sha256sum -c {PKG}.tar.gz.sha256\ntar -xzf {PKG}.tar.gz\ncd {PKG}\n./install-user.sh")]
    s += [P(f"Or, from anywhere: {C('bash install-user.sh --package ' + PKG + '.tar.gz')}. Nothing is "
            "downloaded; every file is checked against the package's SHA-256 list.", small)]
    s += [CondPageBreak(70 * mm), sub("Useful options")]
    s += table([["Option", "What it does"],
                ["--data /srv/lucida-data", "Case data elsewhere (a big disk you can write to). Kept on upgrade and uninstall"],
                ["--port 9443", "Another port (1024 or above: lower ports need root)"],
                ["--local-only", "Only this server can open Lucida, over http://127.0.0.1 (no certificate needed)"],
                ["--hostname lucida.lab.local", "Extra names or addresses examiners type, added to the certificate"],
                ["--prefix DIR", "Programs elsewhere than ~/.local/opt/lucida"],
                ["--cpu-only", "Skip the CUDA libraries (about 3 GB less), for a server without a GPU"],
                ["--keep-cache", "Keep the downloads in ~/.cache/lucida-install for a faster reinstall"],
                ["--help", "Every option"]],
               [50 * mm, 122 * mm], mono=(0,))

    # 4 ---------------------------------------------------------------------------------------
    s += step(4, "Read the end of the output")
    s += [code("""== Acceptance self-test (a few minutes)
...
  OK    self-test passed (log in /home/you/.local/share/lucida/logs)

== Graphics card
Graphics card:   NVIDIA L40S, 44 GB
...
RESULT: models run on the GPU

== Done: Lucida 0.3.0, installed without root
  Open Lucida in Chrome on an examiner PC at:
      https://10.20.30.40:8443
  First install the certificate authority on each examiner PC (once):
      /home/you/.local/share/lucida/tls/workbench-ca.crt
      SHA-256 3A:7F:...:C2
  The first person to open Lucida creates the administrator account.

  Lucida works now. These need an administrator (nothing was changed for them):
  - firewalld is on: for other PCs to reach Lucida an administrator opens the port: ...""",
               "End of the output")]
    s += [box("If <i>RESULT: models run on the CPU</i>: one of the first two administrator items on page 2 is "
              f"missing. Once it is fixed, type {C('lucida restart')} and {C('lucida gpu')}; no reinstall is "
              "needed.", "note")]
    s += [P(f"If {C('lucida')} is <i>command not found</i> in this terminal, open a new one (the installer added "
            f"{C('~/.local/bin')} to your PATH in {C('~/.profile')}).", small)]

    # 5 ---------------------------------------------------------------------------------------
    s += step(5, "Trust the server's certificate on each examiner PC")
    s += [P("Once per PC. Copy the certificate authority from the server, and check that its SHA-256 matches the "
            "server's:")]
    s += [code("scp <your user>@<server address>:.local/share/lucida/tls/workbench-ca.crt lucida-ca.crt\n"
               "certutil -hashfile lucida-ca.crt SHA256", "On a Windows PC (PowerShell)")]
    s += [code("lucida ca", "On the server, to compare")]
    s += [P("Then install it, in a PowerShell opened with <b>Run as administrator</b>, and restart Chrome:")]
    s += [code("certutil -addstore -f Root lucida-ca.crt", "On a Windows PC, as administrator")]
    s += [P(f"Mac: {C('sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain lucida-ca.crt')}. "
            "Linux PC and Group Policy: see the full root guide, step 7.", small)]
    s += [box("The certificate authority's private key is in your data folder "
              f"({C('~/.local/share/lucida/tls')}), readable only by you. Never copy that folder to a PC: only "
              f"{C('workbench-ca.crt')}.", "warn")]

    # 6 ---------------------------------------------------------------------------------------
    s += step(6, "Open Lucida in Chrome and create the administrator")
    s += [code("https://<server address>:8443", "In Chrome's address bar")]
    s += [box("Lucida's first-start screen, with no certificate warning. <i>Connection not private</i>: step 5 on "
              "this PC. <i>Connection timed out</i>: the firewall item on page 2.", "check")]
    s += bullets(
        "Create the <b>administrator</b> (user name, full name, a password of at least 12 characters) now, "
        "before you share the address.",
        "Your name (top right) &gt; <b>Users...</b>: add each examiner with a role, and a <b>second "
        "administrator</b> for safe keeping.")

    # 7 ---------------------------------------------------------------------------------------
    s += step(7, "Confirm and record")
    s += [code("lucida status     # active (running), or: Lucida is running (PID ...)\n"
               "lucida gpu        # RESULT: models run on the GPU\n"
               "lucida selftest   # All checks passed.\n"
               "loginctl show-user $USER -p Linger   # Linger=yes: starts at boot")]
    s += [P(f"The self-test log is in {C('~/.local/share/lucida/logs')}; keep it with the lab's validation "
            f"records. {C('lucida version')} shows exactly what was built (Python, ONNX Runtime and FFmpeg "
            "versions, with SHA-256).")]

    # ------------------------------------------------------------------------------------------
    s += section("Everyday operation")
    s += table([["Command", "What it does"],
                ["lucida status", "Is Lucida running"],
                ["lucida start / stop / restart", "Start, stop, or restart after changing the settings"],
                ["lucida log", "Follow its log (Ctrl+C to leave)"],
                ["lucida selftest", "The acceptance self-test"],
                ["lucida gpu", "The graphics card, the driver, and where each model runs"],
                ["lucida check", "Check the server again (driver, devices, port, disk, lingering)"],
                ["lucida ca", "The certificate authority and its SHA-256 fingerprint"],
                ["lucida backup --output FILE", "A backup of all case data"],
                ["lucida version", "Version and build record"],
                ["bash install-user.sh", "Upgrade: run the newer installer; settings, case data and the certificate are kept"],
                ["lucida uninstall", "Remove the programs and the service; keep the case data and settings"],
                ["lucida uninstall --purge", "Also delete the case data and settings (asks twice; back up first)"]],
               [58 * mm, 114 * mm], mono=(0,))
    s += [P(f"Settings are in {C('~/.config/lucida/workbench.ini')}; each key is described in "
            f"{C('~/.local/opt/lucida/docs/deployment.md')}. After a change: {C('lucida restart')}.")]

    s += [CondPageBreak(80 * mm), sub("If something goes wrong")]
    s += table([["Problem", "Fix"],
                ["<i>this installer is for an ordinary account</i>", "You ran it as root or with sudo. Run it as "
                 "yourself; as root use install.sh from the offline package instead (a system service)."],
                ["Lucida stops when I log out, or is not running after a reboot", "Lingering is off: ask for "
                 f"{C('sudo loginctl enable-linger &lt;you&gt;')}. Meanwhile, after logging in: {C('lucida start')}."],
                ["<i>no systemd user service manager</i>", f"You switched user with {C('su')}, or the server has "
                 "none. Log in directly over SSH as that user and run the installer again; otherwise Lucida runs "
                 "as a background process, which also works."],
                ["Models run on the CPU", f"{C('nvidia-smi')} must work and {C('ls -l /dev/nvidia*')} must show "
                 f"{C('/dev/nvidia-uvm')} that you can open (page 2). Then {C('lucida restart; lucida gpu')}."],
                ["Chrome: connection timed out", "The server's firewall (page 2), or a network firewall between "
                 f"the PCs and the server. On the server, {C('curl -k https://127.0.0.1:8443/api/health')} must answer."],
                ["Chrome: wrong name in certificate, or <i>Invalid host header</i>", f"Add the name or address to "
                 f"{C('allowed_hosts')} in the settings, then {C('lucida restart')}."],
                ["<i>port 8443 is already in use</i>", f"Another program (perhaps a root installation of Lucida) "
                 f"uses it: run again with {C('--port 9443')}."],
                ["<i>free disk for programs</i> too small, or a disk quota", f"Use {C('--prefix')} and "
                 f"{C('--data')} on a disk with room that you can write to."],
                ["<i>no offline package found</i>", "Put the package (.tar.gz, or all its .part pieces) in the same "
                 "folder as install-user.sh, or name it with --package FILE (step 3, option B)."],
                ["Lucida does not start", f"{C('lucida log')} (or {C('journalctl --user -u lucida -n 80')}) says why."]],
               [52 * mm, 120 * mm])

    s += [sub("Sign-off")]
    s += checklist(f"{C('nvidia-smi')} shows the L40S, driver 525 or newer (550+ recommended)",
                   "install-user.sh finished with <i>Done</i>; the ADMIN items, if any, sent to the administrator",
                   f"{C('lucida status')}: running; lingering on ({C('Linger=yes')})",
                   f"{C('lucida gpu')}: models run on the GPU",
                   "Self-test passed; log kept",
                   "Certificate trusted on each examiner PC; Chrome opens Lucida with no warning",
                   "Administrator and a second administrator created; examiners added")
    s += [Spacer(1, 6), P("Installed by: ____________________   Account: ____________   Date: ____________   "
                          "Server: ____________________", small)]
    return s


def build(out: Path) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    doc = Doc(str(out), pagesize=A4, leftMargin=19 * mm, rightMargin=19 * mm, topMargin=18 * mm,
              bottomMargin=22 * mm, title=TITLE, author="Lucida",
              subject="Installing Lucida on a Linux server with an NVIDIA L40S, without root")
    doc.multiBuild(story(), onFirstPage=on_page, onLaterPages=on_page)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(REPO / "docs" / "linux-user-install.pdf"))
    a = ap.parse_args()
    build(Path(a.out))
    print(a.out)
