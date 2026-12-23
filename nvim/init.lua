-- Sections:
--   1. Options & autocmds
--   2. Plugins (vim.pack)
--   3. LSP
--   4. Keymaps

----------------------------------------------------------------------
-- 1. Options & autocmds
----------------------------------------------------------------------
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

vim.opt.number = true
vim.opt.relativenumber = false
vim.opt.mouse = 'a'
vim.opt.showmode = false
vim.opt.clipboard = 'unnamedplus' -- yank/delete/paste use the system clipboard (via wl-clipboard on Wayland)
vim.opt.breakindent = true
vim.opt.undofile = true
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.signcolumn = 'yes'
vim.opt.updatetime = 250
vim.opt.timeoutlen = 300
vim.opt.splitright = true
vim.opt.splitbelow = true
vim.opt.list = true
vim.opt.listchars = { tab = '» ', trail = '·', nbsp = '␣' }
vim.opt.inccommand = 'split'
vim.opt.cursorline = true
vim.opt.scrolloff = 10
vim.opt.hlsearch = true
vim.opt.tabstop = 2
vim.opt.softtabstop = 2
vim.opt.shiftwidth = 2
vim.opt.expandtab = false
vim.opt.autoindent = true
vim.opt.smartindent = true
vim.opt.wrap = true
vim.opt.swapfile = false
vim.opt.backup = false
vim.opt.autoread = true
-- Split borders. stlnc draws inactive statuslines as a line, which is the border between stacked splits
vim.opt.fillchars:append { vert = '│', horiz = '─', horizup = '┴', horizdown = '┬', vertleft = '┤', vertright = '├', verthoriz = '┼', stlnc = '─' }
vim.opt.confirm = true        -- ask to save instead of erroring on :q, :e, etc. with unsaved changes
vim.opt.winborder = 'rounded' -- default border for floating windows that don't set one

-- Set up templ
vim.filetype.add { extension = { templ = 'templ' } }

-- Per-filetype indentation: { tabstop/softtabstop/shiftwidth, expandtab }
local indent_by_ft = {
  c = { 4, true },
  h = { 4, true },
  cpp = { 4, true },
  hpp = { 4, true },
  haskell = { 2, true },
  javascript = { 2, true },
  typescript = { 2, false },
  svelte = { 2, false },
  go = { 4, false },
  html = { 4, false },
  templ = { 2, false },
  python = { 4, true },
}

for ft, indent in pairs(indent_by_ft) do
  vim.api.nvim_create_autocmd('FileType', {
    pattern = ft,
    callback = function()
      vim.opt_local.tabstop = indent[1]
      vim.opt_local.softtabstop = indent[1]
      vim.opt_local.shiftwidth = indent[1]
      vim.opt_local.expandtab = indent[2]
    end,
  })
end

-- Disable auto comment
vim.api.nvim_create_autocmd('BufEnter', {
  desc = 'Disable automatic comment continuation',
  callback = function()
    vim.opt.formatoptions:remove { 'c', 'r', 'o' }
  end,
})

-- Highlight when yanking (copying) text
vim.api.nvim_create_autocmd('TextYankPost', {
  desc = 'Highlight when yanking (copying) text',
  group = vim.api.nvim_create_augroup('framework-highlight-yank', { clear = true }),
  callback = function()
    vim.highlight.on_yank()
  end,
})

-- Reopen files at the last cursor position (Neovim remembers it in the shada file)
vim.api.nvim_create_autocmd('BufReadPost', {
  desc = 'Restore last cursor position',
  group = vim.api.nvim_create_augroup('restore-cursor', { clear = true }),
  callback = function(args)
    local ft = vim.bo[args.buf].filetype
    if ft:match 'commit' or ft == 'gitrebase' then
      return                                              -- always start at the top of commit messages
    end
    local mark = vim.api.nvim_buf_get_mark(args.buf, '"') -- position when the buffer was last left
    if mark[1] > 0 and mark[1] <= vim.api.nvim_buf_line_count(args.buf) then
      pcall(vim.api.nvim_win_set_cursor, 0, mark)
    end
  end,
})

-- Filetype-aware :make
-- When the current directory has no Makefile, `:make` runs a build command that suits
-- the buffer's filetype (using the matching `:compiler` for its errorformat so errors land
-- in the quickfix list). With a Makefile present, plain `make` is used.
local function has_makefile()
  for _, name in ipairs { 'Makefile', 'makefile', 'GNUmakefile' } do
    if (vim.uv or vim.loop).fs_stat(name) then
      return true
    end
  end
  return false
end

-- Use `npm run build` when package.json defines one, otherwise `fallback` (may be nil)
local function npm_build_or(fallback)
  return function()
    local ok, pkg = pcall(function()
      return vim.json.decode(table.concat(vim.fn.readfile 'package.json', '\n'))
    end)
    if ok and type(pkg) == 'table' and type(pkg.scripts) == 'table' and pkg.scripts.build then
      return 'npm run build'
    end
    return fallback
  end
end

-- prg: string, or function returning a string/nil. %:S / %:r:S are expanded by :make.
local make_by_ft = {
  go = { compiler = 'go', prg = 'go build .' },
  zig = { compiler = 'zig_build', prg = 'zig build' },
  rust = { compiler = 'cargo', prg = 'cargo build' },
  c = { compiler = 'gcc', prg = 'gcc -Wall -Wextra -g %:S -o %:r:S' },
  cpp = { compiler = 'gcc', prg = 'g++ -std=c++20 -Wall -Wextra -g %:S -o %:r:S' },
  python = { compiler = 'pyunit', prg = 'python3 -m py_compile %:S' },
  typescript = { compiler = 'tsc', prg = npm_build_or 'npx --no tsc --noEmit --pretty false' },
  javascript = { compiler = 'tsc', prg = npm_build_or(nil) },
  svelte = { compiler = 'tsc', prg = npm_build_or(nil) },
  templ = { prg = 'templ generate' },
  odin = { prg = 'odin build .', efm = '%f(%l:%c) %m' },
}

vim.api.nvim_create_autocmd('QuickFixCmdPre', {
  desc = 'Pick a filetype-appropriate makeprg when there is no Makefile',
  group = vim.api.nvim_create_augroup('filetype-make', { clear = true }),
  pattern = { 'make', 'lmake' },
  callback = function()
    local spec = make_by_ft[vim.bo.filetype]
    if not spec then
      return
    end

    -- Makefile present (or nothing suitable for this project): plain `make`
    local prg
    if not has_makefile() then
      prg = spec.prg
      if type(prg) == 'function' then
        prg = prg()
      end
    end
    if not prg then
      pcall(vim.cmd.compiler, 'make')
      return
    end

    if spec.compiler then
      pcall(vim.cmd.compiler, spec.compiler)
    end
    if spec.efm then
      vim.bo.errorformat = spec.efm
    end
    vim.bo.makeprg = prg
  end,
})

