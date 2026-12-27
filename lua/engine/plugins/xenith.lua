-- Load the Xenith filetype detection, syntax highlighting, and indentation
-- directly from this checkout and start the Xenith language server.
return {
	dir = vim.fn.expand("~/software/personal/rs/xenith/editors/nvim"),
	name = "xenith.nvim",
	lazy = false,
	config = function()
		require("xenith").setup()
	end,
}
