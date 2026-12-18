local setmap = vim.keymap.set
local api = vim.api

-------------------------
--- MCP: project root ---
-------------------------
-- Markers that identify a project root, highest priority first. The VCS ones
-- are listed first, so a stray `package.json` further down never wins over the
-- repository root.
local root_markers = {
    '.git', '.hg', '.svn', '.jj',
    'Cargo.toml', 'go.mod', 'pyproject.toml', 'package.json',
    'DESCRIPTION', 'Makefile',
}

-- Tools on @modelcontextprotocol/server-filesystem that write to disk.
local mcp_mutating = {
    'write_file', 'edit_file', 'append_file', 'move_file',
    'copy_file', 'create_directory', 'delete_file', 'delete_directory',
}

local home = vim.fs.normalize(vim.fn.expand('~'))
local notified = {}

local function notify(msg, level)
    vim.notify('[CodeCompanion] ' .. msg, level or vim.log.levels.WARN,
        { title = 'CodeCompanion' })
end

---The project root that contains `dir`, or `dir` itself when no marker is found
---@param dir string
---@return string
local function project_root(dir)
    dir = vim.fs.normalize(dir):gsub('[/\\]+$', '')
    return (vim.fs.normalize(vim.fs.root(dir, root_markers) or dir):gsub('[/\\]+$', ''))
end

---`$HOME` and `/` are never served as a project root: a dotfiles repo at
---`$HOME` would hand the filesystem server every dotfile, and in auto mode its
---read tools run without asking
---@param dir string
---@return string
local function safe_root(dir)
    dir = vim.fs.normalize(dir):gsub('[/\\]+$', '')

    local root = project_root(dir)
    if root ~= home and root ~= '/' then
        return root
    end

    if not notified.root then
        notified.root = true
        notify(('`%s` is the project root of `%s`, which is too broad to serve; using `%s` instead')
            :format(root, dir, dir))
    end
    return dir
end

---The root the `project` server is serving
---@type string?
local served_root

---Deferred config, read the first time the server is needed, so the root is the
---one of the first chat rather than of `setup()`. CodeCompanion memoizes it:
---one `npx` process serves the session, until `mcp.restart_servers()` re-resolves
---it (see `:CodeCompanionMCPProject`)
---@return table
local function project_server()
    local root = safe_root(vim.fn.getcwd())

    served_root = root
    return {
        cmd = { 'npx', '-y', '@modelcontextprotocol/server-filesystem', root },
        tool_defaults = { require_approval_before = true },
    }
end

---Always ask before a server's write tools run.
---
---Auto mode only honours `protect`; `require_approval_before` alone lets the
---approvals cache short-circuit. `protect` is read from the global tools table,
---so every mutating tool needs a shadow entry. `enabled = false` keeps them out
---of `@` completion until the server reports its tools.
---@param server string
---@return table<string, table>
local function protect_mcp_writes(server)
    local shadows = {}

    for _, tool in ipairs(mcp_mutating) do
        shadows[server .. '_' .. tool] = {
            enabled = false,
            opts = { protect = true },
        }
    end

    return shadows
end

---Move a chat's `mcp:project` group over to the restarted server
---@param chat table A CodeCompanion chat
---@return nil
local function reattach_project_tools(chat)
    ---@diagnostic disable: undefined-field
    local group = require('codecompanion.mcp').tool_prefix() .. 'project'
    if not chat.tool_registry.groups[group] then
        return
    end

    -- `remove_group` drops the stale tool configs, whose closures still hold the
    -- client that was just stopped
    chat.tool_registry:remove_group(group)
    chat.tools:refresh({ adapter = chat.adapter })
    chat.tool_registry:add(group, { config = chat.tools.tools_config })
    ---@diagnostic enable: undefined-field
end

---Serve the project root of the current cwd. The server is memoized for the
---session, so moving to another project needs this to pick it up
---@return nil
local function serve_current_project()
    local desired = safe_root(vim.fn.getcwd())
    if served_root == desired then
        return notify(('already serving `%s`'):format(desired), vim.log.levels.INFO)
    end

    local mcp = require('codecompanion.mcp')
    -- Clears the memoized config, so `project_server()` runs again
    mcp.restart_servers()
    vim.wait(20000, function()
        local status = mcp.get_status().project
        return status and status.ready and status.tool_count > 0
    end, 100)

    ---@diagnostic disable-next-line: undefined-field
    for _, bufnr in ipairs(_G.codecompanion_buffers or {}) do
        local chat = require('codecompanion').buf_get_chat(bufnr)
        if chat and chat.tool_registry then
            reattach_project_tools(chat)
        end
    end

    notify(('MCP server `project` now serving `%s`'):format(served_root), vim.log.levels.INFO)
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
                -- `protect` has to sit in the tools table itself, not in a server's
                -- `tool_defaults`, or auto mode skips it
                tools = vim.tbl_deep_extend('force', protect_mcp_writes('project'), {
                    opts = {
                        approval_mode = 'auto', -- 'ask' | 'auto' | 'yolo'
                        default_tools = {
                            'files', 'agent', -- tools groups
                            'fetch_webpage', 'web_search', 'memory', -- 'search_help',
                            -- MCP servers are attached through
                            -- `mcp.opts.default_servers`, not here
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
                }),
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
        mcp = {
            servers = {
                -- Whichever project root the first chat opens in, found by walking
                -- up from the cwd for `root_markers`
                project = project_server,
            },
            opts = {
                -- Only servers listed here start automatically and get their tools
                -- added to every new chat buffer
                default_servers = { 'project' },
                timeout = 60000,
            },
        },
        extensions = {
            mcphub = {
                callback = 'mcphub.extensions.codecompanion',
                opts = {
                    make_vars = true,
                    make_slash_commands = true,
                    show_result_in_chat = true,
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

    -- Re-resolve the `project` server for the current cwd. The deferred MCP config
    -- is memoized for the session, so `cd` into another project needs this (or a
    -- fresh Neovim) to pick it up
    api.nvim_create_user_command('CodeCompanionMCPProject', function()
        serve_current_project()
    end, { desc = 'CodeCompanion: serve the current project root over MCP' })

    -- A chat created after `cd`-ing into another project would otherwise inherit
    -- the previous root, so check on every new chat
    api.nvim_create_autocmd('User', {
        pattern = 'CodeCompanionChatCreated',
        group = api.nvim_create_augroup('codecompanion.mcp.project', { clear = true }),
        callback = function()
            vim.schedule(function()
                if served_root and served_root ~= safe_root(vim.fn.getcwd()) then
                    serve_current_project()
                end
            end)
        end,
    })

    -- Expand 'cc' into 'CodeCompanion' in the command line
    vim.cmd([[cab cc CodeCompanion]])
end

-----------------------------
--- mcphub (MCP servers UI) --
-----------------------------
local mcphub_setup = function()
    require('mcphub').setup({
        config = vim.fn.expand('~/.config/mcphub/servers.json'),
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