----------------------------------------------------------------------
-- 2. Plugins (vim.pack)
----------------------------------------------------------------------
-- Build steps after a plugin is installed or updated. Registered before
-- vim.pack.add() so it also runs on first install.
vim.api.nvim_create_autocmd('PackChanged', {
  desc = 'Run plugin build steps',
  group = vim.api.nvim_create_augroup('pack-build', { clear = true }),
  callback = function(ev)
    local name, kind = ev.data.spec.name, ev.data.kind
    if kind ~= 'install' and kind ~= 'update' then
      return
    end
    if name == 'telescope-fzf-native.nvim' and vim.fn.executable 'make' == 1 then
      vim.system({ 'make' }, { cwd = ev.data.path })
    elseif name == 'nvim-treesitter' and kind == 'update' then
      if not ev.data.active then
        vim.cmd.packadd 'nvim-treesitter'
      end
      vim.cmd 'TSUpdate'
    elseif name == 'go.nvim' then
      if not ev.data.active then
        vim.cmd.packadd 'go.nvim'
      end
      require('go.install').update_all_sync()
    end
  end,
})

vim.pack.add {
  'https://github.com/neanias/everforest-nvim',
  'https://github.com/tpope/vim-sleuth',
  'https://github.com/windwp/nvim-autopairs',

  -- Completion
  'https://github.com/rafamadriz/friendly-snippets',
  { src = 'https://github.com/saghen/blink.cmp', version = vim.version.range '1.*' }, -- release tag, so pre-built binaries download

  -- LSP server installer, formatting
  'https://github.com/mason-org/mason.nvim',
  { src = 'https://github.com/stevearc/conform.nvim', version = 'v5.7.0' },

  -- Treesitter (`main` branch rewrite; needs the `tree-sitter` CLI to compile parsers)
  { src = 'https://github.com/nvim-treesitter/nvim-treesitter', version = 'main' },

  -- Languages
  'https://github.com/ray-x/guihua.lua',
  'https://github.com/ray-x/go.nvim',
  { src = 'https://github.com/fredrikaverpil/godoc.nvim', version = vim.version.range '*' },
  'https://github.com/ziglang/zig.vim',
  'https://github.com/nvim-mini/mini.nvim',
  'https://github.com/MeanderingProgrammer/render-markdown.nvim',

  -- Navigation & search
  'https://github.com/nvim-lua/plenary.nvim',
  'https://github.com/nvim-telescope/telescope-fzf-native.nvim',
  'https://github.com/nvim-telescope/telescope-ui-select.nvim',
  -- latest release; the old 0.1.x branch breaks with nvim-treesitter's `main` branch
  { src = 'https://github.com/nvim-telescope/telescope.nvim', version = vim.version.range '*' },
  'https://github.com/rmagatti/goto-preview',
  'https://github.com/nvim-tree/nvim-web-devicons',
  'https://github.com/stevearc/oil.nvim',
  'https://github.com/alexghergh/nvim-tmux-navigation',

  -- Editing
  'https://github.com/numToStr/Comment.nvim',
  'https://github.com/folke/todo-comments.nvim',

  -- Git
  'https://github.com/lewis6991/gitsigns.nvim',
  'https://github.com/tpope/vim-fugitive',
  'https://github.com/kdheepak/lazygit.nvim',

  -- UI
  'https://github.com/folke/which-key.nvim',
}

require('nvim-autopairs').setup {}

------------------------------------------------------------------
-- Colorscheme
------------------------------------------------------------------
require('everforest').setup {
  background = 'medium',            -- "soft" | "medium" | "hard"
  transparent_background_level = 2, -- 2 = also status line, tab line, etc.
  float_style = 'blend',            -- floating windows take the (transparent) Normal background
  italics = true,
  show_eob = false,
  on_highlights = function(hl, p)
    -- Popup menu (completion, cmdline completion): transparent instead of a solid bar
    hl.Pmenu = { fg = p.fg, bg = p.none }
    hl.PmenuSbar = { fg = p.none, bg = p.none }
    hl.WhichKeyFloat = { fg = p.none, bg = p.none }

    -- Borders between splits: the default colour (bg4) is nearly invisible on a transparent background
    hl.VertSplit = { fg = p.grey0, bg = p.none }
    hl.WinSeparator = { fg = p.grey0, bg = p.none }
    hl.MiniStatuslineInactive = { fg = p.grey0, bg = p.none }

    -- Tabline (mini.tabline): transparent, current tab highlighted with an accent underline
    hl.TabLine = { fg = p.grey1, bg = p.none }
    hl.TabLineSel = { fg = p.fg, bg = p.bg2, bold = true }
    hl.MiniTablineHidden = { fg = p.grey1, bg = p.none }
    hl.MiniTablineVisible = { fg = p.grey2, bg = p.none }
    hl.MiniTablineCurrent = { fg = p.fg, bg = p.bg2, bold = true, underline = true, sp = p.green }
    hl.MiniTablineModifiedHidden = { fg = p.yellow, bg = p.none }
    hl.MiniTablineModifiedVisible = { fg = p.yellow, bg = p.none }
    hl.MiniTablineModifiedCurrent = { fg = p.yellow, bg = p.bg2, bold = true, underline = true, sp = p.green }

    -- Statusline: the bar itself is transparent (the pills draw their own backgrounds)
    hl.MiniStatuslineFilename = { fg = p.grey1, bg = p.none }
  end,
}
vim.o.background = 'dark'
vim.cmd.colorscheme 'everforest'

