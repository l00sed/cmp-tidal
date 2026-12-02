local utils = require("cmp_tidal.utils")
local cmp = require("cmp")
local scan = require("plenary.scandir")

local source = {}

local default_option = { dirt_samples = utils.get_dirt_samples_path() }

local audio_patterns = { "%.wav$", "%.WAV$", "%.flac$", "%.FLAC$", "%.aiff$", "%.AIFF$" }

source.is_available = function()
	return vim.bo.filetype == "tidal" or vim.bo.filetype == "haskell"
end

source.new = function()
	return setmetatable({}, { __index = source })
end

source.get_trigger_characters = function()
	return { ":" }
end

-- Match `name` or `name:N` so cmp keeps filtering after the colon
source.get_keyword_pattern = function()
	return [[\k\+\(:\d*\)\?]]
end

source._validate_options = function(_, params)
	local opts = vim.tbl_deep_extend("keep", params.option, default_option)
	vim.validate({ dirt_samples = { opts.dirt_samples, "string" } })
	return opts
end

-- SuperDirt indexes files 0-based in sorted filename order
local function scan_samples(folder, callback)
	scan.scan_dir_async(folder, {
		depth = 1,
		search_pattern = audio_patterns,
		on_exit = function(files)
			table.sort(files)
			callback(files)
		end,
	})
end

local function complete_files(dirt_samples, folder_name, callback)
	local folder = dirt_samples .. "/" .. folder_name
	if vim.fn.isdirectory(folder) == 0 then
		return callback({ items = {}, isIncomplete = true })
	end

	scan_samples(folder, function(files)
		local items = {}
		for i, file in ipairs(files) do
			local file_name = file:match("^.+/(.+)$")
			local label = string.format("%s:%d", folder_name, i - 1)
			table.insert(items, {
				label = label,
				filterText = label,
				sortText = string.format("%06d", i),
				kind = cmp.lsp.CompletionItemKind.File,
				labelDetails = { description = file_name },
				documentation = { kind = "markdown", value = string.format("`%s`", file) },
			})
		end
		callback({ items = items, isIncomplete = false })
	end)
end

source.complete = function(self, params, callback)
	local dirt_samples = self:_validate_options(params).dirt_samples

	local before = params.context.cursor_before_line
	local folder_name = before:match("([%w_%-]+):%d*$")
	if folder_name then
		return complete_files(dirt_samples, folder_name, callback)
	end

	scan.scan_dir_async(dirt_samples, {
		depth = 1,
		only_dirs = true,
		on_exit = function(folders)
			local items = {}
			for _, folder in ipairs(folders) do
				local name = folder:match("^.+/(.+)$")
				table.insert(items, { label = name, kind = cmp.lsp.CompletionItemKind.Folder, path = folder })
			end
			callback({ items = items, isIncomplete = true })
		end,
	})
end

-- List files of selected folder in documentation
source.resolve = function(_, completion_item, callback)
	if not completion_item.path then
		return callback(completion_item)
	end

	scan_samples(completion_item.path, function(files)
		local lines = {}
		for i, file in ipairs(files) do
			table.insert(lines, string.format("**:%d ::** %s", i - 1, file:match("^.+/(.+)$")))
		end
		completion_item.documentation = {
			kind = "markdown",
			value = string.format("**Samples**: %d\n\n%s", #files, table.concat(lines, "\n")),
		}
		callback(completion_item)
	end)
end

return source
