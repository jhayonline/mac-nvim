-- File icons. Out of the box only a file named exactly `.env` (or ending in
-- `.env`) gets the env icon, so `.env.local`, `.env.example` and the like show a
-- blank. This gives the usual variants the same icon.
return {
	"nvim-tree/nvim-web-devicons",
	lazy = true,
	opts = function()
		-- U+F462, the glyph nvim-web-devicons itself uses for `.env`.
		local env = { icon = vim.fn.nr2char(0xf462), color = "#FAF743", cterm_color = "227", name = "Env" }

		local stages = {
			"local",
			"example",
			"sample",
			"template",
			"dist",
			"defaults",
			"dev",
			"development",
			"test",
			"testing",
			"staging",
			"stage",
			"prod",
			"production",
			"ci",
			"docker",
			"backup",
			"bak",
		}

		local by_filename = { [".envrc"] = env }
		for _, stage in ipairs(stages) do
			by_filename[".env." .. stage] = env
			by_filename[".env." .. stage .. ".local"] = env
		end

		return { override_by_filename = by_filename }
	end,
}