------------------------------------------------------------------
-- Completion (blink.cmp)
------------------------------------------------------------------
require('blink.cmp').setup {
  sources = {
    default = { 'lsp', 'snippets', 'path', 'buffer' },
    providers = {
      lsp = {
        name = 'lsp',
        enabled = true,
        module = 'blink.cmp.sources.lsp',
        score_offset = 1000,
        fallbacks = { 'buffer' },
      },
      snippets = {
        name = 'snippets',
        enabled = true,
        module = 'blink.cmp.sources.snippets',
        score_offset = 950,
        max_items = 5,
        fallbacks = { 'buffer' },
      },
      path = {
        name = 'path',
        enabled = true,
        module = 'blink.cmp.sources.path',
        score_offset = 900,
        max_items = 3,
        fallbacks = { 'buffer' },
      },
      buffer = {
        name = 'buffer',
        enabled = true,
        module = 'blink.cmp.sources.buffer',
        score_offset = 800,
        max_items = 3,
        min_keyword_length = 4,
      },
    },
  },
  keymap = {
    preset = 'default',
    ['<C-l>'] = { 'snippet_forward', 'fallback' },
    ['<C-h>'] = { 'snippet_backward', 'fallback' },
  },
  appearance = {
    use_nvim_cmp_as_default = true,
    nerd_font_variant = 'mono',
    kind_icons = {
      Text = '󰉿',
      Method = '󰊕',
      Function = '󰊕',
      Constructor = '󰒓',

      Field = '󰜢',
      Variable = '󰆦',
      Property = '󰖷',

      Class = '󱡠',
      Interface = '󱡠',
      Struct = '󱡠',
      Module = '󰅩',

      Unit = '󰪚',
      Value = '󰦨',
      Enum = '󰦨',
      EnumMember = '󰦨',

      Keyword = '󰻾',
      Constant = '󰏿',

      Snippet = '󱄽',
      Color = '󰏘',
      File = '󰈔',
      Reference = '󰬲',
      Folder = '󰉋',
      Event = '󱐋',
      Operator = '󰪚',
      TypeParameter = '󰬛',
    },
  },
  completion = {
    menu = {
      auto_show = true,
      border = 'rounded',
      min_width = 30,
      max_height = 20,
      draw = {
        -- icon | label + detail | kind (kind moved to the right so labels line up)
        columns = { { 'kind_icon' }, { 'label', 'label_description', gap = 1 }, { 'kind' } },
        treesitter = { 'lsp' }, -- syntax-highlight LSP labels
      },
    },
    documentation = {
      auto_show = true,
      auto_show_delay_ms = 200,
      window = {
        border = 'rounded',
        max_height = 30,
        max_width = 100,
      },
    },
    list = {
      max_items = 500,
      selection = {
        auto_insert = false,
      },
    },
  },
  signature = {
    enabled = true,
    window = {
      border = 'rounded',
      max_height = 30,
      max_width = 100,
    },
  },
  fuzzy = { implementation = 'prefer_rust_with_warning' },
}

------------------------------------------------------------------
-- Formatting
------------------------------------------------------------------
require('conform').setup {
  notify_on_error = false,
  format_on_save = {
    timeout_ms = 500,
    lsp_fallback = true,
  },
  formatters_by_ft = {
    c = { 'clang-format' },
    h = { 'clang-format' },
    javascript = { 'prettier' },
    typescript = { 'prettier' },
    svelte = { 'prettier' },
    html = { 'prettier' },
    python = { 'ruff_format' },
  },
  formatters = {
    clang_format = {
      args = { '-style=webkit' },
    },
  },
}

