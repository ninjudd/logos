# Logos

Logos is a dictation app for the Mac menu bar. Hold Option, speak, and let go: Logos transcribes what you said, has a language model clean it up with a prompt you write, and pastes the result wherever you're typing. You choose the speech model and the language model, and you can read and edit the cleanup prompt.

There is no Logos server. The app calls each provider's API directly from your Mac with your own API keys, which it keeps in a config file on your machine. It has no third-party dependencies, only Apple frameworks.

## Get started

You need macOS 26 or later. Setup takes about five minutes.

To have a coding agent such as Claude Code, Cursor, or Codex do it for you, give it https://logosvoice.dev/install.md, or use the **Copy prompt** button on [logosvoice.dev](https://logosvoice.dev).

1. Install Apple's free Command Line Tools, which Logos builds with. Skip this step if you already have Xcode.

   ```sh
   xcode-select --install
   ```

2. Install Logos:

   ```sh
   curl -fsSL https://logosvoice.dev/install.sh | bash
   ```

   The installer builds Logos from source on your Mac, so you need no developer account. It installs `/Applications/Logos.app`, links the `logos` command into `~/.local/bin`, and starts the app. A waveform icon appears in the menu bar.

3. Allow the two permissions macOS asks for:
   - **Microphone**, so Logos can record while you hold the key. Click **Allow**.
   - **Accessibility**, so Logos can notice the hotkey in other apps and press ⌘V for you. Open System Settings → Privacy & Security → Accessibility and turn on **Logos**. Until you do, holding Option does nothing, because Logos can't see the key. Logos notices the change within a few seconds, so you don't need to restart it.

