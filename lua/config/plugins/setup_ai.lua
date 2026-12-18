local setmap = vim.keymap.set
local api = vim.api

---------------------------
--- MCP: hub native tools ---
---------------------------
-- MCP servers come from `mcphub` (`native_servers` and
-- `~/.config/mcphub/servers.json`) and reach CodeCompanion through the `mcphub`
-- extension as `<server>__<tool>`.
--
-- Two adjustments are re-applied after every registration, because the
-- extension rebuilds its dynamic entries on `servers_updated` /
-- `tool_list_changed` and drops both `opts` and `enabled` when it does:
--
--   * mutating tools get `opts.protect`; auto mode otherwise approves any MCP
--     tool without asking (`tools/approvals.lua:88`);
--   * redundant disk/shell tools are disabled, mirroring mcphub's own ACP
--     preset (`bridge/protocol.lua`), since CodeCompanion's `files`/`agent`
--     groups already cover reads, writes, search and shell access.

-- `neovim` tools that must ask before touching the disk or running code
local mcp_mutating = {
    'write_file', 'edit_file', 'move_item', 'delete_items',
    'execute_lua', 'execute_command',
}

-- Duplicates of CodeCompanion's own tools. `edit_file` (SEARCH/REPLACE with an
-- interactive accept/reject session) stays as the one MCP write path
local mcp_hidden = {
    'neovim__execute_lua',
    'neovim__execute_command',
    'neovim__read_file',
    'neovim__read_multiple_files',
    'neovim__write_file',
    'neovim__find_files',
    'neovim__list_directory',
    'neovim__move_item',
    'neovim__delete_items',
}

---Re-apply `protect` and the hidden-tool list to the dynamic MCP tools
---
---The extension rebuilds its entries on every `servers_updated`, which drops
---`opts` and `enabled`, so this has to run after each registration rather than
---once at setup time
---@return nil
local function sync_mcp_tools()
    local ok, cfg = pcall(require, 'codecompanion.config')
    if not ok then
        return
    end

    local chat = cfg.interactions and cfg.interactions.chat
    local tools = chat and chat.tools
    if type(tools) ~= 'table' then
        return
    end

    for _, tool in ipairs(mcp_mutating) do
        local entry = tools['neovim__' .. tool]
        if entry then
            entry.opts = vim.tbl_extend('force', entry.opts or {}, { protect = true })
        end
    end

    for _, name in ipairs(mcp_hidden) do
        if tools[name] then
            tools[name].enabled = false
        end
    end
end


