-- Scrollbar with cursor, diagnostics, search and git marks.
--
-- satellite maps a buffer row to a scrollbar row with
--   (winheight - 1) * lines_before_row / (line_count - 1)
-- In a one-line-tall window over a two-line buffer (a squeezed split, such
-- as the Flutter log or a terminal next to Device Hub) that is 0 / 0 = NaN.
-- The NaN ends up as an extmark id and every cursor move raises
-- "Invalid 'id': Number is not integral". Clamp those results to row 0.

local function is_nan(x)
	return x ~= x
end

return {
	"lewis6991/satellite.nvim",
	opts = {},
	config = function(_, opts)
		local util = require("satellite.util")

		local row_to_barpos = util.row_to_barpos
		util.row_to_barpos = function(winid, row)
			local pos, frac = row_to_barpos(winid, row)
			if is_nan(pos) or is_nan(frac) then
				return 0, 0
			end
			return pos, frac
		end

		local height_to_virtual = util.height_to_virtual
		util.height_to_virtual = function(winid, row, row2)
			local height = height_to_virtual(winid, row, row2)
			if is_nan(height) then
				return 1
			end
			return height
		end

		require("satellite").setup(opts)
	end,
}
