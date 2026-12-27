-- React Native / Expo workflow, mirroring engine.core.flutter.
--
-- Inside a React Native project the <leader>F keys are remapped per buffer to
-- the React Native versions below; everywhere else they stay Flutter's. The
-- project is the nearest package.json that depends on expo or react-native.
--
--   :RNSimulators   pick an iOS simulator, boot it in Device Hub, run on it
--   :RNDevices      pick a connected iPhone or iPad and run on it
--   :RNRun          run again on the last device (asks the first time)
--   :RNReload       reload the JavaScript (saving already fast-refreshes)
--   :RNDevMenu      the in-app developer menu
--   :RNDevTools     React Native DevTools
--   :RNQuit         stop Metro
--   :RNLogToggle    show or hide the Metro / build log
--   :RNInstall      install packages with the project's package manager
--   :RNTypecheck    tsc for the whole project -> quickfix
--   :RNDoctor       expo-doctor
--
-- Runs go through the project's own `expo run:ios`, which builds, installs
-- and opens the app, then keeps Metro running in the log buffer.

local M = {}

local uv = vim.uv or vim.loop
local macos = require("engine.core.macos")
local flutter = require("engine.core.flutter")

local function notify(msg, level)
	vim.notify(msg, level or vim.log.levels.INFO, { title = "React Native" })
end

-- ---------------------------------------------------------------------------
-- Project discovery
-- ---------------------------------------------------------------------------

function M.is_react_native(package_json)
	local ok, pkg = pcall(vim.json.decode, package_json)
	if not ok or type(pkg) ~= "table" or type(pkg.dependencies) ~= "table" then
		return false
	end
	return pkg.dependencies.expo ~= nil or pkg.dependencies["react-native"] ~= nil
end

---Root of the React Native project holding `path`, the current buffer or the
---cwd. A nearer pubspec.yaml wins, so nested Flutter apps keep their keys.
function M.root(path)
	if not path then
		local name = vim.api.nvim_buf_get_name(0)
		path = (name ~= "" and vim.bo.buftype == "") and name or uv.cwd()
	end
	local found = vim.fs.find({ "package.json", "pubspec.yaml" }, { path = path, upward = true, type = "file" })[1]
	if not found or vim.fs.basename(found) ~= "package.json" then
		return nil
	end
	local fd = io.open(found, "r")
	if not fd then
		return nil
	end
	local text = fd:read("*a")
	fd:close()
	return M.is_react_native(text) and vim.fs.dirname(found) or nil
end

local function require_root()
	local root = M.root()
	if not root then
		notify("No React Native project above this file or the cwd", vim.log.levels.WARN)
	end
	return root
end

---Path of a project-local binary. Never falls back to npx, which would
---download the package.
local function local_bin(root, name)
	local bin = root .. "/node_modules/.bin/" .. name
	if vim.fn.executable(bin) == 1 then
		return bin
	end
	notify(name .. " is not installed here -- install packages with <leader>Fp", vim.log.levels.WARN)
end

-- ---------------------------------------------------------------------------
-- Running
-- ---------------------------------------------------------------------------

-- The running `expo run:ios`: { job, buf, root }.
local session
local last_device = {}

local function log_window()
	return session and vim.fn.win_findbuf(session.buf)[1]
end

local function show_log()
	vim.cmd("botright 15split")
	vim.api.nvim_win_set_buf(0, session.buf)
	vim.wo.number = false
	vim.wo.relativenumber = false
	vim.cmd("normal! G")
	vim.cmd("wincmd p")
end

function M.is_running()
	return session ~= nil and session.job ~= nil
end

function M.log_toggle()
	if not session or not vim.api.nvim_buf_is_valid(session.buf) then
		return notify("Nothing has run yet", vim.log.levels.WARN)
	end
	local win = log_window()
	if win then
		vim.api.nvim_win_close(win, false)
	else
		show_log()
	end
end

function M.run_command(expo, udid)
	return { expo, "run:ios", "--device", udid }
end

local function start(root, expo, device)
	pcall(vim.cmd, "silent! wall")
	if session and vim.api.nvim_buf_is_valid(session.buf) then
		vim.api.nvim_buf_delete(session.buf, { force = true })
	end
	local this = { buf = vim.api.nvim_create_buf(false, true), root = root }
	session = this
	last_device[root] = device
	show_log()
	vim.api.nvim_buf_call(this.buf, function()
		this.job = vim.fn.jobstart(M.run_command(expo, device.udid), {
			term = true,
			cwd = root,
			on_exit = function(_, code)
				this.job = nil
				if code ~= 0 and not this.stopping then
					vim.schedule(function()
						notify("expo run:ios exited (" .. code .. ") -- see the log, <leader>Fl", vim.log.levels.ERROR)
					end)
				end
			end,
		})
	end)
	vim.bo[this.buf].bufhidden = "hide"
	notify("Running on " .. device.name)
