local M = {}

function M.setup()
    hl.monitor({ output = "DP-1", mode = "1920x1080@180.00", position = "0x0", scale = 1, bitdepth = 8, cm = "srgb", supports_wide_color = -1 })
    hl.monitor({ output = "HDMI-A-1", mode = "1366x768@59.79", position = "-1366x97", scale = 1 })

    -- ============================================================
    -- WORKSPACES
    -- ============================================================
    hl.workspace_rule({ workspace = 1, monitor = "DP-1", persistent = true })
    hl.workspace_rule({ workspace = 2, monitor = "DP-1", persistent = true })
    hl.workspace_rule({ workspace = 3, monitor = "DP-1", persistent = true })
    hl.workspace_rule({ workspace = 4, monitor = "DP-1", persistent = true })
    hl.workspace_rule({ workspace = 5, monitor = "DP-1", persistent = true })
    hl.workspace_rule({ workspace = 6, monitor = "HDMI-A-1", persistent = true, default = true })
end

return M