-----------------------------------
--- CodeCompanion + its adapters ---
-----------------------------------
local codecompanion_setup = function()
    require('codecompanion').setup({
        opts = {
            language = 'Chinese',
        },
        adapters = {
            http = {
                -- A generic OpenAI compatible endpoint: `openai_compatible` is only
                -- an example adapter, so it needs the handlers it's missing
                qwen = function()
                    return require('codecompanion.adapters').extend('openai_compatible', {
                        formatted_name = 'QWEN',
                        -- `openai_compatible` has no `form_structured_output` handler,
                        -- and the LLM judge needs one
                        opts = { can_form_structured_outputs = true },
                        handlers = {
                            ---`schema` is nil for every request that isn't asking for
                            ---structured output, so this has to bail out early
                            form_structured_output = function(self, schema)
                                if not schema or not (self.opts and self.opts.can_form_structured_outputs) then
                                    return nil
                                end
                                return require('codecompanion.adapters.utils.structured_outputs').to_openai(schema)
                            end,
                        },
                        env = {
                            url = 'https://maas.qianwenaiapi.com/compatible-mode/v1',
                            chat_url = '/chat/completions',
                            models_endpoint = '/models',
                            api_key = 'QWEN_API_KEY',
                        },
                        schema = {
                            model = {
                                -- default = 'deepseek-v4-pro-0813',
                                default = 'deepseek-v4.1-flash',
                                -- choices = { 'qwen3.7-plus', 'deepseek-v4.1-flash-1017' },
                            },
                        },
                    })
                end,
            },
            -- http = {
            --     deepseek = function()
            --         return require('codecompanion.adapters').extend('deepseek', {
            --             env = { api_key = 'DEEPSEEK_API_KEY' },
            --             schema = {
            --                 model = { default = 'deepseek-flash' }, -- or deepseek-v4-pro
            --                 ['thinking.type'] = { default = 'disabled' },  -- enabled
            --                 reasoning_effort = { default = 'high' },  -- high | max
            --             },
            --         })
            --     end,
            -- },
        },
        interactions = {
            chat = {
                adapter = 'qwen',
                opts = { completion_provider = 'blink' },
                tools = {
                    opts = {
                        approval_mode = 'auto', -- 'ask' | 'auto' | 'yolo'
                        default_tools = {
                            'files', 'agent', -- tools groups
                            'fetch_webpage', 'web_search', 'memory', -- 'search_help',
                            -- MCP tools come from the `mcphub` extension
                        },
                    },
                    ['run_command'] = {
                        opts = {
                            permissions = {
                                always_allow = {
                                    'git status', 'git log', 'git show', 'git rev-parse', 'git diff',
                                    'ls', 'pwd', 'cd', 'cat', 'head', 'tail', 'wc', 'file',
                                    'stat', 'du', 'which', 'type', 'tree',
                                    'make test',
                                },
                            },
                            -- judge whether a command is unsafe before asking
                            judge = true,
                        },
                    },
                },
            },
            inline = { adapter = 'qwen' },
            background = {
                adapter = 'qwen', -- default is copilot
                -- The judge borrows `interactions.background.adapter` unless given
                -- one of its own
                gates = {
                    judge = {
                        adapter = { name = 'qwen', model = 'deepseek-v4.1-flash' },
                    },
                },
            },
        },
        extensions = {
            mcphub = {
                callback = 'mcphub.extensions.codecompanion',
                opts = {
                    make_vars = true,
                    make_slash_commands = true,
                    show_result_in_chat = true,
                    -- `show_server_tools_in_chat = true` keeps the individual
                    -- `neovim__*` tools visible in `@` completion
                },
            },
        },
    })

    -- setmap({ 'n', 'v' }, '<C-a>', '<cmd>CodeCompanionActions<cr>', {
    --     noremap = true, silent = true, desc = 'CodeCompanion code action'
    -- })
    setmap({ 'n', 'v' }, [[\a]], '<Cmd>CodeCompanionChat Toggle<CR>', {
        noremap = true, silent = true, desc = 'Toggle CodeCompanion chat'
    })
    setmap('v', 'ga', '<Cmd>CodeCompanionChat Add<CR>', {
        noremap = true, silent = true, desc = 'Send selection to CodeCompanion chat'
    })
    setmap({ 'n', 'v' }, '<F2>', ":'<,'>CodeCompanion<CR>", {
        noremap = true, silent = false, desc = 'Show CodeCompanion inline prompt'
    })

    -- The hub registers the native tools asynchronously, so sync `protect` and
    -- the hidden list as soon as they appear. Subscribing *after* the `mcphub`
    -- extension's own setup matters: it registers its dynamic tools on these
    -- events, and its listener must run before ours re-applies the settings
    vim.schedule(sync_mcp_tools)
    vim.defer_fn(sync_mcp_tools, 3000)
    local ok_mcphub, mcphub = pcall(require, 'mcphub')
    if ok_mcphub and type(mcphub.on) == 'function' then
        mcphub.on(
            { 'servers_updated', 'tool_list_changed' },
            vim.schedule_wrap(sync_mcp_tools)
        )
    end

    -- Expand 'cc' into 'CodeCompanion' in the command line
    vim.cmd([[cab cc CodeCompanion]])
end

-----------------------------
--- mcphub (MCP servers UI) --
-----------------------------
local mcphub_setup = function()
    require('mcphub').setup({
        config = vim.fn.expand('~/.config/mcphub/servers.json'),  -- global servers
        port = 37373,
        use_bundled_binary = true, -- use mcphub installed by bundled_build.lua
        workspace = {
            enabled = true,
            look_for = { '.mcphub/servers.json', '.vscode/mcp.json', '.cursor/mcp.json' },
            reload_on_dir_changed = true,
        },
    })
end

return {
    codecompanion = codecompanion_setup,
    mcphub = mcphub_setup,
}
