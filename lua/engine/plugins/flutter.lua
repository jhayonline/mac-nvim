-- Flutter / Dart.
--
-- flutter-tools.nvim owns the whole Dart side: it starts dartls itself (with
-- the SDK it resolved from `flutter`), so dartls is deliberately NOT enabled
-- in engine.plugins.lsp.lspconfig. Enabling it in both places puts two
-- analysis servers on every .dart buffer.
--
-- What you get:
--   :FlutterRun / :FlutterDebug     run on the selected device, hot reload on save
--   :FlutterDevices / :FlutterEmulators   pick an iOS simulator, Android emulator, or a phone
--   :FlutterReload / :FlutterRestart / :FlutterQuit
--   :FlutterLogToggle               the app's log in a split
--   :FlutterOutlineToggle           widget tree of the current file
--   :FlutterDevTools                Dart DevTools in the browser
--   :FlutterPubGet                  after editing pubspec.yaml
--   nvim-dap                        breakpoints in Dart via the SDK's own debug adapter
--
-- Keymaps live under <leader>F (the `keys` table below). engine.core.flutter
-- adds the production side on the same prefix: Device Hub simulators, tests,
-- analyze, build_runner, release builds and flavors from .vscode/launch.json.

local function capabilities()
	local ok, cmp_nvim_lsp = pcall(require, "cmp_nvim_lsp")
	if ok then
		return cmp_nvim_lsp.default_capabilities()
	end
	return vim.lsp.protocol.make_client_capabilities()
end

return {
	"nvim-flutter/flutter-tools.nvim",
	-- Loads on the first .dart buffer, or on any <leader>F key / :Flutter*
	-- command, so you can pick a device before opening a file.
	ft = { "dart" },
	cmd = {
		"FlutterRun",
		"FlutterDebug",
		"FlutterAttach",
		"FlutterDevices",
		"FlutterEmulators",
		"FlutterCommands",
		"FlutterPubGet",
		"FlutterPubUpgrade",
		"FlutterDevTools",
	},
	keys = {
		{ "<leader>Fc", "<cmd>FlutterCommands<cr>", desc = "Flutter: command palette" },
		{ "<leader>Fr", "<cmd>FlutterRun<cr>", desc = "Flutter: run" },
		{ "<leader>FR", "<cmd>FlutterRestart<cr>", desc = "Flutter: hot restart" },
		{ "<leader>Fh", "<cmd>FlutterReload<cr>", desc = "Flutter: hot reload" },
		{ "<leader>Fq", "<cmd>FlutterQuit<cr>", desc = "Flutter: quit" },
		{ "<leader>Fd", "<cmd>FlutterDevices<cr>", desc = "Flutter: devices" },
		{ "<leader>Fe", "<cmd>FlutterEmulators<cr>", desc = "Flutter: emulators" },
		{ "<leader>Fl", "<cmd>FlutterLogToggle<cr>", desc = "Flutter: toggle log" },
		{ "<leader>FL", "<cmd>FlutterLogClear<cr>", desc = "Flutter: clear log" },
		{ "<leader>Fo", "<cmd>FlutterOutlineToggle<cr>", desc = "Flutter: widget outline" },
		{ "<leader>Ft", "<cmd>FlutterDevTools<cr>", desc = "Flutter: start DevTools" },
		{ "<leader>FT", "<cmd>FlutterOpenDevTools<cr>", desc = "Flutter: open DevTools" },
		{ "<leader>Fi", "<cmd>FlutterInspectWidget<cr>", desc = "Flutter: inspect widget" },
		{ "<leader>Fp", "<cmd>FlutterPubGet<cr>", desc = "Flutter: pub get" },
		{ "<leader>FP", "<cmd>FlutterPubUpgrade<cr>", desc = "Flutter: pub upgrade" },
		{ "<leader>Fs", "<cmd>FlutterSuper<cr>", desc = "Flutter: go to super" },
		{ "<leader>Fn", "<cmd>FlutterRename<cr>", desc = "Flutter: rename (and file)" },
		{ "<leader>Fw", "<cmd>FlutterWidgetPreview<cr>", desc = "Flutter: widget previewer" },
	},
	dependencies = {
		"nvim-lua/plenary.nvim",
		"stevearc/dressing.nvim",
		"mfussenegger/nvim-dap",
	},
	config = function()
		require("flutter-tools").setup({
			ui = { border = "rounded" },
			-- Use the project's pinned SDK when it has one (`fvm use`), so the
			-- editor, `flutter run` and CI all agree on the Flutter version.
			fvm = vim.fs.find(".fvm", { upward = true, type = "directory", path = vim.uv.cwd() })[1] ~= nil,
			decorations = {
				-- Shown in lualine (engine.plugins.lualine).
				statusline = {
					app_version = true,
					device = true,
					project_config = true,
				},
			},
			debugger = {
				-- :FlutterRun goes through nvim-dap, so breakpoints set with
				-- <leader>db are honoured without a separate :FlutterDebug.
				enabled = true,
				exception_breakpoints = {},
				evaluate_to_string_in_debug_views = true,
			},
			root_patterns = { "pubspec.yaml", ".git" },
			widget_guides = { enabled = true },
			closing_tags = {
				highlight = "Comment",
				prefix = "// ",
				enabled = true,
			},
			dev_log = {
				enabled = true,
				notify_errors = true,
				open_cmd = "botright 15split",
				focus_on_open = false,
			},
			outline = { open_cmd = "botright 40vnew" },
			devices = {
				-- Skip the slow wireless scan; plugged-in phones and
				-- simulators still show up.
				args = { "--device-connection", "attached" },
			},
			lsp = {
				capabilities = capabilities(),
				on_attach = function(client, bufnr)
					if client:supports_method("textDocument/inlayHint") then
						vim.lsp.inlay_hint.enable(true, { bufnr = bufnr })
					end
				end,
				settings = {
					showTodos = true,
					completeFunctionCalls = true,
					renameFilesWithClasses = "prompt",
					enableSnippets = true,
					updateImportsOnRename = true,
				},
			},
		})
	end,
}
