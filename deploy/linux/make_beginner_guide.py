"""Write docs/linux-offline-beginner-guide.pdf: a step-by-step guide for someone who has never used
Linux, installing Lucida on a server with NO internet and NO root (administrator) rights, with the
offline package, check-prereqs.sh and install-user.sh. Every step says what to type, what you
should see, and what to do if you see something else.

    python deploy/linux/make_beginner_guide.py [--out docs/linux-offline-beginner-guide.pdf]

It shares its layout with make_install_guide.py.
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

TITLE = f"Lucida {VERSION}: offline installation for Linux beginners"
C = "<font face='Courier'>{}</font>".format
B = f"{PKG}.tar.gz"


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
    s = [Spacer(1, 18 * mm)]
    icon = REPO / "brand" / "lucida-icon-256.png"
    if icon.is_file():
        s += [Image(str(icon), width=20 * mm, height=20 * mm, hAlign="LEFT"), Spacer(1, 5 * mm)]
    s += [
        P("Lucida", ParagraphStyle("t0", parent=h1, fontSize=28, leading=34)),
        P("Installing on an offline Linux server, step by step", ParagraphStyle(
            "t1", parent=h1, fontSize=18, leading=24, textColor=ACCENT)),
        P("For people who have never used Linux. No internet and no administrator rights needed.",
          ParagraphStyle("t2", parent=h1, fontSize=11, leading=15)),
        Spacer(1, 3 * mm), Rule(thickness=2), Spacer(1, 5 * mm),
        P("You will copy a few files from your own computer to the server, type about ten short commands, and "
          "read what the server answers. This guide shows <b>every command</b>, <b>what you should see</b> after "
          "it, and <b>what to do</b> if you see something else. Nothing here can damage the server: the scripts "
          "only write inside your own home folder, and the check script changes nothing at all."),
        Spacer(1, 2 * mm),
    ]
    s += [P("<b>What you get</b>", ParagraphStyle("wg", parent=h1, fontSize=13, leading=17))]
    s += table([["File", "What it is", "Do I need it?"],
                [B, "The whole of Lucida in one file (about 2.4 GB): Python, every library, the NVIDIA CUDA "
                 "libraries, FFmpeg, the AI models and the web interface. Nothing is downloaded later.",
                 "Yes"],
                [B + ".sha256", "A short text file with the package's fingerprint, used to prove the big file "
                 "was copied without damage.", "Yes (small)"],
                [B + ".part00, .part01 ...", "Only if the package was split into pieces for copying. The "
                 "installer joins them itself; copy all the pieces.", "Only if you have them"],
                ["check-prereqs.sh", "The <b>check</b>: looks at the server and lists anything missing, and who "
                 "must fix it (you or the administrator). Changes nothing.", "Yes"],
                ["install-user.sh", "The <b>installer</b>: installs and starts Lucida in your home folder, "
                 "without root. Also inside the package.", "Yes"],
                ["uninstall-user.sh", "The <b>uninstaller</b>: removes Lucida again, keeping your cases unless "
                 "you ask otherwise (last page).", "Only to remove"],
                ["linux-offline-beginner-guide.pdf", "This guide.", "Read it on your PC"]],
               [46 * mm, 98 * mm, 28 * mm], mono=(0,))
    s += [box("Keep all of these files <b>together in one folder</b>, on your PC and later on the server. The "
              "scripts look for the package next to themselves.", "note")]
    s += [PageBreak()]

    # ------------------------------------------------------------------------------------------
    s += section("Five words you need")
    s += table([["Word", "Meaning"],
                ["Terminal", "A window where you type commands instead of clicking. On Windows: <b>PowerShell</b> "
                 "(Start menu, type PowerShell). On a Mac: <b>Terminal</b> (Cmd+Space, type Terminal)."],
                ["Command", "One line of text you type, then press <b>Enter</b>. Type it exactly, including "
                 "spaces and capital letters. You can copy and paste: in most terminals, paste is right-click "
                 "or Ctrl+Shift+V (Cmd+V on a Mac)."],
                ["Prompt", f"What the server shows when it waits for your next command, ending in {C('$')}, for "
                 f"example {C('lior@lucida-srv:~$')}. If you do not see it, the last command is still working: "
                 "wait."],
                [f"Home folder ({C('~')})", f"Your own folder on the server, for example {C('/home/lior')}. "
                 f"{C('~')} is short for it. Everything Lucida installs goes in there."],
                ["Administrator (root, sudo)", "The person who manages the server. You do not need them to "
                 "install Lucida; the check tells you exactly what to ask them for, if anything."]],
               [36 * mm, 136 * mm])
    s += [P("Grey boxes are commands to type. Their title says where: <b>on your PC</b> or <b>on the "
            "server</b>. Lines starting with # are comments: do not type them. Green boxes show what you should "
            "see. Orange boxes matter.", small)]
    s += [sub("What you need before you start")]
    s += bullets(
        f"The server's <b>address</b> (for example {C('10.20.30.40')} or {C('lucida-srv')}) and your <b>user "
        "name and password</b> on it. Ask the administrator if you do not have them.",
        "A PC on the same network as the server, with the files above.",
        "About 15 GB free in your home folder on the server, and 30 to 45 minutes.")

    # 1 ---------------------------------------------------------------------------------------
    s += step(1, "Check the files on your PC (optional, 2 minutes)")
    s += [P("This proves the package you received is complete. Open a terminal on your PC in the folder with the "
            "files (Windows: open the folder in Explorer, click the address bar, type <b>powershell</b>, Enter. "
            "Mac: in Terminal type <b>cd ~/Downloads/Lucida-Linux-Installer</b> or wherever the files are).")]
    s += [code(f"certutil -hashfile {B} SHA256\ntype {B}.sha256", "On your PC: Windows (PowerShell)")]
    s += [code(f"shasum -a 256 {B}\ncat {B}.sha256", "On your PC: Mac (Terminal)")]
    s += [box("Two lines with the <b>same long code</b> of 64 letters and digits (Windows prints it in capitals "
              "and may put spaces in it; the letters and digits are what matter). Different codes: the file is "
              "damaged, get it again. (If you have .part files instead of one big file, skip this step: the "
              "check on the server tests them.)", "check")]

    # 2 ---------------------------------------------------------------------------------------
    s += step(2, "Connect to the server")
    s += [code("ssh <your user>@<server address>\n# for example:   ssh lior@10.20.30.40", "On your PC")]
    s += [P(f"The first time, it asks <i>Are you sure you want to continue connecting (yes/no)?</i>: type "
            f"{C('yes')} and Enter. Then it asks for your password: type it and press Enter. <b>Nothing appears "
            "while you type the password</b>; that is normal.")]
    s += [code("lior@lucida-srv:~$", "You should see a prompt like this")]
    s += [box(f"You are now typing <b>on the server</b>. To leave later, type {C('exit')}. "
              f"<i>Connection refused / timed out</i>: the address is wrong or the PC cannot reach the server "
              f"(ask the administrator). <i>Permission denied</i>: wrong user name or password.", "note")]
    s += [P("Now make a folder for the setup files and leave the server for a moment:")]
    s += [code("mkdir -p ~/lucida-setup\nexit", "On the server")]
    s += [box(f"{C('mkdir')} prints nothing when it works (Linux is silent on success). {C('exit')} brings you "
              "back to your PC's prompt.", "check")]

    # 3 ---------------------------------------------------------------------------------------
    s += step(3, "Copy the files to the server (10 to 20 minutes)")
    s += [P("From the folder with the files on your PC. The asterisk copies the package and its .sha256 (and "
            "the pieces, if you have them) in one go:")]
    s += [code("scp Lucida-* *.sh <user>@<server>:lucida-setup/\n"
               "# for example:\n"
               "scp Lucida-* *.sh lior@10.20.30.40:lucida-setup/",
               "On your PC (PowerShell or Terminal): one line")]
    s += [code(f"{B}         100% 2334MB  95.1MB/s   00:24\n"
               f"{B}.sha256  100%   99     0.1KB/s   00:00\n"
               "check-prereqs.sh   100%   23KB   1.1MB/s   00:00\n"
               "install-user.sh    100%   37KB   1.6MB/s   00:00\n"
               "uninstall-user.sh  100%    3KB   0.2MB/s   00:00", "You should see (sizes and speeds differ)")]
    s += [box("Every line reaches <b>100%</b>. If you prefer clicking: <b>WinSCP</b> (Windows) or "
              "<b>Cyberduck</b> (Mac) connect with the same address, user and password; drag the files into "
              f"the {C('lucida-setup')} folder. Use <i>binary</i> transfer mode if asked.", "check")]

    # 4 ---------------------------------------------------------------------------------------
    s += step(4, "Run the prerequisites check (1 to 2 minutes)")
    s += [code("ssh <your user>@<server address>", "On your PC: connect again")]
    s += [code("cd ~/lucida-setup\nls\nbash check-prereqs.sh", "On the server")]
    s += [P(f"{C('cd')} moves into the folder, {C('ls')} lists it (you should see the files you copied), and the "
            "last command runs the check. It prints one line per item, in nine groups:")]
    s += [code("""Lucida prerequisites check (no root, no network)