4. Add an Anthropic API key for cleanup. Without one, Logos pastes the raw transcript and shows `Cleanup failed, pasted raw text: No anthropic key under "keys" in config.json` after every dictation. To dictate without cleanup and without the message, turn off **Clean up transcripts** under **Cleanup** in **Open Logos… → Config**.
   1. Sign in at [console.anthropic.com](https://console.anthropic.com), open **API Keys**, and create a key. The page shows the key only once, so copy it now.
   2. Click the waveform icon in the menu bar, choose **Open Logos…**, and paste the key into **anthropic** under **API keys** on the **Config** tab. Logos saves it as you type.

5. Click into any text field, hold Option, say a sentence with an "um" in it, and let go. The cleaned-up text appears where you clicked.

Transcription starts on Apple's on-device speech model, which needs no key and keeps your audio on your Mac. For faster and more accurate transcription, switch to Groq. The next section shows how, and Groq's free tier covers everyday dictation.

## Choose a speech model

The speech model turns your recording into a raw transcript. Pick it from the **Model** menu under **Transcription** in **Open Logos… → Config**, or type any `provider/model` name there. The change applies to your next dictation.

| Model | Runs | Key | Speed | Hears your dictionary |
| --- | --- | --- | --- | --- |
| `apple` (default) | On your Mac | None | Fast | No |
| `apple/dictation` | On your Mac | None | Fast | Yes |
| `groq/whisper-large-v3-turbo` | Groq's servers | Groq, free tier | About 0.3 seconds | Yes |
| `openai/gpt-transcribe` | OpenAI's servers | OpenAI, paid | About 1 second | Yes |
| `elevenlabs/scribe_v3` | ElevenLabs' servers | ElevenLabs, free tier then paid | About 1 second (estimate) | Yes |

- **`apple`** keeps your audio on your Mac and works offline. It misses more names and technical words than the server models, and it ignores your dictionary. The first dictation downloads the model for your language.
- **`apple/dictation`** is the model behind macOS keyboard dictation. It also runs on your Mac, and it listens for the words in your dictionary.
- **`groq/whisper-large-v3-turbo`** is the free upgrade. It runs OpenAI's Whisper model on Groq's servers, returns a short dictation in about a third of a second, and spells names better than Apple's models. It still mishears more words than the two paid models below.
- **`openai/gpt-transcribe`** is OpenAI's current transcription model, more accurate than Whisper with accents, jargon, and fast speech. It costs $0.0045 a minute of audio, under a tenth of a cent for a typical dictation. Logos sends your dictionary as its `keywords`. It replaces `gpt-4o-transcribe` and `gpt-4o-mini-transcribe`, which OpenAI shuts down on February 26, 2027.
- **`elevenlabs/scribe_v3`** is ElevenLabs' Scribe, which scores among the most accurate speech models on public benchmarks. Logos sends your dictionary as its keyterms: up to 100 entries, skipping any entry longer than five words or 50 characters, and any entry that contains a line break or one of `< > { } [ ] \`, which Scribe rejects. ElevenLabs charges 20% more for a request that carries keyterms, so a dictionary raises Scribe's cost. Logos leaves out your `transcription.prompt`, which Scribe doesn't take. The free tier includes a few hours of audio a month. The speed in the table is an estimate, because Scribe hasn't been timed from Logos yet.

### Set up Groq

1. Sign in at [console.groq.com](https://console.groq.com), open **API Keys**, and create a key. Copy it, because the page shows it only once.
2. In **Open Logos… → Config**, paste the key into **groq** under **API keys**.
3. Under **Transcription**, choose `groq/whisper-large-v3-turbo` from the **Model** menu.

Groq's free tier has no credits to run out. It's rate-limited instead: about 2,000 transcriptions a day, plus caps per minute and on audio per hour. A busy day of dictation uses a small fraction of that. If you hit a limit, Logos shows Groq's error instead of pasting. Switch back to `apple` in the same menu until the limit resets.

### Set up OpenAI

1. Sign in at [platform.openai.com](https://platform.openai.com). OpenAI bills per minute of audio and has no free tier, so add a payment method and some credit under **Settings → Billing** first.
2. Open [platform.openai.com/api-keys](https://platform.openai.com/api-keys), create a key, and copy it, because the page shows it only once.
3. In **Open Logos… → Config**, paste the key into **openai** under **API keys**.
4. Under **Transcription**, choose `openai/gpt-transcribe` from the **Model** menu.

### Set up ElevenLabs

1. Sign in at [elevenlabs.io](https://elevenlabs.io), open **Developers → API Keys**, and create a key with access to **Speech to Text**. Copy it.
2. In **Open Logos… → Config**, paste the key into **elevenlabs** under **API keys**.
3. Under **Transcription**, choose `elevenlabs/scribe_v3` from the **Model** menu.

### Compare models on your own voice

**Open Logos… → History** lists each dictation with its speech model, its transcript before cleanup, and how long it took. Dictate with one model for a while, switch, and compare the two. For more detail, such as `transcribeSeconds` on its own, read `~/.config/logos/history.jsonl`, which holds one line per dictation.

## Choose a cleanup model

The cleanup model rewrites the raw transcript with your prompt: it removes filler words, applies your corrections, fixes punctuation, and spells your dictionary's words right. Pick it from the **Model** menu under **Cleanup** in **Open Logos… → Config**.

- **`anthropic/claude-opus-5-5`** is the default.
- **`anthropic/claude-haiku-5-5`** answers faster and costs less, and it handles most dictation well.
- **Effort**, Anthropic models only, trades speed for care. `low` is the default and suits dictation.
- **Other providers** work too: `openai/<model>`, `groq/<model>`, `openrouter/<vendor>/<model>`, or `ollama/<model>` for a model running on your Mac in [Ollama](https://ollama.com), which needs no key.

Turn off **Clean up transcripts** to paste the raw transcript. When cleanup fails, Logos pastes the raw transcript and shows why.

## Teach Logos your words

Logos gets names, product names, and jargon right when they're in your dictionary. Open **Open Logos… → Dictionary** and add one word or phrase per line:

```
Ninjudd
Ghostty
logos: "Logos" for the app or project, "logos" for the command
```

An entry sets the spelling, not the capitalization: the cleanup model picks the letter case from context. To say how, add a note after `: `, as in the last line. Lines that start with `#` are ignored. Every model except `apple` listens for these words, and the cleanup model spells them as written.

## Use your contacts

Logos can spell the people you mention the way your contacts list them. In **Open Logos… → Config**, turn on **Use my contacts for names** and allow Contacts access when macOS asks.

Logos reads your contacts on your Mac and keeps up with them, so a contact you add or change works on your next dictation. It matches each transcript against them there, and only the names of the people the transcript seems to mention, at most five, go to the cleanup model:

- **A name counts** when the transcript capitalizes it, as speech models do for names. A capitalized word that starts a sentence counts alone only as an exact name of five letters or more, so "Will you…" doesn't bring in Will.
- **A full name ranks first**: a first name or nickname followed directly by the last name, such as "Jon Grub". Ordinary words in a row can sound like a name, as "will write" sounds like William Wright, so a pair counts only when the transcript capitalizes one of its words as a name, or when both words are spelled exactly as the contact's are. At most two of the five people may rest on a single name.
- **Close matches count**: names that sound alike, such as "Grub" for Grubb or "Kirsten" for Kristin, typos, and short forms of first names, such as "Jon" for Jonathan.
- **Other people's email addresses never go.** Logos doesn't read them, since those people didn't agree to share them with your cleanup provider.

To have Logos fill in your own email address, turn on **Include my email addresses**. When a dictation mentions mail or an address, as in "send it to my email", the cleanup model gets the addresses on your own card in Contacts, if contacts are on, plus any you type under **Other email addresses**. The typed addresses work without Contacts access.

## Tune the prompt

**Open Logos… → Prompt** holds the cleanup prompt, which Logos sends to the cleanup model with every dictation. Change it to match how you write: keep your own punctuation habits, format lists a certain way, or leave your phrasing alone. Logos rereads it on every dictation. The [prompt reference](#prompt-reference) lists the placeholders it can use.

To try a prompt change without dictating, run a recording through it with `logos transcribe`:

```sh
say -o /tmp/test.wav --data-format=LEI16@16000 "um so I think we should meet at three, no wait, at four"
logos transcribe /tmp/test.wav --app Slack
```

It prints the raw and cleaned text and how long the whole run took.

## Pick the hotkey and the microphone

- **Hotkey.** In **Open Logos… → Config**, click the hotkey button and press the key you want to hold. A modifier counts when you press and release it alone, such as Right Option or Fn. Any other key works too, alone or with modifiers, such as F13 or ⌃Space. Logos keeps that key from reaching other apps, so pick one you don't otherwise use.
- **Microphone.** Logos records from your Mac's built-in microphone, even when macOS switches its default input to AirPods, an audio interface, or a display. It never opens another microphone, so your AirPods keep playing at full quality while you dictate. To use another microphone, choose it from the **Microphone** menu. Logos falls back to the built-in microphone while the one you chose isn't connected. The **Config** tab warns you when your choice is a Bluetooth microphone, such as AirPods: these lag as they start, so Logos usually misses the beginning of what you say.

## Use it

Hold the hotkey, talk, and let go. Or double-tap the hotkey, talk, and tap it once more.

- **While you hold the key**, a pill at the bottom of the screen shows the frequencies in your voice, low pitches on the left. A spinner follows, labeled "Transcribing…" while Logos turns your speech into text and "Polishing…" while the cleanup model rewrites it.
- **To cancel a dictation** after you let go, press Esc or click the X on the spinner. Logos stops the request, pastes nothing, and keeps Esc from reaching the app you're typing in. If you dictated again before the first one finished, Esc cancels both. The **History** tab still lists the cancelled dictation, marked **Cancelled**.
- **A double tap**, two taps within half a second, starts a hands-free recording, so you can talk without holding the key. Tap the hotkey once, or click ■ on the pill, to stop, and Logos pastes what you said. To throw the recording away, click the X on the pill or press Esc. A message or a card that covers the pill, such as an earlier dictation's error, gives way to it again when it closes. Other keys and clicks don't end it. Logos starts listening on the first tap, so you can start talking as you tap. To turn double taps off, turn off **Double-tap the hotkey to record hands-free** in **Open Logos… → Config**, which sets `doubleTapHandsFree` in `config.json`.
- **A single quick tap** shorter than `minHoldSeconds` is ignored.
- **A hold with nothing said** shows "No speech detected" and pastes nothing. Logos measures how loud each recording is before it transcribes it, and a recording quieter than `silenceThresholdDB` goes to no model. Given silence, Whisper models can answer with made-up text, often a word from your dictionary.
- **Pressing another key or clicking** while you hold a modifier hotkey cancels the recording, so the modifier's shortcuts keep working.
- **With something other than a text field focused**, such as a button, Logos shows the dictation in a card instead of pasting it into nothing. Click the copy icon beside the text, and press Esc or click the X to dismiss the card. When macOS can't tell Logos what has focus, Logos pastes. If the text goes nowhere, choose **Copy Last Dictation** from the menu bar icon.
- **The menu bar icon** has **Open Logos…**, **Open History**, **Copy Last Dictation**, **Check for Updates…**, **Check for Updates Automatically**, and **Launch at Login**.
- **Open Logos…** opens the Logos window, with tabs for **Config**, **Prompt**, **Dictionary**, and **History**. While it's open, Logos shows a Dock icon, which goes away when you close the window.
- **Open History** opens the Logos window on its **History** tab, which lists your newest 500 dictations, newest first. Each shows what Logos pasted, the transcript before cleanup when cleanup changed it, and any warning. Click the copy icon to copy a dictation, or **Show in Finder** to find `history.jsonl` itself.

## Update

```sh
logos update
```

This builds and installs the newest release, then restarts the app. `logos update --check` only reports whether there is one.

To check from the app, choose **Check for Updates…** from the menu bar icon. Logos asks GitHub at once and answers in a dialog. It offers to install a newer release, says that your version is the latest, or shows why the check failed. **Install** does what `logos update` does.

While an update installs, the menu shows **Updating to vX.Y.Z** and how far it has got, such as "building 59%". The build takes about a minute. Logos then restarts and says **Updated to Logos X.Y.Z**. If an update fails, Logos says so and points to `~/.config/logos/update.log`, which holds the installer's output.

Logos also checks on its own, at launch and every hour, and asks GitHub at most once a day. When it finds a newer release, the menu shows **Update to vX.Y.Z…**, and `logos transcribe` warns that you're behind. To stop these checks, turn off **Check for Updates Automatically** in the menu, or **Check for updates automatically** in **Open Logos… → Config**. Both set `checkForUpdates` in `config.json`. Logos reads the setting at each hourly check, so the change needs no restart. **Check for Updates…** works either way.

## Troubleshooting

- **Nothing happens when you hold the hotkey.** Check that **Logos** is on in System Settings → Privacy & Security → Accessibility. If it is, turn it off and on again.
- **The text lands on the clipboard instead of in the app.** The same Accessibility permission is missing.
- **Another app opens when you double-tap Option**, such as the Claude desktop app's Quick Entry. That app is listening for the same key, while the same double tap starts a hands-free recording in Logos. Turn off or change that app's shortcut, choose another Logos hotkey, or turn off **Double-tap the hotkey to record hands-free**.
- **"No speech detected" on every dictation.** Logos is recording from a device with no microphone attached. Choose **Built-in microphone (recommended)** from the **Microphone** menu in **Open Logos… → Config**.
- **"No speech detected" when you spoke softly.** Your recording was quieter than `silenceThresholdDB`, so Logos didn't transcribe it. Each line of `history.jsonl` gives the dictation's `peakDB`, the level of its loudest 50 milliseconds. Speak closer to the microphone, or set `silenceThresholdDB` below the `peakDB` of your soft speech, such as `-55`.
- **"No speech detected" when you said one word.** A Whisper model gets a hint: your `transcription.prompt`, then your dictionary's words, then "Nothing. …". (`gpt-transcribe` and Scribe get your dictionary as a list of keywords instead, but Logos checks their transcripts the same way.) Given a breath, a click, a keypress, or a voiced "oh", a Whisper model tends to answer by continuing that hint, usually with "…", or with words from the hint, or with a stock phrase such as "Thank you." So Logos drops a server model's transcript in three cases. In the first, Whisper itself marks the transcript's segments as holding no speech. In the second, the transcript is punctuation alone. In the third, the transcript is only a run of the hint's words or a stock phrase, and either the recording's `peakDB` is below `silenceThresholdDB` plus 15, which is -30 by default, or Whisper scores it 0.3 or more for holding no speech. Groq's `whisper-large-v3-turbo` always scores 0, so only the level counts there. A word you said softly can meet that third case. The line in `history.jsonl` then gives the transcript as `dropped`, and `droppedReason` says which case dropped it: `noSpeech` for the first, `echo` for the others. Say the word louder, or with the words around it. Logos checks only server models' transcripts, not those of Apple's on-device models.
- **The start of each dictation is missing.** Logos is recording from a Bluetooth microphone, such as AirPods, which lags as it starts. Choose **Built-in microphone (recommended)** from the **Microphone** menu in **Open Logos… → Config**.
- **"The microphone didn't respond."** The audio system was busy, usually because a display or an audio interface was connecting. Dictate again.
- **"Cleanup failed, pasted raw text."** The message names the cause, usually a missing or mistyped API key. Check the key under **API keys** in **Open Logos… → Config**.
- **A card appears where you expected a paste.** Logos didn't recognize that app's text field. Each card logs the app and what Accessibility reported for its focused element, which `log show --predicate 'process == "Logos"' --last 10m` prints. Add the app's bundle ID to `alwaysPasteApps` in `config.json`. `osascript -e 'id of app "Ghostty"'` prints an app's bundle ID.
- **macOS asks for permissions again after an update.** macOS keeps them only while every build is signed by the same certificate. The build uses your Apple Development or Developer ID certificate when you have one. Otherwise it creates a "Logos Local Signing" certificate once, in its own keychain in `~/Library/Application Support/Logos`, and reuses it. Set `CODESIGN_IDENTITY` to pick a certificate yourself.

## Configuration reference

Logos keeps its files in `~/.config/logos/` and rereads each one when it changes:

- **`config.json`** holds settings and API keys, readable only by you. The **Config** tab writes only the setting you change, so settings you add by hand are kept.
- **`prompt.md`** is the cleanup prompt.
- **`dictionary.txt`** is your dictionary.
- **`history.jsonl`** logs each dictation's raw and cleaned text, models, timings, and loudness, and any transcript that Logos dropped as no speech. A dictation you cancelled has `"cancelled": true` and whatever text Logos had by then: `raw` is empty if you cancelled during "Transcribing…", and `text` is empty if you cancelled during "Polishing…". The **History** tab shows the newest 500.
- **`context.d/`** holds files other apps write to tell Logos what to listen for.

Models are named `provider/model`, and each provider's key goes under `keys`. You can leave out any setting you don't change:

```json
{
  "transcription": { "model": "groq/whisper-large-v3-turbo", "locale": "en-US" },
  "cleanup": { "model": "anthropic/claude-haiku-5-5", "effort": "low" },
  "keys": { "anthropic": "sk-ant-...", "groq": "gsk_..." }
}
```

A key you leave empty falls back to the `<PROVIDER>_API_KEY` environment variable, such as `ANTHROPIC_API_KEY`, but apps opened from Finder don't see your shell's environment.

| Setting | Default | What it does |
| --- | --- | --- |
| `hotkey` | `option` | The key to hold. A modifier alone, either side or one side (`option`, `rightOption`, `leftCommand`, `fn`), or any key with optional modifiers (`f13`, `ctrl+space`, `cmd+shift+d`). |
| `minHoldSeconds` | `0.3` | The shortest hold that counts as a dictation. A shorter press is a tap. |
| `doubleTapHandsFree` | `true` | A double tap of the hotkey, within half a second, starts a hands-free recording, and the next tap stops it. `false` ignores double taps. |
| `silenceThresholdDB` | `-45` | The level below which a recording counts as silence, in decibels below the loudest sound a recording can hold (dBFS). Logos measures the recording's loudest 50 milliseconds. Below this level, the recording goes to no model and nothing is pasted. Speech usually measures between -30 and -10, and a quiet room between -60 and -50. Logos also drops a server model's transcript that only repeats its hint when the recording is quieter than this level plus 15. `-100` sends every recording and turns that level check off. Logos still drops such a transcript when Whisper scores it 0.3 or more for holding no speech. |
| `inputDevice` | `builtIn` | The microphone: `builtIn`, `system` for macOS's default input, or a device's UID from the **Microphone** menu. |
| `transcription.model` | `apple` | The speech model. |
| `transcription.locale` | `en-US` | The language you speak. |
| `transcription.prompt` | empty | A hint for server speech models, sent before your dictionary's words and "Nothing. …". |
| `cleanup.enabled` | `true` | Clean up transcripts, or paste them raw. |
| `cleanup.model` | `anthropic/claude-opus-5-5` | The cleanup model. |
| `cleanup.effort` | `low` | Anthropic models' effort level. Empty uses the model's default. |
| `cleanup.maxTokens` | `4096` | The longest reply from Anthropic models. |
| `cleanup.extraBody` | empty | Merged into the cleanup request last, to set any API parameter, such as `{"temperature": 0}`. |
| `providers` | empty | Extra providers, described below. |
| `trailingSpace` | `true` | Add a space after each paste so dictations don't run together. |
| `restoreClipboard` | `true` | Put your previous clipboard back after pasting, unless it came from another device through Universal Clipboard. |
| `showWhenNoTextField` | `true` | Show a card to copy from when the focused element doesn't take text. |
| `alwaysPasteApps` | empty | Bundle IDs of apps that always get a paste. |
| `readCursorContext` | `true` | Send the text around the cursor, the field's placeholder, the window title, and a browser's page URL to the cleanup model. Password fields are never read, and speech models never see any of it. |
| `useContacts` | `false` | Match each transcript against your contacts, and send the names of the people it mentions to the cleanup model. Never their email addresses. |
| `includeMyEmails` | `false` | When a dictation mentions mail or an address, send your own addresses to the cleanup model: those on your card in Contacts, with `useContacts`, and `myEmails`. |
| `myEmails` | `[]` | More email addresses of yours, sent with `includeMyEmails`. |
| `saveHistory` | `true` | Keep `history.jsonl`. |
| `checkForUpdates` | `true` | Look for a new release when the app starts, every hour, and when `logos transcribe` runs, asking GitHub at most once a day. **Check for Updates…** in the menu works either way. |

To add a provider, give it a name, an API style, and a base URL. `api` is `anthropic` for the Anthropic Messages API, or `openai` for anything OpenAI-compatible:

```json
{
  "providers": { "lmstudio": { "api": "openai", "baseURL": "http://localhost:1234/v1" } },
  "cleanup": { "model": "lmstudio/qwen3-8b" }
}
```

## Prompt reference

`prompt.md` is the system prompt, and the transcript follows as the user message inside `<transcript>` tags. Logos fills in these placeholders, in one pass, so text from a field or an app is never read as a placeholder:

| Placeholder | Becomes |
| --- | --- |
| `{{app}}` | The name of the app you're dictating into, so the prompt can say, for example, to keep commands exact in a terminal. |
| `{{dictionary}}` | Your dictionary as a bulleted list, notes included, or `(none)`. Leave it out and the cleanup model doesn't see your dictionary. |
| `{{context}}` | The text around the cursor, hints from other apps, and, when their settings are on, the names of contacts the transcript mentions and your own email addresses, or `(none)`. Leave it out and none of them reach the cleanup model. The default prompt tells the model to use it only as context and never to repeat it. |
| `{{transcript}}` | The transcript. When the prompt contains it, Logos sends the whole prompt as the user message, with no system prompt. |

## Context from other apps

Apps and tools can tell Logos what to listen for by writing JSON files to `~/.config/logos/context.d/`. At every dictation, Logos reads each file that applies, adds its words to your dictionary, and gives its prompt to the cleanup model in `{{context}}`. Nothing needs to be running or registered: write the file, and update or delete it when the context changes.

```json
{
  "apps": ["com.mitchellh.ghostty", "com.googlecode.iterm2"],
  "words": ["fix-pr", "review-repo", "logos: \"Logos\" for the app, \"logos\" for the command"],
  "prompt": "The user is talking to a coding agent about pull requests.",
  "expires": "2026-11-28T00:00:00Z"
}
```

Every field is optional:

- **`apps`** lists the bundle IDs of the apps the file applies to. Without it, the file applies to every app. A tool that runs in a terminal should list terminal apps, since the terminal is the app in front.
- **`words`** uses the same format as dictionary lines, notes included. Your own dictionary wins when both list a word.
- **`prompt`** is a hint for the cleanup model, labeled with the file's name, such as `From projector:`. Logos uses the first 2,000 characters.
- **`expires`** is an ISO 8601 time after which Logos ignores the file, so context from a closed session doesn't linger.

Name the file after your tool, such as `projector.json`, and write it atomically: write a temporary file, then rename it. Logos skips files that aren't valid JSON.

## The logos command

`logos` is the app's own binary, so it's always the same version as the app. `logos help` lists its commands:

- **`logos transcribe <file>`** runs an audio file through transcription and cleanup and prints the result. Add `--no-cleanup` to stop after transcription, and `--app <name>` to fill in `{{app}}`. Set `LOGOS_CONFIG_DIR` to use a config folder other than `~/.config/logos`.
- **`logos update`** builds and installs the newest release. `--check` only reports whether one is out.
- **`logos version`** prints the installed version, or the branch it was built from when it isn't a release, such as `logos main`. The menu bar icon names it the same way.

Set `LOGOS_OFFLINE` to any value to stop the daily check for a new release. With it set, the waveform menu shows no **Update to** item, and `logos transcribe` never warns that a newer release is out. It doesn't affect `logos update` or **Check for Updates…**, which always ask GitHub for the newest release. Turning off `checkForUpdates` stops the same checks, in both the app and the `logos` command, with no environment variable.

The app sees `LOGOS_OFFLINE` only when launchd passes it on, because an app that Finder or `open` starts doesn't get your shell's environment. Set it for launchd, then quit and reopen Logos:

```sh
launchctl setenv LOGOS_OFFLINE 1
```

The setting lasts until you log out. A shell variable, such as one set in `~/.zshrc`, reaches only the `logos` command.

## Develop

Clone this repository and run the tests with `swift test`. `./scripts/build.sh` builds `build/Logos.app` without installing it, and `./install.sh` builds and installs your checkout. `./scripts/artwork.sh` redraws the app icon and the site's images from the glyph in `Sources/Logos/Glyph.swift`.

## Release

The version lives in one place: `CFBundleShortVersionString` in `Resources/Info.plist`. A release is a tag, `vX.Y.Z`, with no built files, because each Mac builds the source itself. A build from anything else, such as a branch or a checkout with changes, is named by its branch instead of its version: `scripts/build.sh` records it as `LogosBranch` in the built app's `Info.plist`.

1. Run the **Release** workflow from `main` under Actions, choosing patch, minor, or major. It opens a "Release X.Y.Z" pull request that bumps the version.
2. Merge that pull request. The workflow tags `vX.Y.Z` and publishes a GitHub release with generated notes, and `logos update` installs it everywhere.

The workflow needs **Allow GitHub Actions to create and approve pull requests** turned on under Settings → Actions → General.

## License

Logos is open source under the [MIT License](LICENSE).
