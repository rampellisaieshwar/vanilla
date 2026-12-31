# Vanilla
Talk to your Mac; an AI looks at the screen and clicks for you. Pick who does the thinking in the menu: Claude (needs Claude Code), ChatGPT (needs OpenAI's Codex) or Gemini (needs Google's agy). Each uses the sign-in you already have there.

Start: open `dist/Vanilla.app`, allow the three things it lists, press **Control-Option-Space** and talk. A pause sends it.
It waits longer when your sentence isn't finished. Go on talking and it adds that; talk over it and it goes quiet.
Same keys again: stop what it does, or cut off its voice. Say "stop", "no, the other one", or "that's all". It stops listening after 45 s of silence.

It asks before: send, post, buy, pay, delete, share, install, allow, log out, anything in System Settings.
One yes covers one whole deletion with its confirmation boxes (in that app, for a minute). "For everyone", each message, each payment and each install are asked on their own.
A yes counts only for the screen it was given for: if that changed meanwhile, it looks again and asks again.
It refuses: password apps, password fields, terminals.
Goes to the AI you picked (Anthropic, OpenAI or Google): your words as text. Pictures of the whole screen go only when you ask for work or about the screen, not when you just chat. Password apps are left out of them.
Stays here: your voice. `~/Library/Application Support/Vanilla/events.jsonl` has step types and timings, no words.

Phone (beta, needs AgentBridge): "Also ask on my phone" shows its questions in Telegram too. "Take work from my phone" lets you start a message with /mac there: it needs AgentBridge's PIN, works only while the Mac is unlocked and nobody is using Vanilla, and sends back the answer and, if it looked at the screen, a picture of it.

`./build.sh` builds the app. `./test.sh` runs the tests on a pretend Mac (uses a little of your plan; VANILLA_AI=chatgpt or gemini picks another AI).
Remove: quit it, delete this folder and the folder above, and take Vanilla out of the lists in Privacy & Security.
