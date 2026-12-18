local setmap = vim.keymap.set

local function is_subpath(path, parent)
    path = vim.fs.normalize(path)
    parent = vim.fs.normalize(parent)

    return path == parent
        or vim.startswith(path, parent .. '/')
end

local function get_nvim_libraries(workspace)
    local libraries = {}

    local function add(path)
        path = vim.fs.normalize(path)

        if not vim.tbl_contains(libraries, path) then
            table.insert(libraries, path)
        end
    end

    -- Neovim's own runtime
    add(vim.env.VIMRUNTIME)

    -- Neovim configuration
    local config = vim.fn.stdpath('config')
    if is_subpath(workspace, config) then
        add(config)
    end

    -- Runtimepath that workspace belongs to
    for _, runtime in ipairs(vim.split(vim.o.runtimepath, ',', {
        trimempty = true,
    })) do
        if is_subpath(workspace, runtime) then
            add(runtime)
        end
    end

    return libraries
end

local servers = {
    pyright = {
        settings = {
            python = {
                -- disableTaggedHints = false,
                analysis = {
                    autoSearchPaths = true,
                    diagnosticMode = "openFilesOnly",
                    useLibraryCodeForTypes = true
                }
            }
        }
    },
    -- pylsp = {
    --     settings = {
    --         pylsp = {
    --             plugins = {
    --                 pycodestyle = {
    --                     ignore = { 'I001' }, -- 'W391'
    --                     maxLineLength = 100
    --                 }
    --             }
    --         }
    --     }
    -- },
    clangd = {
        -- https://clangd.llvm.org/config#files
        -- specific standard in ~/.config/clangd/config.yaml
        -- or project-specific <project-root>/.clangd
        --
        -- CompileFlags:
        --   Add: [-std=c++23]
        --
        capabilities = {
            offsetEncoding = { "utf-8", "utf-16" },
            textDocument = {
                completion = {
                    editsNearCursor = true
                }
            }
        },
        on_attach = function (_, bufnr)
            vim.api.nvim_buf_set_keymap(
                bufnr, 'n', '<C-s><C-h>',
                '<Cmd>ClangdSwitchSourceHeader<cr>', {noremap=true}
            )
        end,
        cmd = {
            "clangd",
            "--background-index",
            "--suggest-missing-includes",
            "--clang-tidy",
            "--header-insertion=iwyu",
        },
        filetypes = { "c", "cpp", "objc", "objcpp" }
    },
    lua_ls = {
        on_init = function(client)
            local path = vim.fs.normalize(client.workspace_folders[1].name)

            if vim.uv.fs_stat(path .. '/.luarc.json')
                or vim.uv.fs_stat(path .. '/.luarc.jsonc')
            then
                vim.notify('[lua_ls] .luarc.json(c) detected')
                return
            end

            local libraries = get_nvim_libraries(path)

            if #libraries == 1 and libraries[1] == vim.fs.normalize(vim.env.VIMRUNTIME) then
                return -- normal Lua project
            end

            vim.notify('[lua_ls] Neovim environment detected.')
            client.config.settings.Lua = vim.tbl_deep_extend(
                'force',
                client.config.settings.Lua,
                {
                    runtime = {
                        version = 'LuaJIT',
                        path = {
                            'lua/?.lua',
                            'lua/?/init.lua',
                        },
                    },
                    workspace = {
                        checkThirdParty = false,
                        library = libraries,
                    },
                }
            )
        end,
        settings = {
            Lua = {}
        }
    },
    zls = {},
    vimls = {},
    racket_langserver = {}, -- For SICP
    foam_ls = {},
    -- JavaScript / Typescript & HTML & CSS
    -- paru -S extra/vscode-css-languageserver extra/vscode-html-languageserver extra/typescript-language-server
    ts_ls = {},
    html = {},
    cssls = {},
    -- Misc.
    jsonls = {},
}

