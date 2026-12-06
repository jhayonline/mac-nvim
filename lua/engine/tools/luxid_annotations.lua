local M = {}
local annotation = "---@param context Luxid.Context"
local query

local function declaration(node)
	local parent = node:parent()
	if parent and parent:type() == "expression_list" and parent:named_child_count() == 1 then
		local assignment = parent:parent()
		if assignment and assignment:type() == "assignment_statement" then
			local statement = assignment:parent()
			return statement and statement:type() == "variable_declaration" and statement or assignment
		end
	end
	return node
end

local function has_annotation(root, lines, node)
	local row, col = node:start()
	if lines[row + 1]:sub(1, col):find("%S") then
		return false
	end
	for line = row, 1, -1 do
		local text = lines[line]
		local indent = text:match("^(%s*)%-%-")
		if not indent then
			break
		end
		if text:match("^%s*%-%-%-@param%s+context[?]?%s+%S") then
			local comment = root:named_descendant_for_range(line - 1, #indent, line - 1, #indent + 1)
			if comment and comment:type() == "comment" then
				return true
			end
		end
	end
	return false
end

function M.annotate(bufnr)
	if vim.bo[bufnr].filetype ~= "lua" or not vim.bo[bufnr].modifiable or vim.bo[bufnr].buftype ~= "" then
		return
	end
	if not require("engine.core.lua_dev").is_luxid_source(bufnr) then
		return
	end

	local parser = vim.treesitter.get_parser(bufnr, "lua", { error = false })
	if not parser then
		return
	end
	local tree = parser:parse()[1]
	if not tree then
		return
	end
	query = query
		or vim.treesitter.query.parse(
			"lua",
			[[
		((function_declaration parameters: (parameters name: (identifier) @parameter)) @declaration
		 (#eq? @parameter "context"))
		((function_definition parameters: (parameters name: (identifier) @parameter)) @declaration
		 (#eq? @parameter "context"))
	]]
		)

	local root = tree:root()
	local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
	local edits, seen = {}, {}
	for id, node in query:iter_captures(root, bufnr) do
		if query.captures[id] == "declaration" then
			local anchor = declaration(node)
			local row, col = anchor:start()
			local key = row .. ":" .. col
			if
				not seen[key]
				and not has_annotation(root, lines, anchor)
				and (anchor == node or not has_annotation(root, lines, node))
			then
				seen[key] = true
				edits[#edits + 1] = { row = row, col = col }
			end
		end
	end

	table.sort(edits, function(a, b)
		return a.row > b.row or (a.row == b.row and a.col > b.col)
	end)
	for index, edit in ipairs(edits) do
		if index > 1 then
			vim.api.nvim_buf_call(bufnr, function()
				vim.cmd("silent! undojoin")
			end)
		end
		local prefix = vim.api.nvim_buf_get_lines(bufnr, edit.row, edit.row + 1, true)[1]:sub(1, edit.col)
		local indent = prefix:match("^%s*")
		if prefix == indent then
			vim.api.nvim_buf_set_lines(bufnr, edit.row, edit.row, false, { indent .. annotation })
		else
			local width = vim.bo[bufnr].shiftwidth
			if width == 0 then
				width = vim.bo[bufnr].tabstop
			end
			indent = indent .. (vim.bo[bufnr].expandtab and string.rep(" ", width) or "\t")
			local trailing = prefix:match("%s*$")
			vim.api.nvim_buf_set_text(bufnr, edit.row, edit.col - #trailing, edit.row, edit.col, {
				"",
				indent .. annotation,
				indent,
			})
		end
	end
end

function M.setup()
	local group = vim.api.nvim_create_augroup("LuxidContextAnnotations", { clear = true })
	vim.api.nvim_create_autocmd("BufWritePre", {
		group = group,
		pattern = "*.lua",
		callback = function(args)
			M.annotate(args.buf)
		end,
	})
end

return M
