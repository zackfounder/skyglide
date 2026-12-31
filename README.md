<p align="center"><img src="docs/img/logo.svg" width="88" alt="Skyglide logo"></p>
<h1 align="center">Skyglide</h1>
<p align="center"><b>Say it, and watch your Mac do it.</b><br>Claude’s unofficial alternative to OpenAI Skydive.<br><sub>An independent project, not made or approved by Anthropic or OpenAI.</sub></p>
<p align="center"><a href="https://zackfounder.github.io/skyglide/"><b>Website</b></a> · <a href="#install">Install</a> · <a href="#compared">Compared with Skydive</a> · <a href="#use-it-from-claude">Use it from Claude</a> · <a href="#open-models">Open models</a> · <a href="docs/GUIDE.md">Guide</a></p>

![Say it, and watch your Mac do it](docs/img/banner.png)

<p align="center"><a href="docs/img/demo.mp4"><img src="docs/img/demo.gif" width="720" alt="Animated demo: Skyglide gives up its queen and wins a chess game against the computer, opens up a jet engine in 3D part by part, designs a poster and makes it darker, and adds the DNS records Claude Code asked for at Namecheap, then tells Claude Code to go on. Then ten features, a comparison with OpenAI Skydive, and three points: it runs on your Claude plan, or free with open models, and you stay in charge."></a><br><sub><b>Animation, not a screen recording.</b> It shows what Skyglide does, not how fast it is. <a href="docs/img/demo.mp4">Watch it with sound</a> (58 seconds)</sub></p>

| Runs on your Claude plan | Or free, with open models | You stay in charge |
|---|---|---|
| It runs Claude Code with your own sign in. No API key. | A model on your own Mac, with Ollama. Free, and less capable than Claude. | Press Escape twice and everything stops. |
| **Does what Claude Code asks you to do** | **Draws live charts** | **Works in English and French** |
| Such as DNS records for your domain. One OK for all of them, then it tells Claude to go on. | On a page made for your question. | Speak or type in either one. |
| **Plays chess and 2048** | **Compares prices in a table** | **Explains with 3D models** |
| Chess against the computer, with its own engine on your Mac. | Flights, for example, in a table you can sort. | A page made for you, with charts and models you can turn. |
| **Designs your posters** | **Follows your steps in order** | **Works in the background** |
| Saved as PNG, PDF or SVG. | Number them, and it does them one by one. | Say "in the background" and keep your mouse, except for steps such as dragging. |
| **Undoes the whole task** | **Knows your notes** | **Works from your Claude chats** |
| One Undo in the menu bar. | Only the folders and files you add. | Ask Claude to "use Skyglide". |

**Skyglide is a free, open source Mac app that does things on your computer by voice or text. It is an alternative to OpenAI Skydive for people who use Claude, and it also runs on open models.** The app costs nothing. Claude does the thinking on your own Claude plan or API key, or a model on your Mac does it for free.

Tap a key and say what you want, or hold it while you speak. Skyglide opens the apps, clicks, types and checks the result. It lives in the menu bar and works in English and French.

## Install

You need a Mac with Apple silicon, macOS 14 or later, and one of these to think with:

