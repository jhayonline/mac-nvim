return {
	"nvim-lualine/lualine.nvim",
	dependencies = { "nvim-tree/nvim-web-devicons" },
	config = function()
		local lualine = require("lualine")
		local lazy_status = require("lazy.status") -- to configure lazy pending updates count

		-- Flutter: run configuration (flavor), target device and pubspec
		-- version, from flutter-tools' decorations, plus a marker while
		-- build_runner watch is running (engine.core.flutter).
		local function flutter_status()
			local deco = vim.g.flutter_tools_decorations or {}
			local parts = {}
			if deco.project_config and deco.project_config.name then
				parts[#parts + 1] = deco.project_config.name
			end
			if deco.device and deco.device.name then
				parts[#parts + 1] = "󰄜 " .. deco.device.name
			end
			if deco.app_version then
				parts[#parts + 1] = deco.app_version
			end
			local ok, flutter = pcall(require, "engine.core.flutter")
			if ok and flutter.build_runner_watching() then
				parts[#parts + 1] = "⟳ build_runner"
			end
			return table.concat(parts, "  ")
		end
		lualine.setup({
			options = {
				theme = "auto",
			},
			sections = {
				lualine_b = {
					{ "branch" },
					{ "diagnostics" },
				},
				lualine_x = {
					{
						flutter_status,
						cond = function()
							return vim.bo.filetype == "dart" or vim.fn.expand("%:t") == "pubspec.yaml"
						end,
						color = { fg = "#54c5f8" },
					},
					{
						lazy_status.updates,
						cond = lazy_status.has_updates,
					},
					{ "encoding" },
					{ "fileformat" },
					{ "filetype" },
				},
			},
		})

		vim.api.nvim_create_autocmd("ColorScheme", {
			group = vim.api.nvim_create_augroup("SalarLualineThemeSync", { clear = true }),
			callback = function()
				lualine.refresh()
			end,
		})
	end,
}