local lspconfig_setup =  function()
    for lang, cfg in pairs(servers) do
        cfg.capabilities = require('blink.cmp').get_lsp_capabilities(cfg.capabilities)
        vim.lsp.config(lang, cfg)
        vim.lsp.enable(lang)
    end

    vim.api.nvim_create_autocmd('LspAttach', {
        group = vim.api.nvim_create_augroup('user-lsp-config', { clear = true }),
        callback = function(event)
            -- https://github.com/hendrikmi/neovim-kickstart-config/blob/main/lua/plugins/lsp.lua
            local map = function(keys, func, desc, mode)
                mode = mode or 'n'
                setmap(
                    mode, keys, func,
                    { buffer = event.buf, desc = 'LSP: ' .. desc }
                )
            end

            local fzf = require("fzf-lua")

            map('gd', fzf.lsp_definitions, '[G]oto [D]efinition')
            map('gr', fzf.lsp_references, '[G]oto [R]eferences')
            map('gI', fzf.lsp_implementations, '[G]oto [I]mplementation')
            map('gt', fzf.lsp_typedefs, '[G]oto [T]ype Definition')
            map('<leader>rn', vim.lsp.buf.rename, '[R]e[n]ame')
            map('<leader>ca', vim.lsp.buf.code_action,
                '[C]ode [A]ction', { 'n', 'x' })
            map('gD', vim.lsp.buf.declaration, '[G]oto [D]eclaration')
            map('<M-i>', function ()
                    vim.lsp.buf.hover { border = 'none', max_width = 100, max_height = 30 } -- 'winborder'
            end, 'Show Hover [I]nformation')

            map("]d", function () vim.diagnostic.jump({count = 1}) end,
                "Next Diagnostic")
            map("[d", function () vim.diagnostic.jump({count = -1}) end,
                "previous Diagnostic")
            map("]e",
                function ()
                    vim.diagnostic.jump({
                        count = 1,
                        severity = vim.diagnostic.severity.ERROR
                    })
                end,
                "Next Error")
            map("[e", function ()
                    vim.diagnostic.jump({
                        count = -1,
                        severity = vim.diagnostic.severity.ERROR
                    })
                end,
                "Next Error")

            -- toggle inlay hints
            local client = vim.lsp.get_client_by_id(event.data.client_id)
            if client and client:supports_method(vim.lsp.protocol.Methods.textDocument_inlayHint)
            then
                vim.lsp.inlay_hint.enable(true) -- enable by default
                map('<leader>th', function()
                        vim.lsp.inlay_hint.enable(
                            not vim.lsp.inlay_hint.is_enabled { bufnr = event.buf }
                        )
                    end, '[T]oggle Inlay [H]ints')
            end
        end,
    })
end

