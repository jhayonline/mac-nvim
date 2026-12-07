-- Load the Xenith filetype detection, syntax highlighting, and indentation
-- directly from this checkout. The language server stays opt-in.
return {
	dir = vim.fn.expand("~/software/personal/rs/xenith/editors/nvim"),
	name = "xenith.nvim",
	lazy = false,
}
