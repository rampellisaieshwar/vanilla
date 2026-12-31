"""Runs the real AgentBridge approval code with a folder of its own and without Telegram, and answers like the phone would.
phone.py PORT FOLDER y|n SECONDS   (run it with the Python that AgentBridge is installed in)"""
import asyncio, os, sys
port, home, says, delay = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
os.environ.update(AGENTBRIDGE_HOME=home, AB_RUN_DIR=home + "/run", AB_DB=home + "/test.db", AB_HOOK_PORT=port, AB_TRANSPORT="telegram")
from agentbridge import bridge
from agentbridge.httpserver import serve
assert bridge.RUN_DIR == home + "/run"
def say(text, buttons=None, card=None, **more):               # instead of sending it
    print("PHONE SHOWS:", text.replace(bridge.tgui.MONO, "\n"), [b["text"] for b in (buttons or [[]])[0]], flush=True)
    if card: asyncio.get_running_loop().call_later(delay, lambda: print("PHONE:", bridge.answer_approval(card, says == "y"), flush=True))
bridge.say = say
bridge.setup()
async def main():
    async def watch():
        last = None
        while True:
            now = [tuple(r) for r in bridge.DB.execute("select tool, status from approvals")]
            if now != last: print("STATUS:", now, flush=True); last = now
            await asyncio.sleep(0.2)
    await asyncio.gather(serve(bridge.hook_app, "127.0.0.1", int(port)), watch())
asyncio.run(main())
