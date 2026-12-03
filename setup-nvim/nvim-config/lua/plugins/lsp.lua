--------------------------------------------------------------------------------
-- lsp.lua —— LSP 配置 (nvim-lspconfig + pyright)
--------------------------------------------------------------------------------
-- 目标: 让 Neovim 0.11+ 用 pyright 给 Python 代码提供补全、跳转、诊断。
--
-- 【Neovim 版本要求】
--   本配置使用 vim.lsp.config() / vim.lsp.enable() 这套新 API, 需要 Neovim
--   0.11 及以上。当前实测版本: NVIM v0.12.7。
--   旧写法 require("lspconfig").pyright.setup{...} 已废弃, 现在只是警告,
--   将来会直接报错, 所以不要再用。
--
-- 【本机环境约定】
--   * 发行版: WSL Ubuntu (本地) / server41 Ubuntu 20.04 (远程), 用户 liuxd
--   * conda:   自动探测 —— WSL 是 ~/miniforge3, server41 是 ~/miniconda3
--              (见下面 conda_root())
--   * pyright: 装在 conda base 里 → <conda_root>/bin/pyright-langserver
--              版本 1.1.414, 由 conda-forge 的 pyright 包提供(自带 nodejs)
--   * nvim:    ~/.local/bin/nvim → nvim-source*/bin/nvim
--              (WSL 0.12.7; server41 从源码编译, 因为官方包要 GLIBC_2.34
--               而 server41 是 glibc 2.31)
--
-- 【换机器 / 换安装位置时的做法】
--   本文件不写死 pyright 的绝对路径, 而是由 executable() 按固定顺序找。
--   如果 pyright 装在别的地方(比如 npm 全局目录、某个 venv、/opt/pyright),
--   建一条 symlink 指过去就行, 配置一个字都不用改:
--       ln -s <真正的 pyright-langserver 路径> ~/.local/bin/pyright-langserver
--   symlink 优先级高于 PATH, 不会被 PATH 顺序意外盖掉。
--   详见下面 executable() 的注释。
--
-- 【解释器如何跟随 conda】
--   pyright 本身只是类型检查器, 它分析代码时要调用一个「真实的 Python 解释器」
--   来获取标准库和第三方包的类型信息。这个解释器就是 pythonPath。
--   本配置的做法:
--     1) 读取 vim.env.CONDA_PREFIX —— 启动 nvim 的那个 shell 里激活的 conda
--        环境路径, 例如 /home/liuxd/miniforge3/envs/demo-proj
--     2) 拼出该环境下的解释器 <CONDA_PREFIX>/bin/python
--     3) 如果没有激活任何环境(CONDA_PREFIX 为空), 回退到 base 的 python
--   注意: pythonPath 是 nvim 启动那一刻读进来的。之后再 `conda activate` 不会
--   自动改变它, 需要重启 nvim, 或者用下面提供的命令即时切换:
--       :LspPyrightSetPythonPath /path/to/python
--
-- 【安装 pyright 的命令】(已执行过, 重装时用)
--   ~/miniforge3/bin/conda install -y -n base -c conda-forge pyright
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
-- conda_root()
--------------------------------------------------------------------------------
-- 返回 conda 安装根目录(里面有 bin/ 和 envs/), 找不到返回 nil。
--
-- 不写死路径, 因为不同机器上的 conda 装法不一样:
--   * WSL   → ~/miniforge3   (conda-forge 装的 miniforge)
--   * server41 → ~/miniconda3 (Anaconda 官方 miniconda)
-- 写死任何一个都会让另一台机器的 pyright 找不到解释器。
--
-- 优先用 CONDA_EXE(conda 自己设的环境变量), 再试常见目录名。
--------------------------------------------------------------------------------
local function conda_root()
    -- conda 初始化后会设 CONDA_EXE, 直接从它反推根目录
    if vim.env.CONDA_EXE and vim.env.CONDA_EXE ~= "" then
        local root = vim.fn.fnamemodify(vim.env.CONDA_EXE, ":h:h")
        if vim.fn.isdirectory(root) == 1 then
            return root
        end
    end

    for _, name in ipairs({ "miniforge3", "miniconda3", "anaconda3", "miniconda", "conda" }) do
        local dir = vim.fn.expand("~/" .. name)
        if vim.fn.isdirectory(dir .. "/bin") == 1 then
            return dir
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- executable(name)
--------------------------------------------------------------------------------
-- 解析可执行文件的绝对路径, 找不到时返回裸名字。
--
-- 【查找顺序】(第一个可用的就赢)
--   1) ~/.local/bin/<name>  ← 优先! 这是「指哪指哪」的开关
--   2) PATH 里搜 (exepath)
--   3) <conda_root>/bin/<name>  ← conda base 兜底
--   4) 返回裸名字(让 LSP 报「找不到命令」这种明确的错)
--
-- 【为什么 ~/.local/bin 排第一】
--   那是 symlink 的位置。写法:
--       ln -s <pyright 真正的位置> ~/.local/bin/pyright-langserver
--   好处是「配置」和「安装位置」解耦: 换机器、pyright 装在别的路径
--   (比如 /opt/pyright、某个 venv、npm 全局目录), 只要改这条 symlink,
--   本文件一个字都不用动。而且 symlink 是显式声明, 优先级高于 PATH,
--   不会被 PATH 顺序意外盖掉。
--
--   顺带解决了 WSL 的一个经典坑: Windows 侧的 PATH 会渗进 WSL, 用裸名字
--   可能命中 Windows 版二进制(和 WSL 路径不兼容, LSP 起不来)。
--   绝对路径 + symlink 就没有这个问题。
--
-- 【为什么还要 PATH 和 conda 兜底】
--   不是每台机器都会先建 symlink。symlink 缺失时仍要能自动工作:
--     * PATH —— 交互式 shell 里 conda 初始化过, 直接能找到
--     * conda base —— nvim 从 tmux / 桌面 / VS Code remote 启动时, PATH
--       里没有 conda 的 bin, 这条兜底救命
--
-- 【悬空 symlink 怎么办】
--   vim.fn.executable() 会跟随 symlink 解析目标, 目标是死链时返回 0,
--   于是自动落到下一条候选, 不会把 nvim 卡死。
--------------------------------------------------------------------------------
local function executable(name)
    -- 1) 用户显式指定的 symlink —— 优先级最高
    local link = vim.fn.expand("~/.local/bin/" .. name)
    if vim.fn.executable(link) == 1 then
        return link
    end

    -- 2) 按当前 PATH 找
    local found = vim.fn.exepath(name)
    if found ~= "" then
        return found
    end

    -- 3) conda base 兜底(nvim 非交互启动时 PATH 里没有 conda)
    local root = conda_root()
    if root then
        local fallback = root .. "/bin/" .. name
        if vim.fn.executable(fallback) == 1 then
            return fallback
        end
    end

    -- 4) 都找不到, 交回裸名字
    return name
