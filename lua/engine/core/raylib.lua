-- raylib (C/C++) game and graphics workflow.
--
-- clangd already does the editing (engine.plugins.lsp.lspconfig). What it
-- cannot do on its own is find raylib: clangd only knows a project's include
-- paths from compile_commands.json. So this module does two things:
--
--   1. scaffolds raylib projects whose CMakeLists.txt exports
--      compile_commands.json into build/ -- the directory clangd already
--      searches -- so completion and diagnostics work after the first build
--   2. builds, runs and debugs without leaving Neovim
--
--   :RaylibNew {name}    new CMake project in ./{name}, built once so clangd
--                        is ready when main.cpp opens
--   :RaylibBuild         cmake configure (first time) + build, errors to quickfix
--   :RaylibRun           build, then run the game from the project root so
--                        relative paths like "resources/player.png" resolve
--   :RaylibDebug         Debug build, then launch under lldb-dap (nvim-dap)
--   :RaylibRunFile       compile and run just this file against Homebrew's
--                        raylib, no project needed -- for quick sketches
--   :RaylibClean         delete build/
--
-- Keymaps: <leader>m{b,r,d,f,c,n}.
--
-- raylib comes from Homebrew (`brew install raylib`). The generated
-- CMakeLists.txt falls back to downloading it with FetchContent when it is not
-- installed, so the project also builds on a machine without it.

local M = {}

local uv = vim.uv or vim.loop

local function notify(msg, level)
	vim.notify(msg, level or vim.log.levels.INFO, { title = "raylib" })
end

-- ---------------------------------------------------------------------------
-- Project discovery
-- ---------------------------------------------------------------------------

local function start_dir()
	local name = vim.api.nvim_buf_get_name(0)
	return name ~= "" and vim.fs.dirname(name) or uv.cwd()
end

