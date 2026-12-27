# Building Skyglide

Control your Mac by voice or text. It lives in the menu bar.

There are two copies, from the same code:

| | Maker's own copy | Public copy |
|---|---|---|
| Made by | `scripts/make-app.sh` | `scripts/release.sh` |
| Reaches Claude with | Claude Code, signed in by its owner | The person's own Anthropic API key |
| App id, folder | `local.glide.mac`, `Glide` | `SKYGLIDE_ID`, `Skyglide` |
| Personal context | `~/context-os`, when that folder exists | None |
| First page | Permissions | This Mac, Claude Code, API key, cost, then permissions |

What differs is written into Info.plist by `scripts/plist.sh` and read in one place, `Sources/GlideKit/Edition.swift`. Without those lines the app is the maker's own copy.

People who download Skyglide read [the guide](GUIDE.md) ([en français](GUIDE.fr.md)), [the privacy file](../PRIVACY.md) and [the licences](../LICENCES.md). The rest of this file is for whoever builds it.

## What you need

- A Mac with Apple silicon and macOS 14 or later
- Xcode 26 or its command line tools
- Claude Code, installed and signed in. Skyglide starts it for you and never reads your login.

## Install the maker's own copy

1. Build it: `scripts/make-app.sh`
2. Move `dist/Skyglide.app` to your Applications folder and open it.
3. Follow the setup window. Allow Accessibility, Microphone and Speech. macOS may also ask for Input Monitoring, for the talk key.

The app is signed for this Mac only, so macOS may ask for the permissions again after each new build.

## Use it

| To | Do this |
|---|---|
| Talk | Hold the right Option key, speak, let go |
| Talk without the key | Switch on "Listen for Hey Skyglide" in the menu, then say "Hey Skyglide" and the request. "Hey sky", "Sky glide" and "Glide" work too |
| Type | Press Control, Option and Space |
| Stop everything | Press Escape twice |
| Change your mind | Just talk again while it works |
| Take back the last thing | Skyglide in the menu bar, then Undo |
| Save a routine | Do a task, then say "save this as morning" |

## What it will not do

- Send, post, delete, install or change a setting you did not ask for. When you did ask, your request is the yes and it goes ahead
- Pay, run a command in a terminal, delete for good or turn off a protection without asking you, even when you asked for it
- Read password fields, or use password managers and banking apps. It fills in a password field only in sensitive mode, off by default, and only when you ask. See [sensitive mode](SENSITIVE.md)
- Ask to use an app: your own request is enough. A quick second check compares each risky step with your words, and asks you when they do not match. A Claude chat still asks
- Take orders from text on the screen
- Play chess against a person. It plays against the computer only, with its own engine on this Mac, and moves the pieces with your mouse. Move the mouse and it lets go

Text from apps you allow is sent to Claude. Your voice is turned into text on this Mac.
Some windows, such as games, do not say what they show. If you allowed Screen Recording, Skyglide then takes a picture of that one window and reads the words in it on this Mac. The words are sent like other text.

When the text of the window is not enough for what you asked, such as a shape in a drawing, an icon without a name or a slider, Skyglide sends one picture of that window to Claude. Only during a task, only that window, and of a web browser only the page. The pill then says "Looking at a picture of the window". It is never saved on your Mac or written to a log, and never made in private mode, of a blocked app or site, or where a password field is on screen. Turn off Screen Recording for Skyglide and no picture is ever made.
To click, drag or hover at such a place, Skyglide uses your real mouse pointer for a moment and puts it back. It waits while you are using the mouse, and lets go when you move it. A place that says or looks like pay, send, publish, delete, install or an account always asks you first, even when you asked for it.

## Hey Skyglide

Off until you switch it on, in the menu or in Settings. Until then the microphone is open only while you hold the talk key.

- While it is on, the microphone stays on and macOS shows its orange dot. The menu bar icon gets three small dots.
- The sound stays on this Mac. Only the first seconds of speech after a silence are read, on this Mac. If they do not start with the name, they are dropped. Sound is never saved. After the name, the words of your request are treated like any other request.
- A request ends after a short silence, or when you press Return. Escape drops it. "Skyglide, stop" stops the work.
- It pauses while you hold the talk key, in private mode, while the screen is locked or asleep, and while another app uses the microphone.
- A video or another person can say the name too. So a step that sends, posts, submits, or changes settings or files always asks you first, even when the words asked for it. Undo and saving a routine give you a button to press. "Glide" and "Sky glide" without "hey" are ignored while this Mac plays sound.

## Fast reactions

For a game or a reaction test, Claude writes a few rules once, such as "when a green square appears, click it", with a time limit and a press limit. A loop on this Mac then follows them in that one window, without asking Claude again for each press.

- It needs Screen Recording. Pictures of the window stay in memory and are never saved or sent.
- It starts only from your own typed or spoken request. If your words do not ask for clicking or playing, or if you spoke without the talk key, it asks first.
- Not in mail, chats, shops, banks, password managers, settings, the terminal or Finder, and not on a page with a password or card field.
- It ends when you press Escape twice, and when the window moves, closes, shows another page or looks different, or when a limit is reached. The longest run is 2 minutes and 300 presses.
- Clicks go to the window without your mouse where the app accepts that. If it does not, the app comes to the front and the real mouse is used.