end

--------------------------------------------------------------------------------
-- conda_python()
--------------------------------------------------------------------------------
-- 返回「当前应该给 pyright 用的解释器」绝对路径, 一个都找不到时返回 nil。
--
-- 候选顺序:
--   1) $CONDA_PREFIX/bin/python  —— 启动 nvim 时激活的 conda 环境
--   2) <conda_root>/bin/python  —— conda base(没有激活环境时的默认)
--
-- 用 vim.fn.executable 逐个检查, 保证返回的路径真的能执行 —— 有些环境
-- 被删了但 CONDA_PREFIX 还留在环境变量里, 这种情况下会跳过它。
--------------------------------------------------------------------------------
local function conda_python()
    local candidates = {}
    -- 情况 A: 已经激活了某个 conda 环境(conda activate xxx)
    if vim.env.CONDA_PREFIX and vim.env.CONDA_PREFIX ~= "" then
        table.insert(candidates, vim.env.CONDA_PREFIX .. "/bin/python")
    end
    -- 情况 B: 没激活任何环境, 用 base
    local root = conda_root()
    if root then
        table.insert(candidates, root .. "/bin/python")
    end

    for _, py in ipairs(candidates) do
        if vim.fn.executable(py) == 1 then
            return py
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- 插件 spec
--------------------------------------------------------------------------------
return {
    {
        -- nvim-lspconfig 提供各语言服务器的配置片段(lsp/pyright.lua),
        -- 它和 Nvim 内置的 vim.lsp 客户端配合工作。
        "neovim/nvim-lspconfig",

        -- init 里做注册, 而不是 opts。原因是执行时机:
        --   init  → 插件目录已经进入 runtimepath, vim.lsp.config 能找到
        --            插件自带的 lsp/pyright.lua 并与我们的配置合并
        --   opts  → 可能在 runtimepath 就绪前执行, 那时找不到 pyright 的默认
        --            配置(比如 root_markers、on_attach), 会丢默认值
        init = function()
            vim.lsp.config("pyright", {
                -- 启动命令。--stdio 表示用标准输入输出通信(LSP 通用方式)
                cmd = { executable("pyright-langserver"), "--stdio" },

                -- 只对 python 文件生效
                filetypes = { "python" },

                -- 「项目根目录」的判定标志。pyright 会在根目录下查找配置和
                -- 导入路径。从文件所在目录往上走, 第一个含这些标志的目录就是根。
                -- pyrightconfig.json 是 pyright 自己的配置文件(可写
                -- venvPath / include / exclude / typeCheckingMode 等)。
                root_markers = {
                    "pyrightconfig.json",
                    "pyproject.toml",
                    "setup.py",
                    "setup.cfg",
                    "requirements.txt",
                    "Pipfile",
                    ".git",
                },

                -- settings 会被原样发给语言服务器
                settings = {
                    pyright = {
                        -- 关掉 "tagged hint"(如「这是测试」「这是 deprecated」这类
                        -- 灰色标记)。默认开启时噪音太多, Neovim 会把它当普通
                        -- diagnostic 显示, 很吵。
                        disableTaggedHints = true,
                    },
                    python = {
                        -- ★ 核心: 告诉 pyright 用哪个解释器 → 决定它去哪找
                        --   标准库和 site-packages, 也就决定了补全里能不能看到
                        --   numpy / pandas / torch 这些包的类型信息。
                        pythonPath = conda_python(),

                        analysis = {
                            -- 自动在项目根目录搜索导入路径(site-packages 等),
                            -- 免得在每个项目里都写 extraPaths
                            autoSearchPaths = true,
                            -- 允许使用第三方库的源码来做类型推断(比只有 .pyi
                            -- 存根更宽松, 对没写类型标注的库也能给出推断)
                            useLibraryCodeForTypes = true,
                            -- 只诊断「已经打开的文件」。
                            -- "workspace" 模式会扫整个项目, 大项目里非常慢,
                            -- 会卡住 UI。
                            diagnosticMode = "openFilesOnly",
                        },
                    },
                },

                -- on_attach 在 LSP 客户端绑定到某个 buffer 时触发。
                -- 这里用它注册一个 buffer 级别的用户命令, 用于即时切换解释器。
                on_attach = function(client, bufnr)
                    vim.api.nvim_buf_create_user_command(bufnr, "LspPyrightSetPythonPath", function(args)
                        -- args.args 就是命令后面跟的路径参数
                        local path = vim.trim(args.args)
                        -- 合并进 client.settings。注意要读 client.settings 而不是
                        -- 重新调 vim.lsp.config(), 因为后者改的是全局配置,
                        -- 对已经启动的 client 不生效。
                        client.settings = vim.tbl_deep_extend("force", client.settings or {}, {
                            python = { pythonPath = path },
                        })
                        -- 通知服务器配置变了, 让 pyright 重新解析
                        client:notify("workspace/didChangeConfiguration", { settings = nil })
                    end, {
                        desc = "Reconfigure pyright with the provided python path",
                        nargs = 1,       -- 恰好一个参数
                        complete = "file" -- 参数补全走文件名补全
                    })
                end,
            })

            -- 真正启用这个 server。vim.lsp.enable 之后, 打开 python 文件时
            -- Neovim 会自动为该 filetype 启动 pyright。
            vim.lsp.enable("pyright")
        end,
    },
}
