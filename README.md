<p align="center"><img src="design/icon-256.png" width="128" alt="Tlumach icon"></p>

# Tlumach

A keyboard-first translation panel for the macOS menu bar. Select text in any
app, press a shortcut, read the translation — without leaving the keyboard.

*Tlumach* (тлумач) is an old Ukrainian word for interpreter. It is the macOS
sibling of [omarchy-translate](https://github.com/jlab13/omarchy-translate),
the same overlay for the Omarchy Linux shell.

![Tlumach panel](design/screenshot.png)

- Two panes, a language chip for each, a filterable language picker
- Engines: Google (no key), DeepL (your API key), Apple (on-device), MyMemory
- Translate while typing, or on demand
- Opens on the text selected in the frontmost app, or on what you copy with ⌘C+C
- English and Ukrainian interface

Requires macOS 26 or later.

## Install

With Homebrew — the repository is a tap with the cask `Casks/tlumach.rb`:

```sh
brew tap jlab13/tlumach https://github.com/jlab13/tlumach
brew install --cask jlab13/tlumach/tlumach
brew upgrade --cask jlab13/tlumach/tlumach
```

The tap needs its URL: the repository is not named `homebrew-*`. Homebrew 7
trusts a cask of a third-party tap that `brew install` names in full, so no
`brew trust` is needed.

Or download `Tlumach-<version>.dmg` from
[Releases](https://github.com/jlab13/tlumach/releases) and drag Tlumach to
Applications.

**First launch.** Tlumach is signed but not notarized by Apple, so macOS refuses
to open a downloaded copy at first. The Homebrew cask clears the download's
quarantine flag for you. From the DMG, either try to open Tlumach once, then
choose **Open Anyway** in System Settings → Privacy & Security, or run:

```sh
xattr -dr com.apple.quarantine /Applications/Tlumach.app
```

Then allow **Accessibility** when Tlumach asks (see below). Updates keep the
permission: every release is signed with the same certificate.

## Getting text in

| How | What happens |
| --- | --- |
| `⌥⌘K` | Opens the panel on the text selected in the frontmost app, or as you left it; closes it when open. The shortcut can be changed in Settings. |
| `⌘C+C` | Press ⌘C twice quickly in any app: copies as usual and opens the translation. Can be switched off. |
| Services | Right-click selected text → Services → **Translate with Tlumach**. |
| `⌘⇧V` | In the panel: translate whatever is on the clipboard. |

Reading the selection and watching for ⌘C+C need the **Accessibility**
permission (System Settings → Privacy & Security → Accessibility). The panel and
the menu bar offer to open that pane. Without it, everything else works: type or
paste text into the panel, or use Services.

The selection is read only when you press the shortcut. When an app doesn't
share its selection through Accessibility, Tlumach sends it ⌘C and puts your
clipboard back afterwards — but not when the app's Copy item is disabled, so
nothing beeps when nothing is selected.

## Keys in the panel

| Key | Action |
| --- | --- |
| `⌘↩` | translate now |
| `⌘S` | swap languages and panes (instant when the panes hold a translation) |
| `⌘L` / `⌘⇧L` | pick the source / target language |
| `⌘1` / `⌘2` | focus the source / translation pane |
| `⌘⇧C` | copy the translation |
| `⌘⇧V` | translate the clipboard |
| `⌘⇧X` | clear both panes |
| `⌘P` | translate while typing on / off |
| `⌘E` | switch engine: Google / DeepL |
| `⌘⇧E` | set, replace or forget the DeepL key |
| `Tab` / `⇧Tab` | move between panes |
| `F1` or `⌘/` | show the shortcut list |
| `Esc` | close the picker or the list, then the panel |

In the language picker: type to filter (code, English, native or localized
name), `↑`/`↓` to choose, `↩` to apply, `Tab` to switch between source and
target, `Esc` to cancel.

## Behaviour

- The default pair is Auto → your system language. The pair, the engine and
  the switches persist; the pane text stays only in memory until you quit.
- With Auto, text already in the target language goes to English instead (to
  your own language when the target is English): the chip reads `UK → EN` and
  the status says `already UK → EN`.
- Translate-while-typing waits for 600 ms of quiet. `Esc` cancels a request in
  flight.
- When the chosen engine can't answer, the next one takes over and the status
  line says why, e.g. `Google · DeepL: quota exceeded`.

## Engines

| Engine | Key | Text leaves the Mac | Notes |
| --- | --- | --- | --- |
| **Google** | no | yes | `clients5.google.com/translate_a/t`, the keyless endpoint of Chrome's dictionary extension. Unofficial: may change without notice. |
| **DeepL** | yes | yes | The official API. Free-plan keys (`:fx`) use `api-free.deepl.com`. The engine menu shows the month's usage. |
| **Apple** | no | **no** | Apple's Translation framework, fully on device. Languages must be downloaded in System Settings → General → Language & Region → Translation Languages. No online fallback: choosing Apple means the text stays here. |
| **MyMemory** | no | yes | `api.mymemory.translated.net`, about 5,000 characters a day anonymously. The fallback for Google. |

Fallback order: DeepL → Google → MyMemory; Google → MyMemory; MyMemory → Google;
Apple alone.

### DeepL

Pick **DeepL…** in the engine menu (or press `⌘E`) and paste a key from
[deepl.com/your-account/keys](https://www.deepl.com/your-account/keys); the
DeepL API Free plan covers 500,000 characters a month.

- The key is checked against `/v2/usage`, which spends no quota, and saved only
  if DeepL accepts it — in the login **keychain**, not in a file.
- It travels only in the `Authorization` header of a JSON POST, never in a URL.
- English and Portuguese targets follow your region (`EN-GB` / `EN-US`,
  `PT-PT` / `PT-BR`).

## Privacy

- Requests go out over HTTPS through an ephemeral `URLSession` with no cache and
  no cookies, so the text never touches the disk.
- Only the engine that answers sees the text. Nothing else is sent anywhere.
- Logs (`log stream --predicate 'subsystem == "com.jlab13.tlumach"'`) never
  contain the text.

## Building

Needs Xcode 26+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`).

```sh
cp Configs/Signing.example.xcconfig Configs/Signing.xcconfig
# put your Team ID into Configs/Signing.xcconfig
make run
```

Sign with a stable Apple Development identity rather than ad hoc: macOS ties the
Accessibility permission to the signature, and an ad-hoc build loses it on
every rebuild.

| Target | What it does |
| --- | --- |
| `make gen` | generate `Tlumach.xcodeproj` from `project.yml` |
| `make build` | build into `build/` |
| `make run` | build, quit the running copy, launch |
| `make install` | Release build into `/Applications` (or `INSTALL_DIR=…`), relaunched |
| `make uninstall` | quit and remove the installed app |
| `make dmg` | Release build packed into `build/Tlumach-<version>.dmg` |
| `make release` | DMG, tag `v<version>`, GitHub release, cask update (`scripts/release.sh`) |
| `make test` | run the tests (Swift Testing) |
| `make check-strings` | compare the strings in the code with the string catalog |
| `make clean` | remove `build/` and the generated project |

To release, bump `MARKETING_VERSION` in `project.yml`, commit, and run
`make release`.

The app is Swift 6 and AppKit, no SwiftUI. Every UI string goes through
`String(localized:)` with a Ukrainian entry in
`Tlumach/Resources/Localizable.xcstrings`. The icon is generated from
`design/icon-source.png` by `swift scripts/make-icon.swift`.

## License

[MIT](LICENSE)
