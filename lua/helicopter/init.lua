-- Select a part of the codebase and ask a question about it
-- Should store the selected text and open a prompt for the user's query
-- Should store in a table
local M = {}

M.enabled = false

local Config = require("helicopter.config")

function M.setup(opts)
	opts = opts or {}
	Config = setmetatable(opts, { __index = Config })
end

function M.enable_plugin()
	if M.enabled then
		return
	end

	local Servers = require("helicopter.servers")
	local Ui = require("helicopter.ui")

	M.ask = require("helicopter.ask")

	M.session_manager = require("helicopter.session_manager")

	Ui.show_notifications()

	M.session_manager.load_project()

	local server = Servers.start_server(Config.default_server)

	local client_title = Config.initialize_request.clientInfo.title
	local client_version = Config.initialize_request.clientInfo.version
	Ui.notify({
		{ str = "(" .. client_version .. ") ", status = "HelicopterMuted" },
		{ str = client_title, status = "HelicopterInfo" },
	})

	Ui.notify({
		{ str = " Initializing agent", status = "HelicopterHint" },
		{ str = "...", status = "HelicopterMuted" },
	})
	server:initialize(function(json_response)
		if json_response then
			Ui.notify(" Agent initialized!", "HelicopterSuccess")
			if json_response.agentInfo then
				local agent_title = json_response.agentInfo.title or json_response.agentInfo.name
				local agent_version = json_response.agentInfo.version
				Ui.notify({
					{ str = "(" .. agent_version .. ") ", status = "HelicopterMuted" },
					{ str = agent_title, status = "HelicopterInfo" },
				})
			end
			M.enabled = true
		else
			Ui.notify("Failed to initalize. Stopping server...", "HelicopterError")
			server:stop()
		end
	end)
end

function M.disable_plugin()
	local Ui = require("helicopter.ui")
	local Servers = require("helicopter.servers")
	Servers.stop_server()
	require("helicopter.session_manager").cleanup()
	Ui.cleanup_chats()

	Ui.notify("Disabled plugin... Goodbye", "HelicopterHint")
	vim.defer_fn(function()
		Ui.cleanup_notifications()
	end, Config.notification_len * 1000)

	M.enabled = false
end

return M
