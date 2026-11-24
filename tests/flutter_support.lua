vim.opt.runtimepath:prepend(vim.fn.getcwd())

local function assert_equal(actual, expected, message)
	if not vim.deep_equal(actual, expected) then
		error(("%s\nexpected: %s\nactual:   %s"):format(message, vim.inspect(expected), vim.inspect(actual)))
	end
end

local flutter = require("engine.core.flutter")

-- launch.json: comments, trailing commas and URLs inside strings.
local launch = [[
{
  // VS Code run configurations
  "version": "0.2.0",
  "configurations": [
    {
      "name": "dev",
      "request": "launch",
      "type": "dart",
      "program": "lib/main_dev.dart",
      "args": ["--flavor", "dev", "--dart-define=API=https://dev.example.com"], /* inline */
    },
    {
      "name": "prod (release)",
      "type": "dart",
      "flutterMode": "release",
      "toolArgs": ["--flavor=prod"],
      "cwd": "app",
    },
    { "name": "node", "type": "node", "request": "launch" },
    { "name": "attach", "type": "dart", "request": "attach" },
  ],
}
]]

local configs = flutter.project_configs_from_launch_json(launch, "/proj")
assert_equal(#configs, 2, "only dart launch configurations are imported")
assert_equal(configs[1].name, "dev", "name is kept")
assert_equal(configs[1].flavor, "dev", "--flavor X is lifted out")
assert_equal(configs[1].target, "lib/main_dev.dart", "program becomes target")
assert_equal(configs[1].cwd, "/proj", "cwd defaults to the project root")
assert_equal(
	configs[1].additional_args,
	{ "--dart-define=API=https://dev.example.com" },
	"other args pass through, and // inside strings survives"
)
assert_equal(configs[2].flavor, "prod", "--flavor=X is lifted out")
assert_equal(configs[2].flutter_mode, "release", "flutterMode maps to flutter_mode")
assert_equal(configs[2].cwd, "/proj/app", "relative cwd is resolved against the root")
assert_equal(configs[2].additional_args, nil, "no leftover args means none")
assert_equal(flutter.project_configs_from_launch_json("not json", "/p"), {}, "bad json yields nothing")

-- Nearest test.
local lines = {
	"void main() {",
	"  group('LoginBloc', () {",
	"    blocTest<LoginBloc, LoginState>(",
	"      'emits error on bad password',",
	"    );",
	"    testWidgets(\"shows a spinner\", (tester) async {",
	"      await tester.pump();",
	"    });",
	"  });",
	"}",
}
assert_equal(flutter.nearest_test_name(lines, 7), "shows a spinner", "testWidgets with double quotes")
assert_equal(flutter.nearest_test_name(lines, 5), "LoginBloc", "multi-line call falls back to the group")
assert_equal(flutter.nearest_test_name({ "  test('adds', () {});" }, 1), "adds", "plain test")
assert_equal(flutter.nearest_test_name({ "  testing('x')" }, 1), nil, "testing() is not test()")
assert_equal(
	flutter.nearest_test_name({ "blocTest<A, B>('loads', build: () => a);" }, 1),
	"loads",
	"blocTest with type arguments"
)

-- dart analyze --format=machine.
local analyze = table.concat({
	"INFO|LINT|prefer_const_constructors|/p/lib/a.dart|3|5|10|Use 'const' with the constructor.",
	"ERROR|COMPILE_TIME_ERROR|undefined_identifier|/p/lib/b.dart|9|1|3|Undefined name 'foo'.",
	"WARNING|STATIC_WARNING|unused_import|/p/lib/a.dart|1|8|20|Unused import: 'x\\|y'.",
	"Analyzing p...",
}, "\n")
local items = flutter.parse_analyze(analyze)
assert_equal(#items, 3, "noise lines are dropped")
assert_equal(items[1].type, "E", "errors sort first")
assert_equal(items[1].lnum, 9, "line number parsed")
assert_equal(items[2].type, "W", "then warnings")
assert_equal(items[2].text, "Unused import: 'x|y'. (unused_import) [static_warning]", "escaped pipes restored")

-- simctl.
local sims = flutter.parse_simulators(vim.json.encode({
	devices = {
		["com.apple.CoreSimulator.SimRuntime.iOS-27-2"] = {
			{ name = "iPad Air", udid = "A", state = "Shutdown", isAvailable = true },
			{ name = "iPhone 18 Pro", udid = "B", state = "Shutdown", isAvailable = true },
			{ name = "iPhone 18 Pro Max", udid = "C", state = "Booted", isAvailable = true },
			{ name = "iPhone Gone", udid = "D", state = "Shutdown", isAvailable = false },
		},
	},
}))
assert_equal(#sims, 3, "unavailable simulators are skipped")
assert_equal(sims[1].udid, "C", "booted simulator first")
assert_equal(sims[2].udid, "B", "then iPhones")
assert_equal(sims[1].runtime, "iOS 27.2", "runtime label")

-- Release build arguments.
local appbundle = flutter.build_targets[1]
assert_equal(
	flutter.build_args(appbundle, {
		flavor = "prod",
		target = "lib/main_prod.dart",
		dart_define = { B = "2", A = "1" },
		additional_args = { "--dart-define=X=1", "-d", "emulator", "--dart-define-from-file", "env/prod.json" },
	}, true),
	{
		"flutter", "build", "appbundle", "--release",
		"--flavor", "prod",
		"--target", "lib/main_prod.dart",
		"--dart-define", "A=1", "--dart-define", "B=2",
		"--dart-define=X=1", "--dart-define-from-file", "env/prod.json",
		"--obfuscate", "--split-debug-info=build/symbols",
	},
	"build args carry the configuration, drop run-only flags, and obfuscate"
)
local web = flutter.build_targets[6]
assert_equal(
	flutter.build_args(web, { flavor = "prod" }, true),
	{ "flutter", "build", "web", "--release" },
	"web ignores flavor and obfuscation"
)

print("flutter_support: ok")