Server lucida-srv, user lior, 2026-12-08 10:15 IST

== 1. Operating system
  OK    operating system: Ubuntu 22.04.4 LTS
  OK    processor architecture: x86_64
  OK    C library: glibc 2.35 (2.34 or newer needed)
...
== 5. NVIDIA graphics card, driver and CUDA
  OK    GPU: NVIDIA L40S (46068 MiB), 1 card(s)
  OK    NVIDIA driver 550.127.05 (550 or newer recommended)
  OK    driver supports CUDA 12.4 (Lucida bundles CUDA 12 and cuDNN 9 itself; ...)
  OK    your account can open the GPU devices (/dev/nvidiactl, ...)
...
== 6. Running Lucida in the background
  WARN  [admin] lingering is off: Lucida stops when you log out and ...
          -> an administrator runs once: sudo loginctl enable-linger lior
...
== 9. The offline package
  OK    package found: .../Lucida-...-linux-x86_64.tar.gz (2334 MB)
  OK    the package matches its .sha256 (copied without damage)
  OK    the archive opens and contains a Lucida payload

== Summary
  31 OK, 1 warnings, 0 failures
  READY WITH WARNINGS: you can install now (bash install-user.sh); ...

  Report saved: /home/lior/lucida-setup/lucida-prereq-report-...-1015.txt""",
               "You should see something like this")]
    s += table([["Line starts with", "Meaning", "What to do"],
                ["OK", "Ready.", "Nothing."],
                ["WARN [you]", "Lucida works, but something could be better, and you can change it yourself.",
                 "Read the line after the arrow ->. You may install anyway."],
                ["WARN [admin]", "Lucida works, but only the administrator can improve this.",
                 "You may install now; send the report to the administrator."],
                ["FAIL [you]", "Must be fixed first; you can fix it.", "Follow the arrow ->, then run the check again."],
                ["FAIL [admin]", "Must be fixed first, by the administrator.",
                 "Send the report file to the administrator; run the check again after they fix it."],
                ["INFO", "Information only.", "Nothing."]],
               [30 * mm, 76 * mm, 66 * mm])
    s += [box("The last lines say <b>READY</b> or <b>READY WITH WARNINGS</b>: go to step 5. "
              "<b>NOT READY</b>: look at the FAIL lines. The same list is saved in the <b>report file</b> shown "
              "at the bottom; it ends with a section <i>Needs an administrator</i> you can forward as it is.",
              "check")]
    s += [P("To copy the report to your PC (to e-mail it or send it back for help), leave the server with "
            f"{C('exit')} and run:")]
    s += [code("scp '<your user>@<server address>:lucida-setup/lucida-prereq-report-*.txt' .", "On your PC")]
    s += [sub("The usual items for the administrator, and why")]
    s += table([["The check says", "Without it", "The administrator types"],
                ["no NVIDIA driver / driver too old", "AI models run on the processor: works, but much slower",
                 "installs NVIDIA driver 550 or newer (no CUDA toolkit needed)"],
                ["GPU device files: no permission / missing", "same as above",
                 C("sudo usermod -aG video,render &lt;you&gt;") + " or " + C("sudo nvidia-modprobe -u -c=0")],
                ["lingering is off", "Lucida stops when you log out and after a reboot",
                 C("sudo loginctl enable-linger &lt;you&gt;")],
                ["the firewall may block port 8443", "only the server itself can open Lucida",
                 C("sudo firewall-cmd --permanent --add-port=8443/tcp") + " then " + C("sudo firewall-cmd --reload")]],
               [46 * mm, 50 * mm, 76 * mm])

    # 5 ---------------------------------------------------------------------------------------
    s += step(5, "Install Lucida (10 to 20 minutes)")
    s += [code("cd ~/lucida-setup\nbash install-user.sh", "On the server")]
    s += [P("The installer finds the package next to it, checks every file inside it, installs, starts Lucida "
            "and tests it. It prints headings starting with <b>==</b> as it goes:")]
    s += [code("""== Joining the package pieces              (only if you have .part files)
