-- Images and 3D models inside Neovim.
--
-- Images: snacks.nvim's image viewer (enabled in engine.plugins.snacks) draws
-- them with the kitty graphics protocol, which Ghostty speaks.
--
-- glTF/GLB models: no terminal can draw a mesh, so Blender renders the model
-- in the background from VIEWS angles around it (scripts/glb_preview.py) and
-- those pictures are shown the same way. To keep that quick:
--   * the front view is shown as soon as Blender writes it, while it carries
--     on with the other angles;
--   * hovering a model in nvim-tree starts its render, so it is usually done
--     by the time you open it;
--   * renders are cached per file version, so reopening is instant;
--   * at most MAX_JOBS Blenders run at once, newest request first, so
--     scrolling through a folder of models does not queue up stale work.
--
-- In a model buffer:
--   l / h   turn the model to the next / previous angle
--   o       open the model in Blender to orbit it freely
--   R       render again
-- Telescope previews both images and models (see telescope_hook).
local M = {}

local VIEWS = 8
local SIZE = 1024
local MAX_JOBS = 2
local model_exts = { glb = true, gltf = true }

local script = vim.fn.stdpath("config") .. "/scripts/glb_preview.py"
local cache = vim.fn.stdpath("cache") .. "/model_preview"

---@class media.Job
---@field path string
---@field dir string
---@field waiters table<integer, fun(png?: string, err?: string)[]> per view
---@field started? boolean

local jobs = {} ---@type table<string, media.Job> by cache dir
local queue = {} ---@type media.Job[] waiting to start, newest last
local running = 0

---@return string?
local function blender()
	if vim.fn.executable("blender") == 1 then
		return "blender"
	end
	local app = "/Applications/Blender.app/Contents/MacOS/Blender"
	return vim.fn.executable(app) == 1 and app or nil
end

---@param path string
function M.is_model(path)
	return model_exts[vim.fn.fnamemodify(path, ":e"):lower()] == true
end

---A directory per file version, so an edited model gets fresh renders.
---@param path string
---@return string?
local function cache_dir(path)
	local stat = vim.uv.fs_stat(path)
	if not stat then
		return nil
	end
	local key = table.concat({ path, stat.mtime.sec, stat.mtime.nsec, stat.size }, ":")
	return cache .. "/" .. vim.fn.sha256(key):sub(1, 32)
end

---@param dir string
---@param view integer
local function png(dir, view)
	return ("%s/%d.png"):format(dir, view)
end

---@param job media.Job
---@param view integer
---@param file? string
---@param err? string
local function notify_waiters(job, view, file, err)
	local waiters = job.waiters[view] or {}
	job.waiters[view] = nil
	for _, cb in ipairs(waiters) do
		cb(file, err)
	end
end

local start_next

---@param job media.Job
local function start(job)
	job.started = true
	running = running + 1
	vim.fn.mkdir(job.dir, "p")

	local cmd = {
		blender(),
		"--background",
		"--factory-startup",
		"-noaudio",
		"--python",
		script,
		"--",
		job.path,
		job.dir,
		tostring(VIEWS),
		tostring(SIZE),
	}
	local stdout = {} ---@type string[]
	vim.system(cmd, {
		text = true,
		stdout = function(_, data)
			if not data then
				return
			end
			stdout[#stdout + 1] = data
			for view in data:gmatch("PREVIEW_VIEW (%d+)") do
				vim.schedule(function()
					notify_waiters(job, tonumber(view), png(job.dir, tonumber(view)))
				end)
			end
		end,
	}, function(res)
		vim.schedule(function()
			running = running - 1
			jobs[job.dir] = nil
			local out = table.concat(stdout)
			local err
			if res.code ~= 0 then
				local reason = out:match("PREVIEW_ERROR: ([^\n]+)")
				if not reason then
					reason = "see :messages"
					vim.notify(vim.trim(out .. (res.stderr or "")), vim.log.levels.DEBUG)
				end
				err = "Blender could not render this model: " .. reason
			end
			for view in pairs(job.waiters) do
				local file = png(job.dir, view)
				if vim.uv.fs_stat(file) then
					notify_waiters(job, view, file)
				else
					notify_waiters(job, view, nil, err or "Blender did not write this view")
				end
			end
			start_next()
		end)
	end)
end

start_next = function()
	while running < MAX_JOBS and #queue > 0 do
		start(table.remove(queue)) -- newest request first
	end
end

---Calls back with the PNG of one angle of the model, rendering it first if
---needed. View 0 is the front.
---@param path string
---@param view integer
---@param cb fun(png?: string, err?: string)
function M.view(path, view, cb)
	local dir = cache_dir(path)
	if not dir then
		return cb(nil, "file not found")
	end
	local file = png(dir, view)
	-- Views are renamed into place whole, so if it exists it is complete.
	if vim.uv.fs_stat(file) then
		return cb(file)
	end
	if not blender() then
		return cb(nil, "Blender is not installed: install it to preview 3D models")
	end

	local job = jobs[dir]
	if not job then
		job = { path = path, dir = dir, waiters = {} }
		jobs[dir] = job
		table.insert(queue, job)
	elseif not job.started then
		-- Asked for again: move it to the front of the queue.
		for i, queued in ipairs(queue) do
			if queued == job then
				table.remove(queue, i)
				break
			end
		end
		table.insert(queue, job)
	end
	job.waiters[view] = job.waiters[view] or {}
	table.insert(job.waiters[view], cb)
	start_next()
end

---Starts rendering a model without waiting for it.
---@param path string
function M.prefetch(path)
	if M.is_model(path) then
		M.view(path, 0, function() end)
	end
end

---@param buf integer
---@param lines string[]
local function message(buf, lines)
	if not vim.api.nvim_buf_is_valid(buf) then
		return
	end
	vim.bo[buf].modifiable = true
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].modifiable = false
	vim.bo[buf].modified = false