local blink_cmp_setup = function()
    require('blink.cmp').setup({
        keymap = {
            preset = 'default',
            ['<C-n>'] = { 'select_next', 'fallback' },
            ['<C-p>'] = { 'select_prev', 'fallback' },
            ['<Tab>'] = { 'snippet_forward', 'select_next', 'fallback' },
            ['<S-Tab>'] = { 'snippet_backward', 'select_prev', 'fallback' },
            -- ['<CR>'] = { 'select_and_accept', 'fallback' },
        },
        cmdline = { enabled = true },
        completion = {
            accept = { auto_brackets = { enabled = true }, },
            documentation = { auto_show = true, auto_show_delay_ms = 500 },
            ghost_text = { enabled = true },
        },
        appearance = {
            use_nvim_cmp_as_default = true,
            nerd_font_variant = 'mono'
        },
        sources = {
            default = { 'lsp', 'path', 'snippets', 'buffer', 'omni' },
            -- for friendly-snippets
            providers = {
                omni = {
                    enabled = function()
                        local fn = vim.bo.omnifunc
                        return fn ~= '' and fn ~= 'v:lua.vim.lsp.omnifunc'
                    end,
                },
                snippets = {
                    opts = {
                        friendly_snippets = true, -- default
                        -- see the list of frameworks in: https://github.com/rafamadriz/friendly-snippets/tree/main/snippets/frameworks
                        -- and search for possible languages in: https://github.com/rafamadriz/friendly-snippets/blob/main/package.json
                        -- the following is just an example, you should only enable the frameworks that you use
                        extended_filetypes = {
                            markdown = { 'jekyll' },
                            rmd = { 'markdown' },
                            vue = { 'html' },
                            gohtmltmpl = { 'html' },
                            sh = { 'shelldoc' },
                            php = { 'phpdoc' },
                            cpp = { 'unreal' }
                        }
                    }
                }
            }
        },
        signature = { enabled = true }
    })

    local function keys(k)
        return vim.api.nvim_replace_termcodes(k, true, false, true)
    end

    vim.api.nvim_create_autocmd('InsertEnter', {
        group = vim.api.nvim_create_augroup('init_smart_cr', { clear = true }),
        callback = function()
            vim.keymap.set('i', '<CR>', function()
                local ok_blink, blink = pcall(require, 'blink.cmp')
                if ok_blink and blink.is_visible() then
                    vim.schedule(function()
                        if not blink.select_and_accept() then
                            -- menu was visible but nothing acceptable, behave like <CR>
                            vim.api.nvim_feedkeys(keys('<CR>'), 'ni', false)
                        end
                    end)
                    return ''
                end

                local ok_npairs, npairs = pcall(require, 'nvim-autopairs')
                local function autopairs_cr()
                    return ok_npairs and npairs.autopairs_cr() or keys('<CR>')
                end

                if vim.fn.pumvisible() ~= 0 then
                    if vim.fn.complete_info({ 'selected' }).selected ~= -1 then
                        return keys('<C-y>')
                    end
                    return keys('<C-e>') .. autopairs_cr()
                end

                return autopairs_cr()
            end, {
                    buffer = 0,
                    expr = true,
                    replace_keycodes = false,
                    desc = 'Accept completion or smart newline',
                })
        end,
    })
end

local tiny_inline_diagnostic_setup = function()
    vim.diagnostic.config({ virtual_text = false }) -- Disable Neovim's default virtual text diagnostics
    require('tiny-inline-diagnostic').setup {
        preset = "modern",
        show_all_diags_on_cursorline = false,
        use_icons_from_diagnostic = true,
        set_arrow_to_diag_color = true,
        multilines = {
            enabled = false
        }
    }
end

local trouble_setup = function()
    require('trouble').setup {
        use_diagnostic_signs = true
    }
    setmap('n', "<leader>xx", "<cmd>Trouble diagnostics toggle<cr>",
        { desc = "Diagnostics (Trouble)" }
    )
    setmap('n', "<leader>xX", "<cmd>Trouble diagnostics toggle filter.buf=0<cr>",
        { desc = "Buffer Diagnostics (Trouble)" }
    )
    setmap('n', "<leader>cs", "<cmd>Trouble symbols toggle focus=false<cr>",
        {  desc = "Symbols (Trouble)" }
    )
    setmap('n', "<leader>cl", "<cmd>Trouble lsp toggle focus=false win.position=right<cr>",
        { desc = "LSP Definitions / references / ... (Trouble)" }
    )
    setmap('n', "<leader>xL", "<cmd>Trouble loclist toggle<cr>",
        { desc = "Location List (Trouble)" }
    )
    setmap('n', "<leader>xQ", "<cmd>Trouble qflist toggle<cr>",
        { desc = "Quickfix List (Trouble)" }
    )
end

local mason_setup = function()
    require("mason").setup()
end

return {
    lspconfig = lspconfig_setup,
    blink_cmp = blink_cmp_setup,
    tiny_inline_diagnostic = tiny_inline_diagnostic_setup,
    trouble = trouble_setup,
    mason = mason_setup,
}
