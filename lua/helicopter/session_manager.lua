local Servers = require("helicopter.servers")
local Session = require("helicopter.agent").Session
local Utils = require("helicopter.utils")
local M = {}

-- Managed Sessions are an abstraction for sessions that provide convenience features such as storing chat history
-- unloading stale session history from memory, handling presistance, etc
-- Prefer managed sessions over raw sessions for most use cases

---@class ManagedSession
---@field name string
---@field cwd string
---@field history table
---@field action_queue ActionQueue
---@field busy boolean
---@field stale boolean
---@field session_config table[]
---@field package session Session
---@field package update_callbacks UpdateInfo[]
local ManagedSession = {}

---@package
---@param name string
---@param cwd string
---@param callback? Callback
---@return ManagedSession
function ManagedSession:new(name, cwd, callback)
	local new_session_data = {
		name = name,
		cwd = cwd,
		history = {},
		busy = false,
		action_queue = Utils.ActionQueue:new(),
		stale = false,
		session_config = {},
		update_callbacks = {},
	}
	local server = Servers.get_server()
	local session = server:new_session({
		cwd = cwd,
		mcpServers = {
			-- TODO: configure mcp servers to give new sessions
		},
	}, function(json_response)
		new_session_data.session_config = json_response.configOptions
		if callback then
			callback(json_response)
		end
	end)
	new_session_data.session = session

	setmetatable(new_session_data, { __index = self })
	new_session_data.update_callbacks = new_session_data:on_update(function(json_response)
		new_session_data:handle_update(json_response)
	end)
	return new_session_data
end

