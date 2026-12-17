-- Ask a question in chat
-- vim.api.nvim_create_user_command("Ask", require("helicopter").ask.ask, { nargs = "?", range = true })

--
-- vim.api.nvim_create_user_command("AgentHealth", agent.check_health, {})

local function handle_command(opts)
	local Helicopter = require("helicopter")
	if #opts.fargs == 0 then
		if Helicopter.enabled then
			Helicopter.disable_plugin()
		else
			Helicopter.enable_plugin()
		end
		return
	end

	Helicopter.enable_plugin()

	if opts.fargs[1] == "Ask" then
		Helicopter.ask.ask(opts)
	elseif opts.fargs[1] == "Session" then
		Helicopter.session_manager.session(opts)
	elseif opts.fargs[1] == "Agent" then
		-- TODO: low priority
	elseif opts.fargs[1] == "Project" then
		Helicopter.session_manager.project(opts)
		-- delegate to some handler which handles project create, project delete
	end
end

-- Utilize helicopter's functionality through a single command
vim.api.nvim_create_user_command("Helicopter", handle_command, { nargs = "*", range = true })
