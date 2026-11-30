# Privacy & permissions

Pretype needs the **Accessibility** permission. A keylogger asks for the same permission. Pretype uses it to read the focused text field, catch the accept key, and type suggestions back. Pretype does not upload the text that you type, unless you turn on an API provider. See [API providers](#api-providers).

<div align="center">
<img src="diagram-privacy.svg" width="720" alt="Data-flow diagram. On your Mac: the text field sends the text at the caret to Pretype, and Pretype sends the suggestion back. Pretype exchanges data with the local model (MLX or Apple Intelligence) and writes to a local journal file. With optional dictation, the microphone sends audio, in memory only, to the on-device speech model, which sends the transcript to Pretype. From the internet, only downloads come in: model weights from Hugging Face, the speech model from Apple servers, and the latest version number from the GitHub Releases API. By default, your text is not sent to the internet. A dashed arrow goes to an API provider: text or audio goes there only if you turn it on in Settings → API." />
</div>

## Read the code yourself

Do not trust this page without proof. These files read your input or type text back:

| File | What it does |
|---|---|
| [`AXText.swift`](../Sources/Pretype/AXText.swift) | Reads the text field. |
| [`KeyTap.swift`](../Sources/Pretype/KeyTap.swift) | Watches for the accept key. |
| [`TextInjector.swift`](../Sources/Pretype/TextInjector.swift) | Types the text back. |
| [`ScreenContext.swift`](../Sources/Pretype/ScreenContext.swift) | Optional. Reads the focused window with OCR. Reads a region that you select with <kbd>⇧⌘2</kbd>. |
| [`BackgroundProbe.swift`](../Sources/Pretype/BackgroundProbe.swift) | Only with Screen Recording. Measures the brightness beside the caret. |
| [`PromptContext.swift`](../Sources/Pretype/PromptContext.swift) (`currentClipboardContext`) | Optional. Reads the clipboard. |
| [`AudioCapture.swift`](../Sources/Pretype/Dictation/AudioCapture.swift) | Optional. Records the microphone for dictation. |

## What Pretype does with your data

| | |
|---|---|
| **Your text** | By default, Pretype does not upload it. A local MLX model or the Apple Intelligence system model computes every completion on the Mac. If you turn on an API provider for text, your text goes to that provider. See [API providers](#api-providers). |
| **Network** | By default, only downloads and one version check. No request contains your text. See [Network requests](#network-requests). |
| **Accessibility** *(required)* | Pretype uses it to read the focused field, catch the accept key, and type text back. Pretype cannot do this without it. On macOS 27, this permission has the name **Device Control and Data Access**. See [Websites](#websites). |
| **Screen Recording** *(optional, off)* | Pretype uses it for three things:<br>1. On-screen OCR context, only for the focused window, and only if you turn on screen context. If Pretype cannot identify the focused window, it reads no window.<br>2. The brightness beside the caret. When Pretype shows text at the caret, it captures a strip of the screen to the right of the caret. It reduces the capture to 8 × 4 pixels, and then to one brightness value. It uses this value to select dark or light text. It does not capture its own windows. It keeps no image. This occurs when the permission is granted, also with screen context off.<br>3. Text from the screen, only when you start it. Use **Copy Text from Screen** in the menu, or <kbd>⇧⌘2</kbd> if you turn on **Settings → General → Copy text from the screen with ⇧⌘2**. You drag over a region with the macOS crosshair. Pretype reads the text on the Mac and puts it on the clipboard. It deletes the picture at once. The debug log shows only a character count.<br>The debug log does not contain OCR text or clipboard contents. An exported log shows a character count in their place, never the text. |
| **Clipboard** *(optional, off)* | Only if you turn on **Settings → Personalization → Use clipboard context**. When the clipboard changes, Pretype reads its text and keeps the first 600 characters in memory. It adds them to the prompt of a local MLX model. See [Clipboard](#clipboard). |
| **Microphone** *(optional, off)* | Pretype uses it only for dictation, and only while a capture runs. See [Microphone](#microphone). |
| **Stored locally** | A journal for on-device personalization. See [Journal](#journal). |
| **Terminals** | Pretype completes text only in the prompt box of an AI agent, such as Claude Code. See [Terminals](#terminals). |
| **Never runs** | In password managers. In the shell command line of a terminal. While macOS reports secure input. While an input method is in mid-composition (Pinyin, kana, Telex, Hangul). |

To stop Pretype in more apps, add them to the blacklist in **Settings → General**. To stop it in the current app, use the menu bar.

### Network requests

None of these requests contains your text. The optional API providers are different. See [API providers](#api-providers).

| Request | Source | When | Notes |
|---|---|---|---|
| Model weights | Hugging Face | First launch. Also at the next use, if you update from v2.6 or earlier, the style has no stored value, and you have only the Instruct build. | Needed for every local model. |
| New build of your model, or the weights of its recommended style | Hugging Face | One time, in the background, when an update changes the build or the recommendation. Pretype checks at launch and then one time each hour. | Never on a cellular, hotspot or Low Data Mode network. The old model continues to serve until the new one is in place. |
| New default model | Hugging Face | One time, in the background, after an update that changes the default for the memory of your Mac. Pretype checks at launch and then one time each hour. | Never on a cellular, hotspot or Low Data Mode network. The old model continues to serve until the new one is in place. The menu bar status shows the progress. |
| Instruct sibling | Hugging Face | The first time that you use <kbd>⌥Tab</kbd>, **or dictate with “Tidy up” on**. Only on models that need it. | Both features use the same fix pass. A dictation does not wait for the download. It types what it heard and downloads in the background, on an unmetered network only. On a metered network, the first <kbd>⌥Tab</kbd> downloads it. The tidy-up starts after the download is complete. |
| Speculative-decoding drafter, ~150 MB | Hugging Face | Gemma tiers only. In the background, when the drafter is missing. One attempt for each launch. | It makes the fix and reply chords faster. |
| Version check | GitHub Releases API | One time each day. | It sends no data about you. To stop it, go to **Settings → General**. |
| Speech model for your dictation language | Apple servers | When you turn on dictation, or select a new language. | This is the same system download that the built-in keyboard dictation uses. |
| Parakeet dictation model, ~610 MB (CoreML) | Hugging Face (`FluidInference/parakeet-ultra-coreml`) | One time, only if you opt in (**Settings → Dictation**). | Stored in `~/Library/Application Support/FluidAudio`. An install that opted in before this model replaces its earlier `parakeet-tdt-0.6b-v3-coreml` one time. It downloads in the background, on an unmetered network, if the disk has room and no API provider does the dictation. Pretype tries at launch and then one time each hour. If you dictate before this, that dictation starts the download, on any network. |
| Share a per-app style | GitHub, in your browser | Only when you click the share button. | GitHub's new-file page opens with that one style. The style text is in the URL of the page. Thus GitHub and your browser history see it when the page opens. GitHub gets nothing more until you submit the page. |
| Refrain download link | GitHub Releases API | Only when you click **Download Refrain** in the menu bar menu. | Pretype asks `api.github.com/repos/nikiomori/Refrain/releases/latest` for the file list of the latest Refrain release. Then your browser opens the zip file of the release and downloads it. The request contains no text and no data about you. Pretype does not install Refrain. You move it to Applications yourself. |

### Clipboard

The clipboard context is off by default. To turn it on, use **Settings → Personalization → Use clipboard context**.

* Pretype reads the clipboard only when its contents change. It keeps the first 600 characters of the text.
* Pretype does not read a copy that a password manager marks as concealed or transient.
* Pretype does not use the clipboard in terminals, code editors, password managers and apps or websites that you switched off. Screen OCR has the same rule.
* Pretype does not use the clipboard if the field already contains the copied text.
* The clipboard text stays on the Mac. Only a local MLX model gets it in the prompt. Apple Intelligence and an API provider do not get it. See [API providers](#api-providers).
* The journal and the debug log never contain the clipboard text.

### Websites

In a web page, Pretype reads the host name of the page when the focus changes. For example, it reads `mail.google.com`, never the full address. Per-website settings use this host name.

* Pretype keeps the host name in memory only. It never logs, journals or sends it.
* Pretype remembers only the websites that you add or switch off yourself. It keeps them in Settings, as it does for an app.

### Microphone

A capture runs only in these conditions:

| Gesture | Capture starts | Capture stops |
|---|---|---|
| Hold | You hold the key down. | You release the key, press a different key, or switch apps. |
| Hands-free chord | First press. | Second press, or after a few seconds of silence. |

* Pretype never writes audio to disk. It resamples the audio in memory, gives it to the system's on-device speech models, and then discards it. If you opt in to Parakeet, Parakeet does the transcription on this Mac.
* Pretype sends audio only if you turn on an API provider for dictation. See [API providers](#api-providers).
* **Translate dictation to English** is off by default. It translates the finished transcript, not the audio. By default it follows your current text model. Choosing Apple Intelligence or an installed MLX model keeps translation on this Mac. Choosing **API** sends the transcript to the provider configured in **Settings → API → Text**, even if the general text API switch is off and speech recognition runs locally. A model name override changes only the translation model at that same endpoint. If translation fails, Pretype copies the original transcript to the transient clipboard instead of typing it.
* Pretype gives spelling hints to the same on-device recognizer, for that one capture. The spelling hints are the words in **My words** and the names and terms in the field. In the prompt box of an AI agent, they also include the names and terms in the agent's session. From the field and the session, Pretype removes words that look like a key or a token. This filter cannot find every secret.
* The dictation flow never journals the transcript. The debug log does not contain it, as for OCR and clipboard text. An exported log shows a character count in its place.
* Sometimes Pretype cannot type a transcript, for example when the focus moved to a password field or to a Pretype window. Then Pretype puts the transcript on the clipboard. It does the same for a voice command when the selection is gone.
  * This clipboard is for this Mac only (no Universal Clipboard).
  * Pretype marks it as transient, so clipboard managers do not keep it in their history.
* Pretype keeps the last five transcripts in memory for **Copy Recent Dictation** in the menu. It does not write them to disk. When Pretype quits, they are gone.
* After Pretype types the transcript, it is ordinary text in the field. A later suggestion can see it as surrounding context, as it sees text that you type by hand.

### API providers

**Settings → API** can send text, audio or both to a hosted model. Each switch is **off** by default. Dictation translation can use the text provider independently, as described [above](#microphone); choosing it does not enable audio uploads or hosted suggestions.

| | Text | Dictation |
|---|---|---|
| **What goes to the provider** | The text before the caret (up to 1,200 characters), at each suggestion. The selection for the fix chord and voice commands. The conversation for the reply chord. With each suggestion and reply, your persona, the style for the current app or website, and the name of the app. The screen context, if you turned it on. In the prompt box of an AI agent, the end of the agent's session. A dictated transcript, if the text provider handles tidy-up or English translation. | The audio of each capture, as one WAV file, when the capture stops. With OpenAI `gpt-transcribe` and Whisper models, also the spelling hints. The spelling hints are the words in **My words** and the names and terms in the field. In the prompt box of an AI agent, they also include the names and terms in the session. From the field and the session, Pretype removes words that look like a key or a token. This filter cannot find every secret. |
| **When** | When a hosted suggestion is due or a text action uses the provider. For dictation translation, only after transcription. | When the capture stops. If the upload fails because of the network, a timeout or a server error (HTTP 429 or 5xx), Pretype sends the same audio one more time. If that fails too, or the provider does not answer in time, Pretype transcribes the audio on this Mac, with Apple's speech model or Parakeet. It does not send the audio again, and it does not download a model for this. Pretype keeps the audio in memory until it has the transcript. A server on this Mac also gets the audio about once a second, for the live preview. |
| **Never** | The clipboard text, also with clipboard context on. Text in password fields, in blacklisted apps, or while macOS reports secure input. | Audio from a capture that you cancel. If you cancel during the upload, Pretype stops the upload. |

* Pretype keeps each API key in your login keychain. It never writes the key to Settings or to the debug log.
* The debug log never contains the audio or a dictated transcript. For a failed request, it shows the error message from the provider.
* The provider's own privacy policy applies to the data that it gets. Most providers charge for each request.
* A local server, such as Ollama or LM Studio, runs on your Mac. With a local server, the data does not leave the Mac.

### ChatGPT plan (optional)

You can use your ChatGPT plan for text in place of an API key. Select **ChatGPT subscription** in **Settings → API → Text**. Then click **Continue with ChatGPT**. You sign in with your system browser.

* **Sign-in.** To sign in does not turn on text generation. You turn it on separately. The browser returns to a temporary listener on `127.0.0.1` only. The listener closes when the sign-in is complete, cancelled or timed out. The sign-in address that your browser opens contains the host identifier of this installation. When you reconnect an account, the address also contains the email and the stored ID token of that account. Thus OpenAI gets them, and your browser history keeps them.
* **What goes to OpenAI.** The same text as for a hosted model: see [API providers](#api-providers). This includes a dictated transcript if ChatGPT handles tidy-up or English translation.
* **Suggestions stay on the Mac by default.** With **Suggestions on ChatGPT** off, Words completes your words on the Mac. Your text then goes to OpenAI only for a fix, a reply, a voice command, a dictation tidy-up or an English translation.
* **Never.** The clipboard text. Text in password fields and in turned-off apps. Audio: dictation uses its own provider.
* **Endpoints.** `auth.openai.com` for sign-in, token renewal and sign-out. `api.openai.com/v1/models` for the model list. `api.openai.com/v1/responses` for text.
* **Storage of requests.** Each request sends `store: false`. This flag does not promise that OpenAI keeps nothing. The policies of your OpenAI account apply.
* **Connections.** Pretype can keep one connection open for up to 15 seconds between requests. Each request sends its own context. A request does not continue an earlier request.
* **Tokens.** The login keychain item `app.pretype.chatgpt` holds the account registrations, the host identifier, the selected models and the sign-in tokens. Tokens are never in Settings or in the debug log. The lock file `~/Library/Application Support/Pretype/chatgpt-vault.lock` contains no credentials. It stops two copies of Pretype from renewing the same token at the same time.
* **Failures.** After a network failure or a server error (5xx), Pretype pauses the requests for 30 seconds. The menu tells you why. Then Pretype tries again. An expired or revoked session asks you to reconnect in **Settings → API**. When your plan allowance is used up, Pretype pauses the requests until you retry. Pretype never changes to API-key billing.
* **Sign out.** **Sign out** cancels the requests in progress and tries to revoke the session. It removes the tokens of that account from the Mac. The registration stays, for a later reconnect. If Pretype cannot confirm the revocation, it tells you. Then disconnect Pretype in [ChatGPT Settings](https://chatgpt.com/settings/usage). That page also controls the plan allowance and the credits of the app.

### Journal

Pretype keeps a journal in `~/Library/Application Support/Pretype` for on-device personalization.

| | |
|---|---|
| **Contents** | Every suggestion that Pretype showed you, and its result. Each entry has the text around the caret at that time: up to 1,000 characters before it and 192 after it. Plus any text that you import with **Settings → Personalization → Advanced → Import Text…**. |
| **Fixes** | A second file, `fix-journal.jsonl`, keeps every fix that Pretype showed or that you asked for: the original text, the fix and its result (applied, dismissed, not used, nothing to fix, failed). A fix of the last word or of a typo also keeps up to 200 characters before the caret. Voice commands are not in it. The words whose typo fix you did not take are in the preferences of Pretype (`keptWords`), so that the fix does not show again. Pretype keeps them also when the journal is off. **Clear** removes them. |
| **Format** | Plain text. |
| **Maximum size** | 50 MB (years of typing), and 5 MB for the fixes. |
| **Default** | On. |
| **To delete** | Switch it off in **Settings → Personalization → Advanced**. This deletes all of the journal, imported text and fixes included. |
| **Never in the journal** | OCR screen text. Clipboard text. The session of an AI agent. Dictation writes no journal entries of its own. Dictated text that is already in the field is ordinary surrounding text (see [Microphone](#microphone)). |

### Terminals

Pretype completes text only in the prompt box of an AI agent, such as Claude Code. This works in Terminal, iTerm2 and the terminal panel of VS Code-based editors.

* To find the prompt box, Pretype reads the terminal text near the cursor.
* The model gets the text that you typed into the box and the last 600 characters of the agent's session above the box. The session text helps the model continue your reply to the agent.
* Pretype discards all other text (the shell, the command output) in memory. It never journals or logs this text.
* In Terminal and iTerm2, the fix chord, voice commands and screen OCR stay off. The reply chord and dictation operate only in the prompt box of an AI agent.

## Uninstall

Pretype keeps its data in the locations below. Remove all of them, and nothing that Pretype wrote stays on the Mac. The speech models that dictation uses belong to macOS. macOS shares them with its own dictation, so they stay.

> **CAUTION:** If you turned on "Open at login", switch it off before you delete the app. Use **Settings → General**, or **System Settings → General → Login Items**. macOS keeps this registration outside the app. If you delete the app first, the registration stays.

1. Delete the app. If you installed Pretype with Homebrew, use `brew uninstall pretype` in place of this command.

   ```bash
   rm -rf /Applications/Pretype.app
   ```

2. Delete the downloaded models (several GB).

   In **Settings → Model**, the list of models shows the disk size of each downloaded model, with a trash button that deletes it. The list shows only the models of the Pretype catalog. The model that you use now has no trash button. To remove it, select a different model, and then use the trash button on its row. For a full removal, use the command below. The command also removes the lock files and the download records of these models, in `.locks` and `.metadata`.

   > **WARNING:** This command deletes the full `mlx-community`, `openbmb` and `prism-ml` organizations from the shared Hugging Face cache. If a different MLX tool (LM Studio, mlx_lm, …) uses this cache, remove those three names from the command. The `nikimori` and `nikimoriOne` organizations contain only Pretype's own builds (Qwen3.5 2B M40, the default on 8 GB Macs, EuroLLM 1.7B, Pretype One and the slim Gemma tiers).

   ```bash
   hub=~/.cache/huggingface/hub
   find "$hub" "$hub/.locks" "$hub/.metadata" -maxdepth 1 \( \
        -name 'models--nikimori--*' -o -name 'models--nikimoriOne--*' -o \
        -name 'models--openbmb--*' -o -name 'models--mlx-community--*' -o \
        -name 'models--prism-ml--*' \) -exec rm -rf {} +
   ```

3. Delete the Parakeet dictation model (~610 MB). Do this step only if you opted in to Parakeet.

   > **CAUTION:** This folder belongs to the FluidAudio library. If a different app on your Mac also uses it, do not delete it.

   ```bash
   rm -rf ~/Library/Application\ Support/FluidAudio
   ```

4. Delete the local personalization data (the suggestion journal and the learned n-grams).

   ```bash
   rm -rf ~/Library/Application\ Support/Pretype
   ```

5. Delete the download caches.

   ```bash
   rm -rf ~/Library/Caches/app.pretype.Pretype ~/Library/HTTPStorages/app.pretype.Pretype
   ```

6. Delete the API keys. Do this step only if you added a key in **Settings → API**. Do the command one time for each provider (`openai`, `anthropic`, `gemini`, `groq`, `mistral`, `openrouter`, `deepseek`, `ollama`, `lmstudio`, `refrain`, `custom`).

   ```bash
   security delete-generic-password -s app.pretype.api-key -a openai
   ```

   If you selected the **ChatGPT subscription** provider at any time, also delete its keychain item. Pretype makes this item when you select the provider, before you sign in. Sign out first, so that OpenAI revokes the session. Step 4 already deleted its lock file.

   ```bash
   security delete-generic-password -s app.pretype.chatgpt -a accounts
   ```

7. Delete the settings and reset the permission grants. You need the `ScreenCapture` command only if you used screen context or **Copy Text from Screen**. You need the `Microphone` command only if you used dictation.

   ```bash
   defaults delete app.pretype.Pretype
   tccutil reset Accessibility app.pretype.Pretype
   tccutil reset ScreenCapture app.pretype.Pretype
   tccutil reset Microphone app.pretype.Pretype
   ```

To report a security problem, use the private procedure in [SECURITY.md](../SECURITY.md).