---@package
---@param session_update JsonObject
function ManagedSession:handle_update(session_update)
	-- TODO: coalesce message chunks and other updates
	-- clean up formatting instead of insering SessionUpdate directly

	table.insert(self.history, session_update)
	-- print(self.history[#self.history].sessionUpdate)
end

---@class UpdateInfo
---@field update_type UpdateType
---@field id number

---@param update_type UpdateType
---@param callback Callback
---@return UpdateInfo
function ManagedSession:on_update_type(update_type, callback)
	local id = self.session:on_session_update(update_type, callback)
	local update_info = { update_type = update_type, id = id }
	return update_info
end

---@param callback Callback
---@return UpdateInfo[]
function ManagedSession:on_update(callback)
	local update_info_list = {}
	for _, update_type in pairs(Session.UpdateType) do
		local update_info = self:on_update_type(update_type, callback)
		table.insert(update_info_list, update_info)
	end
	return update_info_list
end

---@param update_info UpdateInfo
function ManagedSession:del_update_callback(update_info)
	return self.session:del_update_callback(update_info.update_type, update_info.id)
end

---@param update_info_list UpdateInfo[]
function ManagedSession:del_update_callbacks(update_info_list)
	for _, update_info in ipairs(update_info_list) do
		self:del_update_callback(update_info)
	end
end

---@param id string
---@param value boolean|string
---@param callback? Callback
function ManagedSession:set_config_option(id, value, callback)
	self.session:set_config_option(id, value, function(json_response)
		self.session_config = json_response.configOptions
		if callback then
			callback(json_response)
		end
	end)
end

function ManagedSession:cancel()
	self.session:cancel()
end

-- TODO:

---@class ResourceLink
---@field name string
---@field uri string

---@class Prompt
---@field text? string
---@field resource_link? ResourceLink

---@param prompts Prompt[]
---@param callback? Callback
---@param on_send? Callable
---@return ManagedSession
function ManagedSession:prompt(prompts, callback, on_send)
	local action = {}
	action.content_blocks = {}
	for _, prompt in ipairs(prompts) do
		local cb = {}
		if prompt.text then
			cb.type = "text"
			cb.text = prompt.text
		elseif prompt.resource_link then
			cb.type = "resource_link"
			cb.name = prompt.resource_link.name
			cb.uri = prompt.resource_link.uri
		else
			error("session_manager: cannot send prompt; unrecoginzed prompt type")
		end
		table.insert(action.content_blocks, cb)
	end
	setmetatable(action, {
		__call = function()
			if on_send then
				on_send()
			end
			self.session:prompt(action.content_blocks, function(json_response)
				if callback then
					callback(json_response)
				end
				self.action_queue:epilogue()
			end)
		end,
	})

	self.action_queue:enqueue(action)

	return self
end

---@return JsonObject[]
function ManagedSession:get_queue()
	local res = {}
	for functor in self.action_queue:iter() do
		table.insert(res, functor.content_blocks)
	end
	return res
end

local session_map = {}

---The session that the user is currently directly interacting with
---@type ManagedSession|nil
local active_session = nil

---Creates a new managed session
---@param name string
---@param cwd string
---@param callback? Callback
---@return ManagedSession
function M.new_session(name, cwd, callback)
	local session_data = ManagedSession:new(name, cwd, callback)
	session_map[name] = session_data
	return session_data
end

---@return ManagedSession|nil
function M.get_active_session()
	return active_session
end

---@param name string
function M.set_active_session(name)
	local managed_session = M.get_managed_session(name)
	active_session = managed_session
	return active_session
end

---@param name string
---@return boolean
function M.managed_session_exists(name)
	if session_map[name] then
		return true
	end
	return false
end

---@param name string
---@return ManagedSession
function M.get_managed_session(name)
	if not session_map[name] then
		error("session_manager: session " .. name .. " not found")
	end
	return session_map[name]
end

function M.del_managed_session(name)
	local managed_session = M.get_managed_session(name)
	managed_session:del_update_callbacks(managed_session.update_callbacks)
	session_map[name] = nil
end

function M.cleanup()
	for name, _ in pairs(session_map) do
		M.del_managed_session(name)
	end
	active_session = nil
end

local dummy_id = 0
-- TODO: handle session commands for the current server
function M.session(opts)
	local command = opts.fargs[2]
	if command == "new" then
		local name, cwd = opts.fargs[3], opts.fargs[4]
		if not name then
			name = "default_session#" .. dummy_id
			dummy_id = dummy_id + 1
		end
		if not cwd then
			cwd = os.getenv("PWD") or io.popen("cd"):read()
		end
		M.new_session(name, cwd, function()
			print("created session: " .. name)
		end)
		M.set_active_session(name)
		return
	end
	if command == "active" then
		if not active_session then
			print("no active session")
		else
			print("active session: " .. active_session.name)
		end
		return
	end
	if not active_session then
		print("no active session")
		return
	end
	if command == "set" then
		local name = opts.fargs[3]
		if not M.managed_session_exists(name) then
			print("invalid session name")
		else
			M.set_active_session(name)
			print("set active session: " .. name)
		end
		return
	end
	if command == "list" then
		for name, session in pairs(session_map) do
			if session == active_session then
				print("*" .. name)
			else
				print(name)
			end
		end
		return
	end
	--- TODO: this command parsing is pretty trash but it works for now so whatever
	if command == "queue" then
		local subcommand = opts.fargs[3]
		if subcommand == "pause" then
			active_session.action_queue:pause()
		elseif subcommand == "resume" then
			active_session.action_queue:resume()
		elseif subcommand == "remove" then
			local index = tonumber(opts.fargs[4])
			if not index then
				print("invalid arguments to delete")
				return
			end
			active_session.action_queue:remove(index)
		elseif subcommand == "move" then
			local index = tonumber(opts.fargs[4])
			local target = tonumber(opts.fargs[5])
			if not index or not target then
				print("invalid arguments to move")
				return
			end
			active_session.action_queue:move(index, target)
		else
			-- Print all prompts
			print("queue: ")
			local index = 0
			for action in active_session.action_queue:iter() do
				for _, prompt in ipairs(action.content_blocks) do
					if prompt.type == "text" then
						print(tostring(index) .. ": " .. prompt.text)
						index = index + 1
					end
				end
			end
		end
		return
	end
	if command == "cancel" then
		-- stops agent turn
		active_session:cancel()
	end
end

return M