end

local function run_on(root, device)
	if M.is_running() then
		return notify("App already running -- quit it (<leader>Fq) to switch devices", vim.log.levels.WARN)
	end
	local expo = local_bin(root, "expo")
	if not expo then
		return
	end
	if uv.fs_stat(root .. "/ios/Pods") then
		return start(root, expo, device)
	end
	vim.ui.select({ "Build now", "Cancel" }, {
		prompt = "First iOS build downloads a few hundred MB",
	}, function(choice)
		if choice == "Build now" then
			start(root, expo, device)
		end
	end)
end

local function can_run()
	local root = require_root()
	if not root then
		return
	end
	if M.is_running() then
		notify("App already running -- quit it (<leader>Fq) to switch devices", vim.log.levels.WARN)
		return
	end
	return local_bin(root, "expo") and root
end

function M.simulators()
	local root = can_run()
	if root then
		flutter.simulators({
			on_ready = function(sim)
				run_on(root, sim)
			end,
		})
	end
end

---Parse `xcrun devicectl list devices --json-output`: reachable iPhones and iPads.
function M.parse_devices(json)
	local ok, decoded = pcall(vim.json.decode, json, { luanil = { object = true, array = true } })
	local listed = ok and type(decoded) == "table" and decoded.result and decoded.result.devices or {}
	local devices = {}
	for _, device in ipairs(listed) do
		local hardware = device.hardwareProperties or {}
		local state = (device.connectionProperties or {}).tunnelState
		if hardware.udid and hardware.platform == "iOS" and state ~= "unavailable" then
			devices[#devices + 1] = {
				name = (device.deviceProperties or {}).name or hardware.marketingName or hardware.udid,
				model = hardware.marketingName or "iOS device",
				udid = hardware.udid,
			}
		end
	end
	table.sort(devices, function(a, b)
		return a.name < b.name
	end)
	return devices
end

function M.devices()
	local root = can_run()
	if not root then
		return
	end
	macos.ensure_xcode_developer_dir()
	local out = vim.fn.tempname()
	vim.system({ "xcrun", "devicectl", "list", "devices", "--json-output", out }, { text = true }, function(result)
		vim.schedule(function()
			if result.code ~= 0 then
				return notify("xcrun devicectl failed:\n" .. (result.stderr or ""), vim.log.levels.ERROR)
			end
			local devices = M.parse_devices(table.concat(vim.fn.readfile(out), "\n"))
			vim.fn.delete(out)
			if #devices == 0 then
				return notify("No iPhone connected -- plug it in, unlock it and trust this Mac", vim.log.levels.WARN)
			end
			vim.ui.select(devices, {
				prompt = "Connected iPhone or iPad",
				format_item = function(device)
					return ("%s  (%s)"):format(device.name, device.model)
				end,
			}, function(device)
				if device then
					run_on(root, device)
				end
			end)
		end)
	end)
end

function M.run()
	local root = require_root()
	if not root then
		return
	end
	local device = last_device[root]
	if device then
		run_on(root, device)
	else
		M.simulators()
	end
end

---Metro reads single-key commands from its terminal.
local function metro_key(key)
	return function()
		if not M.is_running() then
			return notify("Not running -- start with <leader>FS", vim.log.levels.WARN)
		end
		vim.fn.chansend(session.job, key)
	end
end

M.reload = metro_key("r")
M.dev_menu = metro_key("m")
M.devtools = metro_key("j")

function M.quit()
	if not M.is_running() then
		return notify("Not running")
	end
	session.stopping = true
	vim.fn.jobstop(session.job)
	notify("Stopped")
end

-- ---------------------------------------------------------------------------
-- Packages / typecheck / doctor
-- ---------------------------------------------------------------------------

local function run_in_terminal(cmd, cwd)
	vim.cmd("botright 15split")
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_win_set_buf(0, buf)
	vim.fn.jobstart(cmd, { term = true, cwd = cwd })
	vim.bo[buf].bufhidden = "wipe"
	vim.cmd("normal! G")
	vim.cmd("wincmd p")
end

function M.package_manager(root)
	for _, entry in ipairs({
		{ "bun.lock", "bun" },
		{ "bun.lockb", "bun" },
		{ "pnpm-lock.yaml", "pnpm" },
		{ "yarn.lock", "yarn" },
	}) do
		if uv.fs_stat(root .. "/" .. entry[1]) then
			return entry[2]
		end
	end
	return "npm"
