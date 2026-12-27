local M = {}
local markers = {
	{ ".luarc.json", ".luarc.jsonc", ".emmyrc.json" },
	".luxid",
	{ ".luacheckrc", ".stylua.toml", "stylua.toml" },
	".git",
}

local function exists(path)
	return vim.uv.fs_stat(path) ~= nil
end

local function root_for(bufnr)
	return vim.fs.root(bufnr, markers) or vim.fs.dirname(vim.api.nvim_buf_get_name(bufnr)) or vim.fn.getcwd()
end

local function engine_dir(root)
	local bundled = root .. "/.luxid/current/src"
	if exists(bundled .. "/luxid/VERSION") or exists(bundled .. "/engine/VERSION") then
		return bundled
	end
	if exists(root .. "/src/luxid/VERSION") or exists(root .. "/src/engine/VERSION") then
		return root .. "/src"
	end
end

function M.is_luxid_source(bufnr)
	local root = root_for(bufnr)
	local file = vim.api.nvim_buf_get_name(bufnr)
	return file ~= "" and engine_dir(root) ~= nil
		and not vim.startswith(file, root .. "/.luxid/")
end

function M.configure_lsp(capabilities)
	vim.lsp.config("lua_ls", {
		capabilities = capabilities,
		root_markers = markers,
		settings = {
			Lua = {
				completion = { callSnippet = "Replace" },
				workspace = { checkThirdParty = false },
			},
		},
		on_init = function(client)
			local root = client.config.root_dir
			if root and (exists(root .. "/.luarc.json") or exists(root .. "/.luarc.jsonc")) then
				return
			end

			local config = vim.uv.fs_realpath(vim.fn.stdpath("config"))
			local source = root and engine_dir(root)
			local settings
			if root and config and vim.uv.fs_realpath(root) == config then
				settings = {
					runtime = { version = "LuaJIT", path = { "lua/?.lua", "lua/?/init.lua" } },
					diagnostics = { globals = { "vim" } },
					workspace = { library = { vim.env.VIMRUNTIME } },
				}
			elseif source then
				local path = { "?.lua", "?/init.lua", "src/?.lua", "src/?/init.lua" }
				if source ~= root .. "/src" then
					vim.list_extend(path, { ".luxid/current/src/?.lua", ".luxid/current/src/?/init.lua" })
				end
				settings = {
					runtime = { version = "LuaJIT", path = path },
					diagnostics = { globals = { "ngx" } },
					workspace = { library = source ~= root .. "/src" and { source } or {} },
				}
			elseif vim.fn.executable("lua") == 1 then
				local version = vim.system({ "lua", "-e", "io.write(_VERSION)" }, { text = true }):wait(1000)
				if version.code == 0 and version.stdout:match("^Lua 5%.[1-5]$") then
					settings = { runtime = { version = version.stdout } }
				end
			end
			if settings then
				client.config.settings.Lua = vim.tbl_deep_extend("force", client.config.settings.Lua, settings)
			end
		end,
	})
	vim.lsp.enable("lua_ls")
end

function M.stylua_args(_, context)
	if engine_dir(root_for(context.buf)) and not vim.fs.root(context.buf, { ".stylua.toml", "stylua.toml" }) then
		return { "--syntax", "LuaJIT", "--indent-type", "Spaces", "--indent-width", "4" }
	end
	return {}
end

local function current_project(bufnr)
	local root = root_for(bufnr)
	local source = engine_dir(root)
	if not source then
		return { cwd = root, interpreter = "lua" }
	end
	local rocks = vim.fs.normalize("~/.luarocks")
	local brew = require("engine.core.macos").homebrew_prefix()
	return {
		cwd = root,
		interpreter = "luajit",
		env = {
			LUA_PATH = table.concat({
				source .. "/?.lua",
				source .. "/?/init.lua",
				root .. "/?.lua",
				rocks .. "/share/lua/5.1/?.lua",
				rocks .. "/share/lua/5.1/?/init.lua",
				vim.env.LUA_PATH or ";",
			}, ";"),
			LUA_CPATH = table.concat({
				rocks .. "/lib/lua/5.1/?.so",
				brew .. "/opt/openresty/lualib/?.so",
				"/usr/local/openresty/lualib/?.so",
				vim.env.LUA_CPATH or ";",
			}, ";"),
		},
	}
end

function M.run(bufnr, args)
	local file = vim.api.nvim_buf_get_name(bufnr)
	if file == "" or vim.bo[bufnr].modified or not exists(file) then
		vim.notify("Save the Lua file before running it.", vim.log.levels.WARN)
		return
	end
	local project = current_project(bufnr)
	if vim.fn.executable(project.interpreter) ~= 1 then
		vim.notify("Lua interpreter not found on PATH: " .. project.interpreter, vim.log.levels.ERROR)
		return
	end
	local command = vim.list_extend({ project.interpreter, file }, args)
	vim.cmd("botright 12new")
	vim.fn.jobstart(command, { term = true, cwd = project.cwd, env = project.env })
	vim.cmd.startinsert()
end

function M.configure_debugger(dap)
	local data = vim.fn.stdpath("data")
	local modern = data .. "/lua-debugger/OneLuaPro"
	local legacy = data .. "/mason/packages/local-lua-debugger-vscode/extension"

	local function extension_for(project)
		if project.interpreter == "lua" and exists(modern .. "/extension/debugAdapter.js") then
			return modern
		end
		return legacy
	end

	dap.adapters["lua-local"] = function(callback, config)
		config.extensionPath = config.extensionPath or extension_for(current_project(0))
		local adapter = config.extensionPath .. "/extension/debugAdapter.js"
		if not exists(adapter) or vim.fn.executable("node") ~= 1 then
			vim.notify("Lua debugging needs Node.js and a Lua debug adapter. See doc/lua.md.", vim.log.levels.ERROR)
			return
		end
		callback({ type = "executable", command = "node", args = { adapter } })
	end
	dap.configurations.lua = {
		{
			name = "Launch current Lua file",
			type = "lua-local",
			request = "launch",
			extensionPath = function()
				return extension_for(current_project(0))
			end,
			cwd = function()
				return current_project(0).cwd
			end,
			program = function()
				local project = current_project(0)
				return {
					lua = extension_for(project) == modern and project.interpreter or "luajit",
					file = vim.api.nvim_buf_get_name(0),
				}
			end,
			env = function()
				return current_project(0).env or {}
			end,
		},
	}
end

return M
