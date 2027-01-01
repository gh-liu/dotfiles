-- Apply with `rex do setup_client` or `rex do ~/.config/rex/setup_client.lua`.
-- Checked against Rex.app 1.0.2 (2522) / rex 1.0.1 (API rev 31).
-- Available settings and enum values live in api.lua; omitted entries are not reset.
-- Import themes on a new machine before selecting them:
-- rex do client.theme.import path='/Applications/Ghostty.app/Contents/Resources/ghostty/themes/Nord'
-- rex do client.theme.import path='/Applications/Ghostty.app/Contents/Resources/ghostty/themes/Nord Light'
local function setup_client()
        -- Notifications
        rex.client.queue("client.setting.notifications.overview.position", { value = "bottom_right" } --[[@as RexClientSettingNotificationsOverviewPositionActionArgs]])
        rex.client.queue("client.setting.notifications.activity.sounds", { value = false })
        rex.client.queue("client.setting.notifications.activity.status_working", {
                value = true,
                tabs = true,
                notifications = false,
                dock_badge = false,
                sound = false,
                sound_name = "loading"
        } --[[@as RexClientSettingNotificationsActivityStatusWorkingActionArgs]])

        -- Interface (style and tint share state; set style before tint)
        rex.client.queue("client.setting.interface.appearance.scheme", { value = "dark" } --[[@as RexClientSettingInterfaceAppearanceSchemeActionArgs]])
        rex.client.queue("client.setting.interface.appearance.style", { value = "classic" } --[[@as RexClientSettingInterfaceAppearanceStyleActionArgs]])
        rex.client.queue("client.setting.interface.appearance.tint", { value = true })
        rex.client.queue("client.setting.interface.toolbar.layout", { value = "left" } --[[@as RexClientSettingInterfaceToolbarLayoutActionArgs]])
        rex.client.queue("client.setting.interface.tabs.color", { value = "active_panes" } --[[@as RexClientSettingInterfaceTabsColorActionArgs]])
        rex.client.queue("client.setting.interface.tabs.shell_icon_theme", { value = "default" } --[[@as RexClientSettingInterfaceTabsShellIconThemeActionArgs]])
        rex.client.queue("client.setting.interface.tabs.count", { value = 3 })
        rex.client.queue("client.setting.interface.panes.density", { value = "compact" } --[[@as RexClientSettingInterfacePanesDensityActionArgs]])
        rex.client.queue("client.setting.interface.panes.headers", { value = "always_show" } --[[@as RexClientSettingInterfacePanesHeadersActionArgs]])
        rex.client.queue("client.setting.interface.window.sidebar_swipe", { value = "swipe" } --[[@as RexClientSettingInterfaceWindowSidebarSwipeActionArgs]])
        rex.client.queue("client.setting.interface.pane_padding.vertical", { value = 6 })
        rex.client.queue("client.setting.interface.pane_padding.program_background", { value = false })
        rex.client.queue("client.setting.interface.launch.show_window", { value = true })

        -- Themes (names work across machines; custom theme IDs do not)
        rex.client.queue("client.setting.themes.light.palette", { value = "Nord Light" })
        rex.client.queue("client.setting.themes.dark.palette", { value = "Nord" })
        rex.client.queue("client.setting.themes.dark.extended_palette", { value = true })

        -- Terminal (setting interval enables custom mode; restore blink preset afterwards)
        rex.client.queue("client.setting.terminal.typography.font", { value = "Maple Mono NL NF CN" })
        rex.client.queue("client.setting.terminal.typography.size", { value = 15 })
        rex.client.queue("client.setting.terminal.cursor.interval", { value = 750 })
        rex.client.queue("client.setting.terminal.cursor.blink", { value = "slow" } --[[@as RexClientSettingTerminalCursorBlinkActionArgs]])
        rex.client.queue("client.setting.terminal.cursor.style", { value = "bar" } --[[@as RexClientSettingTerminalCursorStyleActionArgs]])
        rex.client.queue("client.setting.terminal.keyboard.option", { value = "left_sends_alt" } --[[@as RexClientSettingTerminalKeyboardOptionActionArgs]])
        rex.client.queue("client.setting.terminal.scrolling.smooth", { value = true })

        -- Developer
        rex.client.queue("client.setting.developer.mode.enabled", { value = true })
end

-- require passes the module name; standalone `rex do` passes no varargs.
if ... == "setup_client" then
        return setup_client
end
setup_client()
