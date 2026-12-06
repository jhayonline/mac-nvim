vim.api.nvim_buf_create_user_command(0, "LuaRun", function(args)
	require("engine.core.lua_dev").run(0, args.fargs)
end, { nargs = "*", complete = "file", desc = "Run the current Lua file in a terminal" })

local undo = vim.b.undo_ftplugin
vim.b.undo_ftplugin = (undo and (undo .. " | ") or "") .. "silent! delcommand -buffer LuaRun"
