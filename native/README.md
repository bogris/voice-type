# Voice Type Native

Voice Type is a push-to-talk menu bar app. Whisper large-v3-turbo q8_0 runs locally on Metal. OpenAI is available only after explicit opt-in. The app preserves the original Python formats for settings, recordings, history and screenshots. [PLAN.md](PLAN.md) explains the design and earlier benchmarks.

## Building and testing

You need Xcode 27 on an Apple Silicon Mac running macOS 26 or later.

```
cd native
swift build -c release
swift test
```

The first build downloads ggml-org's whisper.cpp xcframework (build b5907 for v1.9.6, about 67 MB) into `.build`. Package.swift pins its checksum, so nothing binary lives in git.

`swift test` runs everything that needs no hardware: the ported Python tests, the controller, paste flow, recordings, history, the lock and LaunchAgent rules and watchdogs against fakes, the resampler, and drawing (the ink tracker and mouse tap session, the capture worker, marker placement, the text-and-screenshots paste, and the screenshot compositor against Python's own output). Nothing in it opens the keyboard or mouse tap, the microphone or the pasteboard, takes a screenshot, or calls launchctl. The local model test skips itself unless the model is at the default path below or you point at it:

```
VOICE_TYPE_TEST_MODEL=/path/to/ggml-large-v3-turbo-q8_0.bin swift test
```

For a separate speech check, run `swift scripts/compare-local.swift .build/debug/voice-type-native` from this folder. It uses Samantha and Ioana to synthesize two sentences, checks Whisper with automatic and fixed languages, and prints Apple Speech results for installed languages. It uses temporary audio, no microphone, no model downloads and no cloud service. The expected words include Romanian diacritics. Punctuation may vary.

The files in `Tests/VoiceTypeCoreTests/Fixtures/python` were written by the Python version's own recording_archive.py, transcription_history.py and json.dump, and the tests compare against them byte for byte. `Fixtures/marks` is three synthetic window captures and what the Python version's composite_png (in mark_capture.py) made of them, with and without marks. They were generated from the Python version, which was removed after commit 17e8220. To regenerate them, check out that commit and run its `native/scripts/make-python-fixtures.py` or `native/scripts/make-mark-fixtures.py` (the second needs Pillow).

If Xcode reports that a whisper.framework header changed since a module was built, run `swift package clean` in `native/` and build again.

## Installing the app

For your own Mac use the [personal build](#personal-builds). This source build uses Apple Development signing. It is not a notarized distribution package.

The original maintainer runs this from the repository root.

```
native/scripts/build-app.sh
```

This builds the app, signs it and its whisper.framework with "Apple Development: Michael Cann (4BAC88BW64)", checks the designated requirement with `codesign -d -r-`, and installs it to `~/Applications/Voice Type Native.app`. It verifies the speech model in `~/Library/Application Support/Voice Type/models` against a pinned SHA-256. If the model is missing or damaged, it checks a replacement from the benchmark folder or download before installing it and keeps a damaged original as `.invalid.*`. It also writes `~/Library/LaunchAgents/com.mikerosoft.voice-type-native.plist`, and links `voice-type-native` into `~/.local/bin`.

Then it makes sure the LaunchAgent isn't disabled, so the app starts at login, and gets it running. A running app restarts into the new build once it's idle, one you'd quit from its menu is started again, and on a first install the agent is loaded, which starts it.

It never signs ad hoc. An ad hoc signature ties macOS's permission grants to that one binary, so every rebuild would lose them; the Apple Development signature ties them to the bundle id and certificate name, which every rebuild keeps.

`native/scripts/build-app.sh --test-build DIR` is for testing only: it builds and ad hoc signs the app into DIR and writes the LaunchAgent there to look at, without touching the keychain, `~/Applications`, `~/Library/LaunchAgents`, Voice Type's data or launchctl. Don't install what it makes.

## Personal builds

To install this fork using your own Xcode team, run:

```sh
native/scripts/build-app.sh --personal
```

The script selects your valid Apple Development certificate when exactly one is available. If you have several, choose the full certificate name printed by the script:

```sh
native/scripts/build-app.sh --personal "Apple Development: Your Name (TEAMID)"
```

If no certificate is available, create an Apple Development certificate for your team in Xcode on the Mac where you build. Personal builds keep the app name, bundle identifier, LaunchAgent and data formats. The first installation with your certificate needs its own macOS permission grants. Reuse that certificate for later builds. It never falls back to ad hoc signing. Running without `--personal` still requires the original author's certificate.

## First run

1. Run the installer with the same signing option you used before. The first time it signs, macOS asks to use the signing key in your keychain: enter your password and choose Always Allow. The script then starts the app from its LaunchAgent.
2. If a permission it needs is missing, the app opens its settings in the Permissions section. Grant Accessibility and Input Monitoring with their buttons (each adds Voice Type Native to the list in System Settings, where you switch it on), and click Ask now for the microphone. If there's something on your clipboard, click Check now next to Paste from other apps: macOS 26 may ask whether Voice Type Native can read the clipboard, and you want Allow, since it copies your clipboard before pasting so it can put it back afterwards. The keyboard tap is retried every 2 seconds, so dictation starts working as soon as the grants are done.
3. Hold F12 or Right Control and talk. The pill comes up red as soon as audio arrives, shows the live preview, turns orange while Whisper finishes and green with the word count when the text lands. "On your clipboard" means no text box took it, so Cmd+V it yourself. If the focus was on a button, a link or a tab instead, the pill says so: click the text box, then Cmd+V. The log has a line for every paste that wasn't read, with what had focus, which app was in front and whether Voice Type's main thread was answering.

## Keyboard shortcuts

In Settings > Shortcuts, click **Record Shortcut** beside **Microphone** or **Meeting audio**, press your combination and release its main key, then click **Save Shortcuts**. Escape cancels. Dictation shortcuts are suspended while you record a new one; switching away or closing Settings cancels recording. Command, Option, Control and Shift combinations work, such as Command+Shift+D for your voice and Command+Shift+M for meeting audio. Letters, numbers and Space require Command, Option or Control so ordinary typing keeps working. Choose combinations that your other apps do not use.

Changes apply without restarting. Hold the chosen shortcut to record, then release its main key to paste. If you release a modifier first, releasing the main key still stops recording. Defaults are F12 for microphone, F11 for meeting audio, and an optional Right Control microphone shortcut for external keyboards. You can disable that extra shortcut or restore all defaults from Settings. Function keys may still require Fn or Globe on a MacBook. Letter names refer to physical US keyboard positions.

## Meeting audio

Hold your meeting audio shortcut (**F11** by default) while someone in a meeting speaks, then release it to transcribe and paste their words. Focus your agent's text box before pressing the shortcut. F12 and Right Control still capture your own microphone. On keyboards using F11 for a media or system function, you may need Fn+F11.

In Settings > General, choose **All system audio** or a running app under **Meeting audio > Source**. Click **Refresh Apps** if you just opened the meeting app. Source changes apply to the next recording without restarting. Browser capture can include other tabs, and all-system capture can include music and notifications.

The app copies playback with a native Core Audio tap. You keep hearing it through your current headphones or speakers; it does not change your meeting's input or output devices. macOS asks for System Audio Recording permission on first use. If capture is unavailable, grant it under System Settings > Privacy & Security > Screen & System Audio Recording. The settings window has a shortcut to that pane.

The pill identifies meeting capture. Only one source records at a time: the first shortcut held owns the clip, and the other shortcut cannot stop it. Meeting clips use the selected transcription provider, vocabulary, corrections, history and recording-retention setting, with the same 120-second safety cap. Drawing is available during microphone dictation only. There is no recording before you press the meeting shortcut and no recent-audio buffer.

## Transcription and languages

New installs start with the system microphone, automatic language detection, empty vocabulary and corrections, and drawing and audio retention off. Existing Whisper settings without a language keep English. Existing OpenAI selections without explicit consent start locally with automatic detection. A Keychain entry never counts as consent.

On startup the app checks the local model's size and GGML header. If the model is missing or incomplete, Voice Type waits and retries automatically when you restore it. It never switches to OpenAI on its own. Run the installer again for a full checksum check.

The menu bar app keeps Whisper loaded on Metal and lets macOS manage GPU memory residency. Local inference runs at background priority. Live previews use up to the most recent 12 seconds and skip unchanged audio and very quiet pauses. Previews follow the same schedule on battery and on AC power, including in Low Power Mode. Serious or critical thermal pressure pauses previews. The recording indicator and microphone warnings stay active. Releasing the key cancels any in-flight preview and transcribes the full clip with your selected language setting.

In Settings > Transcription choose automatic detection, English or Română. Whisper detects one language per clip in automatic mode. A fixed language can help with short clips. Apply and Restart saves the choice and waits for dictation to finish. The menu and sidebar show the current engine. Command line transcription always uses Whisper and reads the language from the selected settings file.

## OpenAI transcription

To opt in, choose **OpenAI (optional)** in Settings > Transcription, save your API key and choose **Enable OpenAI**. Confirm that you want to send new microphone and meeting clips and your vocabulary to OpenAI. The app restarts to apply the choice. OpenAI also offers **Română + English** as a language hint. Choose Whisper and Apply and Restart to turn uploads off again. The key stays in Keychain until you remove it.

The OpenAI option uses `gpt-live-transcribe` through the [Realtime transcription API](https://developers.openai.com/api/docs/guides/realtime-transcription). It uploads each clip after you release the key and pastes the completed transcript. It requires internet, model access and a paid OpenAI API account. It does not show live transcript previews while you speak. Your vocabulary and corrections still apply. The key is stored in macOS Keychain, separate from settings, recordings and logs. Settings shows whether a key is saved, without revealing it. Use **Remove Key** to delete it. Saving a key does not verify its validity; the API checks it when you transcribe.

OpenAI does not provide word timestamps for this model. Accurate screen markers use the local Whisper timing model when available; rough markers use the app's existing approximate placement. The local model remains useful even when OpenAI handles transcription. Command line transcription continues to use local Whisper.

## Running it

```
voice-type-native status           # what it's doing
voice-type-native restart          # restart it once it's idle (or start it), wait until it's ready
voice-type-native show history     # open a window: settings (the default), words, permissions or history
voice-type-native show transcription # provider and language
voice-type-native show shortcuts     # keyboard shortcuts
voice-type-native history 50       # the last 50 dictations, as the History window lists them
```

`restart` sends the app SIGUSR1. The app waits until nothing is being dictated, exits with 75, and launchd starts a fresh copy; the command waits until the new one says it's ready. `restart --force` restarts straight away, and if the app isn't running (you quit it from its menu, say) `restart` starts it. Both commands work without the app, so they still help when it's broken.

Only one copy dictates. The one launchd starts holds `voice-type.instance.lock` in the data folder, and never turns its keyboard tap on without it. Opening the app from Finder or Spotlight while it's running brings up its settings (a second copy quits straight away). If it isn't running, the copy you opened starts launchd's and quits, so the copy that dictates is always launchd's and restarts the same way.

## Settings and history

**Settings** has five sections. General covers dictation, microphone, meeting audio, storage and drawing. Shortcuts lets you record and save both keys together. Transcription shows the active provider and language. Words holds vocabulary and ordered corrections. Permissions separates the three required grants from optional features. Word edits save after half a second and preserve external edits.

Turn off **Save new dictations in History** to stop saving new text and audio, including the audio used for crash recovery. This leaves earlier history intact. Marked screenshots have their own seven day retention. Turning History back on leaves audio retention off.

**History** (History... in the menu) lists the last 30 days of dictations, newest first, from the recordings and the history file. Click one to copy it, or search. Each has a play button while its audio is kept, thumbnails of any screenshots (7 days), and a menu with:

- **Fix It**: type what you actually said. It's saved in the recording as `corrected_text`, and the recording is copied into `labelled/` in the data folder, where it stays until you delete it.
- **Transcribe Again on This Mac** runs Whisper on the saved audio without the gates, for a clip that was skipped as too quiet, say, one at a time. The result goes in the recording as `retranscribed_text` and shows in grey; it isn't typed anywhere.
- **Show in Finder**.
- **Delete** removes the transcript, the recording and its labelled copy after confirmation.

**Clear All History** in the toolbar removes all history including older labelled copies, even when search is active. Screenshots expire separately. The app prunes expired text at startup and hourly while running. If keeping audio is off, a failed transcription has no recording to retry.

**Crash safety.** Recovery and Transcribe Again always use local Whisper, even with OpenAI active. While the key is held, the audio is also written to `recordings/<id>.wav.partial` (only when recordings are kept), and deleted once the recording is saved properly at key-up. If the app goes down mid-dictation (a crash, a watchdog, `restart --force`), the next launch turns that file into a recording, transcribes it with your word list and corrections, and adds it to the history with `recovered: true`; a recording that was saved but never transcribed (the app went down after key-up) is picked up the same way. It's never pasted, since whatever it was for has moved on: the pill says "Recovered" and the menu has a Recovered item that opens History. Only the last two days are looked at, and each attempt is counted in the recording before Whisper sees it, with two allowed, so one that brings the app down isn't tried at every launch. A restart or Quit while it's recovering waits for it to finish, as it does for a dictation.

**The 120 s cap.** A dictation stops itself after two minutes, in case the key looks stuck. For the last 10 seconds the pill's REC counts down, so it doesn't stop mid-sentence without warning.

## When something keeps failing

If Core Audio or Metal hangs (a watchdog fires, a microphone call doesn't return in 2 s, the microphone gives nothing for 45 s after a wake), native exits with 75 and launchd starts a fresh copy, as Python did at every wake. If that keeps happening (a corrupt model, say), the restarts back off: the first is immediate, then 30 s, 2 minutes and 5 minutes, and after five in half an hour it stops trying. The menu then shows what went wrong and a Try Again item, and F12 and Right Control work as normal keys until you fix it. `voice-type-native restart` (which the build script runs) also starts it afresh. F12 and Right Control also go through as normal keys while dictation is paused from the menu or the model is missing.

If F12 just beeps, another app has macOS's Secure Input on, which keeps every key away from Voice Type, so it can't see the press. Usually that's a focused password box, but Terminal and iTerm's Secure Keyboard Entry does it at any prompt too. The menu bar icon turns into a lock and the menu names the app ("Google Chrome is blocking keys"), `voice-type-native status` shows it too, and the log gets a line when it turns on and off. Click out of the password box or close that tab, or turn off Secure Keyboard Entry in the terminal's menu, and F12 works again.

## Drawing while you talk

Enable Draw on screen in General. Hold F12 or Right Control, talk, and click or drag on the screen. A click leaves a ring, a straight drag an arrow, and anything else (a circle, a scribble) stays as you drew it, each with a number. Moving the mouse without a button pressed works as normal, and nothing reaches the app underneath while you draw, from the moment the key goes down, even if the microphone is still opening. When you let go, the text goes in with `[1]`, `[2]` and so on where you were talking when you finished each mark, then a screenshot of each window you drew on, each as its own Cmd+V 0.35 s apart, and the clipboard is put back once at the end. Marks on the same window share one screenshot. If you draw but don't say anything, only the screenshots are pasted. Up to 10 marks per dictation.

- **The mouse.** A second event tap, on the same thread as the keyboard's, watches only left mouse down, drag and up, and is only switched on for the length of a dictation. It stops swallowing the moment the key goes up, on the tap's own thread. A drag already under way when you press the key belongs to the app; if you let go of the key mid-drag the mark ends there and the mouse-up that's owed is swallowed (given up after 5 s if it never comes); a press still owed from the last dictation stays yours in the next; and after a tap timeout, a wake or a keyboard tap timeout Voice Type lets go of the button. A watchdog checks four times a second while the tap is on.
- **The ink** is drawn live on a click-through panel on each display you draw on, which never takes focus and is left out of screenshots. The panels are closed once the ink has gone, so they don't hold on to their memory between dictations.
- **Screenshots.** Each mark captures the window under it with `screencapture -x -o -l <window>`, or an 800-point region of the display over bare desktop, on a worker while you're still holding the key. Ink and numbers are drawn with Core Graphics, then the image is shrunk to a 1568 px long edge and saved as a 256-colour PNG, using ports of the same Pillow resize and quantizer Python used, so they come out the same (about 100 to 190 KB for a typical window). They're saved in `screenshots/` under the data folder and deleted after 7 days.
- **Markers** need each word's time. The text always comes from the normal pass; a dictation with marks then gets a second, timing-only pass in another whisper.cpp context that aligns the words the way mlx-whisper did for Python (DTW over the model's alignment heads, which needs flash attention off, hence the second context). That context is about 1 GB: it's loaded on its own thread once your first mark of a dictation has been captured, usually before you let go, and freed 5 minutes after your last mark (sleep counts) or when the Mac wakes. The pass adds about 0.4 s before the paste on a short dictation. If it can't load, or takes longer than 4 s plus 0.1 s per second of audio, the normal pass's own token timestamps are used, which are rougher, and the words still go in. To skip the timing pass and its memory altogether, set Marker timing to Rough in Settings (it's `"native": {"marker_timings": "rough"}` in settings.json; `"accurate"` is the default); it applies from the next key-down.
- **Screen Recording.** The first time you draw without it, your words still paste, the pill says "No screenshots" and macOS asks. Switch on Voice Type Native under System Settings > Privacy & Security > Screen & System Audio Recording (or use the button in the Permissions section in Settings), then run `voice-type-native restart`.
- Turn it off with Draw on screen in Settings (`draw_on_screen_enabled` in settings.json); native picks it up at the next key-down.

To check the compositor without holding the key:

```
.build/release/voice-type-native composite capture.png out.png --rect X,Y,W,H --marks marks.json
```

`--rect` is what the capture covers in screen points and `marks.json` is `[{"number": 1, "points": [[x, y], ...]}]` in the same points.

## Data

Everything lives in `~/Library/Application Support/Voice Type` (or `$VOICE_TYPE_DATA_DIR`), the folder the Python version used, in the formats it wrote, so older settings, recordings and history carry on.

- `settings.json`: native reads `microphone_name`, `vocabulary`, `corrections`, `audio_recording_enabled` and `draw_on_screen_enabled`, notices when the file changes (so a hand edit works too), and when you change something in Settings or pick a microphone from the menu rewrites the file in the same format, keeping every other key. The keys only the Python version used (`final_model`, `stream_model`, `output_mode` and `formatter_*`) are removed at launch. Native-only settings go under `"native"`: `marker_timings`, `shortcuts`, `meeting_app_bundle_id`, `save_history`, `language`, `transcription_provider` and `openai_opt_in`.
- `recordings/`: the same float WAVs and JSON the Python version wrote, byte for byte, with the same statuses and 30-day cleanup, and for dictations with marks the same `mark_count`, `screenshots` and `text` with markers (`decoded_text` is without). Native adds `app: "native"`, `engine`, `segments` (with no-speech and token probabilities) and `timings`, and from the History window and crash recovery `corrected_text` and `corrected_at` (Fix It), `retranscribed_text` (Transcribe Again), and `recovered`, `recovered_from: "partial"` and `recovery_attempts`. A `<id>.wav.partial` is the audio of a dictation in progress (see Crash safety). A near-silent clip of a second or more that Whisper turned into one of its silence phrases (the "Thank you." case) is saved as `skipped_low_level` with `skip_reason: "long_near_silent"` and what Whisper heard in `raw_transcript`; quiet real words in a clip that level still get typed.
- `transcription-history.jsonl`: the same lines, mode `final_only`.
- `screenshots/`: the same file names, so ones the Python version left are deleted after 7 days too.
- `labelled/`: the recordings you fixed in History, WAV and JSON, kept for good.
- `models/ggml-large-v3-turbo-q8_0.bin`: native's model.
- `native-status.json`: what native is doing, for the command line. Only the copy holding the lock writes it.
- `voice-type.instance.lock`: held by the copy that dictates.
- `native-restarts.json`: recent failed restarts, for the backoff.

New diagnostic logs omit transcript and correction text. Earlier log files can still contain it. The log is `~/Library/Logs/Voice Type/voice-type-native.log`, in the same format as Python's. It rotates while the app runs (past 1 MB it keeps the last 2,000 lines), and the live preview gets one line per dictation rather than one every half second. launchd's output goes to `native-launchd.log` next to it, which now only gets what the process prints itself (a crash, say) and is trimmed at launch. A watchdog that fires writes every thread's stack to `voice-type-native-hang-<time>.txt` there before the app exits for launchd to restart it (only for the first two restarts in half an hour).

If macOS won't let Voice Type Native read the clipboard (Paste from other apps set to Deny, or Don't Allow on its prompt), it can't put your clipboard back after a paste, so the dictated text stays on the clipboard instead, and the pill says so once. Allow it in System Settings > Privacy & Security, or from the Permissions tab in Settings.

## Testing the engine against the benchmark

None of these commands touch the keyboard tap, the microphone or the instance lock, so they're safe to run while Voice Type is dictating. settings.json and the recordings are only ever read. Pass `--model` until the app has put the model in place (the benchmark's copy is `~/dev/me/voice-type-benchmark/models/whispercpp/ggml-large-v3-turbo-q8_0.bin`).