- **Your own Claude plan:** press "Connect" on Skyglide's first page and sign in on Anthropic's page in your browser. No API key. Skyglide runs [Claude Code](https://code.claude.com/docs/en/setup), unchanged, and gets it from Anthropic if you don't have it. It never sees your password. It uses your plan's limit.
- **Or an [API key](https://platform.claude.com/keys/api-keys)** of your own, billed by use.
- **An open model:** [Ollama](https://ollama.com/download) with a model you like. Free, and it stays on your Mac.

Paste this in Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/zackfounder/skyglide/main/get.sh | zsh
```

Then follow the window that opens: choose what it thinks with, and allow Accessibility, Microphone and Speech. After an update, macOS may ask for the permissions again.

Good to know: Apple has not checked this app yet, because that needs a paid developer account. The command checks that the file is the one published here, and [get.sh](get.sh) is short enough to read first. If you prefer to build it yourself, with Apple's command line tools:

```bash
git clone https://github.com/zackfounder/skyglide && cd skyglide && ./install.sh
```

## Try

| Say | What happens |
|---|---|
| "Open Notes and add milk to my shopping list" | Works in your apps |
| "Compare flights from Paris to Rome on Friday" | A table you can sort |
| "Explain how a jet engine works, with a 3D model" | A page made for you |
| "Make a poster for a chess tournament" | A design, saved as PNG, PDF or SVG |
| "Play 2048" | Its own solver plays |
| "Do what Claude just said" | Does the manual steps from your Claude chat |

**For a big task, tap Option twice.** A window opens where you write a full prompt, number the steps so they are done one by one, and pick the model: Automatic, Haiku, Sonnet or Opus.

Press Escape twice to stop everything.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/img/states-dark.png"><img src="docs/img/states-light.png" width="640" alt="Skyglide listening, thinking, working, asking, done and asking for help"></picture>

## Compared

Checked on 31 December 2026. The Freefall numbers are for its version 0.3.1, except the games. The "Glide" on the LiveStage site is another app, made by Lexmount, not Skyglide. Bold is ahead. "Not the same test" means nobody can say who is ahead.

| | Skyglide | OpenAI Skydive | Freefall (open source) |
|---|---|---|---|
| Mac tasks, outside test | Not tested yet | **[162 of 217](https://livestage.lexmount.io/studies/mac-desktop/en/index.html)** | 63 of 217 |
| 130 small web tasks | 113, our own run after practice, not the same setup | [112](https://livestage.lexmount.io/studies/miniwob-standalone/en/tasks.html) | 84 |
| Long, hard tasks | Not tested yet | **[10.7 of 100](https://livestage.lexmount.io/studies/osworld-v21/en/index.html)** | 0.6 of 100 |
| Fast browser games | Not tested yet | **[815 of 1,000](https://arxiv.org/html/2612.35593v1)** | 200 of 1,000 |
| Request to first action | 2.2 s by voice, the middle of 121 daily uses | 8.6 s, not the same test | 5.5 s, not the same test |
| Leaves your mouse alone | Most steps, and every step if you add "in the background" | No, it takes over the Mac | Yes, fails in some apps |
| Pages with charts and 3D models | **Yes** | Small overlays | Answer cards |
| Undo the whole last task | **Yes** | The app's own undo | The app's own undo |
| Banks and password apps | **The known ones are blocked from the start** | No setting to exclude an app | Password apps blacked out |
| Open model on your own Mac | Yes, but much weaker than Claude | No | Yes |
| Used from a Claude chat | Yes | Nothing found | Not checked |
| Price | App is free. Thinking: your Claude plan, your API use, or nothing with an open model | [From $100 a month](https://openai.com/index/meet-skydive/) | Free |

**In short:** Skydive has the better proof today, on Mac tasks, long tasks and games. Skyglide has no monthly price, makes more than clicks and sends no live video of your screen. On small web tasks they look level, but we ran our own test and had practised on those tasks.

The numbers and sources are in [results](results/compare.json).

## Use it from Claude

Claude can hand a task to Skyglide instead of giving you a list of steps.

**You can also ask from your Claude chats.** On Skyglide's first page, press "Use it this way". Then ask in the Claude app or Claude Code: "use Skyglide to add milk to my shopping list in Notes". Claude does the thinking on your own plan, and Skyglide only looks, clicks and types. What to expect:

- It is slower than talking to Skyglide, because Claude looks and decides between the steps, and it uses your plan's limit.
- Ordinary buttons go through without a question. Paying, sending, posting, deleting, installing, accounts and forms still ask you first.
- To talk to Skyglide itself, connect your Claude, or use a key or an open model.

- **Claude for Mac:** download [Skyglide.mcpb](https://github.com/zackfounder/skyglide/releases/latest/download/Skyglide.mcpb) and open it.
- **The skill:** download [skyglide-skill.zip](https://github.com/zackfounder/skyglide/releases/latest/download/skyglide-skill.zip) and upload it at [claude.ai/customize/skills](https://claude.ai/customize/skills). It tells Claude when and how to use Skyglide.
- **Claude Code:** `claude mcp add --scope user glide -- /Applications/Skyglide.app/Contents/MacOS/GlideMCP`

Then ask: "Add this DNS record for me with Glide."

## Open models

In Settings, General, "Thinks with", pick a model you have in [Ollama](https://ollama.com). It runs on your Mac, costs nothing, and Skyglide then sends nothing to Claude. The exception is a job you hand to Claude Code yourself.

**An open model is much weaker than Claude here.** Use one for privacy or for free, not for the best result. It can also be wrong and sound sure: asked for the days between 3 March and 20 April, ours said 18. It is 48.

| | Claude | Open model, 7B on a 16 GB M1 |
|---|---|---|
| Short questions, notes, lists, translations | Yes | Yes, about 1 to 10 seconds |
| A few steps in one app | Yes | Sometimes, and slow: 7 × 8 in Calculator worked in 45 seconds, 9 + 6 did not |
| Long tasks over several apps | Yes | Not to be relied on |
| Web research | Yes | No |
| Illustrated pages with charts and 3D models | Yes | No, plain text instead |
| Looking at pictures of the screen | Yes | Only with a model that can see |

Opening apps, sums, timers and other instant commands need no model, so they are just as fast. With an open model Skyglide also asks you a little more often, because the second check by Claude is missing. A bigger model on a Mac with more memory should do better, but we have not tested that.

## What it asks first

Your request is the yes. Clicking, typing, forms, games and files just happen. It still asks before it pays, runs a risky command or empties the Trash, and before it deletes, installs, sends or posts something you did not ask for. The banks and password managers it knows stay blocked. [Privacy](PRIVACY.md) and [security](SECURITY.md)

## Questions

**Is there a free alternative to OpenAI Skydive?** Skyglide is one: the app is free and open source under the MIT licence. With an open model on your Mac nothing is paid at all, but the result is much weaker. Freefall is another free and open source one.

**Can I use Claude to control my Mac?** Yes. Install Skyglide, press "Connect" and sign in on Anthropic's page. Then talk or type. It works on your own Claude plan, without an API key. You can also ask from the Claude app or Claude Code.

**Is Skyglide better than Skydive?** Not proven. Skydive has better published results on Mac tasks, long tasks and games. Skyglide looks level on small web tasks in our own run, has no monthly price, and blocks the banks and password managers it knows from the start.

**When should I pick something else?** Pick Skydive if you want the best tested results and $100 a month is fine. Skyglide does not run on Windows, Linux or Intel Macs, and Apple has not checked it yet.

**Is it made by Anthropic or OpenAI?** No. It is an independent project.

## Build and change it

The code is under the [MIT licence](LICENSE). [Building Skyglide](docs/BUILD.md) has the tests, the release script and how the parts fit.

---

Skyglide is an independent project. It is not made, approved or supported by OpenAI, Anthropic or the makers of Freefall. Skydive, Claude and other names belong to their owners.
