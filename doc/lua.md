# Lua development

Open a Lua file from the project you want to work on. LuaLS supplies completion, hover, definitions, references, and diagnostics. Treesitter supplies highlighting.

- Standalone Lua uses the installed interpreter's version by default and honors the project's `.luarc.json` or `.luarc.jsonc` when present.
- Neovim's own config uses LuaJIT and indexes the Neovim runtime for `vim.*` APIs.
- Luxid uses LuaJIT, recognizes OpenResty's `ngx` global, and resolves modules from the framework checkout or an app's active `.luxid/current/src/` bundle.

## Format and run

| Command | Action |
| --- | --- |
| `:Format` | Format with StyLua. Lua files also format on save. |
| `:FormatInfo` | Show the formatter and whether it is available. |
| `:FormatToggle!` | Toggle format on save for this buffer. |
| `:LuaRun [args]` | Run the saved file in a terminal from the project directory. Luxid files run with LuaJIT and standalone files with `lua`. |
| `:LspInfo` | Check which language server is attached to the buffer. |

StyLua honors project configuration. Luxid files without a StyLua config use four spaces and LuaJIT syntax.

Saving a Lua file in a Luxid project adds `---@param context Luxid.Context` above functions that declare a parameter named `context`. Existing annotations for that parameter are preserved.

## Debug a Lua script

Save the script and put the cursor on a line where execution should pause. Press `<leader>db` to set a breakpoint, then `<leader>dc` to launch the current file. Use `<leader>ds` to step over, `<leader>di` to step in, and `<leader>dt` to stop. For Luxid, this launches a standalone LuaJIT script or test. HTTP handlers that need a live OpenResty request run inside the server.

For Lua 5.5 debugging, this setup uses [OneLuaPro Local Lua Debugger](https://marketplace.visualstudio.com/items?itemName=OneLuaPro.oneluapro-local-lua-debugger). On a fresh machine, extract the VSIX's `extension/` directory into `stdpath("data") .. "/lua-debugger/OneLuaPro"`. The resulting directory should contain `extension/debugAdapter.js` and `debugger/lldebugger.lua`. Debugging also uses Node.js.

Mason already manages LuaLS. Use `:MasonInstall stylua` to install the formatter. Use `:MasonInstall local-lua-debugger-vscode` to install the LuaJIT adapter. Luxid uses this adapter, and standalone scripts can use it as a fallback when OneLuaPro is unavailable.