------------------------------------------------------------------
-- Treesitter
------------------------------------------------------------------
do
  local ts = require 'nvim-treesitter'
  ts.setup {}

  -- Custom parser for `go doc` output (used by :GoDoc), which injects Go highlighting into code regions
  local godoc_parser = {
    install_info = {
      url = 'https://github.com/fredrikaverpil/tree-sitter-godoc',
      revision = 'v0.1.0',
    },
  }
  require('nvim-treesitter.parsers').godoc = godoc_parser
  vim.api.nvim_create_autocmd('User', {
    pattern = 'TSUpdate', -- re-register after parser lists reload
    callback = function()
      require('nvim-treesitter.parsers').godoc = godoc_parser
    end,
  })

  -- Parsers to keep installed (async; no-op for ones already present)
  ts.install {
    'go',
    'gomod',
    'gosum',
    'gowork',
    'gitignore',
    'rust',
    'bash',
    'comment',
    'dockerfile',
    'fish',
    'typescript',
    'c',
    'lua',
    'vim',
    'vimdoc',
    'query',
    'heex',
    'javascript',
    'html',
    'zig',
    'cpp',
    'svelte',
    'sql',
    'gotmpl',
    'python',
    'css',
    'templ',
    'tsx',
    'godoc',
  }

  -- Enable highlighting + treesitter indent per buffer, and install a
  -- missing parser on first use (replaces `auto_install`/`highlight`/`indent`).
  vim.api.nvim_create_autocmd('FileType', {
    group = vim.api.nvim_create_augroup('treesitter-start', { clear = true }),
    callback = function(args)
      local lang = vim.treesitter.language.get_lang(args.match)
      if not lang then
        return
      end

      if not vim.tbl_contains(ts.get_installed(), lang) then
        if vim.tbl_contains(ts.get_available(), lang) then
          ts.install(lang) -- async; highlighting starts next time the buffer is opened
        end
        return
      end

      if pcall(vim.treesitter.start, args.buf, lang) then
        vim.bo[args.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
      end
    end,
  })
end

------------------------------------------------------------------
-- Languages
------------------------------------------------------------------
-- Golang
require('go').setup {
  lsp_inlay_hints = {
    enable = false,
  },
  remap_commands = { GoDoc = false },
}

-- Run gofmt on save
vim.api.nvim_create_autocmd('BufWritePre', {
  pattern = '*.go',
  callback = function()
    require('go.format').goimport()
  end,
  group = vim.api.nvim_create_augroup('GoFormat', {}),
})

require('godoc').setup {
  picker = {
    type = 'telescope',
  },
  adapters = {
    {
      name = 'go',
      opts = {
        -- highlight docs with the godoc tree-sitter parser (Go code blocks use the Go parser)
        get_syntax_info = function()
          return { filetype = 'godoc', language = 'godoc' }
        end,
      },
    },
  },
}
vim.keymap.set('n', '<leader>sD', '<cmd>GoDoc<cr>', { desc = '[S]earch Go [D]oc' })

vim.g.zig_fmt_autosave = 0

require('render-markdown').setup {}

------------------------------------------------------------------
-- Navigation & search
------------------------------------------------------------------
do -- Fuzzy Finder (files, lsp, etc)
  require('telescope').setup {
    defaults = {
      -- Search box at the top, with results listed downward beneath it
      sorting_strategy = 'ascending',
      layout_config = {
        prompt_position = 'top',
        -- Preview gets 60% of the picker, the results list 40%
        -- (the default is the reverse on windows under 150 columns)
        horizontal = { preview_width = 0.6 },
      },
    },
    extensions = {
      ['ui-select'] = {
        require('telescope.themes').get_dropdown(),
      },
      fzf = {},
    },
  }

  -- Enable telescope extensions, if they are installed
  pcall(require('telescope').load_extension, 'fzf')
  pcall(require('telescope').load_extension, 'ui-select')

  -- See `:help telescope.builtin`
  local builtin = require 'telescope.builtin'

  local custom_diagnostics = function()
    builtin.diagnostics { root_dir = true }
  end

  local custom_man = function()
    builtin.man_pages { sections = { 'ALL' } }
  end

  vim.keymap.set('n', '<leader>scc', builtin.colorscheme, { desc = '[S]earch [C]olorscheme' })
  vim.keymap.set('n', '<leader>scs', builtin.commands, { desc = '[S]earch [C]ommand[s]' })
  vim.keymap.set('n', '<leader>sch', builtin.command_history, { desc = '[S]earch [C]ommand [H]istory' })
  vim.keymap.set('n', '<leader>scr', builtin.colorscheme, { desc = '[S]earch [C]olo[R]schemes' })
  vim.keymap.set('n', '<leader>sh', builtin.help_tags, { desc = '[S]earch [H]elp' })
  vim.keymap.set('n', '<leader>sk', builtin.keymaps, { desc = '[S]earch [K]eymaps' })
  vim.keymap.set('n', '<leader>sf', builtin.find_files, { desc = '[S]earch [F]iles' })
  vim.keymap.set('n', '<leader>bb', builtin.buffers, { desc = '[B]uffer: find open [B]uffers' })
  vim.keymap.set('n', '<leader>ss', builtin.builtin, { desc = '[S]earch [S]elect Telescope' })
  vim.keymap.set('n', '<leader>sm', custom_man, { desc = '[S]earch [M]an Pages' })
  vim.keymap.set('n', '<leader>sw', builtin.grep_string, { desc = '[S]earch current [W]ord' })
  vim.keymap.set('n', '<leader>sg', builtin.live_grep, { desc = '[S]earch by [G]rep' })
  vim.keymap.set('n', '<leader>sd', custom_diagnostics, { desc = '[S]earch [D]iagnostics' })
  vim.keymap.set('n', '<leader>sr', builtin.resume, { desc = '[S]earch [R]esume' })
  vim.keymap.set('n', '<leader>s.', builtin.oldfiles, { desc = '[S]earch Recent Files ("." for repeat)' })

  -- Slightly advanced example of overriding default behavior and theme
  vim.keymap.set('n', '<leader>/', function()
    -- You can pass additional configuration to telescope to change theme, layout, etc.
    builtin.current_buffer_fuzzy_find(require('telescope.themes').get_dropdown {
      winblend = 10,
      previewer = false,
    })
  end, { desc = '[/] Fuzzily search in current buffer' })

  vim.keymap.set('n', '<leader>s/', function()
    builtin.live_grep {
      grep_open_files = true,
      prompt_title = 'Live Grep in Open Files',
    }
  end, { desc = '[S]earch [/] in Open Files' })

  vim.keymap.set('n', '<leader>sn', function()
    builtin.find_files { cwd = vim.fn.stdpath 'config' }
  end, { desc = '[S]earch [N]eovim files' })
end

require('goto-preview').setup {
  width = 200,
  height = 45,
}

require('oil').setup {
  default_file_explorer = true,
  view_options = {
    show_hidden = true,
  },
  preview_win = {
    -- Skip previews of big files so they can't freeze the editor
    disable_preview = function(filename)
      local stat = (vim.uv or vim.loop).fs_stat(filename)
      if not stat or stat.type ~= 'file' then
        return false
      end
      local image_exts = { png = 1, jpg = 1, jpeg = 1, gif = 1, webp = 1, bmp = 1, tif = 1, tiff = 1, avif = 1, heic = 1, svg = 1, ico = 1 }
      local is_image = image_exts[(filename:match '%.([^./]+)$' or ''):lower()] ~= nil
      local max_bytes = is_image and 16 * 1024 * 1024 or 2 * 1024 * 1024 -- 16 MB images, 2 MB everything else
      return stat.size > max_bytes
    end,
  },
}
vim.keymap.set('n', '-', '<cmd>Oil<cr>', { desc = 'Open parent directory (Oil)' })

------------------------------------------------------------------
-- Editing
------------------------------------------------------------------
require('Comment').setup {}
require('todo-comments').setup { signs = false }

do
  local statusline = require 'mini.statusline'

  -- Transparent bar made of rounded "pills": mode | git + diagnostics | ... | lsp, filetype | position
  local nr = vim.fn.nr2char
  local cap_l, cap_r = nr(0xe0b6), nr(0xe0b4) -- rounded pill ends
  local diag_icons = { Error = nr(0xf015a), Warn = nr(0xf0026), Info = nr(0xf02fc), Hint = nr(0xf0335) }
  local diag_hl = {
    Error = 'DiagnosticError',
    Warn = 'DiagnosticWarn',
    Info = 'DiagnosticInfo',
    Hint =
    'DiagnosticHint'
  }

  -- Pill ends need fg = the pill's background and a transparent bg. Derived from the
  -- current colorscheme, so (re)build them lazily and whenever the colorscheme changes.
  local hl_ready = false
  local function get_hl(name)
    return vim.api.nvim_get_hl(0, { name = name, link = false })
  end
  local function ensure_hl()
    if hl_ready then
      return
    end
    for _, mode in ipairs { 'Normal', 'Insert', 'Visual', 'Replace', 'Command', 'Other' } do
      vim.api.nvim_set_hl(0, 'MiniStatuslineCap' .. mode, { fg = get_hl('MiniStatuslineMode' .. mode).bg })
    end
    local info_bg = get_hl('MiniStatuslineDevinfo').bg
    vim.api.nvim_set_hl(0, 'MiniStatuslineCapInfo', { fg = info_bg })
    for sev, group in pairs(diag_hl) do
      vim.api.nvim_set_hl(0, 'MiniStatuslineDiag' .. sev, { fg = get_hl(group).fg, bg = info_bg })
    end
    vim.api.nvim_set_hl(0, 'MiniStatuslineDim', { fg = get_hl('Comment').fg })
    hl_ready = true
  end
  vim.api.nvim_create_autocmd('ColorScheme', {
    desc = 'Rebuild statusline pill highlights',
    callback = function()
      hl_ready = false
    end,
  })

  local function pill(text_hl, cap_hl, text)
    return table.concat { '%#', cap_hl, '#', cap_l, '%#', text_hl, '#', text, '%#', cap_hl, '#', cap_r, '%*' }
  end

  local function join(parts)
    return table.concat(vim.tbl_filter(function(p)
      return p ~= ''
    end, parts), ' ')
  end

  -- Per-severity coloured counts, e.g. "E 2  W 1"
  local function diagnostics()
    if statusline.is_truncated(75) then
      return ''
    end
    local counts = vim.diagnostic.count(0)
    local parts = {}
    for _, sev in ipairs { 'Error', 'Warn', 'Info', 'Hint' } do
      local n = counts[vim.diagnostic.severity[sev:upper()]]
      if n and n > 0 then
        parts[#parts + 1] = string.format('%%#MiniStatuslineDiag%s#%s %d', sev, diag_icons[sev], n)
      end
    end
    return table.concat(parts, ' ')
  end

  statusline.setup {
    content = {
      active = function()
        ensure_hl()
        local mode, mode_hl = statusline.section_mode { trunc_width = 120 }
        local suffix = mode_hl:gsub('^MiniStatuslineMode', '')

        local git = statusline.section_git { trunc_width = 40 }
        local diff = statusline.section_diff { trunc_width = 75 }
        -- trunc_width this large always takes the short form: just the filetype icon + name
        local filetype = statusline.section_fileinfo { trunc_width = 9999 }
        -- always the short form: path relative to cwd, with [+]/[RO] flags
        local filename = statusline.section_filename { trunc_width = 9999 }
        local lsp = statusline.section_lsp { trunc_width = 100 }
        local search = statusline.section_searchcount { trunc_width = 75 }

        local info = join { git, diff, diagnostics() }
        local position = '%l:%v  %p%%'

        return join {
          pill(mode_hl, 'MiniStatuslineCap' .. suffix, ' ' .. mode:upper() .. ' '),
          info ~= '' and pill('MiniStatuslineDevinfo', 'MiniStatuslineCapInfo', ' ' .. info .. ' ') or '',
          '%#MiniStatuslineFilename#' .. filename .. '%<',
          '%=',
          lsp ~= '' and ('%#MiniStatuslineDim#' .. lsp) or '',
          search ~= '' and ('%#MiniStatuslineFilename#' .. search) or '',
          filetype ~= '' and pill('MiniStatuslineFileinfo', 'MiniStatuslineCapInfo', ' ' .. filetype .. ' ') or '',
          pill(mode_hl, 'MiniStatuslineCap' .. suffix, ' ' .. position .. ' '),
        }
      end,
      inactive = function()
        return '%#MiniStatuslineInactive# %f%m%='
      end,
    },
  }

  -- mini.statusline sets a statusline on every window it sees, including
  -- floats (blink.cmp menu/docs, hovers), which then show "Normal", "Command", etc.
  -- Clear it again on floats. Registered after setup() so it runs after mini's own autocmds.
  vim.api.nvim_create_autocmd({ 'WinEnter', 'BufEnter', 'WinLeave', 'BufLeave' }, {
    desc = 'Keep mini.statusline off floating windows',
    callback = function()
      if vim.api.nvim_win_get_config(0).relative ~= '' then
        vim.wo.statusline = ''
      end
    end,
  })

  require('mini.move').setup {
    mappings = {
      left = '<M-H>',
      right = '<M-L>',
      down = '<M-J>',
      up = '<M-K>',
      line_left = '<M-H>',
      line_right = '<M-L>',
      line_down = '<M-J>',
      line_up = '<M-K>',
    },
  }

  require('mini.splitjoin').setup()

  -- Open buffers shown as tabs along the top
  require('mini.tabline').setup {
    format = function(buf_id, label)
      local text = vim.trim(MiniTabline.default_format(buf_id, label)) -- "<icon> <name>"
      local modified = vim.bo[buf_id].modified and ' ●' or '' -- unsaved-changes marker
      return string.format('  %s%s  ', text, modified) -- two spaces of padding on each side
    end,
  }

  -- Buffer management (bufremove keeps window layout when deleting a buffer)
  local bufremove = require 'mini.bufremove'
  bufremove.setup()

  local function delete_other_buffers()
    local current = vim.api.nvim_get_current_buf()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if buf ~= current and vim.bo[buf].buflisted then
        bufremove.delete(buf, false) -- asks before discarding unsaved changes
      end
    end
  end

  vim.keymap.set('n', '<leader>bn', '<cmd>bnext<CR>', { desc = '[B]uffer: [N]ext' })
  vim.keymap.set('n', '<leader>bp', '<cmd>bprevious<CR>', { desc = '[B]uffer: [P]revious' })
  vim.keymap.set('n', 'H', '<cmd>bprevious<CR>', { desc = 'Previous buffer' })
  vim.keymap.set('n', 'L', '<cmd>bnext<CR>', { desc = 'Next buffer' })
  vim.keymap.set('n', '<leader>bl', '<cmd>buffer #<CR>', { desc = '[B]uffer: [L]ast (alternate)' })
  vim.keymap.set('n', '<leader>bd', function()
    bufremove.delete(0, false)
  end, { desc = '[B]uffer: [D]elete' })
  vim.keymap.set('n', '<leader>bD', function()
    bufremove.delete(0, true)
  end, { desc = '[B]uffer: [D]elete (force, discard changes)' })
  vim.keymap.set('n', '<leader>bo', delete_other_buffers, { desc = '[B]uffer: delete [O]thers' })
end

------------------------------------------------------------------
-- Git
------------------------------------------------------------------
require('gitsigns').setup {
  signs = {
    add = { text = '+' },
    change = { text = '~' },
    delete = { text = '_' },
    topdelete = { text = '‾' },
    changedelete = { text = '~' },
  },
}
vim.keymap.set('n', '<C-g>', '<cmd>LazyGit<cr>', { desc = 'LazyGit' })

------------------------------------------------------------------
-- UI
------------------------------------------------------------------
require('which-key').setup {
  notify = false,
  win = { border = 'rounded' },
  spec = {
    { '<leader>b',  group = '[B]uffer' },
    { '<leader>c',  group = '[C]ode' },
    { '<leader>d',  group = '[D]iagnostics / [D]ocument' },
    { '<leader>g',  group = '[G]et / [G]oto' },
    { '<leader>l',  group = '[L]sp' },
    { '<leader>p',  group = '[P]lugins' },
    { '<leader>q',  group = '[Q]uickfix' },
    { '<leader>r',  group = '[R]ename' },
    { '<leader>s',  group = '[S]earch' },
    { '<leader>sc', group = '[C]olorschemes / [C]ommands' },
    { '<leader>w',  group = '[W]orkspace' },
  },
}

----------------------------------------------------------------------
-- 3. LSP
----------------------------------------------------------------------
-- Mason only installs the server binaries (and puts them on PATH);
-- the servers themselves are configured and started by vim.lsp.
require('mason').setup {
  ui = { border = 'rounded', backdrop = 100 }, -- 100 = no dimmed backdrop
}

do
  local mason_packages = {
    'gopls',
    'typescript-language-server',
    'svelte-language-server',
    'html-lsp',
    'htmx-lsp',
    'tailwindcss-language-server',
    'ols',
    'clangd',
    'lua-language-server',
    'css-lsp',
    'eslint-lsp',
    'templ',
    'zls',
    'basedpyright',
    'ruff',
  }
  local registry = require 'mason-registry'
  registry.refresh(function()
    for _, name in ipairs(mason_packages) do
      local ok, pkg = pcall(registry.get_package, name)
      if ok and not pkg:is_installed() then
        pkg:install()
      end
    end
  end)
end

-- Defaults applied to every server
vim.lsp.config('*', {
  capabilities = require('blink.cmp').get_lsp_capabilities(),
})

do
  -- Don't let the templ buffers use these servers' formatting/highlight
  local no_templ_on_attach = function(client, _)
    if vim.bo.filetype == 'templ' then
      client.server_capabilities.documentFormattingProvider = false
      client.server_capabilities.documentRangeFormattingProvider = false
      client.server_capabilities.documentHighlightProvider = false
    end
  end

  local js_ts_filetypes = { 'javascript', 'javascriptreact', 'javascript.jsx', 'typescript', 'typescriptreact', 'typescript.tsx' }

  vim.lsp.config('gopls', {
    cmd = { 'gopls' },
    filetypes = { 'go', 'gomod', 'gowork', 'gotmpl' },
    root_markers = { 'go.work', 'go.mod', '.git' },
    on_attach = no_templ_on_attach,
    settings = {
      gopls = {
        gofumpt = true,
        hints = {
          assignVariableTypes = true,
          compositeLiteralFields = true,
          compositeLiteralTypes = true,
          constantValues = true,
          functionTypeParameters = true,
          parameterNames = true,
          rangeVariableTypes = true,
        },
        analyses = {
          nilness = true,
          unusedparams = true,
          unusedwrite = true,
          unusedfunc = true,
          useany = true,
        },
        completeUnimported = true,
        staticcheck = true,
      },
    },
  })
  vim.lsp.config('ts_ls', {
    cmd = { 'typescript-language-server', '--stdio' },
    filetypes = js_ts_filetypes,
    root_markers = { '.git' },
    init_options = { hostInfo = 'neovim' },
  })
  vim.lsp.config('svelte', {
    cmd = { 'svelteserver', '--stdio' },
    filetypes = { 'svelte' },
    root_markers = { 'package.json', '.git' },
  })
  vim.lsp.config('eslint', {
    cmd = { 'vscode-eslint-language-server', '--stdio' },
    filetypes = vim.list_extend({ 'vue', 'svelte', 'astro', 'htmlangular' }, js_ts_filetypes),
    root_markers = {
      '.eslintrc',
      '.eslintrc.js',
      '.eslintrc.cjs',
      '.eslintrc.yaml',
      '.eslintrc.yml',
      '.eslintrc.json',
      'eslint.config.js',
      'eslint.config.mjs',
      'eslint.config.cjs',
      'eslint.config.ts',
      'eslint.config.mts',
      'eslint.config.cts',
    },
    workspace_required = true, -- only start in projects that have an ESLint config
    -- The server reads these instead of having its own defaults
    settings = {
      validate = 'on',
      useESLintClass = false,
      codeActionOnSave = { enable = false, mode = 'all' },
      format = true,
      quiet = false,
      onIgnoredFiles = 'off',
      rulesCustomizations = {},
      run = 'onType',
      problems = { shortenToSingleLine = false },
      nodePath = '',
      workingDirectory = { mode = 'location' },
      codeAction = {
        disableRuleComment = { enable = true, location = 'separateLine' },
        showDocumentation = { enable = true },
      },
    },
    before_init = function(_, config)
      if config.root_dir then
        config.settings.workspaceFolder = { uri = config.root_dir, name = vim.fn.fnamemodify(config.root_dir, ':t') }
      end
    end,
  })
  vim.lsp.config('zls', {
    cmd = { 'zls' },
    filetypes = { 'zig', 'zir' },
    root_markers = { 'build.zig', '.git' },
    settings = {
      zls = {
        enable_build_on_save = true,
        enable_argument_placeholders = false,
      },
    },
  })
  vim.lsp.config('ols', {
    cmd = { 'ols' },
    filetypes = { 'odin' },
    root_markers = { 'ols.json', '.git' },
  })
  vim.lsp.config('clangd', {
    cmd = { 'clangd' },
    filetypes = { 'c', 'cpp', 'objc', 'objcpp', 'cuda', 'proto' },
    root_markers = { '.clangd', '.clang-tidy', '.clang-format', 'compile_commands.json', 'compile_flags.txt', 'configure.ac', '.git' },
    capabilities = {
      textDocument = { completion = { editsNearCursor = true } },
      offsetEncoding = { 'utf-8', 'utf-16' },
    },
  })
  vim.lsp.config('templ', {
    cmd = { 'templ', 'lsp' },
    filetypes = { 'templ' },
    root_markers = { 'go.work', 'go.mod', '.git' },
  })
  vim.lsp.config('html', {
    cmd = { 'vscode-html-language-server', '--stdio' },
    filetypes = { 'html', 'templ', 'javascript', 'typescript' },
    root_markers = { 'package.json', '.git' },
    on_attach = no_templ_on_attach,
    settings = {},
    init_options = {
      provideFormatter = false,
      embeddedLanguages = { css = true, javascript = true },
      configurationSection = { 'html', 'css', 'javascript' },
    },
  })
  vim.lsp.config('cssls', {
    cmd = { 'vscode-css-language-server', '--stdio' },
    filetypes = { 'css', 'html', 'templ' },
    root_markers = { 'package.json', '.git' },
    on_attach = no_templ_on_attach,
    init_options = { provideFormatter = true },
    settings = {
      css = {
        validate = true,
        lint = {
          unknownAtRules = 'ignore',
        },
      },
      scss = { validate = true },
      less = { validate = true },
    },
  })
  vim.lsp.config('htmx', {
    cmd = { 'htmx-lsp' },
    filetypes = { 'html' },
    root_markers = { '.git' },
    on_attach = no_templ_on_attach,
  })
  vim.lsp.config('tailwindcss', {
    cmd = { 'tailwindcss-language-server', '--stdio' },
    filetypes = { 'html', 'templ', 'svelte', 'javascript', 'typescript', 'css' },
    root_markers = {
      'tailwind.config.js',
      'tailwind.config.cjs',
      'tailwind.config.mjs',
      'tailwind.config.ts',
      'postcss.config.js',
      'postcss.config.cjs',
      'postcss.config.mjs',
      'postcss.config.ts',
      'package.json',
      '.git',
    },
    on_attach = no_templ_on_attach,
    init_options = { userLanguages = { templ = 'html' } },
    settings = {
      tailwindCSS = {
        validate = true,
        lint = {
          cssConflict = 'warning',
          invalidApply = 'error',
          invalidScreen = 'error',
          invalidVariant = 'error',
          invalidConfigPath = 'error',
          invalidTailwindDirective = 'error',
          recommendedVariantOrder = 'warning',
        },
        classAttributes = { 'class', 'className', 'class:list', 'classList', 'ngClass' },
      },
    },
  })
  vim.lsp.config('lua_ls', {
    cmd = { 'lua-language-server' },
    filetypes = { 'lua' },
    root_markers = { '.luarc.json', '.luarc.jsonc', '.luacheckrc', '.stylua.toml', 'stylua.toml', 'selene.toml', 'selene.yml', '.git' },
    settings = {
      Lua = {
        runtime = { version = 'LuaJIT' },
        workspace = {
          checkThirdParty = false,
          library = {
            '${3rd}/luv/library',
            unpack(vim.api.nvim_get_runtime_file('', true)),
          },
        },
        completion = {
          callSnippet = 'Replace',
        },
      },
    },
  })
  local python_root_markers = { 'pyproject.toml', 'setup.py', 'setup.cfg', 'requirements.txt', 'Pipfile', 'pyrightconfig.json', 'ruff.toml', '.ruff.toml', '.git' }
  vim.lsp.config('basedpyright', {
    cmd = { 'basedpyright-langserver', '--stdio' },
    filetypes = { 'python' },
    root_markers = python_root_markers,
    settings = {
      basedpyright = {
        analysis = {
          autoSearchPaths = true,
          useLibraryCodeForTypes = true,
          diagnosticMode = 'openFilesOnly',
        },
      },
    },
  })
  -- basedpyright handles hover/types; ruff handles lint/format. Avoid duplicate hovers.
  vim.lsp.config('ruff', {
    cmd = { 'ruff', 'server' },
    filetypes = { 'python' },
    root_markers = python_root_markers,
    settings = {},
    on_attach = function(client, _)
      client.server_capabilities.hoverProvider = false
    end,
  })
end

vim.lsp.enable {
  'templ',
  'gopls',
  'clangd',
  'ts_ls',
  'eslint',
  'svelte',
  'ols',
  'zls',
  'html',
  'cssls',
  'htmx',
  'tailwindcss',
  'lua_ls',
  'basedpyright',
  'ruff',
}

vim.diagnostic.config { float = { border = 'single' } }

----------------------------------------------------------------------
-- 4. Keymaps
-- (Defined after the plugins because several reference plugin modules.)
----------------------------------------------------------------------

-- Clear search highlight
vim.keymap.set('n', '<Esc>', '<cmd>nohlsearch<CR>', { desc = 'Clear search highlight' })

-- Plugins (vim.pack)
vim.keymap.set('n', '<leader>pu', '<cmd>packupdate<CR>', { desc = '[P]lugins: [U]pdate' })
vim.keymap.set('n', '<leader>pc', '<cmd>packdel ++all<CR>', { desc = '[P]lugins: [C]lean (delete plugins no longer in config)' })

-- Diagnostic keymaps
vim.keymap.set('n', '[d', function()
  vim.diagnostic.jump { count = -1, float = true }
end, { desc = 'Go to previous [D]iagnostic message' })
vim.keymap.set('n', ']d', function()
  vim.diagnostic.jump { count = 1, float = true }
end, { desc = 'Go to next [D]iagnostic message' })

-- Quickfix
vim.keymap.set('n', '<leader>qo', vim.diagnostic.setloclist, { desc = '[O]pen diagnostic [Q]uickfix list' })
vim.keymap.set('n', '<leader>qc', '<cmd>cclose<CR>', { desc = '[C]lose diagnostic [Q]uickfix list' })
vim.keymap.set('n', '<A-N>', '<cmd>cnext<CR>', { desc = 'Go to next Quickfix' })
vim.keymap.set('n', '<A-P>', '<cmd>cprevious<CR>', { desc = 'Go to previous Quickfix' })

-- Split navigation
local nvim_tmux_nav = require 'nvim-tmux-navigation'
vim.keymap.set('n', '<C-h>', nvim_tmux_nav.NvimTmuxNavigateLeft, { desc = 'Move focus to the left window' })
vim.keymap.set('n', '<C-l>', nvim_tmux_nav.NvimTmuxNavigateRight, { desc = 'Move focus to the right window' })
vim.keymap.set('n', '<C-j>', nvim_tmux_nav.NvimTmuxNavigateDown, { desc = 'Move focus to the lower window' })
vim.keymap.set('n', '<C-k>', nvim_tmux_nav.NvimTmuxNavigateUp, { desc = 'Move focus to the upper window' })

-- Movement
vim.keymap.set('n', '<C-d>', '<C-d>zz', { desc = 'Move down half page' })
vim.keymap.set('n', '<C-u>', '<C-u>zz', { desc = 'Move up half page' })
vim.keymap.set('n', 'n', 'nzzzv', { desc = 'Move to next search match' })
vim.keymap.set('n', 'N', 'Nzzzv', { desc = 'Move to previous search match' })

-- Terminal
-- <C-t> toggles a persistent fish terminal in a 40-line split along the bottom.
-- Hiding it keeps the shell running; it's unlisted so it stays out of the tabline and H/L.
local term_buf
vim.keymap.set({ 'n', 't' }, '<C-t>', function()
  local term_win = term_buf and vim.fn.bufwinid(term_buf) or -1
  if term_win ~= -1 then
    vim.api.nvim_win_hide(term_win)
    return
  end
  vim.cmd 'botright 40split'
  if term_buf and vim.api.nvim_buf_is_valid(term_buf) then
    vim.api.nvim_win_set_buf(0, term_buf)
  else
    vim.cmd.terminal 'fish'
    term_buf = vim.api.nvim_get_current_buf()
    vim.bo[term_buf].buflisted = false
  end
  vim.cmd.startinsert()
end, { desc = 'Toggle a terminal under the current window' })
vim.keymap.set('t', '<C-q>', '<C-\\><C-n>', { desc = 'Exit terminal mode' })
vim.keymap.set('t', '<C-h>', '<Cmd>wincmd h<CR>', { desc = 'Move focus to the left window' })
vim.keymap.set('t', '<C-l>', '<Cmd>wincmd l<CR>', { desc = 'Move focus to the right window' })
vim.keymap.set('t', '<C-j>', '<Cmd>wincmd j<CR>', { desc = 'Move focus to the lower window' })
vim.keymap.set('t', '<C-k>', '<Cmd>wincmd k<CR>', { desc = 'Move focus to the upper window' })

local function toggle_inlay()
  vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled())
end

-- LSP: Actions
vim.keymap.set('n', '<leader>lr', '<cmd>lsp restart<CR>', { silent = true, desc = '[L]sp [R]estart' })
vim.keymap.set('n', '<leader>ca', vim.lsp.buf.code_action, { desc = '[C]ode [A]ction' })
vim.keymap.set('n', '<leader>cr', vim.lsp.buf.rename, { desc = '[R]ename' })
vim.keymap.set('n', '<leader>dd', vim.diagnostic.open_float, { desc = 'Open [D]iagnostic In Hover' })
vim.keymap.set('n', '<leader>i', toggle_inlay, { desc = 'Toggle [I]nlay Hints' })

-- LSP: Hovers
local border = 'single'
local function signature_help()
  vim.lsp.buf.signature_help { border = border, max_width = 140, max_height = 30 }
end
vim.keymap.set('n', 'K', function()
  vim.lsp.buf.hover { border = border, max_width = 140, max_height = 30 }
end, { desc = 'Hover' })
vim.keymap.set('i', '<C-S>', signature_help, { desc = 'Signature Documentation' })
vim.keymap.set('n', '<C-S>', signature_help, { desc = 'Signature Documentation' })

-- LSP: Jumps
vim.keymap.set('n', 'gd', vim.lsp.buf.definition, { desc = '[G]oto [D]efinition' })
vim.keymap.set('n', 'gt', vim.lsp.buf.type_definition, { desc = '[G]oto [T]ype Definition' })
vim.keymap.set('n', 'gD', vim.lsp.buf.declaration, { desc = '[G]oto [D]eclaration' })

-- LSP: Previews
local goto_preview = require 'goto-preview'
vim.keymap.set('n', 'gpd', goto_preview.goto_preview_definition, { desc = '[G]oto [P]review [D]efinition' })
vim.keymap.set('n', 'gpr', goto_preview.goto_preview_references, { desc = '[G]oto [P]review [R]eferences' })
vim.keymap.set('n', 'gpt', goto_preview.goto_preview_type_definition, { desc = '[G]oto [P]review [T]ype Definition' })
vim.keymap.set('n', 'gpi', goto_preview.goto_preview_implementation, { desc = '[G]oto [P]review [I]mplementation' })
vim.keymap.set('n', 'gpD', goto_preview.goto_preview_declaration, { desc = '[G]oto [P]review [D]eclaration' })
vim.keymap.set('n', 'gP', goto_preview.close_all_win, { desc = 'Close All [P]reviews' })

-- LSP: Search
local telescope_builtin = require 'telescope.builtin'
vim.keymap.set('n', '<leader>gd', telescope_builtin.lsp_definitions, { desc = '[G]et [D]efinition' })
vim.keymap.set('n', '<leader>gtd', telescope_builtin.lsp_type_definitions, { desc = '[G]et [T]ype [D]efinition' })
vim.keymap.set('n', 'gr', telescope_builtin.lsp_references, { desc = '[G]et [R]eferences' })
vim.keymap.set('n', '<leader>ds', telescope_builtin.lsp_document_symbols, { desc = '[D]ocument [S]ymbols' })
vim.keymap.set('n', '<leader>ws', telescope_builtin.lsp_dynamic_workspace_symbols, { desc = '[W]orkspace [S]ymbols' })
vim.keymap.set('n', 'gi', telescope_builtin.lsp_implementations, { desc = '[G]et [I]mplementation' })
vim.keymap.set('n', 'gI', telescope_builtin.lsp_incoming_calls, { desc = '[G]et [I]ncoming Calls' })
vim.keymap.set('n', 'gO', telescope_builtin.lsp_outgoing_calls, { desc = '[G]et [O]utgoing Calls' })

-- Goto: symbols
vim.keymap.set('n', 'gs', telescope_builtin.lsp_document_symbols, { desc = '[G]oto document [S]ymbol' })
vim.keymap.set('n', 'gS', telescope_builtin.lsp_dynamic_workspace_symbols, { desc = '[G]oto workspace [S]ymbol' })

-- Goto: diagnostics by severity (]d / [d above jump to any severity)
local severity = vim.diagnostic.severity
vim.keymap.set('n', ']e', function()
  vim.diagnostic.jump { count = 1, severity = severity.ERROR, float = true }
end, { desc = 'Go to next [E]rror' })
vim.keymap.set('n', '[e', function()
  vim.diagnostic.jump { count = -1, severity = severity.ERROR, float = true }
end, { desc = 'Go to previous [E]rror' })
vim.keymap.set('n', ']w', function()
  vim.diagnostic.jump { count = 1, severity = severity.WARN, float = true }
end, { desc = 'Go to next [W]arning' })
vim.keymap.set('n', '[w', function()
  vim.diagnostic.jump { count = -1, severity = severity.WARN, float = true }
end, { desc = 'Go to previous [W]arning' })

-- Goto: git hunks (gitsigns)
vim.keymap.set('n', ']h', function()
  require('gitsigns').nav_hunk 'next'
end, { desc = 'Go to next git [H]unk' })
vim.keymap.set('n', '[h', function()
  require('gitsigns').nav_hunk 'prev'
end, { desc = 'Go to previous git [H]unk' })

-- Goto: last edit
vim.keymap.set('n', 'gl', '`.', { desc = '[G]oto [L]ast edit position' })
