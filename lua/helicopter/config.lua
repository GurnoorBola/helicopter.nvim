local M = {}

-- The default configuration for Helicopter
-- use opts to override

-- TODO: this can change based on model so this hardcoded trash is temporary
-- will come up with a better way to set up based on the agent provider

M.agent_data_dir = "~/.helicopter"

M.default_server = "opencode"

M.server_cmds = {
	opencode = { "opencode", "acp" },
}

M.agent_writable_dir = { "~/.local", "~/.cache", "/tmp", "~/.opencode" }
M.agent_writable_file = { "/dev/null" }

M.notification_len = 3

M.initialize_request = {
	protocolVersion = 1,
	clientCapabilities = {
		fs = {
			readTextFile = true,
			writeTextFile = true,
		},
		terminal = true,
	},
	clientInfo = {
		name = "helicopter-nvim",
		title = "Helicopter.nvim",
		version = "1.0.0",
	},
}

M.default_model = { id = "model", value = "opencode/deepseek-v4.1-flash-free" }
M.default_agent = { id = "mode", value = "ask" }

M.default_ask_model = nil

M.default_act_model = nil

M.default_helicopter_model = nil

return M