end

function M.install()
	local root = require_root()
	if root then
		run_in_terminal({ M.package_manager(root), "install" }, root)
	end
end

---Parse `tsc --pretty false` into quickfix items.
function M.parse_tsc(output, root)
	local items = {}
	for line in output:gmatch("[^\r\n]+") do
		local file, lnum, col, severity, code, msg = line:match("^(.-)%((%d+),(%d+)%): (%a+) (TS%d+): (.*)$")
		if file then
			items[#items + 1] = {
				filename = file:sub(1, 1) == "/" and file or (root .. "/" .. file),
				lnum = tonumber(lnum),
				col = tonumber(col),
				type = severity == "error" and "E" or "W",
				text = ("%s [%s]"):format(msg, code),
			}
		end
	end
	return items
end

function M.typecheck()
	local root = require_root()
	local tsc = root and local_bin(root, "tsc")
	if not tsc then
		return
	end
	pcall(vim.cmd, "silent! wall")
	notify("tsc ...")
	vim.system({ tsc, "--noEmit", "--pretty", "false" }, { cwd = root, text = true }, function(result)
		vim.schedule(function()
			local output = (result.stdout or "") .. "\n" .. (result.stderr or "")
			local items = M.parse_tsc(output, root)
			vim.fn.setqflist({}, " ", { title = "tsc", items = items })
			if #items > 0 then
				vim.cmd("botright copen")
				notify(("tsc: %d error(s)"):format(#items), vim.log.levels.ERROR)
			elseif result.code ~= 0 then
				notify("tsc failed:\n" .. vim.trim(output), vim.log.levels.ERROR)
			else
				vim.cmd("cclose")
				notify("tsc: no errors")
			end
		end)
	end)
end

function M.doctor()
	local root = require_root()
	if root then
		run_in_terminal({ "npx", "expo-doctor" }, root)
	end
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

M.keys = {
	{ "S", M.simulators, "iOS simulator (Device Hub) + run" },
	{ "H", flutter.open_device_hub, "open Device Hub" },
	{ "d", M.devices, "connected iPhone + run" },
	{ "r", M.run, "run on the last device" },
	{ "h", M.reload, "reload" },
	{ "R", M.reload, "reload" },
	{ "c", M.dev_menu, "developer menu" },
	{ "t", M.devtools, "open DevTools" },
	{ "q", M.quit, "quit" },
	{ "l", M.log_toggle, "toggle log" },
	{ "p", M.install, "install packages" },
	{ "A", M.typecheck, "typecheck project -> quickfix" },
	{ "D", M.doctor, "doctor" },
}

---Map or unmap the <leader>F keys of `buf` to match its project.
function M.attach(buf)
	local name = vim.api.nvim_buf_get_name(buf)
	local is_file = name ~= "" and vim.bo[buf].buftype == ""
	local wanted = M.root(is_file and name or uv.cwd()) ~= nil
	if wanted == (vim.b[buf].react_native_keys == true) then
		return
	end
	for _, key in ipairs(M.keys) do
		if wanted then
			vim.keymap.set("n", "<leader>F" .. key[1], key[2], { buffer = buf, desc = "React Native: " .. key[3] })
		else
			pcall(vim.keymap.del, "n", "<leader>F" .. key[1], { buffer = buf })
		end
	end
	vim.b[buf].react_native_keys = wanted
end

function M.setup()
	for name, fn in pairs({
		RNSimulators = M.simulators,
		RNDevices = M.devices,
		RNRun = M.run,
		RNReload = M.reload,
		RNDevMenu = M.dev_menu,
		RNDevTools = M.devtools,
		RNQuit = M.quit,
		RNLogToggle = M.log_toggle,
		RNInstall = M.install,
		RNTypecheck = M.typecheck,
		RNDoctor = M.doctor,
	}) do
		vim.api.nvim_create_user_command(name, function()
			fn()
		end, {})
	end

	local group = vim.api.nvim_create_augroup("EngineReactNative", { clear = true })
	vim.api.nvim_create_autocmd({ "BufEnter", "FileType" }, {
		group = group,
		callback = function(args)
			M.attach(args.buf)
		end,
	})
	vim.api.nvim_create_autocmd("DirChanged", {
		group = group,
		callback = function()
			M.attach(vim.api.nvim_get_current_buf())
		end,
	})
	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = group,
		callback = function()
			if M.is_running() then
				session.stopping = true
				pcall(vim.fn.jobstop, session.job)
			end
		end,
	})
end

return M