```
# What Voice Type would type for a recording
.build/release/voice-type-native transcribe clip.wav --model PATH

# The benchmark's line protocol on stdin and stdout
.build/release/voice-type-native serve --model PATH

# Rerun saved recordings since a UTC date and show where the text differs
# from what was typed at the time
.build/release/voice-type-native replay --since 2026-10-20 --model PATH

# The word list prompt's tokens, ours and whisper.cpp's
.build/release/voice-type-native tokens --model PATH
```

`serve --word-timings` also times every word, as the app does for a dictation with marks, and returns the times with each segment.

By default each command runs the whole pipeline the way the app does: the flatline and short-clip gates, the 0.3 s minimum, Whisper, the repetition loop guard, the "Thank you." check on near-silent clips, then your corrections. `--raw` runs Whisper alone (still with the word list prompt, since that's part of how it decodes).

`serve` reads one JSON request per line, `{"id": ..., "path": FILE}`, where FILE is raw 16 kHz float32 (what the benchmark writes) or a WAV. It answers with the text, Whisper's time in `ms`, the segments, and the gate's status and levels. If a request carries `prompt_tokens` they're used as given; leave them out to test the native tokenizer.

`scripts/parity.py` runs the labelled short clips and the 2026-10-20 review batch through `serve` and compares the text with the benchmark's saved whisper.cpp output:

```
python3 native/scripts/parity.py ~/dev/me/voice-type-benchmark /tmp/parity --model PATH --raw
python3 native/scripts/parity.py ~/dev/me/voice-type-benchmark /tmp/parity --model PATH
```

Add `--word-timings` to either to check that timing words doesn't change the text.

`scripts/marker-check.py`, which compared native's word timings with mlx-whisper's to check where markers land (PLAN.md's phase 2 result has the numbers), ran the Python version's code, so it went with it after commit 17e8220.

## Layout

- `Sources/VoiceTypeCore`: every decision, with no AppKit, Core Audio or whisper in it, including settings, the word list prompt and tokenizer, the gates, loop guard and corrections, the recording archive and history (in the Python version's bytes), the controller's state machine, microphone readiness and stream logic, the recording spool and crash recovery, the History list and labels, the paste flow, the pill's timings, watchdogs and the restart backoff, the lock rules, the LaunchAgent and the status file. And drawing: stroke shapes, windows and coordinates (ScreenMarks), the ink tracker and mouse tap session, the capture worker, the screenshot store, marker placement, and drawing ink with Core Graphics.
- `Sources/VoiceTypeImaging`: ports of Pillow's LANCZOS resize and FASTOCTREE quantizer and its palette PNG output, always built optimised (unoptimised Swift takes seconds per screenshot).
- `Sources/VoiceTypeWhisper`: the whisper.cpp engine, the only code that calls whisper.cpp.
- `Sources/VoiceTypeMac`: the thin layer that touches the Mac, behind VoiceTypeCore's protocols: the keyboard and mouse taps, Core Audio input and resampling, NSPasteboard, Accessibility and Cmd+V, launchctl, the menu bar item, the pill, the live ink, the window list and `screencapture`, and the settings and history windows (SwiftUI, built when opened and let go when closed). `voice-type-native snapshot-windows DIR` saves PNGs of them, from windows put behind all your others for a couple of seconds, so nothing takes focus.
- `Sources/voice-type-native`: one executable, the app when launched from its bundle and the command line otherwise.
- `scripts/build-app.sh`: build, sign, install. `scripts/parity.py`: the benchmark check.

Why the tokenizer is our own: whisper.cpp's `whisper_tokenize` picks the longest matching token at each step, while Whisper was trained on tiktoken's byte-pair encoding. They split Claude, Tailscale, Vercel and Parakeet differently, so the prompt wouldn't be the one the benchmark measured. `WhisperBPETokenizer` repeats tiktoken's rules using the ranks in the model file and gives the same 55 tokens as mlx-whisper for today's word list.
