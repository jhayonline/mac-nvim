vim.opt.runtimepath:prepend(vim.fn.getcwd())

local function assert_equal(actual, expected, message)
	if not vim.deep_equal(actual, expected) then
		error(("%s\nexpected: %s\nactual:   %s"):format(message, vim.inspect(expected), vim.inspect(actual)))
	end
end

local rn = require("engine.core.react_native")
vim.g.mapleader = " "

local function write(path, text)
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	vim.fn.writefile(vim.split(text, "\n"), path)
end

-- Project detection.
local tmp = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/rn-test"
write(tmp .. "/app/package.json", '{"dependencies":{"expo":"1"}}')
write(tmp .. "/app/src/a.tsx", "")
write(tmp .. "/app/flutter/pubspec.yaml", "name: x")
write(tmp .. "/app/flutter/lib/main.dart", "")
write(tmp .. "/web/package.json", '{"dependencies":{"next":"1"}}')
write(tmp .. "/web/a.tsx", "")
assert_equal(rn.root(tmp .. "/app/src/a.tsx"), tmp .. "/app", "expo project is found")
assert_equal(rn.root(tmp .. "/web/a.tsx"), nil, "a Next.js project is not React Native")
assert_equal(rn.root(tmp .. "/app/flutter/lib/main.dart"), nil, "a nearer pubspec.yaml wins")
assert_equal(rn.is_react_native("not json"), false, "bad json is not a project")

-- <leader>F keys follow the buffer's project.
rn.setup()
local function fs_desc()
	return vim.fn.maparg("<leader>FS", "n", false, true).desc
end
vim.keymap.set("n", "<leader>FS", "<nop>", { desc = "Flutter: simulator" })
vim.cmd.edit(tmp .. "/app/src/a.tsx")
assert_equal(fs_desc(), "React Native: iOS simulator (Device Hub) + run", "React Native buffer")
vim.cmd.edit(tmp .. "/web/a.tsx")
assert_equal(fs_desc(), "Flutter: simulator", "other buffers keep Flutter")
vim.cmd.edit(tmp .. "/app/flutter/lib/main.dart")
assert_equal(fs_desc(), "Flutter: simulator", "Flutter buffer keeps Flutter")

-- devicectl.
local devices = rn.parse_devices(vim.json.encode({
	result = {
		devices = {
			{
				hardwareProperties = { udid = "A", platform = "iOS", marketingName = "iPhone 17" },
				deviceProperties = { name = "My phone" },
				connectionProperties = { tunnelState = "disconnected" },
			},
			{
				hardwareProperties = { udid = "B", platform = "iOS" },
				connectionProperties = { tunnelState = "unavailable" },
			},
			{ hardwareProperties = { udid = "C", platform = "watchOS" } },
		},
	},
}))
assert_equal(devices, { { name = "My phone", model = "iPhone 17", udid = "A" } }, "only reachable iOS devices")
assert_equal(rn.parse_devices("nope"), {}, "bad json yields nothing")

-- tsc.
assert_equal(rn.parse_tsc("App.tsx(3,7): error TS2322: Type 'string' is wrong.\nnoise", "/p"), {
	{ filename = "/p/App.tsx", lnum = 3, col = 7, type = "E", text = "Type 'string' is wrong. [TS2322]" },
}, "tsc errors become quickfix items")

-- Picking a simulator runs the project's expo on it; no network, no simulator.
local flutter = require("engine.core.flutter")
local bin = tmp .. "/app/node_modules/.bin/expo"
write(bin, '#!/bin/sh\nstty -icanon; echo "$@" > args; dd bs=1 count=1 of=keys 2>/dev/null; sleep 30')
vim.fn.setfperm(bin, "rwxr-xr-x")
vim.fn.mkdir(tmp .. "/app/ios/Pods", "p")
flutter.simulators = function(opts)
	opts.on_ready({ name = "iPhone", udid = "SIM-1" })
end
vim.cmd.edit(tmp .. "/app/src/a.tsx")
rn.simulators()
local function wait_for(file, text)
	return vim.wait(5000, function()
		return vim.fn.filereadable(file) == 1 and table.concat(vim.fn.readfile(file), "\n"):find(text, 1, true) ~= nil
	end, 20)
end
assert(wait_for(tmp .. "/app/args", "run:ios --device SIM-1"), "expo run:ios did not get the simulator")
assert_equal(rn.is_running(), true, "session is running")
rn.reload()
assert(wait_for(tmp .. "/app/keys", "r"), "reload key did not reach Metro")
rn.log_toggle()
rn.log_toggle()
rn.quit()
assert(
	vim.wait(5000, function()
		return not rn.is_running()
	end, 20),
	"quit did not stop the session"
)

vim.fn.delete(tmp, "rf")
print("react_native_support: ok")
