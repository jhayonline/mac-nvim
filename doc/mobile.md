# Mobile (Flutter, React Native, Swift/SwiftUI) and raylib

## Flutter / Dart

`flutter-tools.nvim` (`lua/engine/plugins/flutter.lua`) starts `dartls` with the
SDK resolved from `flutter` (or the project's `.fvm` SDK), and adds run, hot
reload, devices, logs and debugging. `lua/engine/core/flutter.lua` adds the
production workflow: Device Hub simulators, tests, analysis, code generation,
flavors and release builds. Formatting is `dart format` on save; `pubspec.yaml`
and `analysis_options.yaml` are validated by `yamlls`.

### Xcode and Device Hub

When `xcode-select` still points at the Command Line Tools, Neovim sets
`DEVELOPER_DIR` to Xcode itself, so `flutter devices` sees your simulators and
`flutter run` can build for iOS. To fix it for your shell too:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

`<leader>FS` lists your iOS simulators (booted ones first), boots the one you
pick, brings up Device Hub and runs the app on it. `:FlutterEmulators` also
works: Flutter itself opens Device Hub.

### Flavors and run configurations

`.vscode/launch.json` Dart configurations are loaded automatically, so
`<leader>Fr` asks for `dev` / `staging` / `prod` just like VS Code. `--flavor`,
`program`, `flutterMode`, `cwd`, `env` and the other args all carry over.
Alternatively, put this in a `.nvim.lua` at the project root. Neovim asks you to
trust the file the first time:

```lua
require("flutter-tools").setup_project({
  { name = "dev", flavor = "dev", target = "lib/main_dev.dart",
    dart_define_from_file = "env/dev.json" },
  { name = "prod", flavor = "prod", target = "lib/main_prod.dart",
    dart_define_from_file = "env/prod.json" },
})
```

The active configuration, device and pubspec version show in the statusline.

### Keys

| Key | Action |
| --- | --- |
| `<leader>FS` | pick iOS simulator, boot in Device Hub, run |
| `<leader>FH` | open Device Hub |
| `<leader>Fd` / `<leader>Fe` | pick device / start emulator or simulator |
| `<leader>Fr` | run (through nvim-dap, so breakpoints work) |
| `<leader>Fh` / `<leader>FR` | hot reload / hot restart (saving also hot-reloads) |
| `<leader>Fq` | quit app |
| `<leader>Fl` / `<leader>FL` | toggle / clear app log |
| `<leader>Fo` | widget outline |
| `<leader>Ft` / `<leader>FT` | start / open DevTools |
| `<leader>Fi` | inspect widget |
| `<leader>Fu` / `<leader>FU` / `<leader>Fa` | test nearest / file / all (`:FlutterTest --coverage`) |
| `<leader>FI` | integration tests on the current device |
| `<leader>FA` | `dart analyze` whole project → quickfix |
| `<leader>Ff` | `dart fix --apply` |
| `<leader>Fg` / `<leader>FG` | build_runner build / toggle watch (freezed, json_serializable, riverpod...) |
| `<leader>Fm` | `flutter gen-l10n` |
| `<leader>Fb` | release build: appbundle, apk, ipa, ios, macos, web, with a flavor, optionally obfuscated |
| `<leader>FC` | `flutter clean`, `pub get`, `pod install` |
| `<leader>FD` | `flutter doctor -v` |
| `<leader>Fp` / `<leader>FP` | `pub get` / `pub upgrade` |
| `<leader>Fs` / `<leader>Fn` | go to super / rename class and file |
| `<leader>Fw` | widget previewer |
| `<leader>Fc` | every flutter-tools command |

Debugging: `<leader>db` breakpoint, then `<leader>Fr` or `<leader>dc`.

Obfuscated builds write symbols to `build/symbols`. Keep them, because you need
them to read crash reports (`flutter symbolize`, or upload them to Crashlytics or
Sentry).

### Toolchain

iOS needs full Xcode and CocoaPods (`brew install cocoapods`, already
installed). Android needs Android Studio (SDK + an emulator), then
`flutter doctor --android-licenses`. `flutter doctor` (`<leader>FD`) tells you
what is missing.

## React Native / Expo

`lua/engine/core/react_native.lua`. In a project whose `package.json` depends on
`expo` or `react-native`, these `<leader>F` keys switch from Flutter to React
Native. Editing uses `ts_ls` and prettier, like any TypeScript project.

`<leader>FS` boots the simulator you pick and runs the project's own
`expo run:ios` on it. It asks before the first build, which downloads a few
hundred MB. Saving a file fast-refreshes the app.

| Key | Action |
| --- | --- |
| `<leader>FS` | pick iOS simulator, boot in Device Hub, run |
| `<leader>Fd` | pick a connected iPhone or iPad, run |
| `<leader>Fr` | run again on the last device |
| `<leader>Fh` / `<leader>FR` | reload |
| `<leader>Fq` | quit |
| `<leader>Fl` | toggle the build / Metro log |
| `<leader>Fc` / `<leader>Ft` | developer menu / React Native DevTools |
| `<leader>FA` | `tsc` whole project → quickfix |
| `<leader>Fp` | install packages (npm, bun, pnpm or yarn, from the lockfile) |
| `<leader>FH` / `<leader>FD` | open Device Hub / `expo-doctor` (downloads it if needed) |

## Swift / SwiftUI / iOS

- `sourcekit-lsp` (from Xcode) for Swift editing.
- `xcodebuild.nvim` (`lua/engine/plugins/xcode.lua`) for building, running,
  testing, previews and debugging.
- Format on save: `swift format` (bundled with Swift 6), or `swiftformat` when the
  project has a `.swiftformat` file.

**Needs full Xcode** from the App Store, not just the Command Line Tools:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

Already installed: `xcode-build-server`, `xcbeautify`. For physical devices also
run `pipx install pymobiledevice3`.

**First time in a project:** open a `.swift` file and press `<leader>Xs`
(`:XcodebuildSetup`). Pick the project, scheme and device. This writes
`buildServer.json`, which is what lets sourcekit-lsp resolve UIKit and SwiftUI
imports. Restart the LSP afterwards with `<leader>rs`.

| Key | Action |
| --- | --- |
| `<leader>Xs` | set up project |
| `<leader>Xr` / `<leader>XR` | build & run / run without building |
| `<leader>Xb` / `<leader>Xc` | build / cancel |
| `<leader>Xd` / `<leader>XS` | select device / scheme |
| `<leader>Xt` / `<leader>XT` / `<leader>Xn` | all tests / class / nearest |
| `<leader>Xe` | test explorer |
| `<leader>Xp` | SwiftUI preview (needs the `xcodebuild-nvim-preview` package in the app) |
| `<leader>XD` / `<leader>Xx` | build & debug / stop debugger |
| `<leader>Xl` / `<leader>Xq` | logs / build errors |
| `<leader>Xv` / `<leader>XV` | coverage marks / report |
| `<leader>Xm` | project manager (add/rename files in the .xcodeproj) |
| `<leader>XX` | every action |

Files created, renamed or deleted from nvim-tree are synced into the `.xcodeproj`.

### Swift treesitter parser (optional)

Swift uses Neovim's built-in syntax until you build this parser. nvim-treesitter
cannot generate it with the current tree-sitter CLI, so build it by hand:

```sh
git clone https://github.com/alex-pinkus/tree-sitter-swift /tmp/ts-swift
cd /tmp/ts-swift && npm install && tree-sitter generate
cc -O2 -fPIC -shared -Isrc src/parser.c src/scanner.c \
  -o ~/.local/share/nvim/lazy/nvim-treesitter/parser/swift.so
```

## raylib (C/C++)

`lua/engine/core/raylib.lua`. clangd handles editing. Projects export
`compile_commands.json`, so `<raylib.h>` resolves. Loose files fall back to the
Homebrew include path.

| Key | Command | Action |
| --- | --- | --- |
| `<leader>mn` | `:RaylibNew name` | scaffold a CMake project (Homebrew raylib, FetchContent fallback) |
| `<leader>mb` | `:RaylibBuild` | configure + build, errors to quickfix |
| `<leader>mr` | `:RaylibRun` | build & run from the project root |
| `<leader>md` | `:RaylibDebug` | Debug build, launch under lldb-dap |
| `<leader>mf` | `:RaylibRunFile` | compile & run just this file |
| `<leader>mc` | `:RaylibClean` | delete `build/` |

Shaders: `glsl_analyzer` plus `:ShaderCheck` (see `engine.core.graphics`).

## Vue / Nuxt and Laravel

These were already set up: see [`frontend.md`](frontend.md) and [`php.md`](php.md).
`prettier`, `blade-formatter` and `pint` are now installed globally as fallbacks
when a project doesn't ship its own.
