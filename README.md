# <img src="native/icons/voice-type-native.png" width="48" alt=""> Voice Type Native

Hold a key to dictate on your Mac. Release it to paste into the text field you were using.

**Whisper runs on your Mac by default.** Once you have the speech model, dictation works offline with no account. OpenAI is optional and requires a separate confirmation and your own API key.

## Get started

This is a build from source for Apple Silicon Macs on macOS 26 or later. You need Xcode 27 and an Apple Development certificate. There is no notarized download yet.

```sh
git clone https://github.com/bogris/voice-type.git
cd voice-type
native/scripts/build-app.sh --personal
```

The installer builds and signs the app, installs it in your Applications folder, downloads and verifies the Whisper model (874 MB), and sets up launch at login. Reuse the same signing certificate when you update.

1. In **Settings > Permissions**, grant Accessibility, Input Monitoring and Microphone.
2. Click a text field and hold **F12** or **Right Control**. Speak, then release to paste. On a MacBook you may need Fn with F12.
3. Use the waveform and cursor in the menu bar to pause, select a microphone, check the active provider or open History. Change the keys in **Settings > Shortcuts**.

New installations detect the spoken language for each clip. If you mostly dictate in one language, choose **Română** or **English** in **Settings > Transcription** and apply the change.

## Other ways to dictate

- Hold **F11** to transcribe meeting playback. Choose one app or all system audio in General. Make sure everyone involved agrees to recording.
- Enable **Draw on screen** to mark windows as you speak. Numbered screenshots follow your words when you release the key. Only this feature needs Screen Recording.

## What stays on your Mac

History saves recent text. Turn off **Save new dictations in History** to stop saving new text and audio. Audio retention and drawing start off on a new installation. When enabled, audio is kept for 30 days and marked screenshots for 7 days. Crash recovery and retry need audio retention. When it is off, failed audio is lost. Fix It saves a labelled copy until you delete it. Use Delete on a row or Clear All History in the toolbar to remove text, audio and labelled copies. Screenshots expire separately.

If you enable OpenAI, the app sends each new microphone or meeting clip and vocabulary to OpenAI after release. History, crash recovery and Transcribe Again use local storage and local transcription. A saved key alone never enables uploads.

The [Mac guide](native/README.md) covers upgrades, data, tests and the command line. The [iPhone project](ios/README.md) has its own setup.

Based on [Mike Cann's Voice Type](https://github.com/mikecann/voice-type), licensed under the [MIT License](LICENSE).
