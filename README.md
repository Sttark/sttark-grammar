# Sttark Grammar

A Mac menu bar app for Sttark that uses Claude to check your writing as you type, in any app: the Claude app, Gmail, Slack, Google Chat, Asana, TextEdit and more.

- **Fixes as you type.** Spelling, grammar and capitals get underlined (red for spelling, yellow for grammar and capitals). Hover one to see the fix, and click it or press Tab to take it.
- **Fix all.** A small dot by the text box counts the mistakes. Hover it and take them all in one click.
- **Tidy up.** For a longer message, Claude offers a cleaner layout: paragraphs split, blank lines between them, and things run together turned into a bulleted or numbered list. One click swaps it in.
- **Your words and names.** Add jargon to your dictionary so it's never flagged, and save names like Sttark with their capital so the app always writes them that way. Web and email addresses are left alone.
- **Translate to Chinese**, with an English check of what the Chinese says.
- **Read aloud**, in a natural voice, at the speed you pick.
- **Rewrite a selection** as a clearer message for people (Command-3) or as a prompt for an AI (Command-4).
- **Shortcuts** you can change for Fix all, Tidy up, both rewrites, read aloud and translate.
- **Updates itself** within an hour of a new version being released, with no click. Your settings stay as they are.

![The corner dot, the card for a misspelled word, and the dot's card with Fix all, Tidy up and a preview of the tidied message](screenshot.png)

*Drawn by the app's own code: the underlines, the dot and both cards as they look in use.*

## Install

You need a Mac on macOS 14 or later, and two API keys from DT: one from Anthropic (for checking) and one from OpenAI (for read aloud).

1. Download **SttarkGrammar.zip** from the [latest release](https://github.com/Sttark/sttark-grammar/releases/latest) and open it.
2. Drag **SttarkGrammar** into your **Applications** folder, then open it.
3. The first time, macOS says it can't check the app for malicious software, because it isn't sold through Apple. Click **Done**, go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.
4. macOS asks you to allow Sttark Grammar under **System Settings > Privacy & Security > Accessibility**. Turn it on. The app can't see what you type until you do.
5. Paste the Anthropic key from DT when the app asks. It asks for the OpenAI key the first time you use read aloud.

The app starts by itself when you log in. Its icon in the menu bar is the Sttark S next to a text cursor.

## Updates

The app checks for a new version every hour and installs it by itself: you don't click anything. It downloads the new version, checks that it's signed by Sttark, swaps it in and restarts in a few seconds, in the background. Your settings, dictionary, keys and the Accessibility permission all stay as they are.

It restarts only when it can't get in your way. It waits while:
- the menu, or one of the app's dialogs (an API key, a shortcut), is open, or a key you entered is being checked
- a fix, Fix all or Tidy up is going in, since the clipboard holds the new text until the app puts yours back
- the text box you're in changed in the last minute: you're typing, or a fix just went in
- a fix card or the dot's card is open
- a translation or read aloud is running, or the translation card is showing
- a rewrite is running or going in, or its notice is showing

It tries again every minute until none of these is true.

You see a notice only when an update fails to install. Click it, or choose **Update to …** at the top of the menu, to try again; the app also tries again by itself after 6 hours. **Check for updates** in the menu checks right away and installs a new version at once.

## Using it

- Type anywhere. About 4 to 5 seconds after you pause, mistakes get underlined.
- Hover an underline to see the fix. Click the green fix, or press **Tab**, to take it. **Esc** ignores it.
- **Add to dictionary** stops a word from being flagged. Use it for names and jargon. A word saved with a capital, like Sttark, counts as a name: the app writes it that way everywhere except inside addresses like sttark.com. Edit the list with **My dictionary…** in the menu.
- Web addresses, email addresses and file paths are never flagged.
- In Messages, a paste of a copy with paragraphs (from the Claude app, for example) goes in as plain text, so the blank lines between paragraphs stay. Messages would otherwise show each paragraph as one line with no gap.
- In an email you're forwarding or replying to, only what you wrote is checked and tidied. Everything from the "Forwarded message" line, the "On … wrote:" line or Outlook's From/Sent header down is left alone. In Gmail, the quoted or forwarded email is also found by Gmail's own quote block, whatever its first line says.
- A small 12-pixel dot sits by the text box, off any buttons and inside the app's window: inside the bottom-right corner of a box with room for several lines (an email), right beside a one-line box level with your text (Google Chat), or just outside the box's corner when buttons sit along it (above the Claude app's chat box). If your text reaches the corner, it steps outside the box. It stays in one spot while you type. Gray and spinning while it checks, red with the number of mistakes, blue when there's a tidy-up, red with a blue corner when there are both. A turning gray ring means a check is still running; a green ring means Tidy up found nothing to change; a green check means everything is done and nothing was found. Hover it for a card with **Fix all** and **Tidy up**, one click each. Click the dot to keep the card open; Esc or a click anywhere else closes it.
- **Command-1** takes every fix (Fix all), and **Command-2** tidies up when the dot is blue. You can change both (see Shortcuts).
- Made-up words get fixed to Claude's best guess from the sentence, using your dictionary, or flagged as not a word if there's no guess. Add your work terms to the dictionary so the guess is right.

### Tidy up

For a longer message, the dot turns blue when Claude has a cleaner version: paragraphs split, blank lines between them, things run together turned into a bulleted or numbered list, and spelling fixed. Hover the dot to see it, and click **Tidy up** to swap your message for it. Command-Z undoes it.

- Claude gets the whole message once you pause, if it's at least 3 words. It keeps your meaning and only rewords what a list needs.
- Tidying selects the whole message and pastes the new version over it in one go. The paste carries a formatted copy, which rich boxes like the Claude app, Slack, Asana and Gmail turn into real lists and bold, and a plain copy with "- " lines for plain boxes. Nothing is typed after, and Return is never pressed, since it would send the message in the Claude app or Slack. Chrome now and then takes a paste and drops it; in a plain text box the tidied text is then set straight in, and in other boxes the offer stays so you can try again.
- The one or two things a reader must not miss are made bold, in boxes that keep bold: a deadline or a required action, or else the sentence with the main point.
- A box that already puts space between paragraphs gets no empty lines, so they don't look doubled.
- Pictures in the message (a Gmail draft's images) stay where they are. Claude sees where each one sits, and the text between them is tidied piece by piece, last piece first, without ever selecting a picture.
- @mentions stay as they are. In Google Chat, Asana and Gmail, mentions at the start of a message are kept and only the text after them is tidied, with or without pictures in the message; with a mention in the middle, Tidy up isn't offered. Fixes never go over a mention. If Google Chat puts the tidied words on a new line under a mention, the app moves them back beside it. In other rich boxes like Slack, tidying turns links and @mentions into plain text.
- Turn it off with **Offer to tidy up** in the menu. It costs about one extra check each time you pause in a long message.

### Translate to Chinese

Select any text, then either:
- click the menu bar icon and choose **Translate selection to Chinese** (works in every app), or
- right-click and choose **Translate to Chinese with Claude**. On some Macs it's inside a **Services** submenu. Some apps, like the Claude app and Slack, don't show it at all.

If the selected text can be edited, it gets replaced with the Chinese. A note shows what the Chinese says in English, so you can check it, and fades after 8 seconds.

If the text can't be edited, like a web page, a card shows the Chinese and the English check instead.

Either way the Chinese is also copied. Select Chinese text and you get English instead.

Pictures in the selection stay where they are: only the text around them is replaced, piece by piece. One Command-Z right after takes all of it back; once you type something, Command-Z goes one step at a time. A list beside a picture is replaced line by line, so it stays a real list. If the app can't tell where the pictures sit, your text is left as it is and the Chinese is copied.

Translation uses Claude Opus 5.5, which wrote the most natural Chinese in testing. If its safety check declines a message, Sonnet 5.5 and then Haiku 4.5 get it instead, and the log notes the reason. A short message costs about half a cent.

### Read aloud

Select text in any app and press **Command-`** (the key above Tab), or choose **Read selection aloud** from the menu bar icon. Reading starts in about a second. Press it again to stop. The menu bar icon turns into a speaker while it reads.

Claude can't speak, so read aloud uses OpenAI's voice model (gpt-realtime-2.1-mini). The first time you use it, the app asks for the OpenAI key you got from DT. The rest of the app doesn't need it.

Pick a speed under **Reading speed** in the menu: 0.75× to 2×. The model speaks at up to 1.5× itself. Above that the app speeds up the playback without raising the pitch.

It costs about a cent per paragraph, or about 20 cents for 1,000 words, billed to your OpenAI key.

### Shortcuts

The three you'll use most sit under your left hand: Command-` reads aloud, Command-1 is Fix all, Command-2 is Tidy up.

![Three rendered left-hand shortcut positions on a Mac keyboard: middle finger braced against the left edge, thumb on Command, and index finger on backtick, 1, or 2](docs/shortcuts.webp)

Change the read aloud, Fix all, Tidy up, rewrite and translate shortcuts under **Shortcuts** in the menu. Click one, press the new keys, and click **Save**. A shortcut needs at least one of Command, Control or Option. **No shortcut** turns one off. Translate has no shortcut until you set one.

Fix all, Tidy up and the two rewrites only take over their keys while you're in a text box the app is checking, so a key like Command-1 or Command-3 still switches Chrome tabs everywhere else. Two keys to know about:
- **Command-Esc** can't be used: macOS opens the Game Overlay with it before any app sees it (System Settings > Keyboard > Keyboard Shortcuts > Game Controllers turns that off).
- **Option-`** normally starts an accent like à. Used as a shortcut, it can't type accents in the boxes the app checks.

The menu bar icon (the Sttark S and a text cursor) has:
- On/off
- Offer to tidy up (paragraphs, lists)
- Skip the app you're in
- Pause for 1 hour
- Read selection aloud, and its reading speed
- Translate selection to Chinese
- Rewrite selection as AI prompt, and for people
- Fix all and Tidy up
- Shortcuts
- Model choice: the newest Sonnet unless you pick another. When a newer version of the kind you picked (Sonnet or Haiku) comes out, the app moves to it by itself. To stay on an older version, pick it again; it stays until the next release
- Today's checks and cost
- My dictionary
- Change API key, and the OpenAI key once you've added one
- Check for updates, which installs a new version at once, or Update to … while a new version waits for a quiet moment or after one failed to install

Terminal, iTerm2, Ghostty, Warp, 1Password and Keychain Access are skipped from the start. Password fields are never readable by any app, and search boxes are skipped.

## Cost and privacy

Each paragraph you write is sent to Claude through Anthropic's API, billed to your API key. A longer message is also sent whole for the tidy-up check. With the default model (the newest Sonnet), one check costs from about $0.003 for a clean paragraph to $0.009 for one full of mistakes. A heavy day of typing comes to around 60 cents to $1. Haiku 5.5 costs less than a tenth of that. The menu shows today's total.

The text goes to Anthropic and nowhere else, except text you have read aloud, which goes to OpenAI. The app keeps no copy of it on disk. Results are remembered in memory until the app quits, so unchanged paragraphs aren't sent twice. (The optional log file under Debugging is the one exception, and it's off unless you turn it on.)

## Troubleshooting

- **Nothing gets underlined.** Make sure Sttark Grammar is on in System Settings > Privacy & Security > Accessibility. A triangle in the menu bar icon means it's missing that permission or a key.
- **It worked, then stopped after building it yourself.** A build made on your own Mac isn't signed with the Sttark certificate, so macOS treats each one as a new app and Accessibility has to be turned on again. Versions from the Releases page don't have this problem.
- **Underlines in the wrong place, or none in one app.** Some apps don't tell other apps where their text sits on screen. Use Skip in the menu for that app.
- **Read aloud stops when you switch speakers.** Connecting or dropping AirPods mid-read stops it. Press the shortcut again to start over on the new speaker.
- **Command-` no longer switches windows.** Read aloud uses it. Change it under Shortcuts if you want it back.
- **A shortcut won't record.** macOS keeps some keys for itself before any app sees them, like Command-Esc (see Shortcuts). Pick another.
- **Red dotted underlines that aren't from Sttark Grammar.** Chrome and the Claude app have their own spell checkers. Chrome's is under Settings > Languages > Spell check.

## Rewrite selected text

Both actions rewrite your selection using your existing Anthropic key and the model selected in the menu. They preserve supplied facts and intent rather than answering or carrying out the selected text's instructions. Usage counts toward today's total.

| Default shortcut | Menu action | Purpose |
| --- | --- | --- |
| **Command-3** | **Rewrite selection for people** | Improve wording, grammar, flow, and presentation for human readers. Preserve tone, uncertainty, and commitments without adding promises or requirements. |
| **Command-4** | **Rewrite selection as AI prompt** | Turn the draft into clear AI instructions. Make the outcome explicit and organize supplied context and constraints without inventing facts or requirements. |

Select text, then use the shortcut or menu action. Change or disable either shortcut under **Shortcuts**. Like Fix all and Tidy up, the shortcuts only take over their keys while you're in a text box the app is checking, so Command-3 and Command-4 still switch Chrome tabs everywhere else. The menu actions work in any app.

When the original selection is still available, the rewrite replaces it in one paste. A compact **Undo** notice lasts 10 seconds; later typing or clicks elsewhere dismiss it to protect subsequent edits. You can also use the host app's normal Command-Z.

Pictures in the selection stay, the same way as in Translate. The notice then has no **Undo**; use Command-Z.

Both commands edit directly, including in editors that only expose selection through Copy. Neither opens a full result window. If the selection has changed, you switched apps, or replacement cannot be completed, the rewrite is copied and a compact notice offers Command-V; the app does not overwrite unrelated text. Starting either action cancels the other; Escape or Cancel cancels pending work. Selections over 20,000 characters are rejected rather than truncated.

## Uninstall

Quit it from the menu and drag it from Applications to the Trash. To also remove your keys, settings and dictionary, run `uninstall.sh` from this repo:

```
curl -fsSL https://raw.githubusercontent.com/Sttark/sttark-grammar/main/uninstall.sh | zsh
```

## How it works

1. Every 0.12 s the app reads the focused text box through the macOS Accessibility API.
2. When you stop typing for 2 s, each changed paragraph of 3+ words goes to Claude, all at once. Claude sends back a corrected copy plus a short reason for each change. Made-up words get a best guess, or are listed with no fix, like "somnerhqw". The app checks sentence-start capitals, end punctuation and dictionary names itself, since Claude sometimes misses those. The whole message (3+ words) also goes to Claude for a tidy-up.
3. The app compares your text with the corrected copy word by word to get exact positions. A transparent overlay draws the underlines. Chrome-based apps (the Claude app, Slack, web pages) return an empty box when asked where a range of their text sits on screen. For those, the app asks each run of text inside the box instead.
4. Fixes go in through the Accessibility API. Fix all makes one change per line. Apps that ignore it get the fix pasted over a selection, and the clipboard is restored afterward. A fix replaces only the part that changes and never starts or ends with a space, since some boxes (Asana) drop those from a paste. Chrome-based apps count lines differently in their cursor positions than in the text they hand over (list items, blank lines), so the app reads the box's own text, lines the two up, and checks the flagged word is at that spot before replacing it. A word at the end of a line is selected all but its last letter, then Shift-Right, so the selection can't take the line break with it. If the word can't be selected, the fix is skipped instead of pasted.
5. A tidy-up selects the whole message (Command-A) and pastes once, with a formatted copy for rich boxes and a plain copy for plain ones. If the box already spaces its paragraphs, measured on screen, it gets no empty lines.

On a test paragraph full of mistakes, five runs each, Sonnet 5.6 made the same 15 fixes every time in 4 to 5 s. Haiku 5.5 made 13 or 14 in about 3.3 s.

If a new model refuses the app's requests, the app asks again with no special settings, then asks the version before it, so a release can't stop the checks.

### Building it yourself

Most people should use the Releases page. To build from the code you need Apple's command line tools (`xcode-select --install`), then:

```
git clone https://github.com/Sttark/sttark-grammar.git ~/sttark-grammar
~/sttark-grammar/install.sh
```

This builds the app into `~/Applications` and opens it. Without the Sttark signing certificate the build is signed ad hoc, so Accessibility has to be turned on again after each build.

### Offline regression checks

Run `./Tests/run.sh` with Apple's command line tools installed. The checks use mocked Anthropic responses and cover both rewrite actions, shortcut settings, cancellation, clipboard-only selection handling, Undo protection, and pictures in a selection staying in place. They make no live API calls.

### Releases

Every change to the app's code on `main` (`Sources`, `Resources`, `Info.plist`, `build.sh`) makes GitHub build, sign and publish a new release by itself (`.github/workflows/release.yml`). The version is 1 followed by the number of commits, so each one is higher than the last. The app looks at the latest release on GitHub every hour, and installs it only if it's signed with the same Sttark certificate. The certificate is in the repo's secrets (`SIGN_P12`, `SIGN_P12_PASSWORD`). It's self-made, not from Apple: it keeps the Accessibility permission on through updates, but can't skip the Open Anyway step on a first install.

### Files

- `Sources/AX.swift`: Accessibility API helpers (focused text box, where text sits on screen, edits)
- `Sources/Checker.swift`: Claude requests and prompts (fixes and tidy-ups), the word-by-word comparison, and the checks the app does itself (capitals, end punctuation, names, addresses)
- `Sources/Controller.swift`: main loop, where underlines and the dot go, hover cards, fixes, tidy-ups, keys, menu
- `Sources/UI.swift`: underline overlay, hover card, the corner dot and its card
- `Sources/Translate.swift`: the right-click translate item and its card. It's declared under `NSServices` in `Info.plist`.
- `Sources/Pictures.swift`: keeps the pictures in a selection when Translate or a rewrite replaces the text around them
- `Sources/Speak.swift`: read aloud. It streams audio from OpenAI's realtime voice model over a WebSocket and plays it as it arrives, with a fresh audio engine for each read so it follows the current speaker.
- `Sources/Shortcuts.swift`: the shortcuts you can change and how they're saved
- `Sources/Update.swift`: the hourly update check and the install that runs by itself, where the keys are saved, and carrying settings over from the app's old name (ClaudeGrammar)
- `tools/update-test.sh`: tests the install that runs by itself. It puts the real `Sources/Update.swift` in a stand-in app (`tools/update-test/main.swift`) with its own ID, in a temporary folder, against fake releases. It checks that a new version waits while the app is busy, then installs and restarts with no notice; that a version not signed like the app fails with one notice, no dialog and no second try; and that the same version does nothing. The installed app and its settings, dictionary and keys aren't touched.
- `Sources/Brand.swift`: Sttark colors and type, from the brand guide on docs.sttark.com
- `Resources/`: the app icon and menu bar icon, made by `tools/make-icons.py`
- `tools/screenshot.swift`: draws `screenshot.png`
- `build.sh`: builds `build/SttarkGrammar.app` for Apple Silicon and Intel
- `install.sh`, `uninstall.sh`
- `mockup.html`: the original design mockup

Settings: `defaults read com.sttark.sttark-grammar`. Dictionary: `~/Library/Application Support/SttarkGrammar/dictionary.txt`. Keys: `~/Library/Application Support/SttarkGrammar/keys.json`, readable only by your Mac account. They're not in the Keychain, because macOS ties a Keychain item to the exact build that saved it and would ask for your password after every update. `ANTHROPIC_API_KEY` and `OPENAI_API_KEY` environment variables take priority.

### Debugging

- Debug log: `open -a /Applications/SttarkGrammar.app --env CG_DEBUG=1 --stderr /tmp/sttark-grammar.log`. It includes the start of each paragraph checked, so delete it when you're done.
- Log file, off by default: `defaults write com.sttark.sttark-grammar logToFile -bool true`, then restart the app. Fixes and tidy-ups, including the text sent for each tidy-up check, are noted in `~/Library/Logs/SttarkGrammar.log`, which starts over past 1 MB. `defaults delete com.sttark.sttark-grammar logToFile` turns it off.

## License

Copyright Sttark. For use by Sttark employees. The code is public so the app can update itself; it isn't offered for use outside Sttark.
