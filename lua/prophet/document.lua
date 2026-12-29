-- Offsets are one-based bytes with exclusive ends. Neovim rows and columns
-- are zero-based byte positions, even when a line contains multibyte text.
local M = {}
local Document = {}
Document.__index = Document

function M.new(text)
	local starts = { 1 }
	for pos in text:gmatch("\n()") do
		starts[#starts + 1] = pos
	end
	return setmetatable({ text = text, starts = starts }, Document)
end

function Document:position(offset)
	local lo, hi = 1, #self.starts
	while lo < hi do
		local mid = math.ceil((lo + hi) / 2)
		if self.starts[mid] <= offset then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return lo - 1, offset - self.starts[lo]
end

function Document:cursor()
	local pos = vim.api.nvim_win_get_cursor(0)
	return self.starts[pos[1]] + pos[2]
end

return M