---Nearest directory with a CMakeLists.txt, walking up from the buffer. The
---outermost one wins, so a src/CMakeLists.txt does not shadow the project.
function M.root()
	local found = vim.fs.find("CMakeLists.txt", { path = start_dir(), upward = true, type = "file", limit = math.huge })
	return found[#found] and vim.fs.dirname(found[#found]) or nil
end

---Executable name from `project(Name ...)` in the root CMakeLists.txt.
local function project_name(root)
	local ok, lines = pcall(vim.fn.readfile, root .. "/CMakeLists.txt")
	if not ok then
		return nil
	end
	for _, line in ipairs(lines) do
		local name = line:match("^%s*[Pp][Rr][Oo][Jj][Ee][Cc][Tt]%s*%(%s*([%w_%-]+)")
		if name then
			return name
		end
	end
	return nil
end

local function executable(root)
	local name = project_name(root)
	if not name then
		return nil
	end
	for _, candidate in ipairs({
		root .. "/build/" .. name,
		root .. "/build/Debug/" .. name,
		root .. "/build/" .. name .. ".app/Contents/MacOS/" .. name,
	}) do
		if vim.fn.executable(candidate) == 1 then
			return candidate
		end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Runners
-- ---------------------------------------------------------------------------

local function save_all()
	pcall(vim.cmd, "silent! wall")
end

local function run_in_terminal(cmd, cwd, title)
	vim.cmd("botright " .. math.max(10, math.floor(vim.o.lines / 3)) .. "split")
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_win_set_buf(0, buf)
	vim.fn.jobstart(cmd, { term = true, cwd = cwd })
	vim.bo[buf].bufhidden = "wipe"
	vim.b[buf].term_title = title
	vim.wo.number = false
	vim.wo.relativenumber = false
	vim.cmd("wincmd p")
end

-- clang's "file:line:col: error: msg", plus CMake's "CMake Error at
-- CMakeLists.txt:12 (add_executable):". Everything else is noise.
local ERRORFORMAT = table.concat({
	"%f:%l:%c: %trror: %m",
	"%f:%l:%c: %tarning: %m",
	"%f:%l:%c: %tote: %m",
	"%f:%l: %trror: %m",
	"CMake Error at %f:%l %m",
	"%-G%.%#",
}, ",")

---Run the commands one after another, stop at the first failure, and put
---the compiler's errors in the quickfix list.
local function run_steps(steps, cwd, title, on_success)
	local output = {}

	local function finish(code)
		vim.schedule(function()
			local saved = vim.o.errorformat
			vim.o.errorformat = ERRORFORMAT
			vim.fn.setqflist({}, " ", { title = title, lines = output })
			vim.o.errorformat = saved

			local errors = vim.tbl_filter(function(item)
				return item.valid == 1
			end, vim.fn.getqflist())

			if code == 0 then
				if #errors == 0 then
					vim.cmd("cclose")
				end
				if on_success then
					on_success()
				else
					notify(title .. " succeeded")
				end
				return
			end

			if #errors > 0 then
				vim.cmd("botright copen")
				vim.cmd("wincmd p")
				notify(title .. " failed -- " .. #errors .. " location(s)", vim.log.levels.ERROR)
			else
				notify(
					title .. " failed:\n" .. table.concat(vim.list_slice(output, math.max(1, #output - 20)), "\n"),
					vim.log.levels.ERROR
				)
			end
		end)
	end

	local function step(i)
		if i > #steps then
			return finish(0)
		end
		vim.system(steps[i], { cwd = cwd, text = true }, function(result)
			for _, stream in ipairs({ result.stdout or "", result.stderr or "" }) do
				for line in stream:gmatch("[^\r\n]+") do
					output[#output + 1] = (line:gsub("\27%[[%d;]*m", ""))
				end
			end
			if result.code ~= 0 then
				return finish(result.code)
			end
			step(i + 1)
		end)
	end

	notify(title .. " ...")
	step(1)
end

local function build_steps(root, build_type)
	local steps = {}
	local cache = root .. "/build/CMakeCache.txt"
	local cached_type
	if uv.fs_stat(cache) then
		for _, line in ipairs(vim.fn.readfile(cache)) do
			cached_type = cached_type or line:match("^CMAKE_BUILD_TYPE:STRING=(.*)$")
		end
	end

	-- Configure on the first build, and again whenever the build type changes
	-- (a Release build would otherwise be debugged without symbols).
	if not uv.fs_stat(cache) or (build_type and cached_type ~= build_type) then
		steps[#steps + 1] = {
			"cmake",
			"-S",
			".",
			"-B",
			"build",
			"-DCMAKE_BUILD_TYPE=" .. (build_type or "Debug"),
			"-DCMAKE_EXPORT_COMPILE_COMMANDS=ON",
		}
	end
	steps[#steps + 1] = { "cmake", "--build", "build", "--parallel" }
	return steps
end

local function require_project()
	if vim.fn.executable("cmake") ~= 1 then
		notify("cmake not found -- brew install cmake", vim.log.levels.ERROR)
		return nil
	end
	local root = M.root()
	if not root then
		notify("no CMakeLists.txt above this buffer -- :RaylibNew or :RaylibRunFile", vim.log.levels.WARN)
	end
	return root
end

function M.build(on_success, build_type)
	local root = require_project()
	if not root then
		return
	end
	save_all()
	run_steps(build_steps(root, build_type), root, "raylib build", on_success)
end

function M.run()
	M.build(function()
		local root = M.root()
		local exe = root and executable(root)
		if not exe then
			notify("built, but no executable found under build/", vim.log.levels.ERROR)
			return
		end
		run_in_terminal({ exe }, root, vim.fs.basename(exe))
	end)
end

function M.debug()
	M.build(function()
		local root = M.root()
		local exe = root and executable(root)
		if not exe then
			notify("built, but no executable found under build/", vim.log.levels.ERROR)
			return
		end
		local ok, dap = pcall(require, "dap")
		if not ok then
			notify("nvim-dap is not available", vim.log.levels.ERROR)
			return
		end
		dap.run({
			name = "raylib: " .. vim.fs.basename(exe),
			type = "lldb",
			request = "launch",
			program = exe,
			cwd = root,
			stopOnEntry = false,
		})
	end, "Debug")
end

function M.run_file()
	local file = vim.api.nvim_buf_get_name(0)
	if file == "" then
		notify("save the file first", vim.log.levels.WARN)
		return
	end
	save_all()

	local is_c = vim.bo.filetype == "c"
	local compiler = is_c and "clang" or "clang++"
	local std = is_c and "-std=c17" or "-std=c++23"

	local flags = vim.fn.systemlist({ "pkg-config", "--cflags", "--libs", "raylib" })
	if vim.v.shell_error ~= 0 then
		notify("pkg-config cannot find raylib -- brew install raylib", vim.log.levels.ERROR)
		return
	end
	flags = vim.split(table.concat(flags, " "), "%s+", { trimempty = true })

	local out = vim.fn.stdpath("cache") .. "/raylib/" .. vim.fn.fnamemodify(file, ":t:r")
	vim.fn.mkdir(vim.fs.dirname(out), "p")

	local cmd = { compiler, std, "-g", "-Wall", "-Wextra", file, "-o", out }
	vim.list_extend(cmd, flags)

	local dir = vim.fs.dirname(file)
	run_steps({ cmd }, dir, "raylib " .. vim.fs.basename(file), function()
		run_in_terminal({ out }, dir, vim.fs.basename(file))
	end)
end

function M.clean()
	local root = M.root()
	if not root then
		return
	end
	vim.fn.delete(root .. "/build", "rf")
	notify("removed " .. root .. "/build")
end

-- ---------------------------------------------------------------------------
-- Scaffolding
-- ---------------------------------------------------------------------------

local CMAKELISTS = [[
cmake_minimum_required(VERSION 3.24)
project(%s LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
# compile_commands.json in build/ is what gives clangd raylib's headers.
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# Homebrew's raylib when it is installed, otherwise download and build it.
find_package(raylib 5.0 QUIET)
if(NOT raylib_FOUND)
  include(FetchContent)
  FetchContent_Declare(
    raylib
    GIT_REPOSITORY https://github.com/raysan5/raylib.git
    GIT_TAG master
    GIT_SHALLOW TRUE
  )
  set(BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
  FetchContent_MakeAvailable(raylib)
endif()

file(GLOB_RECURSE SOURCES CONFIGURE_DEPENDS src/*.cpp src/*.c)
add_executable(${PROJECT_NAME} ${SOURCES})
target_link_libraries(${PROJECT_NAME} PRIVATE raylib)

if(APPLE)
  target_link_libraries(${PROJECT_NAME} PRIVATE
    "-framework IOKit" "-framework Cocoa" "-framework OpenGL")
endif()

if(CMAKE_CXX_COMPILER_ID MATCHES "Clang|GNU")
  target_compile_options(${PROJECT_NAME} PRIVATE -Wall -Wextra)
endif()
]]

local MAIN_CPP = [[
#include <raylib.h>

int main() {
    constexpr int width = 1280;
    constexpr int height = 720;

    SetConfigFlags(FLAG_MSAA_4X_HINT | FLAG_VSYNC_HINT | FLAG_WINDOW_HIGHDPI);
    InitWindow(width, height, "%s");
    SetTargetFPS(60);

    Camera3D camera{};
    camera.position = {6.0f, 6.0f, 6.0f};
    camera.target = {0.0f, 0.0f, 0.0f};
    camera.up = {0.0f, 1.0f, 0.0f};
    camera.fovy = 45.0f;
    camera.projection = CAMERA_PERSPECTIVE;

    while (!WindowShouldClose()) {
        UpdateCamera(&camera, CAMERA_ORBITAL);

        BeginDrawing();
        ClearBackground(RAYWHITE);

        BeginMode3D(camera);
        DrawCube({0.0f, 1.0f, 0.0f}, 2.0f, 2.0f, 2.0f, MAROON);
        DrawCubeWires({0.0f, 1.0f, 0.0f}, 2.0f, 2.0f, 2.0f, DARKGRAY);
        DrawGrid(10, 1.0f);
        EndMode3D();

        DrawFPS(10, 10);
        EndDrawing();
    }

    CloseWindow();
    return 0;
}
]]

local GITIGNORE = "build/\n.cache/\n"

function M.new(name)
	if not name or name == "" then
		notify("usage: :RaylibNew {name}", vim.log.levels.WARN)
		return
	end
	local dir = uv.cwd() .. "/" .. name
	if uv.fs_stat(dir) then
		notify(dir .. " already exists", vim.log.levels.ERROR)
		return
	end

	vim.fn.mkdir(dir .. "/src", "p")
	vim.fn.mkdir(dir .. "/resources", "p")
	vim.fn.writefile(vim.split(CMAKELISTS:format(name), "\n"), dir .. "/CMakeLists.txt")
	vim.fn.writefile(vim.split(MAIN_CPP:format(name), "\n"), dir .. "/src/main.cpp")
	vim.fn.writefile(vim.split(GITIGNORE, "\n"), dir .. "/.gitignore")

	vim.cmd.cd(vim.fn.fnameescape(dir))
	vim.cmd.edit(vim.fn.fnameescape(dir .. "/src/main.cpp"))

	-- Configure straight away so compile_commands.json exists and clangd
	-- resolves <raylib.h> on the buffer that just opened, then restart clangd
	-- so it picks the database up.
	run_steps(build_steps(dir, "Debug"), dir, "raylib configure " .. name, function()
		for _, client in ipairs(vim.lsp.get_clients({ name = "clangd" })) do
			client:stop()
		end
		vim.defer_fn(function()
			vim.cmd("silent! edit")
		end, 500)
		notify(name .. " ready -- <leader>mr to run")
	end)
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

function M.setup()
	local command = vim.api.nvim_create_user_command

	command("RaylibNew", function(opts)
		M.new(opts.args)
	end, { nargs = 1, desc = "Scaffold a CMake + raylib project in ./{name}" })
	command("RaylibBuild", function()
		M.build()
	end, { desc = "Build the raylib project, errors to quickfix" })
	command("RaylibRun", M.run, { desc = "Build and run the raylib project" })
	command("RaylibDebug", M.debug, { desc = "Debug build and launch under lldb-dap" })
	command("RaylibRunFile", M.run_file, { desc = "Compile and run this file against raylib" })
	command("RaylibClean", M.clean, { desc = "Delete build/" })

	local map = function(lhs, fn, desc)
		vim.keymap.set("n", lhs, fn, { desc = "raylib: " .. desc })
	end
	map("<leader>mb", function()
		M.build()
	end, "build")
	map("<leader>mr", M.run, "build & run")
	map("<leader>md", M.debug, "build & debug")
	map("<leader>mf", M.run_file, "run this file")
	map("<leader>mc", M.clean, "clean")
	map("<leader>mn", function()
		vim.ui.input({ prompt = "New raylib project: " }, function(name)
			if name and name ~= "" then
				M.new(name)
			end
		end)
	end, "new project")
end

return M
