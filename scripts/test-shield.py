"""End-to-end Shield check on a disposable CI runner: real helper, real OS resolver."""
import http.client, json, os, shutil, ssl, subprocess, sys, tempfile, time, urllib.error, urllib.request

assert os.environ.get("GITHUB_ACTIONS") == "true", "CI runner only: this changes system DNS"
binary, database = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
windows = os.name == "nt"
root = tempfile.mkdtemp(prefix="veilnest-shield-")


def dns_settings():
    if windows:
        command = ["powershell", "-NoProfile", "-Command",
                   "Get-DnsClientServerAddress | Sort-Object InterfaceIndex,AddressFamily | "
                   "ForEach-Object { \"$($_.InterfaceIndex) $($_.AddressFamily) $($_.ServerAddresses -join ',')\" }"]
        return subprocess.check_output(command, text=True)
    names = subprocess.check_output(["networksetup", "-listallnetworkservices"], text=True).splitlines()[1:]
    return "".join(f"{n}: " + subprocess.check_output(["networksetup", "-getdnsservers", n], text=True)
                   for n in names if not n.startswith("*"))


def resolves(name):
    """A fresh process each time, so no in-process cache hides the result."""
    code = f"import socket;socket.getaddrinfo('{name}', 443)"
    return subprocess.run([sys.executable, "-c", code], capture_output=True, timeout=60).returncode == 0


def restored(label):
    after = dns_settings()
    if after != before:
        print(f"--- before ---\n{before}\n--- after ---\n{after}")
    expect(after == before, label)


def expect(condition, label):
    print(("ok: " if condition else "FAIL: ") + label, flush=True)
    if not condition:
        raise SystemExit(1)


shutil.copy(database, os.path.join(root, "shield.bin"))
subprocess.check_call([binary, "init", root])
token = open(os.path.join(root, "token")).read().strip()
tls = ssl.create_default_context(cafile=os.path.join(root, "cert.pem"))
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), urllib.request.HTTPSHandler(context=tls))


def call(action, body=None):
    request = urllib.request.Request("https://127.0.0.1:47683/" + action, method="POST",
                                     data=json.dumps(body or {}).encode(),
                                     headers={"Authorization": "Bearer " + token})
    started = time.time()
    try:
        with opener.open(request, timeout=45) as response:
            result = json.load(response)
            print(f"   {action} {body or ''} took {time.time() - started:.1f}s", flush=True)
            return result
    except urllib.error.HTTPError as error:
        raise SystemExit(f"{action} failed: {error.read().decode()}")
    except (ConnectionResetError, http.client.RemoteDisconnected):
        time.sleep(2)
        print(f"DIAG {action}: connection closed after {time.time() - started:.1f}s, helper exit code {helper.poll()}", flush=True)
        raise


def start():
    process = subprocess.Popen([binary, "serve", root])
    for _ in range(60):
        try:
            call("shield-status")
            return process
        except OSError:
            time.sleep(0.5)
    raise SystemExit("helper did not start")


before = dns_settings()
expect(resolves("doubleclick.net") and resolves("example.com"), "baseline resolves")
helper = start()
try:
    state = call("shield-set", {"level": 1})
    if windows:
        print("DIAG registry", subprocess.check_output(["powershell", "-NoProfile", "-Command",
              "Get-NetAdapter | ForEach-Object { $g=$_.InterfaceGuid; $p=Get-ItemProperty \"HKLM:\\SYSTEM\\CurrentControlSet\\Services\\Tcpip\\Parameters\\Interfaces\\$g\"; \"$($_.Name) $($_.Status) $g ns=[$($p.NameServer)] dhcp=[$($p.DhcpNameServer)]\" }"], text=True), flush=True)
    expect(state["running"] and state["domains"] > 1_000_000, f"Shield on, {state['domains']} domains")
    expect(not resolves("doubleclick.net"), "level 1 blocks an ad domain through the OS resolver")
    expect(resolves("example.com") and resolves("github.com"), "normal sites still resolve")
    expect(resolves("pornhub.com"), "level 1 leaves adult sites alone")
    call("shield-set", {"level": 3})
    time.sleep(1)
    expect(not resolves("pornhub.com") and not resolves("xvideos.com"), "level 3 blocks adult sites")
    expect(resolves("wikipedia.org"), "normal sites still resolve at level 3")

    # A killed helper must come back protecting, with the original settings still remembered.
    helper.kill()
    helper.wait()
    helper = start()
    expect(call("shield-status")["level"] == 3, "level survives a restart")
    expect(resolves("example.com") and not resolves("doubleclick.net"), "protection resumes after a restart")

    call("shield-set", {"level": 0})
    restored("original DNS settings restored")
    expect(resolves("doubleclick.net") and resolves("example.com"), "resolution back to normal")

    # The uninstaller path: restore with the service already gone.
    call("shield-set", {"level": 2})
    helper.kill()
    helper.wait()
    subprocess.check_call([binary, "shield-off", root])
    restored("offline removal restores DNS")
    expect(resolves("example.com"), "resolution works after removal")
    print("Shield verified on this operating system.")
finally:
    helper.kill()
    subprocess.run([binary, "shield-off", root])
    # A disposable runner must always get its DNS back, or it cannot report the result.
    if windows:
        subprocess.run(["powershell", "-NoProfile", "-Command",
                        "Get-NetAdapter | Set-DnsClientServerAddress -ResetServerAddresses -ErrorAction SilentlyContinue"])
    shutil.rmtree(root, ignore_errors=True)
