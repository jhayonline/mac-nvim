-- Apple Silicon tool discovery shared by language-specific modules.
--
-- GUI-launched Neovim does not inherit a login shell's PATH, so the config
-- needs to know the stable locations used by Homebrew and macOS. Keep those
-- decisions here rather than scattering architecture-specific paths through
-- each language setup.

local M = {}

local uv = vim.uv or vim.loop

local function home()
	return vim.env.HOME or uv.os_homedir()
end

function M.homebrew_prefix()
	local configured = vim.env.HOMEBREW_PREFIX
	if configured and configured ~= "" then
		return configured
	end
	return "/opt/homebrew"
end

function M.dotnet_roots()
	return {
		home() .. "/.dotnet",
		M.homebrew_prefix() .. "/opt/dotnet/libexec",
		"/usr/local/opt/dotnet/libexec",
	}
end

function M.php_bin_dirs()
	local prefix = M.homebrew_prefix()
	return {
		prefix .. "/opt/php@8.4/bin",
		prefix .. "/opt/php/bin",
		prefix .. "/bin",
		home() .. "/.composer/vendor/bin",
		home() .. "/.config/composer/vendor/bin",
		"/usr/local/opt/php@8.4/bin",
		"/usr/local/opt/php/bin",
		"/usr/local/bin",
		"/usr/bin",
	}
end

function M.java_runtime_candidates()
	local user_home = home()
	local prefix = M.homebrew_prefix()

	return {
		{
			name = "JavaSE-21",
			default = true,
			paths = {
				user_home .. "/.local/share/mise/installs/java/temurin-21",
				user_home .. "/.local/share/mise/installs/java/21",
				prefix .. "/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home",
				"/Library/Java/JavaVirtualMachines/*21*.jdk/Contents/Home",
			},
		},
		{
			name = "JavaSE-27",
			paths = {
				user_home .. "/.local/share/mise/installs/java/temurin-27",
				user_home .. "/.local/share/mise/installs/java/27",
				prefix .. "/opt/openjdk@27/libexec/openjdk.jdk/Contents/Home",
				"/Library/Java/JavaVirtualMachines/*27*.jdk/Contents/Home",
			},
		},
	}
end

function M.java_runtimes()
	local runtimes = {}

	for _, candidate in ipairs(M.java_runtime_candidates()) do
		local resolved
		for _, path in ipairs(candidate.paths) do
			local matches = path:find("*", 1, true) and vim.fn.glob(path, false, true) or { path }
			for _, match in ipairs(matches) do
				if uv.fs_stat(match) then
					resolved = match
					break
				end
			end
			if resolved then
				break
			end
		end

		if resolved then
			runtimes[#runtimes + 1] = {
				name = candidate.name,
				path = resolved,
				default = candidate.default or nil,
			}
		end
	end

	return runtimes
end

-- `xcode-select` often still points at the Command Line Tools after Xcode is
-- installed. That is enough for clang, but not for anything that needs the
-- iOS SDK or CoreSimulator: `flutter devices` finds no simulators,
-- `xcrun simctl` does not exist and xcodebuild refuses to run. Pointing
-- DEVELOPER_DIR at Xcode fixes that for every child process Neovim starts,
-- without needing `sudo xcode-select -s`.

local function is_dir(path)
	local stat = uv.fs_stat(path)
	return stat and stat.type == "directory" or false
end

---The active developer directory, as `xcode-select -p` would report it.
function M.selected_developer_dir()
	if vim.env.DEVELOPER_DIR and vim.env.DEVELOPER_DIR ~= "" then
		return vim.env.DEVELOPER_DIR
	end
	-- xcode-select stores its choice in this symlink; reading it avoids a
	-- process spawn at startup.
	local link = uv.fs_readlink("/var/db/xcode_select_link")
	if link then
		return link
	end
	if vim.fn.executable("xcode-select") == 1 then
		local result = vim.system({ "xcode-select", "-p" }, { text = true }):wait()
		if result.code == 0 then
			return vim.trim(result.stdout)
		end
	end
end

---Developer directory of the newest installed Xcode.app, or nil.
function M.xcode_developer_dir()
	local candidates = { "/Applications/Xcode.app" }
	local others = vim.fn.glob("/Applications/Xcode*.app", false, true)
	table.sort(others, function(a, b)
		return a > b
	end)
	vim.list_extend(candidates, others)
	for _, app in ipairs(candidates) do
		local dir = app .. "/Contents/Developer"
		if is_dir(dir .. "/Platforms/iPhoneSimulator.platform") or is_dir(dir .. "/Platforms/iPhoneOS.platform") then
			return dir
		end
	end
end

---Point DEVELOPER_DIR at Xcode when the selected one is the Command Line
---Tools. Returns the directory now in effect.
function M.ensure_xcode_developer_dir()
	local selected = M.selected_developer_dir()
	if selected and not selected:find("CommandLineTools", 1, true) and is_dir(selected) then
		return selected
	end
	local xcode = M.xcode_developer_dir()
	if xcode then
		vim.env.DEVELOPER_DIR = xcode
		return xcode
	end
	return selected
end

---Xcode's Device Hub (Xcode 27+), falling back to Simulator.app on older
---Xcodes. This is the same lookup `flutter emulators --launch` does.
function M.simulator_app()
	local developer_dir = M.ensure_xcode_developer_dir()
	if not developer_dir then
		return nil
	end
	local hub = vim.fs.dirname(developer_dir) .. "/Applications/DeviceHub.app"
	if is_dir(hub) then
		return hub
	end
	local simulator = developer_dir .. "/Applications/Simulator.app"
	return is_dir(simulator) and simulator or nil
end

function M.clang_query_drivers()
	local bin = M.homebrew_prefix() .. "/bin"
	return {
		"/usr/bin/clang",
		"/usr/bin/clang++",
		bin .. "/clang",
		bin .. "/clang++",
		bin .. "/gcc-*",
		bin .. "/g++-*",
		"/usr/local/bin/clang",
		"/usr/local/bin/clang++",
		"/usr/local/bin/gcc-*",
		"/usr/local/bin/g++-*",
	}
end

return M
