# Security

Skyglide can see and use the apps on your Mac, so you should know exactly what that means. This page describes version 9.6 and was checked against its code on 31 December 2026. [PRIVACY.md](PRIVACY.md) has the full list of what is read and stored.

Nobody outside the project has audited Skyglide. Apple has not checked it either: the download is signed "ad hoc", without a developer certificate, and is not notarized.

## What it can see and do

Skyglide does not run in Apple's app sandbox. It gets its power from permissions that you give in System Settings:

| Permission | What it is used for |
|---|---|
| Accessibility | Reading the text and buttons of windows, pressing, typing, and noticing the talk key |
| Microphone, Speech Recognition | Hearing your request. The sound becomes text on the Mac |
| Screen Recording, optional | A picture of one window when words are not enough, and the sound of a game you asked it to play |
| Calendar and Mail, optional | Reading your calendar entries, and counting unread messages |

With Accessibility, macOS lets an app read and control nearly every other app. Skyglide limits itself in its own code. macOS does not enforce those limits.

By default it may use every app that is not blocked. In Settings, Apps, you can block an app, or make it ask for each step there.

## What leaves the Mac

- **To Anthropic, through Claude Code:** your request, the text of the window it works in, sometimes a picture of that window, and in long tasks the text of documents it needs.
- **Before you let go of the talk key:** your words so far and the text of the window in front, to save time. Not in private mode.
- **At start and after a task:** a short fixed sentence that keeps the connection ready.
- **With "Hey Skyglide" on, off by default:** what is heard without the talk key can go to Claude as text, to decide whether it was meant for Skyglide.
- **To an open model:** if you choose one in Ollama, the same things go to Ollama on this Mac (`127.0.0.1`) and not to Claude. A job you hand to Claude Code yourself still goes to Claude.
- **To the project:** nothing. There is no Skyglide server, account, analytics or automatic update in the code.

Sound is not sent. When macOS asks for the speech permission, its own standard text says that speech data will be sent to Apple. Skyglide only starts speech recognition that runs on the Mac. If your Mac cannot turn speech into text by itself, Skyglide refuses instead of sending the sound to Apple.

What Anthropic keeps depends on your account. On a personal plan (Free, Pro, Max or Ultra), your own Claude setting decides whether it may be used to train models. See [Anthropic's page](https://code.claude.com/docs/en/data-usage).

## What it blocks

- **Password managers, banks, wallets and payment sites**, from a built-in list of apps and web addresses. A bank that is not on the list is not recognised by its address. Some are caught by words in the window title, such as "online banking". Add your own bank in Settings, Apps. You can also lift a block there.
- **macOS permission and password windows, and Skyglide's own windows.** This block cannot be lifted.
- **Password fields.** It does not read them, and it refuses to type in them unless you switched on [sensitive mode](docs/SENSITIVE.md).

It shows a question before it pays or runs a risky command. For sending, posting, deleting, installing and account changes, your request can count as the yes: when you asked for it, a second check by Claude may let the step through without a question. Ordinary clicks, forms and file moves in a task you asked for go on without one.

Press Escape twice to stop everything. Every approval that was given before that is void.

## What it does not protect you from

- **Text that tries to trick the AI.** A web page or a mail can contain instructions. Skyglide marks screen text as data and checks each step in code, but no such protection is complete. Watch it when it works on pages you do not trust.
- **Mistakes.** The AI can press the wrong button. It said "done" when it was not in 2 of 130 web tasks in our own test.
- **Buttons that hide what they do.** The checks read names, places and page text. A payment button with a harmless name can get past them.
- **Other programs on your Mac.** Any program that runs as your user can talk to Skyglide's local socket (`glide.sock`), the way your Claude chats do. Its requests pass the same checks and it cannot approve a step, but it can ask for ordinary ones.
- **Someone at your unlocked Mac.** Notes, history and settings are in files that only your user can open. Skyglide does not encrypt them. Only the vault of sensitive mode is encrypted.

## How "Connect" works, step by step

1. You press "Connect" on the first page.
2. Skyglide looks for Claude Code in the usual places. If there is none, it runs Anthropic's own installer: `curl -fsSL https://claude.ai/install.sh | bash`.
3. It checks the signature of the program it found. It has to be Anthropic's, or Skyglide stops.
4. It asks `claude auth status`. If you are already signed in with a Claude account, that is all.
5. If not, it starts `claude auth login --claudeai`. Claude Code opens Anthropic's page in your browser, and you sign in there.
6. It asks `claude auth status` again, and uses two facts from the answer: whether you are signed in, and by which method. The answer sits in a private temporary file for a moment and is then deleted.

Skyglide has no code that reads, asks for or stores your Claude password, code or token. Claude Code keeps the sign in. Skyglide then starts Claude Code as published, with your plan and its limits. It passes on seven ordinary environment variables, such as `HOME` and `PATH`, and turns off Claude Code's optional statistics and error reports.

To undo it, open your Anthropic account in Settings, Privacy and press "Stop using it". That does not sign you out of Claude Code. For that, run `claude auth logout`.

The code is in [ClaudeSignIn.swift](Sources/GlideBrain/ClaudeSignIn.swift) and [ClaudeProgram.swift](Sources/GlideBrain/ClaudeProgram.swift).

## The download

`get.sh` downloads the app and its SHA-256 from the same GitHub release and compares them. That catches a damaged file. It would not catch someone who took over the GitHub account, because they could change both. To avoid the ready-made file, build it yourself with `./install.sh`.

## Report a problem

If the problem could hurt someone, please do not open a public issue. Use [Report a vulnerability](https://github.com/zackfounder/skyglide/security/advisories/new), which only the maintainer can read. For everything else, open a normal [issue](https://github.com/zackfounder/skyglide/issues).

Please say which version you use, what you did, and what happened. Leave out passwords, keys and private screen text. Only the newest version gets fixes.
