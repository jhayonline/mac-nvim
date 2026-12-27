local M = {}

local function yuwai_root(path)
	local dir = vim.fs.dirname(path)
	while dir do
		if vim.uv.fs_stat(dir .. "/yuwai.toml") then return dir end
		local base = vim.fs.basename(dir)
		local parent = vim.fs.dirname(dir)
		if (base == "pages" or base == "components") and (vim.uv.fs_stat(parent .. "/pages") or vim.uv.fs_stat(parent .. "/components")) then return parent end
		if parent == dir then break end
		dir = parent
	end
	return nil
end

function M.setup(opts)
	opts = opts or {}
	vim.filetype.add({
		extension = {
			html = function(path)
				local root = yuwai_root(path)
				if root then
					return "html", function(bufnr)
						vim.b[bufnr].yuwai_project = true
						vim.b[bufnr].yuwai_root = root
						vim.schedule(function()
							if not vim.api.nvim_buf_is_valid(bufnr) or not vim.b[bufnr].yuwai_project then return end
							vim.api.nvim_buf_call(bufnr, function()
								vim.bo.syntax = "html"
								for _, group in ipairs({ "yuwaiInterpolationDelimiter", "yuwaiDirective", "yuwaiServerType", "yuwaiGlobal", "yuwaiRaw" }) do
									vim.cmd("silent! syntax clear " .. group)
								end
								vim.cmd("runtime after/syntax/html.vim")
							end)
						end)
					end
				end
				return "html"
			end,
		},
	})
	local executable = vim.fn.exepath("yuwai-lsp")
	if executable == "" then executable = vim.fn.expand("~/.cargo/bin/yuwai-lsp") end
	local command = opts.cmd or { executable }
	local config = {
		name = "yuwai",
		cmd = command,
		filetypes = { "html", "yuwai" },
		root_dir = function(bufnr, on_dir)
			local fname = vim.api.nvim_buf_get_name(bufnr)
			local root = vim.b[bufnr].yuwai_root or yuwai_root(fname)
			if root then on_dir(root) end
		end,
	}
	if vim.lsp.config then
		vim.lsp.config("yuwai", config)
		vim.lsp.enable("yuwai")
	else
		vim.api.nvim_create_autocmd("FileType", {
			pattern = { "html", "yuwai" },
			callback = function(ev)
				local root = vim.b[ev.buf].yuwai_root or yuwai_root(vim.api.nvim_buf_get_name(ev.buf))
				if root then
					vim.lsp.start(vim.tbl_extend("force", config, { root_dir = root }), { bufnr = ev.buf })
				end
			end,
		})
	end

	vim.api.nvim_create_user_command("YuwaiTreeSitter", function()
		if not vim.b.yuwai_project then
			vim.notify("Open a Yuwai project HTML file first", vim.log.levels.WARN)
			return
		end
		vim.bo.filetype = "yuwai"
	end, { desc = "Use the dedicated Yuwai Tree-sitter grammar in this buffer" })
	vim.api.nvim_create_user_command("YuwaiHtml", function()
		if vim.b.yuwai_project then vim.bo.filetype = "html" end
	end, { desc = "Use Neovim's standard HTML parser in this buffer" })
	vim.api.nvim_create_autocmd("FileType", {
		pattern = "yuwai",
		callback = function(ev)
			local ok = pcall(vim.treesitter.start, ev.buf, "yuwai")
			if not ok then vim.notify("Yuwai Tree-sitter parser is not installed", vim.log.levels.WARN) end
		end,
	})
end

function M.patch_treesitter_mimetype()
	local query = vim.treesitter.query
	query.add_directive("set-lang-from-mimetype!", function(match, _, bufnr, pred, metadata)
		local captured = match[pred[2]]
		local node = type(captured) == "table" and captured[#captured] or captured
		if type(node) ~= "userdata" then return end
		local ok, value = pcall(vim.treesitter.get_node_text, node, bufnr)
		if not ok then return end
		local known = {
			importmap = "json",
			module = "javascript",
			["application/ecmascript"] = "javascript",
			["text/ecmascript"] = "javascript",
			server = "tsx",
		}
		if known[value] then
			metadata["injection.language"] = known[value]
		else
			local parts = vim.split(value, "/", {})
			metadata["injection.language"] = parts[#parts]
		end
	end, { force = true })
end

return M