== Unpacking the package                    (a few minutes: just wait)
== Lucida ... from the offline package: checking its files
  OK    every file matches its SHA-256
== Checking this computer
  OK    processor architecture: x86_64
  ...
  ADMIN lingering is off, ...
  Some items need an administrator (ADMIN above); Lucida works meanwhile. Continue? [Y/n]""",
               "You should see (first part)")]
    s += [box("If it asks <i>Continue? [Y/n]</i>, just press <b>Enter</b>. ADMIN items are the same ones the check "
              "reported; Lucida works without them and they are listed again at the end.", "note")]
    s += [code("""== Programs in /home/lior/.local/opt/lucida
  OK    installed 41210 files; command: /home/lior/.local/bin/lucida
== Settings in /home/lior/.config/lucida/workbench.ini
== Case data in /home/lior/.local/share/lucida
== Running Lucida
== Starting Lucida
  OK    Lucida is running and answers on https://127.0.0.1:8443
== Acceptance self-test (a few minutes)
  ...
  OK    self-test passed (log in /home/lior/.local/share/lucida/logs)
== Graphics card
Graphics card:   NVIDIA L40S, 44 GB
RESULT: models run on the GPU
== Done: Lucida ..., installed without root
  Open Lucida in Chrome on an examiner PC at:
      https://10.20.30.40:8443
  First install the certificate authority on each examiner PC (once):
      /home/lior/.local/share/lucida/tls/workbench-ca.crt
      SHA-256 3A:7F:...:C2
  The first person to open Lucida creates the administrator account.""", "You should see (end)")]
    s += [box("<b>Success</b> is: <i>self-test passed</i>, <i>RESULT: models run on the GPU</i> and <i>Done</i>. "
              "Write down the https:// address it prints. <i>RESULT: models run on the CPU</i> means the "
              "graphics card is not usable yet (an ADMIN item); Lucida still works, and uses the card as soon as "
              f"the administrator fixes it and you type {C('lucida restart')}.", "check")]
    s += [box("<i>Installation stopped: ...</i> in red means nothing was half-installed that could break; the "
              "message says what to do. Fix it and run the same command again. If you are stuck, send the last "
              "30 lines on the screen together with the check's report file.", "warn")]
    s += [P(f"If you type {C('lucida')} later and see <i>command not found</i>, close the terminal and connect "
            "again (the installer added the command to your settings; a new login picks it up).", small)]

    # 6 ---------------------------------------------------------------------------------------
    s += step(6, "Let each examiner PC trust the server (once per PC)")
    s += [P("Lucida uses an encrypted (https) connection with its own certificate. Each PC must trust that "
            "certificate once, otherwise Chrome warns <i>Your connection is not private</i>.")]
    s += [code("scp <your user>@<server address>:.local/share/lucida/tls/workbench-ca.crt lucida-ca.crt\n"
               "certutil -hashfile lucida-ca.crt SHA256", "On a Windows examiner PC (PowerShell)")]
    s += [box("The code printed must match the SHA-256 the installer showed at the end (on the server, "
              f"{C('lucida ca')} shows it again).", "check")]
    s += [P("Then open PowerShell with <b>Run as administrator</b> (right-click PowerShell in the Start menu) on "
            "that PC, go to the same folder, and type:")]
    s += [code("certutil -addstore -f Root lucida-ca.crt", "On the Windows PC, as administrator")]
    s += [box(f"{C('CertUtil: -addstore command completed successfully.')} Close and reopen Chrome.", "check")]
    s += [P(f"Mac: {C('sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain lucida-ca.crt')} "
            "(asks for your Mac password).", small)]

    # 7 ---------------------------------------------------------------------------------------
    s += step(7, "Open Lucida and create the administrator")
    s += [code("https://<server address>:8443", "In Chrome's address bar on the examiner PC")]
    s += [box("Lucida's first-start page, with a padlock and no warning. Create the <b>administrator</b> account "
              "(user name, full name, a password of at least 12 characters) straight away, then add the examiners "
              "under your name (top right) &gt; Users.", "check")]
    s += table([["You see", "Why", "Fix"],
                ["<i>This site can't be reached / timed out</i>", "the server's firewall blocks port 8443",
                 "the firewall item for the administrator (step 4)"],
                ["<i>Your connection is not private</i>", "this PC does not trust the certificate yet", "step 6 on this PC"],
                ["<i>Invalid host header</i>", "you typed a name the certificate does not know",
                 f"use the address the installer printed, or reinstall with {C('--hostname NAME')}"]],
               [52 * mm, 56 * mm, 64 * mm])

    # ------------------------------------------------------------------------------------------
    s += section("Everyday commands (on the server)")
    s += table([["Type", "What it does", "Good answer"],
                ["lucida status", "Is Lucida running?", "active (running) / Lucida is running"],
                ["lucida restart", "Restart it (after the administrator fixed something)", "no error"],
                ["lucida gpu", "Is the graphics card used?", "RESULT: models run on the GPU"],
                ["lucida selftest", "Full self-test (a few minutes)", "All checks passed."],
                ["lucida log", "Show what Lucida is doing (press Ctrl+C to stop watching)", ""],
                ["lucida backup --output ~/backup.zip", "Back up all cases", "a file is written"],
                ["bash check-prereqs.sh", "Run the check again, any time", "READY"],
                ["bash install-user.sh", "Upgrade later with a newer package: settings and cases are kept", "Done"],
                ["bash uninstall-user.sh", "Remove Lucida (keeps your cases); see below", "Lucida is uninstalled."]],
               [52 * mm, 74 * mm, 46 * mm], mono=(0,))
    s += [box("Lucida never connects to the internet: not while installing, not while running. It has no update "
              "checks, no usage reporting and no downloads. To upgrade, you copy a newer package the same way and "
              "run the installer again.", "note")]

    s += [CondPageBreak(90 * mm), sub("Removing Lucida")]
    s += [P("Back up your cases first if you may need them. Then, in the setup folder on the server:")]
    s += [code("cd ~/lucida-setup\nbash uninstall-user.sh", "On the server: remove the programs, KEEP the cases")]
    s += [code("""Removing Lucida: Lucida ... for Linux x86_64 (NVIDIA GPU through CUDA 12)
