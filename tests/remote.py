"""The whole way: fake Telegram -> real AgentBridge (the copy in the folder given) -> this app's own code -> real AI on a pretend Mac.
remote.py AGENTBRIDGE_FOLDER PORT AI     (run it with that folder's .venv/bin/python)"""
import os, re, runpy, subprocess, sys, json, tempfile, threading, time, http.server
root, port, ai = sys.argv[1], int(sys.argv[2]), sys.argv[3]
src = open(root + "/tests/test_macapp.py").read().split("\ntry:\n")[0].replace("18811, 18812", f"{port}, {port + 1}")       # its fake Telegram
g = {"__file__": root + "/tests/test_macapp.py", "__name__": "x"}; exec(compile(src, g["__file__"], "exec"), g)
send, told, tap, check, CALLS, RUN = (g[k] for k in ("send", "told", "tap", "check", "CALLS", "RUN"))
here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
try:
    for _ in range(100):
        if os.path.exists(RUN + "/hook_token"): break
        time.sleep(0.1)
    g["policy"].set_pin(RUN, "4711"); time.sleep(1)
    app = subprocess.Popen([here + "/build/vanilla-tests", "worker"], env={**os.environ, "AB_RUN_DIR": RUN, "AB_HOOK_PORT": str(port + 1), "VANILLA_AI": ai, "VANILLA_JOBS": "2"}, stdout=subprocess.PIPE, text=True)
    time.sleep(1.5); n = len(CALLS); send("/mac hi, how are you?"); told("Send your PIN", n); n = len(CALLS); send("4711"); told("On it", n)
    n = len(CALLS); first = app.stdout.readline(); check("a chat: answered, without a picture", "picture false" in first, first); time.sleep(1)
    n = len(CALLS); t = time.time(); send("/mac send Rahul a message, I will be ten minutes late")
    card = told("Send”?", n, secs=40); check("it asks on the phone before it sends", card, CALLS[n:]); print("     ", card and card["text"].replace("\n", " / "))
    tap(re.search(r'y:[0-9a-f]{4}', json.dumps(card))[0]); second = app.stdout.readline(); check(f"after Allow it is sent ({time.time() - t:.0f} s)", 'sent ["I' in second and "picture true" in second, second)
    check("the picture reaches Telegram", told("screen.jpg", n, method="sendPhoto")); print("     ", [b.get("text") for m, b in CALLS[n:] if m == "sendMessage"][-1])
finally:
    g["bridge"].terminate(); app.kill(); g["shutil"].rmtree(g["HOME"], ignore_errors=True)
sys.exit(1 if [n for n, ok in g["R"] if not ok] else 0)
