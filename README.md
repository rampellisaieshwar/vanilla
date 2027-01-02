<img src="docs/icon.png" width="96" alt="">

# Vanilla

**Say it. Your Mac does it.** A free, open-source assistant for the Mac: it listens, looks at your screen, and clicks and types for you. It thinks with the Claude, ChatGPT or Gemini you already have.

[Website](https://rampellisaieshwar.github.io/vanilla/) · [Download](https://github.com/rampellisaieshwar/vanilla/releases/latest) · early beta

## Install

You need a Mac with Apple silicon, macOS 26 or newer, and **one** of these installed and signed in: [Claude Code](https://code.claude.com/docs), [OpenAI Codex](https://developers.openai.com/codex) or [Google Antigravity CLI](https://antigravity.google).

```sh
curl -fsSL https://rampellisaieshwar.github.io/vanilla/install.sh | zsh
```

Or download `Vanilla.zip`, move Vanilla to Applications and open it. Vanilla isn't notarised by Apple yet, so macOS blocks it the first time: go to System Settings > Privacy & Security and choose **Open Anyway**. After an update, macOS may ask for the permissions again for the same reason.

Or build it yourself (needs Xcode's command line tools): `./build.sh`, then open `dist/Vanilla.app`.

## Use

Vanilla appears in the Dock while running. Click its icon to start listening or show the current task. **Control-Option-Space** can also reopen Vanilla after you quit. A small helper handles that shortcut until logout without using the microphone or screen. To disable it, uncheck **Keep shortcut active after quitting** in Vanilla’s menu. After signing in again, open Vanilla once to enable the shortcut for that session.

Allow the things it lists, press **Control-Option-Space** and talk. A pause sends it, and it waits longer when your sentence isn't finished. Go on talking and it adds that; talk over it and it goes quiet. The same keys stop what it does. Say "stop", "no, the other one", or "that's all". It stops listening after 45 seconds of silence.

It understands English only for now. Pick your kind of English and who does the thinking in the menu bar.

**Wake phrase (off unless you turn it on):** menu > Wake phrase. Choose "Hey Vanilla" or type your own, one to five words. A single word like “Edith” needs at least four letters and must match exactly. The microphone then stays on while Vanilla waits, so macOS shows its orange dot. Your Mac does the listening: what is said before the phrase goes to nobody and isn't kept. It doesn't listen while the Mac is locked.

## Updates

Once a day Vanilla asks GitHub which version is the newest. If there is a new one it says so, and **Update to …** appears in its menu. One click downloads it, checks that it is signed with Vanilla's release certificate, replaces the app and opens it again. Nothing is installed without that click. GitHub sees your internet address, as with any download; nothing else about you is sent. To stop the daily look, untick **Look once a day**.

## What it asks, and what it refuses

- **Asks first:** send, post, buy, pay, delete, share, install, allow, log out, and anything in System Settings. One yes covers one whole deletion with its confirmation boxes. "For everyone", each message, each payment and each install are asked on their own.
- **A yes counts only for the screen it was given for.** If that changed meanwhile, it looks again and asks again.
- **Refuses:** password apps, password fields and terminals.

It's an AI using your mouse, so it can still get things wrong. Watch it with anything that matters.

## Where your things go

| | |
|---|---|
| Your voice | Stays on the Mac. Apple's speech recognition turns it into words there. |
| Your words | To the AI you picked: Anthropic, OpenAI or Google. |
| Pictures of the whole screen | To the same AI, only when you ask for work or about the screen, not when you just chat. Password apps are left out. |
| Your phone | Only if you turn it on: answers, questions and a picture of the screen, through your own Telegram bot. |
| To me | Nothing. There is no server and no tracking. `~/Library/Application Support/Vanilla/events.jsonl` on your Mac has step types and timings, no words. |

## Accounts

Vanilla has no account of its own and never reads your sign-in. It starts the company's own, unchanged program on your Mac, under your own login. What you use counts toward your own plan.

For Claude you can use an API key instead of a plan (menu > Use a Claude API key). Anthropic [asks apps made by others to use API keys](https://code.claude.com/docs/en/legal-and-compliance), so check which one is right for you.

## From your phone (beta, needs AgentBridge)

With [AgentBridge](https://github.com/rampellisaieshwar/agentbridge) 0.4.15 or newer on the same Mac, Vanilla also works from Telegram. Both are off until you turn them on in Vanilla's menu:

- **Take work from my phone (/mac):** send `/mac open Brave and check my messages`. AgentBridge asks for your PIN. The answer comes back to the chat, with a picture of your screen if Vanilla looked at it. It works only while the Mac is unlocked and nobody is using Vanilla there.
- **Also ask on my phone:** Vanilla's questions ("Click Send?") appear in Telegram too, with Allow and Deny.

What you turn on here goes through Telegram: your words, the answer, the questions with what Vanilla typed, and the picture of your whole screen.

## For developers

`./test.sh` runs the tests on a pretend Mac (uses a little of your plan; `VANILLA_AI=chatgpt` or `gemini` picks another AI). To remove Vanilla, quit it, put it and `~/Library/Application Support/Vanilla` in the Trash, and take it out of the lists in Privacy & Security.

MIT licence. Not made or endorsed by Anthropic, OpenAI, Google or Apple, and not related to the menu bar app Vanilla by Matthew Palmer.
