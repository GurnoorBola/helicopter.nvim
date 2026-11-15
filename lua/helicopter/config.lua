local M = {}

-- The default configuration for Helicopter
-- use opts to override

-- M.agent_start_cmd = { "opencode", "acp" }
M.agent_start_cmd = { "opencode", "acp" }

-- TODO: this can change based on model so this hardcoded trash is temporary

M.agent_data_dir = ".helicopter"

M.agent_writable = { ".local", ".cache", ".config", "/dev", "/tmp", ".opencode" }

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

M.default_model = { id = "model", value = "opencode/glm-5.3-flash-free" }

M.default_ask_model = nil

M.default_act_model = nil

M.default_helicopter_model = nil

return M
