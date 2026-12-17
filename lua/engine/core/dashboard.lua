-- `nvim <directory>`: file tree on the left, LazyVim-style dashboard on the
-- right. Without this, nvim-tree hijacks the directory buffer and fills the
-- whole screen. Plain `nvim` is untouched and still gets alpha
-- (engine.plugins.alpha).
local M = {}

-- Room for the 35-column tree plus the 60-column dashboard. Anything narrower
-- would clip the logo, so the tree keeps the whole window there.
local MIN_COLUMNS = 100

local header = [[
██╗      █████╗ ███████╗██╗   ██╗██╗   ██╗██╗███╗   ███╗          Z
██║     ██╔══██╗╚══███╔╝╚██╗ ██╔╝██║   ██║██║████╗ ████║      Z    
██║     ███████║  ███╔╝  ╚████╔╝ ██║   ██║██║██╔████╔██║   z       
██║     ██╔══██║ ███╔╝    ╚██╔╝  ╚██╗ ██╔╝██║██║╚██╔╝██║ z         
███████╗██║  ██║███████╗   ██║    ╚████╔╝ ██║██║ ╚═╝ ██║           
╚══════╝╚═╝  ╚═╝╚══════╝   ╚═╝     ╚═══╝  ╚═╝╚═╝     ╚═╝           ]]

---@param dir string the directory nvim was opened on; the pickers search it
local function menu(dir)
	local function telescope(picker, opts)
		return function()
			require("telescope.builtin")[picker](opts)
		end
	end

	return {
		{ icon = " ", key = "f", desc = "Find File", action = telescope("find_files", { cwd = dir }) },
		{ icon = " ", key = "n", desc = "New File", action = ":ene | startinsert" },
		{
			icon = " ",
			key = "p",
			desc = "Projects",
			action = function()
				require("snacks").picker.projects()
			end,
		},
		{ icon = " ", key = "g", desc = "Find Text", action = telescope("live_grep", { cwd = dir }) },
		{ icon = " ", key = "r", desc = "Recent Files", action = telescope("oldfiles") },
		{
			icon = " ",
			key = "c",
			desc = "Config",
			action = telescope("find_files", { cwd = vim.fn.stdpath("config") }),
		},
		{ icon = "󰒲 ", key = "l", desc = "Lazy", action = ":Lazy" },
		{ icon = " ", key = "q", desc = "Quit", action = ":qa" },
	}
end

---@param dir string absolute path
function M.open(dir)
	local tree = require("nvim-tree.api").tree
	local buf = vim.api.nvim_create_buf(false, true)
	local win = vim.api.nvim_open_win(buf, true, { split = "right", win = 0 })

	-- Close the full-screen tree and reopen it as a sidebar from the
	-- dashboard's window. nvim-tree remembers that window as the one to open
	-- files in, so picking a file replaces the dashboard.
	tree.close()
	require("snacks").dashboard.open({
		win = win,
		buf = buf,
		preset = { header = header, keys = menu(dir) },
	})
	tree.open({ path = dir })
end

function M.setup()
	-- Read now, not on VimEnter: nvim-tree renames the directory buffer, and the
	-- argument with it, as soon as it loads.
	if vim.fn.argc(-1) ~= 1 then
		return
	end
	local dir = vim.fn.fnamemodify(vim.fn.argv(0), ":p")
	if vim.fn.isdirectory(dir) == 0 then
		return
	end

	vim.api.nvim_create_autocmd("VimEnter", {
		group = vim.api.nvim_create_augroup("EngineDashboard", { clear = true }),
		once = true,
		-- Scheduled to run after the other VimEnter handlers.
		callback = vim.schedule_wrap(function()
			if vim.o.columns < MIN_COLUMNS or vim.bo.filetype ~= "NvimTree" then
				return
			end
			-- `nvim . +cmd` may have opened a split. Floats (smear-cursor) don't count.
			local splits = vim.tbl_filter(function(win)
				return vim.api.nvim_win_get_config(win).relative == ""
			end, vim.api.nvim_tabpage_list_wins(0))
			if #splits == 1 then
				M.open(dir)
			end
		end),
	})
end

return M
