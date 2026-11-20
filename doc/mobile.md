# Mobile (Flutter, Swift/SwiftUI) and raylib

## Flutter / Dart

`flutter-tools.nvim` (`lua/engine/plugins/flutter.lua`) starts `dartls` with the
SDK resolved from `flutter`, and adds run, hot reload, devices, logs and debugging.
Formatting is `dart format` on save.

| Key | Action |
| --- | --- |
| `<leader>Fd` / `<leader>Fe` | pick device / start emulator or simulator |
| `<leader>Fr` | run (through nvim-dap, so breakpoints work) |
| `<leader>Fh` / `<leader>FR` | hot reload / hot restart (saving also hot-reloads) |
| `<leader>Fq` | quit app |
| `<leader>Fl` | toggle app log |
| `<leader>Fo` | widget outline |
| `<leader>Ft` / `<leader>FT` | start / open DevTools |
| `<leader>Fp` | `flutter pub get` |
| `<leader>Fw` | widget previewer |
| `<leader>Fc` | every Flutter command |

Debugging: `<leader>db` breakpoint, then `<leader>Fr` or `<leader>dc`.

Android needs Android Studio (SDK + an emulator); iOS needs full Xcode.
`flutter doctor` tells you what is missing.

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
