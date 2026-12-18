local M = {}

local Agent = require("helicopter.agent")
local Config = require("helicopter.config")

---@type table<string, Server>
M._servers = {}

---@param agent string
---@return Server
function M.start_server(agent)
	local cmd = Config.server_cmds[agent]
	if not cmd then
		error("Error: failed to start server; no command configured for agent " .. agent)
	end
	local server = Agent.Server:new(cmd)
	server:start()
	---@private
	M._active = {
		server = server,
		agent_name = agent,
	}
	---@private
	M._servers[agent] = server
	return server
end

--- stops server started with specified command
--- stops active server if unspecified
---@param agent? string
function M.stop_server(agent)
	if not agent then
		if not M._active then
			return
		end
		local agent_name = M._active.agent_name
		local server = M._servers[agent_name]
		server:stop()
		M._servers[agent_name] = nil
		M._active = nil
		return
	end
	local server = M._servers[agent]
	if server then
		server:stop()
		M._servers[agent] = nil
		if server == M._active then
			M._active = nil
		end
	end
end

---@param agent? string
---@return Server, string
function M.get_server(agent)
	if agent then
		return M._servers[agent], agent
	end
	if not M._active then
		error("Error: Failed to get server; no server started")
	end
	return M._active.server, M._active.agent_name
end

return M