Four small games made for this show how well it does: `GLIDE_IDLE=300 .build/release/GlideProof play results/play-1.json`. They wait until nobody has used the Mac for that many seconds, and stop as soon as somebody does. All 12 runs passed, three of each game, on versions of 26 and 27 December 2026: `results/play-*.json`. We made the games ourselves, so this is no comparison with another tool.

## From your Claude chats

`claude mcp add --scope user glide -- /Applications/Skyglide.app/Contents/MacOS/GlideMCP`

`claude mcp get glide` says whether it is connected.

Skyglide must be open. Chats follow the same rules, and only you can approve a card.

The other way round works too: with a Claude session in front, say "do what Claude just said". "Ask Claude Code to fix the login bug in my shop project" starts a session in that folder, and its permission questions come to you. Both were tested mostly with stand-ins.

## Files

Settings, the action log and speed numbers are in `~/Library/Application Support/Glide`. The log keeps no typed text. The newest 500 requests and their answers are kept in `history.jsonl` in the same folder, on this Mac only, without anything that looks like a password or key.

## Make a release

1. Set the version in `VERSION` and commit.
2. `scripts/release.sh`. It builds from nothing, looks for names and paths of the building Mac inside the app, signs with your Developer ID, has Apple check it, and writes `dist/release/Skyglide-VERSION.dmg` with its SHA-256. It publishes nothing.
3. It stops and says what to do when the Developer ID certificate or the notary profile is missing.

`scripts/release.sh --test` makes `Skyglide-VERSION-UNSIGNED-TEST.dmg` without either, for your own tests only. The public app id is `app.skyglide.mac` unless `SKYGLIDE_ID` says otherwise. Decide it before the first release: with another id, every Mac asks for the permissions again.

The public copy installs to the same place as the maker's own, `/Applications/Skyglide.app`, so do not drag it there on the maker's Mac.

Why an own API key: Anthropic does not let other developers offer Claude.ai login or use Free, Pro or Max plans for their users (https://code.claude.com/docs/en/legal-and-compliance). The key is typed by the person, kept in the Keychain, and given to Claude Code as `ANTHROPIC_API_KEY` in its environment, only after the person agreed to the cost and only when the program is signed by Anthropic.

## Tests

`swift test`, and `python3 -m unittest discover -s scripts/tests`. No test uses a real key, the Keychain or the real Claude Code, apart from the ones you switch on by name.

### Before you finish speaking

While you hold the key, Skyglide already starts. The first thing you ask for is really opened when it is one app or the front page of a known site and nothing in the sentence speaks against it. It goes through the same safety gate, and whatever would need a question waits. When you pause, the quick model prepares the rest, up to three times in one hold. For that, your words so far and the text of the window in front go to Claude a moment before you let go. Nothing of it is shown or done until your final words say the same; otherwise it is thrown away, and its cost still counts in what was spent today. In private mode, or with an app set to ask first, nothing is opened early, and in private mode nothing is sent before you let go.

`timings.csv` has a line for each `head_start`, `head_start_before_release`, `guess_sent`, `guess_used` and `guess_wasted`, never any words. `GLIDE_AHEAD=1 swift test --filter AheadBench` measures it with made up speech and a made up screen, for about 25 quick turns.

To measure the time from key release to first action, set `GLIDE_SPEED_STUB` to the path of a small throwaway app and run `swift test --filter SpeedBench`. It opens only that app.

## Pages

Ask Skyglide to explain, compare or picture something ("Explain how a jet engine works", "Compare X and Y", "Show me the solar system in 3D") and it opens a page with charts, diagrams, a live curve or a 3D model you can turn. A short answer appears first, then the full page. It can also make a page about what is on screen.

Claude writes only a description of the page. Skyglide draws it in a window with no network access and no way to run what was written. Facts that may have changed are searched on the web and listed under Sources. In private mode nothing is searched. "Show the last page" in the menu or "show me that table again" brings it back, until you quit Skyglide.

- Designs: "Make a poster for a chess tournament on Saturday", then "make it darker". Saves as PNG, PDF, SVG or HTML. In our own test 10 of 10 new requests worked, with the first drawing after 3.8 s (median).
- Maths: "Solve x squared plus 3x equals 10". Code does the sums it is sure of, the rest goes to Claude. 0 of 16,000 generated sums were wrong against Python.
- Reports: "Compare three electric scooters and make a full report". 10 of 10 new tasks were right, on websites we made up.

## Knowledge

In Settings, Knowledge, a person adds folders of notes, a Claude export, the text of Claude's memory, or facts about themselves. The index is on the Mac and not encrypted. The few passages that fit a request go to Claude. With notes we made up it found the right note for 19 of 20 unseen questions. No real Claude export was tried. More in [the privacy file](../PRIVACY.md).
