-- Flutter production workflow, on top of flutter-tools.nvim.
--
-- flutter-tools (engine.plugins.flutter) owns dartls, `flutter run`, hot
-- reload, the device list and debugging. This module adds what a production
-- app needs around that:
--
--   Xcode / Device Hub
--     DEVELOPER_DIR is pointed at Xcode when xcode-select still selects the
--     Command Line Tools (engine.core.macos), so iOS simulators show up.
--     :FlutterSimulators     pick an iOS simulator, boot it in Device Hub and
--                            run the app on it
--     :FlutterDeviceHub      open Device Hub
--
--   Flavors / run configurations
--     .vscode/launch.json "dart" launch configurations become flutter-tools
--     project configurations, so :FlutterRun asks which one (dev, staging,
--     prod...) exactly like VS Code does. A trusted .nvim.lua calling
--     require("flutter-tools").setup_project{...} takes precedence.
--
--   Tests
--     :FlutterTestNearest    the test/group under the cursor
--     :FlutterTestFile       this test file
--     :FlutterTest [args]    the whole suite (e.g. :FlutterTest --coverage)
--     :FlutterIntegrationTest  integration_test/ on the selected device
--
--   Code quality and generation
--     :FlutterAnalyze        `dart analyze` for the whole project -> quickfix
--     :FlutterFix            `dart fix --apply`
--     :FlutterBuildRunner    build_runner build (freezed, json_serializable...)
--     :FlutterBuildRunnerWatch  toggle build_runner watch in the background
--     :FlutterGenL10n        flutter gen-l10n
--
--   Shipping
--     :FlutterBuild          release build: apk, appbundle, ipa, ios, macos,
--                            web -- with a run configuration's flavor, target
--                            and dart-defines, optionally obfuscated
--     :FlutterClean          flutter clean, pub get, pod install
--     :FlutterDoctor
--
-- Keymaps: <leader>F (see M.setup), next to flutter-tools' own.

local M = {}

local uv = vim.uv or vim.loop
local macos = require("engine.core.macos")

local function notify(msg, level)
	vim.notify(msg, level or vim.log.levels.INFO, { title = "Flutter" })
end

-- ---------------------------------------------------------------------------
-- Project discovery
-- ---------------------------------------------------------------------------

---Directory holding the nearest pubspec.yaml above `path` (a file or
---directory), the current buffer or the cwd.
function M.root(path)
	if not path then
		local name = vim.api.nvim_buf_get_name(0)
		path = (name ~= "" and vim.bo.buftype == "") and name or uv.cwd()
	end
	local pubspec = vim.fs.find("pubspec.yaml", { path = path, upward = true, type = "file" })[1]
	return pubspec and vim.fs.dirname(pubspec) or nil
end

local function require_root()
	local root = M.root()
	if not root then
		notify("No pubspec.yaml above this file or the cwd", vim.log.levels.WARN)
	end
	return root
end

local function read_file(path)
	local fd = io.open(path, "r")
	if not fd then
		return nil
	end
	local content = fd:read("*a")
	fd:close()
	return content
end

---True when pubspec.yaml lists `package` (as a dependency or dev dependency).
function M.has_dependency(root, package)
	local pubspec = read_file(root .. "/pubspec.yaml") or ""
	return pubspec:find("\n%s+" .. vim.pesc(package) .. "%s*:") ~= nil
end

local function save_all()
	pcall(vim.cmd, "silent! wall")
end

local function run_in_terminal(cmd, cwd, title)
	save_all()
	vim.cmd("botright " .. math.max(10, math.floor(vim.o.lines / 3)) .. "split")
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_win_set_buf(0, buf)
	vim.fn.jobstart(cmd, { term = true, cwd = cwd })
	vim.bo[buf].bufhidden = "wipe"
	vim.b[buf].term_title = title
	vim.wo.number = false
	vim.wo.relativenumber = false
	vim.cmd("normal! G")
	vim.cmd("wincmd p")
end

-- ---------------------------------------------------------------------------
-- .vscode/launch.json -> flutter-tools project configurations
-- ---------------------------------------------------------------------------

