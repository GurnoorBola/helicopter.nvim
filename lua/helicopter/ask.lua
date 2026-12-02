local M = {}

local Utils = require("helicopter.utils")
local Json = require("helicopter.json")
local SessionManager = require("helicopter.session_manager")
local Ui = require("helicopter.ui")
local Config = require("helicopter.config")

-- TODO: update this to build better prompts
local function build_context(opts)
	local lines = Utils.get_lines(opts.line1, opts.line2)
	local flattened_lines = Utils.flatten_str_arr(lines)
	local json_prompt = {}
	json_prompt["filename"] = vim.api.nvim_buf_get_name(0)
	json_prompt["line_range"] = opts.line1 .. "-" .. opts.line2
	json_prompt["context"] = flattened_lines
	local str_prompt = Json.encode(json_prompt)
	return str_prompt
end

local id = 1
function M.ask(opts)
	local active_session = SessionManager.get_active_session()
	if active_session and Ui.is_chat_open(active_session) then
		Ui.chat_hide()
		return
	end

	if active_session == nil or (#opts.fargs == 2 and opts.fargs[2] == "new") then
		local session_name = "ask_sess#" .. id
		id = id + 1

		local managed_session = SessionManager.new_session(
			session_name,
			os.getenv("PWD") or io.popen("cd"):read(),
			function()
				Ui.notify("new session: " .. session_name, "HelicopterStandard")
			end
		)

		if Config.default_ask_model then
			managed_session:set_config_option(Config.default_ask_model.id, Config.default_ask_model.value, function()
				Ui.notify("using model " .. Config.default_ask_model.value, "HelicopterStandard")
			end)
		else
			managed_session:set_config_option(Config.default_model.id, Config.default_model.value, function()
				Ui.notify("using model " .. Config.default_model.value, "HelicopterStandard")
			end)
			managed_session:set_config_option(Config.default_agent.id, Config.default_agent.value, function()
				Ui.notify("Agent: " .. Config.default_agent.value, "HelicopterStandard")
			end)
		end

		active_session = SessionManager.set_active_session(session_name)
	end

	local context
	if opts.range == 2 then
		context = build_context(opts)
	end

	Ui.chat_open(active_session)

	if opts.range == 2 then
		Ui.chat_append_input_text({ context })
	end
end

return M
