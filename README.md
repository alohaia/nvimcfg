<p align='center'>My Neovim configuration</p>

- Use `vim.pack` with customized `load` callback, see [code](https://github.com/alohaia/nvimcfg/blob/ab6aaa08ce4951c692aa344e380932dfa17e52bb/lua/config/plugins/init.lua#L1040).
- AI(LLM)-Integrated via [CodeCompanion.nvim](https://github.com/olimorris/codecompanion.nvim), use DeepSeek as default (specific API key via environment varible `DEEPSEEK_API_KEY`.


## Additional functions to `vim.pack`

- `spc.data.config`
- `spc.data.ft`
- `spc.data.build`
    1. Script under plugin root: `build = 'bundled_build.lua'`
    1. Function: `build = function(path, spec) ... end`
    1. External command: `{ cmd = { 'make' }, cwd = '.', env = {}, timeout = 30000 }`