end

---Draws an image in a buffer once the buffer is on screen. snacks only
---places an image when the buffer is in a window, and Telescope shows its
---preview buffer a moment later without firing the events snacks listens
---for; attaching too early left "identify loading …" there for good.
---@param buf integer
---@param file string
---@param tries? integer
local function draw(buf, file, tries)
	if not vim.api.nvim_buf_is_valid(buf) then
		return
	end
	tries = tries or 0
	if vim.fn.bufwinid(buf) == -1 and tries < 20 then
		return vim.defer_fn(function()
			draw(buf, file, tries + 1)
		end, 10)
	end
	message(buf, { "" }) -- the picture replaces any status line
	require("snacks").image.buf.attach(buf, { src = file })
end

---@param buf integer
---@param path string
local function show(buf, path)
	local view = vim.b[buf].model_preview_view or 0
	local waiting = true
	M.view(path, view, function(file, err)
		waiting = false
		if not vim.api.nvim_buf_is_valid(buf) or (vim.b[buf].model_preview_view or 0) ~= view then
			return -- closed, or turned to another angle meanwhile
		end
		if not file then
			return message(buf, { err })
		end
		draw(buf, file)
	end)
	if waiting then
		message(buf, { "Rendering " .. vim.fn.fnamemodify(path, ":t") .. " with Blender..." })
	end
end

---@param buf integer
---@param step integer
local function turn(buf, step)
	vim.b[buf].model_preview_view = ((vim.b[buf].model_preview_view or 0) + step) % VIEWS
	show(buf, vim.api.nvim_buf_get_name(buf))
end

---@param path string
local function open_in_blender(path)
	local exe = blender()
	if not exe then
		return vim.notify("Blender is not installed", vim.log.levels.WARN)
	end
	local import = ("import bpy; bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=%q)")
		:format(path)
	vim.system({ exe, "--python-expr", import }, { detach = true })
end

---@param buf integer
local function attach_model(buf)
	local path = vim.api.nvim_buf_get_name(buf)
	vim.bo[buf].buftype = "nowrite" -- the buffer only holds a status line; never write it over the model
	vim.bo[buf].swapfile = false
	vim.bo[buf].undolevels = -1

	local function map(lhs, fn, desc)
		vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
	end
	map("l", function()
		turn(buf, 1)
	end, "Model: next angle")
	map("h", function()
		turn(buf, -1)
	end, "Model: previous angle")
	map("o", function()
		open_in_blender(path)
	end, "Model: open in Blender")
	map("R", function()
		local dir = cache_dir(path)
		if dir and not jobs[dir] then
			vim.fn.delete(dir, "rf")
		end
		show(buf, path)
	end, "Model: render again")

	show(buf, path)
end

---Telescope `preview.filetype_hook`: draws images and models in the preview
---window. Returns false to stop Telescope reading the file as text.
---@param filepath string
---@param bufnr integer
---@return boolean
function M.telescope_hook(filepath, bufnr)
	if require("snacks").image.supports_file(filepath) then
		draw(bufnr, filepath)
		return false
	end
	if M.is_model(filepath) then
		message(bufnr, { "Rendering " .. vim.fn.fnamemodify(filepath, ":t") .. " with Blender..." })
		M.view(filepath, 0, function(file, err)
			if not file then
				return message(bufnr, { err })
			end
			draw(bufnr, file)
		end)
		return false
	end
	return true
end

function M.setup()
	local group = vim.api.nvim_create_augroup("EngineMedia", { clear = true })
	vim.api.nvim_create_autocmd("BufReadCmd", {
		group = group,
		-- Also matches .GLB on macOS, where file patterns ignore case.
		pattern = { "*.glb", "*.gltf" },
		callback = function(ev)
			attach_model(ev.buf)
		end,
	})

	-- Start rendering the model under the cursor in nvim-tree, after a short
	-- pause so scrolling past a folder of models does not start them all.
	local timer = assert(vim.uv.new_timer())
	vim.api.nvim_create_autocmd("CursorMoved", {
		group = group,
		callback = function(ev)
			if vim.bo[ev.buf].filetype ~= "NvimTree" then
				return
			end
			timer:stop()
			timer:start(
				150,
				0,
				vim.schedule_wrap(function()
					local ok, node = pcall(require("nvim-tree.api").tree.get_node_under_cursor)
					if ok and node and node.type == "file" and node.absolute_path then
						M.prefetch(node.absolute_path)
					end
				end)
			)
		end,
	})
end

return M
