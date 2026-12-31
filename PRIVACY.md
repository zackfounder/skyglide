# Skyglide and your privacy

This describes the copy of Skyglide that you download. It says what the app does today, no more. Last checked against the code on 27 December 2026.

## In short

- Skyglide has no server, no account of its own, no analytics and no ads. Its maker receives nothing from your Mac.
- To think, it sends text, and sometimes a picture of one window, to Anthropic, the company that makes Claude, through your own Anthropic account.
- If you choose an open model instead, that text and those pictures go only to Ollama on this Mac. Nothing goes to Claude, except a job you ask Skyglide to hand to Claude Code.
- Your voice is turned into text on your Mac. Sound is never saved and never sent.
- When you ask it to play a game or do a test that speaks or plays sounds, it can listen to that app. See below.

## What is sent to Anthropic

- Your request, in words, and a few of the requests before it when they belong together.
- The text of the window you use for the request: names of buttons, text on the page, the address of a web page. Passwords arrive as dots.
- In a long task, the text of the documents it needs from your own folders, and the names in those folders, read without opening each one: texts, PDF, RTF and Word. Hidden and system folders, files whose name or text looks like a password or a key, and everything while the Finder is blocked stay unread. Bank, tax and pay papers, by their name, are read only when your request speaks of them. Account and card numbers in a document are taken out first.
- When words are not enough, such as a shape in a drawing, an icon without a name, a slider or a game in its own window: a picture of that window, or of the page only in a web browser. Only during a task, and only if you allowed Screen Recording. Never in private mode, of a blocked app or site, or with a password field on screen. Skyglide does not save it.
- While you hold the talk key, your words so far and the text of the window in front, a moment before you let go. This saves time. In private mode it does not happen.
- While it plays a game you asked for and listens to it, the words the game said in the last 45 seconds, as text.
- For a risky step, your request, the name of the step, the app, the window and the short text of the fields.
- For a page with charts, your request and what is on screen. Claude may then search the web for facts. In private mode it does not search.
- If you added notes or facts about yourself in Settings, Knowledge: the few passages that fit your request, at most about 2,400 characters, with the names of the notes. Nothing is sent when nothing fits.
- When Skyglide opens and after a task, a short fixed sentence that keeps the connection ready.

Listening to an app works only for a game or a test that you asked for yourself, with the Screen Recording permission. It does not use the microphone. The sound is turned into text on your Mac, is kept in memory only, and is gone when the task ends. macOS gives the sound of a whole app, so in a browser other tabs that play are heard too. Skyglide does not listen on call and meeting sites, nor while another app uses the microphone, nor in sensitive mode.

Password managers and banking apps are never read. What is in a password field is not read either. In sensitive mode, off by default, Skyglide can fill one in when you ask. You can block any other app in Settings, Apps.

Skyglide sends this through Claude Code, Anthropic's own program. If you don't have it, "Connect" runs Anthropic's installer for you. Skyglide switches off that program's optional usage statistics and error reports. What Anthropic keeps and uses depends on your account. With an API key, its commercial terms apply. With a personal Claude plan (Free, Pro, Max or Ultra), its consumer terms apply, and your own Claude setting decides whether your data may be used to train models: https://code.claude.com/docs/en/data-usage and https://www.anthropic.com/legal/privacy

## What stays on your Mac

In your home folder, under `Library/Application Support/Skyglide`:

