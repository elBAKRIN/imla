# Imla · إملاء

**[اقرأها بالعربية](README.ar.md)**

Dictation for the Mac that types what you say straight into the field you are in, in two languages at once, entirely on your Mac.

Press the 🎤 key, or Control twice, and talk. A red dot appears at the bottom of the screen and the words go into the field as you speak. The dot turns green when everything you said has been written and will not change any more, so you know when to press send.

<img src="docs/dots.png" width="250" alt="Red while listening or writing, green when the text is ready">

## What it does

- **Types where you are typing.** Any app, any text field. No window in the way.
- **Two languages together.** Pick Arabic and English, for example, and speak either one: each sentence is written in its own language, with nothing to switch.
- **75 languages**, each a download of about 30 to 38 MB, from the settings. Arabic comes in Standard and 11 dialects: Gulf, Yemeni, Egyptian, Levantine, Iraqi, Sudanese, Libyan, Tunisian, Algerian, Moroccan and Mauritanian.
- **Private.** Recognition runs on your Mac. No audio is saved, nothing you say is sent anywhere, and there is no account and no tracking. The internet is used only to download a language you add.
- **Your words.** Keep a list of names and terms you use often, and the recognizer leans towards them.
- **Punctuation** is added for you. The microphone closes by itself after 30 seconds of silence.
- The app itself is in Arabic on an Arabic Mac and in English on any other, and you can choose in the settings.

<img src="docs/settings-en.png" width="420" alt="Settings">

## Accuracy

Imla uses [TinyASR](https://github.com/dkaraush/tinyasr), a small open speech recognizer. These are the word error rates **its authors publish** (lower is better), on two public test sets; they are not our measurements. See the [full benchmark](https://dkaraush.github.io/tinyasr/benchmark.html).

| | FLEURS | Common Voice 17 |
|---|---|---|
| **Arabic**, TinyASR | **5.0 %** | **6.2 %** |
| Arabic, Apple Dictation | 19.1 % | 24.6 % |
| **English**, TinyASR | 7.8 % | 13.5 % |
| English, Apple Dictation | 12.1 % | 20.4 % |
| English, Apple's newer speech recognizer | **7.4 %** | **11.7 %** |

Those tests are mostly clear, read speech. Fast talk, dialect and noise come out worse.

Using two languages at once costs next to nothing. In a small test of our own with version 1.1, 50 public clips of everyday Saudi speech came out word for word the same with Arabic and English together as with Arabic alone, except for three in which the speaker switches to English: there the English was written as English, and in one of them two Arabic words before it were lost. None of 20 English clips picked up any Arabic.

On an M1 Pro with two languages it takes about one processor core while you speak, nothing the rest of the time, and 140 to 340 MB of memory.

## What it does not do well

- An English word inside an Arabic sentence is written in English when it is common («أرسل ال file على ال email») or heard clearly («وال previous experiences»). Others still come out in Arabic letters. With other pairs of languages a single foreign word usually takes the letters of the sentence it is in.
- Sometimes a word that has just been typed is corrected once more of the sentence is heard. That is what the red dot is telling you.
- Two languages can run together, not more.

## Install

You need a Mac with an Apple chip (M1 or later) and macOS 14 or later.

1. Download `Imla.zip` from [Releases](../../releases/latest), open it, and move **Imla** to Applications.
2. Open it. The app is not notarized by Apple, so macOS blocks it the first time: go to **System Settings → Privacy & Security**, scroll down, and press **Open Anyway**.
3. In the window that opens, allow the microphone and typing into apps, and download your language.

If Apple's own dictation is set to the same keys, your words are typed twice. Imla warns you and takes you to the setting that turns the shortcut off.

While Imla is running, the 🎤 key belongs to it. Quit Imla and the key goes back to Apple's dictation.

## Build it yourself

Xcode's command line tools and [Rust](https://rustup.rs) are all you need.

```bash
git clone https://github.com/elBAKRIN/imla.git
```

```bash
cd imla && ./build.sh && open build/Imla.app
```

With a signing certificate of your own (`SIGN="Apple Development" ./build.sh`), macOS keeps the permissions from one build to the next.

To try it on a file, with no microphone:

```bash
build/Imla.app/Contents/MacOS/imla --file speech.wav --langs ar,en --live
```

## How two languages work together

TinyASR recognizes one language at a time. Imla runs one recognizer per language on the same sound, and both write what they hear along with how sure they are of every word; the wrong language is usually silent or unsure. Imla then takes the most convincing path through the two, with a cost for every switch so that one odd word does not flip the sentence. That is [`Choice.swift`](app/Sources/Choice.swift).

Arabic with English gets one more step, because the Arabic recognizer spells English words in Arabic letters and is sure of them («إكسبيرينسز»). When such a word is not in the Mac's own Arabic dictionary, and at that moment the English recognizer heard a real English word that sounds like it ("experiences"), the English one is written. The English recognizer rarely hears a single word, though, so about 300 common ones are listed in [`loanwords.txt`](app/Resources/loanwords.txt); a word missing from it is one line to add. A garbled one counts too, if it is not Arabic and sounds almost like a word of the list. The other way round, when the English recognizer spells Arabic speech in Latin letters ("Rachtan"), those are not English words, so they do not count against the Arabic. And when a word falls between the two, with speech that the Arabic recognizer left blank or wrote as something that is not Arabic, that second of sound is played again to the English recognizer by itself, where it usually hears it ([`Again.swift`](app/Sources/Again.swift)). The last 40 seconds of sound at most are kept in memory for this, never in a file. The rest is in [`Loanwords.swift`](app/Sources/Loanwords.swift).

| | |
|---|---|
| [`tinyasr/`](tinyasr) | the recognizer (Rust), with one small change listed in [NOTICE](NOTICE) |
| [`Engine.swift`](app/Sources/Engine.swift) | runs a recognizer per language |
| [`Choice.swift`](app/Sources/Choice.swift) | chooses between the languages |
| [`Typist.swift`](app/Sources/Typist.swift) | decides what to type, and when to correct it |
| [`Languages.swift`](app/Sources/Languages.swift) | the languages and their downloads |

## License

[Apache License 2.0](LICENSE). TinyASR and its models are Apache 2.0 as well, Silero VAD is MIT, and the start and stop sounds are CC0 recordings of a real kalimba. Credits are in [NOTICE](NOTICE).

Imla is an independent project, not made or endorsed by Telegram or Apple.