---Strip // and /* */ comments and trailing commas, which launch.json allows
---but vim.json does not. String contents are left alone.
function M.strip_jsonc(text)
	local out, i, n = {}, 1, #text
	while i <= n do
		local c = text:sub(i, i)
		if c == '"' then
			local j = i + 1
			while j <= n do
				local d = text:sub(j, j)
				if d == "\\" then
					j = j + 2
				elseif d == '"' then
					break
				else
					j = j + 1
				end
			end
			out[#out + 1] = text:sub(i, j)
			i = j + 1
		elseif text:sub(i, i + 1) == "//" then
			local nl = text:find("\n", i, true) or n + 1
			i = nl
		elseif text:sub(i, i + 1) == "/*" then
			local close = text:find("*/", i + 2, true)
			i = close and close + 2 or n + 1
		else
			out[#out + 1] = c
			i = i + 1
		end
	end
	return (table.concat(out):gsub(",(%s*[}%]])", "%1"))
end

---Turn the Dart launch configurations of a launch.json into flutter-tools
---project configurations.
function M.project_configs_from_launch_json(text, root)
	local ok, decoded = pcall(vim.json.decode, M.strip_jsonc(text), { luanil = { object = true, array = true } })
	if not ok or type(decoded) ~= "table" or type(decoded.configurations) ~= "table" then
		return {}
	end

	local configs = {}
	for _, launch in ipairs(decoded.configurations) do
		if launch.type == "dart" and (launch.request == nil or launch.request == "launch") then
			local args = {}
			-- Dart-Code passes both toolArgs and (for Flutter apps) args to
			-- `flutter run`; real-world launch.json files put --flavor in either.
			vim.list_extend(args, launch.toolArgs or {})
			vim.list_extend(args, launch.args or {})

			local conf = {
				name = launch.name,
				target = launch.program,
				flutter_mode = launch.flutterMode,
				device = launch.deviceId,
				env = launch.env,
				additional_args = {},
			}
			if launch.cwd then
				local cwd = launch.cwd:gsub("%${workspaceFolder}", root)
				conf.cwd = cwd:sub(1, 1) == "/" and cwd or (root .. "/" .. cwd)
			else
				conf.cwd = root
			end

			-- Lift --flavor out so :FlutterBuild and the statusline can see it.
			local i = 1
			while i <= #args do
				local arg = args[i]
				if arg == "--flavor" and args[i + 1] then
					conf.flavor = args[i + 1]
					i = i + 2
				elseif arg:match("^%-%-flavor=") then
					conf.flavor = arg:match("^%-%-flavor=(.+)$")
					i = i + 1
				else
					table.insert(conf.additional_args, arg)
					i = i + 1
				end
			end
			if #conf.additional_args == 0 then
				conf.additional_args = nil
			end
			configs[#configs + 1] = conf
		end
	end
	return configs
end

-- Root whose launch.json is currently loaded into flutter-tools, so a
-- .nvim.lua's setup_project is never overwritten and switching projects
-- reloads.
local loaded_root

function M.load_launch_json(root, force)
	if not root or (root == loaded_root and not force) then
		return
	end
	local ok, ft_config = pcall(require, "flutter-tools.config")
	if not ok then
		return
	end
	-- Something else (a .nvim.lua) already configured this session.
	if not loaded_root and #(ft_config.project or {}) > 0 then
		return
	end

	local text = read_file(root .. "/.vscode/launch.json")
	local configs = text and M.project_configs_from_launch_json(text, root) or {}
	if #configs == 0 and not loaded_root then
		return
	end
	require("flutter-tools").setup_project(configs)
	loaded_root = root
	if #configs > 0 and force then
		notify(("Loaded %d run configuration(s) from .vscode/launch.json"):format(#configs))
	end
end

local function project_configs()
	local ok, ft_config = pcall(require, "flutter-tools.config")
	return ok and (ft_config.project or {}) or {}
end

-- ---------------------------------------------------------------------------
-- Device Hub / iOS simulators
-- ---------------------------------------------------------------------------

local function runtime_label(key)
	-- com.apple.CoreSimulator.SimRuntime.iOS-27-2 -> iOS 27.2
	local os_name, version = key:match("SimRuntime%.([%a]+)%-([%d%-]+)$")
	if not os_name then
		return key
	end
	return os_name .. " " .. version:gsub("%-", ".")
end

---Parse `xcrun simctl list devices available -j`.
function M.parse_simulators(json)
	local ok, decoded = pcall(vim.json.decode, json)
	if not ok or type(decoded) ~= "table" or type(decoded.devices) ~= "table" then
		return {}
	end
	local sims = {}
	for runtime, devices in pairs(decoded.devices) do
		for _, device in ipairs(devices) do
			if device.isAvailable ~= false then
				sims[#sims + 1] = {
					name = device.name,
					udid = device.udid,
					state = device.state,
					runtime = runtime_label(runtime),
					is_iphone = device.name:find("iPhone", 1, true) ~= nil,
				}
			end
		end
	end
	table.sort(sims, function(a, b)
		local ab, bb = a.state == "Booted", b.state == "Booted"
		if ab ~= bb then
			return ab
		end
		if a.is_iphone ~= b.is_iphone then
			return a.is_iphone
		end
		if a.runtime ~= b.runtime then
			return a.runtime > b.runtime
		end
		return a.name < b.name
	end)
	return sims
end

function M.open_device_hub()
	local app = macos.simulator_app()
	if not app then
		notify("Device Hub not found -- install Xcode from the App Store", vim.log.levels.ERROR)
		return false
	end
	vim.system({ "open", "-a", app })
	return true
end

local function run_on(udid)
	local ok, commands = pcall(require, "flutter-tools.commands")
	if not ok then
		vim.cmd("FlutterRun -d " .. udid)
		return
	end
	if commands.is_running() then
		notify("App already running -- quit it (<leader>Fq) to switch devices", vim.log.levels.WARN)
		return
	end
	commands.run({ device = { id = udid } })
end

---Pick an iOS simulator, boot it in Device Hub and (optionally) run on it.
---`opts.on_ready(sim)` replaces the Flutter run (engine.core.react_native).
function M.simulators(opts)
	opts = opts or {}
	macos.ensure_xcode_developer_dir()
	vim.system({ "xcrun", "simctl", "list", "devices", "available", "-j" }, { text = true }, function(result)
		vim.schedule(function()
			if result.code ~= 0 then
				notify(
					"xcrun simctl failed -- is full Xcode installed?\n" .. (result.stderr or ""),
					vim.log.levels.ERROR
				)
				return
			end
			local sims = M.parse_simulators(result.stdout)
			if #sims == 0 then
				notify("No iOS simulators -- add one in Device Hub", vim.log.levels.WARN)
				return
			end
			vim.ui.select(sims, {
				prompt = "iOS simulator (Device Hub)",
				format_item = function(sim)
					local mark = sim.state == "Booted" and "● " or "  "
					return ("%s%s  (%s)"):format(mark, sim.name, sim.runtime)
				end,
			}, function(sim)
				if not sim then
					return
				end
				local function after_boot()
					M.open_device_hub()
					if opts.on_ready then
						opts.on_ready(sim)
					elseif opts.run ~= false and M.root() then
						run_on(sim.udid)
					else
						notify(sim.name .. " is ready")
					end
				end
				if sim.state == "Booted" then
					return after_boot()
				end
				notify("Booting " .. sim.name .. " ...")
				vim.system({ "xcrun", "simctl", "boot", sim.udid }, { text = true }, function(boot)
					vim.schedule(function()
						-- "Unable to boot device in current state: Booted" is fine.
						if boot.code ~= 0 and not (boot.stderr or ""):find("Booted", 1, true) then
							notify("Boot failed:\n" .. (boot.stderr or ""), vim.log.levels.ERROR)
							return
						end
						after_boot()
					end)
				end)
			end)
		end)
	end)
end

-- ---------------------------------------------------------------------------
-- Tests
-- ---------------------------------------------------------------------------

local TEST_FUNCTIONS = { "testWidgets", "testGoldens", "patrolTest", "blocTest", "group", "test" }

---Name of the test or group enclosing `lnum` (1-based) in `lines`.
function M.nearest_test_name(lines, lnum)
	for i = math.min(lnum, #lines), 1, -1 do
		local line = lines[i]
		for _, fn in ipairs(TEST_FUNCTIONS) do
			-- test('name', ...) and blocTest<Bloc, State>('name', ...)
			for _, pattern in ipairs({ "%s*%(%s*r?(['\"])(.-)%1", "%s*<.->%s*%(%s*r?(['\"])(.-)%1" }) do
				local _, name = line:match("%f[%w_]" .. fn .. pattern)
				if name then
					return name
				end
			end
		end
	end
end

local function test_command(root, extra)
	local cmd = { "flutter", "test" }
	if not M.has_dependency(root, "flutter") then
		cmd = { "dart", "test" }
	end
	vim.list_extend(cmd, extra or {})
	return cmd
end

local function current_test_file(root)
	local file = vim.api.nvim_buf_get_name(0)
	if not file:match("_test%.dart$") then
		notify("Not a *_test.dart file", vim.log.levels.WARN)
		return nil
	end
	return vim.fs.relpath and vim.fs.relpath(root, file) or file
end

function M.test(args)
	local root = require_root()
	if root then
		run_in_terminal(test_command(root, args), root, "flutter test")
	end
end

function M.test_file()
	local root = require_root()
	local file = root and current_test_file(root)
	if file then
		run_in_terminal(test_command(root, { file }), root, "flutter test " .. file)
	end
end

function M.test_nearest()
	local root = require_root()
	local file = root and current_test_file(root)
	if not file then
		return
	end
	local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
	local name = M.nearest_test_name(lines, vim.api.nvim_win_get_cursor(0)[1])
	if not name then
		notify("No test() / testWidgets() / group() above the cursor -- running the file", vim.log.levels.WARN)
		return M.test_file()
	end
	run_in_terminal(test_command(root, { file, "--plain-name", name }), root, "flutter test: " .. name)
end

function M.integration_test()
	local root = require_root()
	if not root then
		return
	end
	if not uv.fs_stat(root .. "/integration_test") then
		notify("No integration_test/ directory", vim.log.levels.WARN)
		return
	end
	local cmd = { "flutter", "test", "integration_test" }
	local ok, commands = pcall(require, "flutter-tools.commands")
	local device = ok and commands.current_device and commands.current_device()
	if device and device.id then
		vim.list_extend(cmd, { "-d", device.id })
	end
	run_in_terminal(cmd, root, "flutter integration test")
end

-- ---------------------------------------------------------------------------
-- Analyze / fix / codegen
-- ---------------------------------------------------------------------------

---Parse `dart analyze --format=machine` into quickfix items.
function M.parse_analyze(output)
	local items = {}
	local types = { ERROR = "E", WARNING = "W", INFO = "I" }
	for line in output:gmatch("[^\r\n]+") do
		local severity, kind, code, file, lnum, col, _, msg =
			line:match("^(%u+)|([%u_]+)|([%w_]+)|(.-)|(%d+)|(%d+)|(%d+)|(.*)$")
		if severity then
			items[#items + 1] = {
				filename = file,
				lnum = tonumber(lnum),
				col = tonumber(col),
				type = types[severity] or "I",
				text = ("%s (%s) [%s]"):format(msg:gsub("\\|", "|"), code:lower(), kind:lower()),
			}
		end
	end
	table.sort(items, function(a, b)
		local rank = { E = 1, W = 2, I = 3 }
		if a.type ~= b.type then
			return rank[a.type] < rank[b.type]
		end
		if a.filename ~= b.filename then
			return a.filename < b.filename
		end
		return a.lnum < b.lnum
	end)
	return items
end

function M.analyze()
	local root = require_root()
	if not root then
		return
	end
	save_all()
	notify("dart analyze ...")
	vim.system({ "dart", "analyze", "--format=machine", "." }, { cwd = root, text = true }, function(result)
		vim.schedule(function()
			local items = M.parse_analyze((result.stdout or "") .. "\n" .. (result.stderr or ""))
			vim.fn.setqflist({}, " ", { title = "dart analyze", items = items })
			if #items == 0 then
				vim.cmd("cclose")
				notify("dart analyze: no issues")
				return
			end
			local errors = #vim.tbl_filter(function(i)
				return i.type == "E"
			end, items)
			vim.cmd("botright copen")
			notify(
				("dart analyze: %d issue(s), %d error(s)"):format(#items, errors),
				errors > 0 and vim.log.levels.ERROR or vim.log.levels.WARN
			)
		end)
	end)
end

function M.fix()
	local root = require_root()
	if root then
		run_in_terminal({ "dart", "fix", "--apply" }, root, "dart fix")
	end
end

function M.gen_l10n()
	local root = require_root()
	if root then
		run_in_terminal({ "flutter", "gen-l10n" }, root, "flutter gen-l10n")
	end
end

function M.build_runner()
	local root = require_root()
	if not root then
		return
	end
	if not M.has_dependency(root, "build_runner") then
		notify("build_runner is not in pubspec.yaml", vim.log.levels.WARN)
		return
	end
	run_in_terminal(
		{ "dart", "run", "build_runner", "build", "--delete-conflicting-outputs" },
		root,
		"build_runner build"
	)
end

local watchers = {}

function M.build_runner_watch()
	local root = require_root()
	if not root then
		return
	end
	if watchers[root] then
		vim.fn.jobstop(watchers[root])
		watchers[root] = nil
		notify("build_runner watch stopped")
		return
	end
	if not M.has_dependency(root, "build_runner") then
		notify("build_runner is not in pubspec.yaml", vim.log.levels.WARN)
		return
	end
	local function on_output(_, data)
		for _, line in ipairs(data or {}) do
			line = line:gsub("\27%[[%d;]*m", "")
			if line:find("SEVERE", 1, true) or line:find("Failed after", 1, true) then
				notify("build_runner: " .. line, vim.log.levels.ERROR)
			elseif line:find("Succeeded after", 1, true) or line:find("Built with build_runner", 1, true) then
				notify("build_runner: " .. vim.trim(line))
			end
		end
	end
	watchers[root] = vim.fn.jobstart(
		{ "dart", "run", "build_runner", "watch", "--delete-conflicting-outputs" },
		{
			cwd = root,
			on_stdout = on_output,
			on_stderr = on_output,
			on_exit = function(_, code)
				if watchers[root] then
					watchers[root] = nil
					vim.schedule(function()
						notify("build_runner watch exited (" .. code .. ")", vim.log.levels.WARN)
					end)
				end
			end,
		}
	)
	notify("build_runner watch started (toggle again to stop)")
end

function M.build_runner_watching()
	local root = M.root()
	return root ~= nil and watchers[root] ~= nil
end

-- ---------------------------------------------------------------------------
-- Release builds
-- ---------------------------------------------------------------------------

M.build_targets = {
	{ id = "appbundle", label = "Android App Bundle (Play Store)" },
	{ id = "apk", label = "Android APK" },
	{ id = "ipa", label = "iOS IPA (App Store / TestFlight)" },
	{ id = "ios", label = "iOS app (no codesign)", args = { "--no-codesign" } },
	{ id = "macos", label = "macOS app" },
	{ id = "web", label = "Web" },
}

---`flutter build` arguments for a target, a flutter-tools project
---configuration and whether to obfuscate.
function M.build_args(target, conf, obfuscate)
	local args = { "flutter", "build", target.id, "--release" }
	vim.list_extend(args, target.args or {})
	conf = conf or {}
	if conf.flavor and target.id ~= "web" then
		vim.list_extend(args, { "--flavor", conf.flavor })
	end
	if conf.target then
		vim.list_extend(args, { "--target", conf.target })
	end
	if conf.dart_define_from_file then
		vim.list_extend(args, { "--dart-define-from-file", conf.dart_define_from_file })
	end
	if conf.dart_define then
		local keys = vim.tbl_keys(conf.dart_define)
		table.sort(keys)
		for _, key in ipairs(keys) do
			vim.list_extend(args, { "--dart-define", key .. "=" .. conf.dart_define[key] })
		end
	end
	-- Keep only flags that also mean something to `flutter build`.
	local i, extra = 1, conf.additional_args or {}
	while i <= #extra do
		local arg = extra[i]
		if arg:match("^%-%-dart%-define") or arg:match("^%-%-target") or arg:match("^%-t$") then
			table.insert(args, arg)
			if not arg:find("=", 1, true) and extra[i + 1] then
				table.insert(args, extra[i + 1])
				i = i + 1
			end
		end
		i = i + 1
	end
	if obfuscate and target.id ~= "web" then
		vim.list_extend(args, { "--obfuscate", "--split-debug-info=build/symbols" })
	end
	return args
end

function M.build()
	local root = require_root()
	if not root then
		return
	end
	vim.ui.select(M.build_targets, {
		prompt = "flutter build (release)",
		format_item = function(t)
			return t.label
		end,
	}, function(target)
		if not target then
			return
		end
		local function with_conf(conf)
			vim.ui.select({ false, true }, {
				prompt = "Obfuscate Dart code?",
				format_item = function(o)
					return o and "Yes -- symbols in build/symbols (keep them for crash reports)" or "No"
				end,
			}, function(obfuscate)
				if obfuscate == nil then
					return
				end
				local cmd = M.build_args(target, conf, obfuscate)
				run_in_terminal(cmd, conf and conf.cwd or root, table.concat(cmd, " "))
			end)
		end
		local configs = project_configs()
		if #configs == 0 then
			return with_conf(nil)
		end
		vim.ui.select(configs, {
			prompt = "Configuration (flavor / target / dart-defines)",
			format_item = function(c)
				return c.name or c.flavor or vim.inspect(c)
			end,
		}, function(conf)
			if conf then
				with_conf(conf)
			end
		end)
	end)
end

function M.clean()
	local root = require_root()
	if not root then
		return
	end
	local steps = { "flutter clean", "flutter pub get" }
	if uv.fs_stat(root .. "/ios/Podfile") and vim.fn.executable("pod") == 1 then
		steps[#steps + 1] = "(cd ios && pod install)"
	end
	if uv.fs_stat(root .. "/macos/Podfile") and vim.fn.executable("pod") == 1 then
		steps[#steps + 1] = "(cd macos && pod install)"
	end
	run_in_terminal(table.concat(steps, " && "), root, "flutter clean")
end

function M.doctor()
	run_in_terminal({ "flutter", "doctor", "-v" }, M.root() or uv.cwd(), "flutter doctor")
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

function M.setup()
	if vim.fn.has("mac") == 1 then
		macos.ensure_xcode_developer_dir()
	end

	-- l10n source files are JSON.
	vim.filetype.add({ extension = { arb = "json" } })

	local command = vim.api.nvim_create_user_command
	command("FlutterSimulators", function()
		M.simulators()
	end, { desc = "Boot an iOS simulator in Device Hub and run on it" })
	command("FlutterDeviceHub", M.open_device_hub, { desc = "Open Device Hub" })
	command("FlutterTest", function(o)
		M.test(o.fargs)
	end, { nargs = "*", desc = "flutter test" })
	command("FlutterTestFile", M.test_file, {})
	command("FlutterTestNearest", M.test_nearest, {})
	command("FlutterIntegrationTest", M.integration_test, {})
	command("FlutterAnalyze", M.analyze, {})
	command("FlutterFix", M.fix, {})
	command("FlutterGenL10n", M.gen_l10n, {})
	command("FlutterBuildRunner", M.build_runner, {})
	command("FlutterBuildRunnerWatch", M.build_runner_watch, {})
	command("FlutterBuild", M.build, {})
	command("FlutterClean", M.clean, {})
	command("FlutterDoctor", M.doctor, {})
	command("FlutterLoadLaunchJson", function()
		M.load_launch_json(M.root(), true)
	end, { desc = "Reload .vscode/launch.json run configurations" })

	local map = function(lhs, rhs, desc)
		vim.keymap.set("n", lhs, rhs, { desc = "Flutter: " .. desc })
	end
	map("<leader>FS", M.simulators, "iOS simulator (Device Hub) + run")
	map("<leader>FH", M.open_device_hub, "open Device Hub")
	map("<leader>Fu", M.test_nearest, "test nearest")
	map("<leader>FU", M.test_file, "test file")
	map("<leader>Fa", function()
		M.test()
	end, "test all")
	map("<leader>FI", M.integration_test, "integration tests")
	map("<leader>FA", M.analyze, "analyze project -> quickfix")
	map("<leader>Ff", M.fix, "dart fix --apply")
	map("<leader>Fg", M.build_runner, "build_runner build")
	map("<leader>FG", M.build_runner_watch, "toggle build_runner watch")
	map("<leader>Fm", M.gen_l10n, "gen-l10n")
	map("<leader>Fb", M.build, "release build")
	map("<leader>FC", M.clean, "clean + pub get + pod install")
	map("<leader>FD", M.doctor, "doctor")

	local group = vim.api.nvim_create_augroup("EngineFlutter", { clear = true })
	vim.api.nvim_create_autocmd({ "BufEnter" }, {
		group = group,
		pattern = { "*.dart", "pubspec.yaml" },
		callback = function(args)
			M.load_launch_json(M.root(args.file))
		end,
	})
	vim.api.nvim_create_autocmd("BufWritePost", {
		group = group,
		pattern = "*/.vscode/launch.json",
		callback = function(args)
			M.load_launch_json(M.root(args.file), true)
		end,
	})
	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = group,
		callback = function()
			for _, job in pairs(watchers) do
				pcall(vim.fn.jobstop, job)
			end
		end,
	})
end

return M
