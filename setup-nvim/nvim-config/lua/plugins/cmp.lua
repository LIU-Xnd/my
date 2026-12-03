--------------------------------------------------------------------------------
-- cmp.lua —— 代码补全 (nvim-cmp + LuaSnip)
--------------------------------------------------------------------------------
-- 目标: 在插入模式下提供补全菜单, 并把 LSP(pyright)的补全结果接进来。
--
-- 【依赖关系】
--   nvim-cmp          —— 补全引擎/前端, 负责显示菜单、接受候选
--   cmp-nvim-lsp      —— 桥接: 把 LSP 的 completion 请求转成 cmp 的候选源
--   cmp-nvim-lua      —— 给 Lua 文件本身提供补全(写 nvim 配置时有用)
--   LuaSnip           —— 片段引擎, LSP 的 snippet 靠它展开
--   friendly-snippets —— 一批通用代码片段(LuaSnip 的片段库)
--
-- 【按键映射】(在插入模式下生效)
--   <C-L>      手动唤起补全菜单   ← l for lsp
--   <C-e>      关闭补全菜单
--   <CR>       接受当前选中项(如果菜单没开, 正常换行)
--   <Tab>      补全菜单开着 → 选下一项; 没开 → 正常的缩进/制表
--   <S-Tab>    补全菜单开着 → 选上一项; 没开 → 反向缩进
--   <C-b>      文档窗向上滚 4 行
--   <C-f>      文档窗向下滚 4 行
--   <C-u>      文档窗向上滚 12 行(大步)
--   <C-d>      文档窗向下滚 12 行(大步)
--
-- 【两个浮窗的区别】(这是最容易搞混的地方)
--   1) 候选列表 —— <C-L> 弹出的那列条目。
--      滚动靠「移动选中项」: <Tab>/<S-Tab> 或 <C-n>/<C-p>。
--      选中项移动时列表自动跟随滚动。
--      ★ 这个浮窗不支持鼠标滚轮(nvim-cmp 源码里没有任何 mouse/ScrollWheel
--        处理), 只有键盘。
--   2) 文档窗 —— 侧边显示当前选中候选的文档(函数签名、参数类型、docstring)。
--      随补全自动弹出(默认 auto_open = true), 用 <C-b>/<C-f>/<C-u>/<C-d> 滚动。
--      ★ 这个窗支持鼠标滚轮(它是普通浮窗 buffer)。
--
-- 【自动补全是关掉的】
--   completion.autocomplete = false —— 只有按 <C-L> 才真正向 pyright 发请求。
--   见下面「为什么用 <C-L> 而不是 <S-Space>」那段之后的详细注释。
--
-- 【为什么用 <C-L> 而不是 <S-Space>】
--   Shift+Space 在很多终端里发不出去 —— Windows Terminal / WSL 默认终端
--   对 Shift+Space 的处理各不相同, 常见结果是「按了没反应」或被终端
--   自己吃掉。Ctrl+L 是标准控制字符(^L, ASCII 12), 所有终端都能送达。
--
--   占用情况已核实:
--     * insert 模式下 Neovim 没有给 <C-L> 任何默认映射
--       (normal 模式的 <C-L> 是 nohlsearch|diffupdate, 不同模式不冲突)
--     * nvim-cmp 的 preset.insert 只占 <C-n> <C-p> <C-y> <C-e> <Down> <Up>
--     * 已装的插件(buffline/cmp/LuaSnip/lspconfig)都没绑 <C-L>
--
--   注意: 在真正的 TTY 里, Ctrl+L 有时是终端的「清屏」键, 但 nvim 接管
--   整个屏幕后终端不再处理它, 所以在 nvim 里按 <C-L> 是安全的。
--   若你的终端确实拦截了, 备选: <C-x><C-o>(Neovim 内建补全)或改用 <C-Space>。
--
-- 【cmp.mapping.preset.insert(...)】
--   返回一张「插入模式按键 → 动作」的表。第一个参数是 preset 里的基础映射,
--   在它之上再传一张自定义表来覆盖/新增。
--   cmp.mapping.complete()  → 打开补全菜单
--   cmp.mapping.abort()     → 关闭补全菜单
--   cmp.mapping.confirm()   → 接受选中项
--   fallback 参数: 当自定义函数自己不想处理这个键时, 把它交还给默认行为。
--------------------------------------------------------------------------------