Remove the Lucida programs from /home/lior/.local/opt/lucida? Your cases ... [y/N] y
Removed the lucida user service
Removed the command /home/lior/.local/bin/lucida
Removed /home/lior/.local/opt/lucida
Kept the case data in /home/lior/.local/share/lucida and the settings in ...

Lucida is uninstalled.""", "You should see (type y and Enter at the question)")]
    s += [P(f"Reinstalling later ({C('bash install-user.sh')}) finds the kept cases and settings again, with "
            "the same certificate, so examiner PCs need nothing new.")]
    s += [code("bash uninstall-user.sh --purge", "On the server: remove EVERYTHING, including all cases")]
    s += [box(f"{C('--purge')} deletes all case data, evidence, audit logs and user accounts for good. It asks you "
              f"to type {C('DELETE')} and then to confirm again. There is no undo.", "warn")]
    s += [P(f"<i>No Lucida installation ... found</i>: it is already removed, or was installed elsewhere: add "
            f"{C('--prefix')} with that folder.", small)]

    s += [CondPageBreak(70 * mm), sub("Done? Tick these off")]
    s += checklist("The check said READY (or READY WITH WARNINGS) and the report was sent to the administrator if "
                   "it listed admin items",
                   "The installer ended with <i>Done</i> and <i>self-test passed</i>",
                   f"{C('lucida gpu')} says <i>models run on the GPU</i>",
                   "Each examiner PC trusts the certificate; Chrome opens Lucida with a padlock",
                   "The administrator account and a second administrator exist")
    return s


def build(out: Path) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    doc = Doc(str(out), pagesize=A4, leftMargin=19 * mm, rightMargin=19 * mm, topMargin=18 * mm,
              bottomMargin=22 * mm, title=TITLE, author="Lucida",
              subject="Installing Lucida on an offline Linux server without root, for beginners")
    doc.multiBuild(story(), onFirstPage=on_page, onLaterPages=on_page)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(REPO / "docs" / "linux-offline-beginner-guide.pdf"))
    a = ap.parse_args()
    build(Path(a.out))
    print(a.out)
