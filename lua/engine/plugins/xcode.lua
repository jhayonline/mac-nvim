-- Swift / SwiftUI / iOS.
--
-- Two halves, same split as Flutter:
--
--   sourcekit-lsp        completion, diagnostics, go-to, rename
--                        (engine.plugins.lsp.lspconfig)
--   xcodebuild.nvim      everything Xcode does that is not editing: build,
--                        run on a simulator or a phone, tests with a test
--                        explorer, code coverage, SwiftUI previews, debugging
--                        through nvim-dap, and adding files to the .xcodeproj
--                        when you create them in nvim-tree
--
-- First time in a project: open any .swift file and run :XcodebuildSetup (or
-- <leader>Xs). It asks for the project, scheme, test plan and device, writes
-- .nvim/xcodebuild/settings.json, and runs `xcode-build-server config` so
-- sourcekit-lsp can see the project's build settings.
--
-- Needs full Xcode (not just the Command Line Tools) for xcodebuild and
-- `xcrun simctl`, plus:  brew install xcode-build-server xcbeautify
--                        pipx install pymobiledevice3   (physical devices)
-- The plugin ships `make install` that installs all of these.
--
-- Debugging uses `xcrun lldb-dap` from Xcode 16+, so there is no codelldb to
-- download.

return {
	"wojciech-kulik/xcodebuild.nvim",
	ft = { "swift" },
	cmd = { "XcodebuildSetup", "XcodebuildPicker" },
	dependencies = {
		"nvim-telescope/telescope.nvim",
		"MunifTanjim/nui.nvim",
		"folke/snacks.nvim", -- SwiftUI previews
		"mfussenegger/nvim-dap",
		"rcarriga/nvim-dap-ui",
	},
	keys = {
		{ "<leader>Xs", "<cmd>XcodebuildSetup<cr>", desc = "Xcode: set up project" },
		{ "<leader>XX", "<cmd>XcodebuildPicker<cr>", desc = "Xcode: all actions" },
		{ "<leader>Xb", "<cmd>XcodebuildBuild<cr>", desc = "Xcode: build" },
		{ "<leader>XB", "<cmd>XcodebuildBuildForTesting<cr>", desc = "Xcode: build for testing" },
		{ "<leader>Xr", "<cmd>XcodebuildBuildRun<cr>", desc = "Xcode: build & run" },
		{ "<leader>XR", "<cmd>XcodebuildRun<cr>", desc = "Xcode: run without building" },
		{ "<leader>Xc", "<cmd>XcodebuildCancel<cr>", desc = "Xcode: cancel" },
		{ "<leader>XC", "<cmd>XcodebuildCleanBuild<cr>", desc = "Xcode: clean build" },
		{ "<leader>Xt", "<cmd>XcodebuildTest<cr>", desc = "Xcode: run tests" },
		{ "<leader>XT", "<cmd>XcodebuildTestClass<cr>", desc = "Xcode: test this class" },
		{ "<leader>Xn", "<cmd>XcodebuildTestNearest<cr>", desc = "Xcode: test nearest" },
		{ "<leader>Xf", "<cmd>XcodebuildTestFailing<cr>", desc = "Xcode: rerun failing tests" },
		{ "<leader>Xt", "<cmd>XcodebuildTestSelected<cr>", mode = "v", desc = "Xcode: test selected" },
		{ "<leader>Xe", "<cmd>XcodebuildTestExplorerToggle<cr>", desc = "Xcode: test explorer" },
		{ "<leader>Xl", "<cmd>XcodebuildToggleLogs<cr>", desc = "Xcode: toggle logs" },
		{ "<leader>Xd", "<cmd>XcodebuildSelectDevice<cr>", desc = "Xcode: select device" },
		{ "<leader>XS", "<cmd>XcodebuildSelectScheme<cr>", desc = "Xcode: select scheme" },
		{ "<leader>Xp", "<cmd>XcodebuildPreviewGenerateAndShow<cr>", desc = "Xcode: SwiftUI preview" },
		{ "<leader>XP", "<cmd>XcodebuildPreviewToggle<cr>", desc = "Xcode: toggle preview" },
		{ "<leader>Xv", "<cmd>XcodebuildToggleCodeCoverage<cr>", desc = "Xcode: toggle coverage" },
		{ "<leader>XV", "<cmd>XcodebuildShowCodeCoverageReport<cr>", desc = "Xcode: coverage report" },
		{ "<leader>Xm", "<cmd>XcodebuildProjectManager<cr>", desc = "Xcode: project manager" },
		{ "<leader>Xa", "<cmd>XcodebuildCodeActions<cr>", desc = "Xcode: code actions" },
		{ "<leader>Xq", "<cmd>Telescope quickfix<cr>", desc = "Xcode: build errors" },
		{ "<leader>Xo", "<cmd>XcodebuildOpenInXcode<cr>", desc = "Xcode: open in Xcode" },
		{
			"<leader>XD",
			function()
				require("xcodebuild.integrations.dap").build_and_debug()
			end,
			desc = "Xcode: build & debug",
		},
		{
			"<leader>Xx",
			function()
				require("xcodebuild.integrations.dap").terminate_session()
			end,
			desc = "Xcode: stop debugger",
		},
	},
	config = function()
		require("xcodebuild").setup({
			show_build_progress_bar = true,
			logs = {
				auto_open_on_success_tests = false,
				auto_open_on_failed_tests = false,
				auto_open_on_success_build = false,
				auto_open_on_failed_build = true,
				auto_focus = false,
				auto_close_on_app_launch = true,
				-- Falls back to raw xcodebuild output if xcbeautify is missing,
				-- rather than failing every build on a command not found.
				logs_formatter = vim.fn.executable("xcbeautify") == 1
						and "xcbeautify --disable-colored-output --disable-logging"
					or "",
			},
			code_coverage = { enabled = true },
			integrations = {
				-- Keeps the .xcodeproj in sync when files are created, moved
				-- or deleted from nvim-tree.
				nvim_tree = { enabled = true },
				xcode_build_server = { enabled = true },
				pymobiledevice = { enabled = vim.fn.executable("pymobiledevice3") == 1 },
				-- Quick test results are located with the swift treesitter
				-- parser, which is built by hand (see doc/mobile.md).
				quick = { enabled = vim.treesitter.language.add("swift") == true },
			},
		})

		-- lldb-dap adapter + "iOS App Debugger" configuration, and the
		-- simulator's stdout in the dap-ui console.
		require("xcodebuild.integrations.dap").setup()
	end,
}