return {
    {
        -- 补全主插件
        "hrsh7th/nvim-cmp",

        -- 这些依赖会先于 nvim-cmp 装好并进入 runtimepath, 这样 nvim-cmp
        -- 初始化时就能找到它们注册的 source。
        dependencies = {
            "hrsh7th/cmp-nvim-lsp",
            "hrsh7th/cmp-nvim-lua",
        },

        -- opts 用函数形式, 可以在运行时修改配置, 比静态表更灵活。
        -- 第一个参数是 lazy.nvim 传入的插件对象, 第二个是用户已有的 opts。
        opts = function(_, opts)
            local cmp = require("cmp")

            -- 用户可能已经在别处配置过 nvim-cmp, 这里做增量合并而不是覆盖
            opts = opts or {}

            -- 补全窗口的显示选项
            opts.completion = opts.completion or {
                -- menu     → 显示菜单
                -- menuone  → 补全菜单只显示一行(配合 <Tab> 逐项浏览)
                -- noselect → 默认不预选第一项, 避免直接敲回车就误接受
                completeopt = "menu,menuone,noselect",
            }

            -- ★ 关掉自动补全 —— 只有按 <C-L> 才真正触发
            --
            --   默认值是 { types.cmp.TriggerEvent.TextChanged }, 意思是每敲一个
            --   字符就向所有 source 发一次请求。对 pyright 来说这意味着: 每敲
            --   一个字母就启动一次类型分析请求, 算力全浪费在「你还没打算接受
            --   任何候选」的时候。关掉后按 <C-L> 才发一次请求。
            --
            --   源码依据 (lua/cmp/core.lua 的 core.on_change):
            --     if vim.tbl_contains(config.get().completion.autocomplete or {}, trigger_event) then
            --       self:complete(ctx)   -- ← 向每个 source 发请求(贵)
            --     else
            --       self:filter()        -- ← 只过滤已有条目(便宜)
            --     end
            --
            --   文档: :help cmp-config.completion.autocomplete
            --     "If set to false, then completion is only invoked manually"
            --
            --   注意: autocmd 监听本身还在(InsertEnter / TextChangedI), 只是
            --   不再发起请求, 所以几乎没有开销。
            opts.completion.autocomplete = false

            -- 按键映射表
            opts.mapping = cmp.mapping.preset.insert({
                -- 手动唤起补全菜单。
                -- <C-L> 是控制字符, 终端一定送得到(不像 <S-Space>)。
                -- insert 模式下 Neovim 默认不占用这个键, 不会被覆盖。
                ["<C-L>"] = cmp.mapping.complete(),

                -- 关闭补全菜单
                ["<C-e>"] = cmp.mapping.abort(),

                -- 接受选中项。select = true 表示若当前项是文本(非 snippet)就
                -- 直接插入, 而不是先进入 snippet 的编辑状态。
                ["<CR>"] = cmp.mapping.confirm({ select = true }),

                -- 滚动文档窗。delta 是行数, 正数向下, 负数向上。
                -- 这四个键只影响「文档窗」, 不会移动候选列表的选中项。
                --
                -- 两组不同的步长, 方便快速定位:
                --   <C-b> / <C-f>   小步(4 行)   —— 精调
                --   <C-u> / <C-d>   大步(12 行)  —— 快速翻
                --
                -- ★ 关于 <C-d> / <C-u> 覆盖了原生键位的问题:
                --   insert 模式下 <C-d> 是「删除一个 shiftwidth 的缩进」
                --   (:help i_CTRL-D), <C-u> 是「删到行首」。直接覆盖会破坏
                --   Python 的缩进编辑。
                --   但 cmp.mapping.scroll_docs() 带了 fallback: 文档窗不可见时
                --   cmp.scroll_docs() 返回 false, 此时 fallback() 会把按键
                --   原样交还给 Neovim, 原生行为照常生效。
                --   也就是说: 文档窗开着 → 滚动文档; 没开 → 正常删缩进。
                --
                --   源码依据 (lua/cmp/config/mapping.lua):
                --     mapping.scroll_docs = function(delta)
                --       return function(fallback)
                --         if not require('cmp').scroll_docs(delta) then
                --           fallback()      -- ← 交还原键
                --         end
                --       end
                --     end
                ["<C-b>"] = cmp.mapping.scroll_docs(-4),
                ["<C-f>"] = cmp.mapping.scroll_docs(4),
                ["<C-u>"] = cmp.mapping.scroll_docs(-12),
                ["<C-d>"] = cmp.mapping.scroll_docs(12),

                -- Tab: 菜单开着就选下一项, 没开着就走原来的行为(缩进)
                ["<Tab>"] = cmp.mapping(function(fallback)
                    if cmp.visible() then
                        cmp.select_next_item()
                    else
                        fallback()
                    end
                end, { "i", "s" }), -- "i"=插入模式, "s" = select 模式

                -- Shift+Tab: 菜单开着就选上一项, 没开着就走原来的行为
                ["<S-Tab>"] = cmp.mapping(function(fallback)
                    if cmp.visible() then
                        cmp.select_prev_item()
                    else
                        fallback()
                    end
                end, { "i", "s" }),
            })

            -- 候选来源的优先顺序:
            --   1) nvim_lsp —— LSP 服务器返回的补全(pyright 的类型信息就靠它)
            --   2) nvim_lua —— Lua 语言的补全
            --   3) buffer —— 当前 buffer 里出现过的词(放在最后兜底)
            opts.sources = cmp.config.sources({
                { name = "nvim_lsp" },
                { name = "nvim_lua" },
            }, {
                { name = "buffer" },
            })

            return opts
        end,
    },

    {
        -- 片段引擎。pyright 的补全里可能带 snippet(比如带默认参数签名的函数),
        -- 需要 LuaSnip 来展开。
        "L3MON4D3/LuaSnip",

        -- event = "InsertEnter": 只在进入插入模式时加载。片段引擎平时用不到,
        -- 延迟加载可以让启动更快。
        event = "InsertEnter",

        dependencies = { "rafamadriz/friendly-snippets" },

        opts = {
            -- LSP 请求 snippet 展开时调这个函数, 交给 luasnip 处理
            expand = function(args)
                require("luasnip").lsp_snippet(args)
            end,
        },
    },
}
