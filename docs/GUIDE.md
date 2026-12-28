# Skyglide, a short guide

Skyglide does things on your Mac when you ask, by voice or by typing. It lives in the menu bar. It is an independent app that uses Claude, an AI made by Anthropic. It can make mistakes, so look at what it did.

## What you need

- A Mac with Apple silicon (M1 or later) and macOS 14 or later
- Claude Code, a free program from Anthropic: https://code.claude.com/docs/en/setup
- An Anthropic API key from the Claude Console: https://platform.claude.com. You need credit there. A Claude subscription, such as Pro or Max, does not work in Skyglide itself. To use your plan, choose "Use it from Claude, without a key" on the first page and ask in your Claude chats instead. Anthropic's own terms apply to your account, including who may have one

## Install

1. Open the disk image and drag Skyglide to Applications.
2. Open Skyglide from Applications. A window shows what is still missing, one step at a time.
3. Install Claude Code if it is not there, then come back. Skyglide finds it by itself. If not, press "Choose the file".
4. Paste your API key and press "Keep it". It goes into the Keychain of your Mac.
5. Read what it costs. "I agree, connect" makes the first paid call, one short question. Nothing is paid before that.
6. Allow Accessibility, Microphone and Speech. Screen Recording is optional. macOS may also ask for Input Monitoring, for the talk key.

## What it costs

Anthropic bills your account for what you use, in US dollars. Skyglide itself takes no money and sets no limit. Set a monthly limit in the Claude Console: https://platform.claude.com/spending/spend-limits

In our test of 32 small tasks on 26 December 2026, one task cost $0.0071 on average. Pages with charts and long tasks cost more. Skyglide also makes small paid calls by itself: when it opens, to stay ready, while you speak, and to check risky steps. Settings, Privacy shows an estimate for today. The real amount is in the Claude Console.

## Use it

| To | Do this |
|---|---|
| Talk | Hold the right Option key, speak, let go |
| Type | Press Control, Option and Space |
| Talk without the key | Switch on "Listen for Hey Skyglide" in the menu, then say "Hey Skyglide" and the request |
| Stop everything | Press Escape twice |
| Take back the last thing | Skyglide in the menu bar, then Undo |
| Let it know your notes | Settings, Knowledge, then "Add a folder or file", or drop a folder there |
| Save a routine | Do a task, then say "save this as morning" |

Try: "Open Notes", "What is the latest mail about", "Find flights from Paris to Rome on Friday", "Explain how a jet engine works", "Make a poster for a chess tournament on Saturday", "Solve x squared plus 3x equals 10".

## Let it know your notes

In Settings, Knowledge:

- Notes: press "Add a folder or file", or drop it on the page. Folders from Obsidian or a Notion export, text, PDF, Word and CSV work. Or say "add a folder to what you know".
- From your Claude: on claude.ai open Settings, Privacy, Export data. Open the link in the email within 24 hours, then add the ZIP. Your memory is a separate export under Settings, Your Claude. You can also copy its text and press "Paste text".
- About me: press "About me" and fill in only what you want it to know.

Then ask "What do you know about me?", "Which note says that?" or "Forget that".

## When something is wrong

| What you see | What to do |
|---|---|
| Claude Code is not on this Mac | Install it from Anthropic's page, then press "Check again" |
| This copy of Claude Code is not signed by Anthropic | Remove it and install it from Anthropic's page. Skyglide does not give your key to other programs |
| Anthropic refused this API key | Check the key in the Claude Console, or make a new one |
| Your Anthropic account has no credit left | Add credit in the Claude Console, under Billing |
| I can't reach Claude | Check your internet connection |
| It does not hear you | Menu bar, "Check permissions" |

## Privacy

See the privacy file. In short: your voice stays on your Mac, and the text of the window you use, and sometimes a picture of it, goes to Anthropic through your own account.