| File | What is in it |
|---|---|
| `settings.json` | Your settings and routines |
| `routines.json` | Tasks you saved by asking |
| `history.jsonl` | Your last 500 requests, how they ended and what they cost. Words that look like a password, a card number or a key are left out |
| `unfinished.json` | Only while a long task runs: your request, its plan and the list of steps done, so that "go on" works if the app is closed in the middle. Deleted when the task ends, when you ask it to forget everything, and after 6 hours. Never written for a task that private or sensitive mode was on in at any time, or when it holds what looks like a password. Only your user account can open it, and it is left out of backups |
| `Safety/` | Your rule for each app, today's cost, and a list of steps taken, without typed text |
| `Knowledge/` | The text of the notes you added, made searchable, and what you wrote about yourself. Only your user account can open it, and it is left out of Time Machine backups. It is not encrypted by Skyglide |
| `memory.json` | What you asked it to remember, at most 100 short facts. The few that fit go to Claude with a request |
| `timers.json` | Your timers, alarms and reminders |
| `Vault/` | Only if you use sensitive mode: the passwords and keys you saved, encrypted with the chip of this Mac. Claude gets their names, never the values |
| `voiceprint` | Only if you let it learn your voice: numbers that describe the voice, no sound. Never sent |
| `timings.csv` | Speed numbers and dates, never words |
| `first-run.json` | That you connected your Claude or agreed to the cost, and where Claude Code is if you chose it by hand |

If you connect your own Claude, you sign in on Anthropic's page, inside Claude Code. Skyglide asks Claude Code only whether you are signed in. It never sees, reads or keeps your password or your login.

If you use an API key, it is in the Keychain of your Mac and in no file. Skyglide hands it to Claude Code when it starts it, and to nothing else. Before that, it checks that the program is signed by Anthropic.

If you allow Screen Recording, Skyglide can also take pictures that it only reads words from, or uses to react fast in a game. They stay in memory on your Mac and are never saved. The words are treated like other text.

Your Mac may download Apple's language files for speech. That is between your Mac and Apple.

## Knowledge

Empty until you add something. Skyglide never looks for notes by itself, never signs in to Claude for you, and never changes your files. A folder stays linked and is read again when its files change. An export or a single file from Claude is read once.

Lines that look like a password, a key, a card or an ID number are left out, and the page says how many. This goes by patterns, so it can miss one. Keep passwords in sensitive mode, not in notes. Your whole home folder, system and hidden folders, browser profiles, Mail and `.env` files are refused.

When you press Remove, everything read from that source is deleted from Skyglide. What was already sent to Claude for an earlier answer is not called back.

## Passwords

A password you say in a request is used only in sensitive mode. It is taken out before the request goes to Claude and forgotten when the task ends. This goes by the way you say it, so some ways are missed. Saving it in sensitive mode is safer.

## Calendar and mail

Off until you switch them on. Skyglide then reads the entries of your calendar, and in Mail only the number of unread messages.

## Private mode

In the menu. Your notes and facts about you are not used or added. Nothing is sent before you let go of the key, no facts are searched for pages, and "Hey Skyglide" pauses. Skyglide does not start Claude Code in a project folder; a session that was already at work goes on until it is done or you stop it. Your request and the text of the window are still sent to Claude, because without them it cannot help.

## Claude Code in your projects

Only when you ask for it. Skyglide then starts Claude Code in the folder you named and gives it your task in your words. From there Claude Code reads and changes files in that folder with its own permission questions, and what it reads goes to Anthropic under your own account. Words that look like a password or a key are not passed on. What it answers is kept in memory until the session ends; how your request ended is in `history.jsonl`.

## Spoken answers

Off until you switch them on in Settings. A voice of your Mac reads the answer. Nothing is sent for it.

## Your Claude chats

Skyglide can take tasks from Claude chats on this Mac, only if you connect them yourself. What they ask to read then goes to that chat. A chat can also choose each step itself: it then gets the text of the window it works in, after every step. It cannot see blocked apps, press anything in the Claude app or approve a step for you.

## Remove everything

1. In Settings, Privacy, open your Anthropic account and press "Stop using it", or Remove next to the key.
2. Quit Skyglide and move it to the Trash.
3. Delete the folder `Library/Application Support/Skyglide` in your home folder.
4. In System Settings, Privacy and Security, remove Skyglide from the lists.
5. If you no longer use the key, delete it in the Claude Console too.
