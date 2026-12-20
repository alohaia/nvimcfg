local global_options = {
    background     = 'dark',
    termguicolors  = true,
    -- use two spaces after . where a sentence ends.
    formatoptions  = 'ro/qm1j',
    cpoptions      = 'aABceFsI',
    lazyredraw     = true,
    timeout        = true,
    timeoutlen     = 500,
    autochdir      = false,
    virtualedit    = 'block',
    hidden         = true,
    tags           = './tags;,tags,./.tags',
    wildcharm      = 26,  -- wildchar for cmap, <c-z>
    wildmode       = 'longest:full,full',
    wildignore     = '*.o,*~,*.pyc',
    fileformats    = 'unix,dos,mac',
    ignorecase     = true,
    smartcase      = true,
    hlsearch       = true,
    incsearch      = true,
    magic          = true,
    completeopt    = 'noselect,noinsert',
    backspace      = 'start,eol,indent',
    whichwrap      = 'b,s,<,>,h,l',
    sidescroll     = 1,
    sidescrolloff  = 5,
    scrolloff      = 3,
    linebreak      = false,
    breakindent    = false,
    -- tab:«·» ⏎ ␤ ␍ ↵  ↩
    -- nbsp: <C-k><Space><Space>
    listchars      = 'tab:»·,nbsp:~,trail:˽,eol:↩,extends:›,precedes:‹',
    fillchars      = 'vert:┆', -- ┆ ▏
    showbreak      = '↪',
    fileencodings  = 'utf-8,ucs-bom,gb18030,gbk,gb2312,cp936',
    emoji          = true,
    equalalways    = false,
    switchbuf      = 'useopen,usetab,newtab',
    showtabline    = 2,
    cmdheight      = 1,
    shortmess      = 'atAIFc',
    mouse          = 'a',
    grepprg        = 'rg -n',
    foldlevel      = 999,
    conceallevel   = 0,
    wrap           = false,
    list           = true,
    number         = true,
    relativenumber = true,
    cursorline     = true,
    colorcolumn    = '88,100,120',
    signcolumn     = 'yes',
    -- backup swap undo
    backup         = true,
    swapfile       = true,
    undofile       = true,
    undodir        = vim.fn.stdpath('data')..'/undo',
    backupdir      = vim.fn.stdpath('data')..'/backup',
    directory      = vim.fn.stdpath('data')..'/swap',
    -- tab, see :h tabstop
    shiftwidth = 8,
    tabstop    = 8,
    shiftround = true,
    expandtab  = true,
    smarttab   = true,  -- softtabstop = 4,

    -- indent(use treesitter instead)
    -- autoindent  = true,
    -- smartindent = true, -- !cindent | !indentexpr
    -- cindent  = true,
    -- cinwords = 'if,else,while,do,for,switch', -- smartindent | cindent
    -- cinkeys  = '0{,0},0),0],:,0#,!^F,o,O,e', -- cindent & !indentexpr
    -- indentkeys        = ':,0#,!^F,o,O,e', -- indentexpr
    -- set indentexpr = Get{Vim|Lua|Cpp}Indent -- Xcindent Xsmartindent !lisp

    inccommand   = 'nosplit',

    splitbelow   = true,
    splitright   = true,

    -- for auto-session.nvim
    sessionoptions = 'blank,buffers,curdir,folds,help,tabpages,winsize,winpos,terminal,localoptions',
}

local filetype_options = {
    ['markdown,tex'] = {
        spell = true,
        spelllang    = 'en_us,cjk',
        spellfile    = vim.fn.expand('~/.config/nvim/spell/en.utf-8.add'),
        formatoptions = 'qwn21jp',
        -- spelloptions = 'camel',
        colorcolumn = '100',
        textwidth = 100,
        wrap = true,
        linebreak = true,
        breakindent = true,
        breakindentopt = 'list:-1,sbr',
    },
    ['rmd'] = {
        spell = true,
        spelllang    = 'en_us,cjk',
        spellfile    = vim.fn.expand('~/.config/nvim/spell/en.utf-8.add'),
        formatoptions = 'qwn21jp',
        colorcolumn = '100',
        textwidth = 100,
        wrap = true,
        linebreak = true,
        breakindent = true,
        breakindentopt = 'list:-1,sbr',
        syntax = "rmd",
    },
    ['r'] = {
        colorcolumn = '80',
        textwidth = 80,
    },
    ['c,cpp'] = {
        path = {
            behavior = 'append',
            content = {'./include'}
        }
    },
    ['python'] = {
        expandtab  = true,
        colorcolumn = '88',
        shiftwidth = 4,
        tabstop    = 4,
        textwidth  = 88,
        formatoptions = 'c1jroqp',
    },
    ['lua'] = {
        shiftwidth = 4,
        tabstop    = 4,
    }
}

-------------------------
-- set global options ---
-------------------------
local function apply_options(opts)
    for o,v in pairs(opts) do
        if type(v) == 'table' and v.behavior and v.content then
            local opt = vim.opt_local[o]
            if v.behavior == 'append' then
                opt:append(v.content)
            elseif v.behavior == 'prepend' then
                opt:prepend(v.content)
            elseif v.behavior == 'remove' then
                opt:remove(v.content)
            else
                error(('unknown option behavior %q for %q'):format(v.behavior, o))
            end
        else
            vim.opt_local[o] = v
        end
    end
end
apply_options(global_options)

---------------------------
-- Set filetype options ---
---------------------------
local aug_ft_options = vim.api.nvim_create_augroup('init_ft_options', {clear=true})
if type(filetype_options) == 'table' then
    for filetypes,options in pairs(filetype_options) do
        vim.api.nvim_create_autocmd('FileType', {
        group = aug_ft_options,
        pattern = filetypes,
        callback = function ()
                apply_options(options)
        end
        })
    end
end
