#Requires AutoHotkey v2
#SingleInstance Force
Persistent
SetWorkingDir A_ScriptDir

; 版本标识
scriptVersion := "0.9.1"
try A_TrayMenu.Tip := "KeyCounter " scriptVersion

;-------------------------
; 配置
;-------------------------
#Include counter.ahk
#Include keyboard.ahk
global counter := 0
global apiPort := 55555
global isLoggedIn := 0
global loggedInEmail := ""

;-------------------------
; 全局变量
;-------------------------
global isGuiShown := 0

global dashboardPid := 0
global apiPid := 0
global lastSittingReminderTime := 0
global lastTenosynovitisReminderTime := 0
global lastWaterReminderTime := 0
global continuousSessionStart := 0

global lastTrayLang := ""
global dashboardHash := ""

;-------------------------
; 启动与登录流程
;-------------------------
StartUp() {
    global
    SetWorkingDir A_ScriptDir
    ; 登录场景：API 后台启动，不阻塞 Electron 登录窗弹出
    StartApi(false)
    ; 统一走 Electron 登录窗口：
    ; - 有有效 session：Electron 自己显示“登录成功/欢迎”界面后退出
    ; - 无 session：用户输入账号密码，成功后退出
    if (!ShowLoginElectron()) {
        ExitApp()
    }
    StartAfterLogin()
}

IsApiHealthy() {
    return CloudHttp("GET", "/api/summary")["Status"] = 200
}

StartApi(waitForReady := true) {
    global apiPid, apiPort
    apiScript := A_ScriptDir "\api\index.js"
    if (IsApiHealthy())
        return
    if (apiPid && apiPid != 0) {
        try ProcessClose(apiPid)
        apiPid := 0
        Sleep(200)
    }
    try Run('node "' apiScript '"', A_ScriptDir, "Hide", &apiPid)
    if (!waitForReady)
        return
    Loop 20 {
        Sleep(100)
        if (IsApiHealthy())
            break
    }
}

TryAutoLogin() {
    ; 调用 /api/cloud/bootstrap 然后 /api/cloud/me
    CloudHttp("POST", "/api/cloud/bootstrap")
    resp := CloudHttp("GET", "/api/cloud/me")
    if (resp["Status"] != 200)
        return false
    if !RegExMatch(resp["Text"], '"ok"\s*:\s*true')
        return false
    email := ""
    if RegExMatch(resp["Text"], '"email"\s*:\s*"([^"]+)"', &m)
        email := m[1]
    if (email = "")
        return false
    ; 优先使用 displayName 作为欢迎显示名
    displayName := ""
    if RegExMatch(resp["Text"], '"displayName"\s*:\s*"([^"]+)"', &m2)
        displayName := m2[1]
    global loggedInEmail, isLoggedIn
    loggedInEmail := (displayName != "") ? displayName : email
    isLoggedIn := 1
    return true
}

ShowLoginElectron() {
    global loggedInEmail, isLoggedIn, apiPort
    isLoggedIn := 0
    loggedInEmail := ""
    loginDir := A_ScriptDir "\login"
    electronExe := ResolveElectronExe()
    exitCode := 1
    if (electronExe != "") {
        exitCode := RunWait('"' electronExe '" "' loginDir '" ' apiPort, loginDir)
    } else {
        exitCode := RunWait('npx electron . ' apiPort, loginDir)
    }
    if (exitCode != 0)
        return false
    ; 登录成功，session 已由 API 保存，刷新获取用户信息
    if (!TryAutoLogin())
        return false
    return true
}

CloudHttp(method, path, body := "") {
    global apiPort
    url := "http://127.0.0.1:" apiPort path
    http := ComObject("WinHttp.WinHttpRequest.5.1")
    http.Open(method, url, false)
    if (method = "POST" || method = "PUT")
        http.SetRequestHeader("Content-Type", "application/json")
    try {
        http.Send(body)
        status := http.Status
        text := http.ResponseText
    } catch {
        status := 0
        text := ""
    }
    return Map("Status", status, "Text", text)
}

StartAfterLogin() {
    global
    counter := VikiCounter(A_ScriptDir)
    counter.active := true
    FlushSave()
    BackupCounter()
    SetTimer(BackupCounter, 3600000)
    ResetHealthStatusOnStartup()
    InitGui()

    ; 托盘菜单与定时器
    SetTimer(CheckWidgetCommand, 500)
    SetTimer(CheckHealthCommand, 500)
    SetTimer(FlushSave, 2000)
    SetTimer(CheckHealthReminders, 30000)
    BuildTrayMenu()
}

; 根据 gui.ini Language 构建托盘菜单（支持中英文）
BuildTrayMenu() {
    global lastTrayLang
    lang := StrLower(IniRead("gui.ini", "Preferences", "Language", "zh"))
    if (lang != "en")
        lang := "zh"
    lastTrayLang := lang
    A_TrayMenu.Delete()
    if (lang = "en") {
        A_TrayMenu.Add("Open Dashboard", OpenDashboard)
        A_TrayMenu.Default := "Open Dashboard"
        A_TrayMenu.Add("Preferences", Preferences)
        A_TrayMenu.Add("Show Window", ShowGui)
        A_TrayMenu.Add("Hide Window", HideGui)
        A_TrayMenu.Add("Center widget", CenterWidget)
        A_TrayMenu.Add("Toggle theme", ToggleTheme)
        A_TrayMenu.Add()
        A_TrayMenu.Add("Update check", UpdateCheck)
        A_TrayMenu.Add("Open source", OpenSource)
        A_TrayMenu.Add()
        A_TrayMenu.Add("Reset", Reset)
        A_TrayMenu.Add("Exit", ExitAppLabel)
    } else {
        A_TrayMenu.Add("打开仪表盘", OpenDashboard)
        A_TrayMenu.Default := "打开仪表盘"
        A_TrayMenu.Add("设置", Preferences)
        A_TrayMenu.Add("显示悬浮框", ShowGui)
        A_TrayMenu.Add("隐藏悬浮框", HideGui)
        A_TrayMenu.Add("悬浮框居中", CenterWidget)
        A_TrayMenu.Add("切换主题", ToggleTheme)
        A_TrayMenu.Add()
        A_TrayMenu.Add("检查更新", UpdateCheck)
        A_TrayMenu.Add("开源地址", OpenSource)
        A_TrayMenu.Add()
        A_TrayMenu.Add("重置", Reset)
        A_TrayMenu.Add("退出", ExitAppLabel)
    }
}

A_MaxHotkeysPerInterval := 1000
RegisterKeyboard()
OnExit(SaveOnExit)
StartUp()

;-------------------------
; 悬浮框右键菜单命令
;-------------------------
CheckWidgetCommand() {
    global lastTrayLang, isLoggedIn
    ; 语言变更时重建托盘菜单
    if (isLoggedIn) {
        lang := StrLower(IniRead("gui.ini", "Preferences", "Language", "zh"))
        if (lang = "en")
            curLang := "en"
        else
            curLang := "zh"
        if (curLang != lastTrayLang)
            BuildTrayMenu()
    }
    widgetCmdFile := A_ScriptDir "\keycounter_widget_cmd.txt"
    if !FileExist(widgetCmdFile)
        return
    widgetCmd := FileRead(widgetCmdFile)
    FileDelete(widgetCmdFile)
    switch widgetCmd {
        case "OpenDashboard": OpenDashboard()
        case "Preferences": Preferences()
        case "ToggleTheme": ToggleTheme()
        case "UpdateCheck": UpdateCheck()
        case "OpenSource": OpenSource()
        case "Reset": Reset()
        case "LogoutAndRestart": DoLogoutAndRestart()
    }
}

;-------------------------
; 健康命令（Widget 长按确认）
;-------------------------
CheckHealthCommand() {
    global
    cmdFile := A_ScriptDir "\keycounter_health_cmd.txt"
    if !FileExist(cmdFile)
        return
    cmd := Trim(FileRead(cmdFile))
    FileDelete(cmdFile)
    switch cmd {
        case "WaterAck":
            global lastWaterReminderTime := A_Now
            IniWrite("0", "health_status.ini", "Status", "Water")
        case "SittingRestStart":
            IniWrite("2", "health_status.ini", "Status", "Sitting")
        case "SittingRestEnd":
            global continuousSessionStart := A_Now
            global lastSittingReminderTime := 0
            IniWrite("0", "health_status.ini", "Status", "Sitting")
    }
}

;-------------------------
; 鼠标事件（仅登录后启用）
;-------------------------
#HotIf IsObject(counter) && counter.active
~*LButton::counter.Record("MouseLeft")
~*RButton::counter.Record("MouseRight")
~*WheelUp::counter.Record("WheelUp")
~*WheelDown::counter.Record("WheelDown")
#HotIf

FlushSave() {
    global counter
    static notified := false
    if !IsObject(counter) || !counter.active
        return
    if counter.Flush()
        notified := false
    else if !notified {
        notified := true
        TrayTip("统计保存失败，将自动重试。请检查磁盘和目录权限。", "Viki")
    }
}

BackupCounter() {
    global counter
    if IsObject(counter) && !counter.Backup()
        TrayTip("统计备份未完成，请检查 backups 文件夹。", "Viki")
}

SaveOnExit(*) {
    global counter
    if IsObject(counter) && counter.active {
        counter.active := false
        if !counter.Flush() {
            counter.active := true
            TrayTip("保存未完成，请检查磁盘后重试退出。", "Viki")
            return 1
        }
        BackupCounter()
    }
    return 0
}

;-------------------------
; 健康提醒
;-------------------------
CheckHealthReminders() {
    CheckSittingReminder()
    CheckTenosynovitisReminder()
    CheckWaterReminder()
    WriteHealthStatus()
}

CheckSittingReminder() {
    global
    if !FileExist("gui.ini")
        return
    ; Sitting=2 表示用户已确认休息中，仅由长按绿灯结束
    sittingState := IniRead("health_status.ini", "Status", "Sitting", "0")
    if (sittingState = "2")
        return
    enabled := IniRead("gui.ini", "Preferences", "SittingEnabled", "1")
    if (enabled != "1")
        return
    sittingMins := Integer(IniRead("gui.ini", "Preferences", "SittingMinutes", "60"))
    cooldownMin := Integer(IniRead("gui.ini", "Preferences", "ReminderCooldown", "1"))
    now := A_Now
    idleMins := A_TimeIdlePhysical / 60000
    if (idleMins >= 3) {
        continuousSessionStart := now
        IniWrite("0", "health_status.ini", "Status", "Sitting")
        return
    }
    if (continuousSessionStart = 0)
        continuousSessionStart := now
    diffMins := -DateDiff(continuousSessionStart, now, "Minutes")
    if (diffMins < sittingMins) {
        IniWrite("0", "health_status.ini", "Status", "Sitting")
        return
    }
    if (lastSittingReminderTime > 0) {
        diffCooldown := -DateDiff(lastSittingReminderTime, now, "Minutes")
        if (diffCooldown < cooldownMin)
            return
    }
    lastSittingReminderTime := now
    continuousSessionStart := now
    IniWrite("1", "health_status.ini", "Status", "Sitting")
}

CheckTenosynovitisReminder() {
    global
    if !FileExist("gui.ini")
        return
    now := A_Now
    enabled := IniRead("gui.ini", "Preferences", "TenosynovitisEnabled", " ")
    if (enabled = "")
        enabled := IniRead("gui.ini", "Preferences", "ReminderEnabled", "1")
    if (enabled != "1")
        return
    kbThreshold := Integer(IniRead("gui.ini", "Preferences", "KeyboardThreshold", "50000"))
    mouseThreshold := Integer(IniRead("gui.ini", "Preferences", "MouseThreshold", "10000"))
    cooldownMin := Integer(IniRead("gui.ini", "Preferences", "ReminderCooldown", "1"))
    if (kbThreshold <= 0 && mouseThreshold <= 0) {
        IniWrite("0", "health_status.ini", "Status", "Tenosynovitis")
        return
    }
    todayMouse := counter.today["MouseLeft"] + counter.today["MouseRight"] + counter.today["WheelUp"] + counter.today["WheelDown"]
    exceeded := 0
    if (kbThreshold > 0 && counter.today["Keyboard"] >= kbThreshold)
        exceeded := 1
    if (mouseThreshold > 0 && todayMouse >= mouseThreshold)
        exceeded := 1
    if (exceeded = 0) {
        IniWrite("0", "health_status.ini", "Status", "Tenosynovitis")
        return
    }
    if (lastTenosynovitisReminderTime > 0) {
        diffMins := -DateDiff(lastTenosynovitisReminderTime, now, "Minutes")
        if (diffMins < cooldownMin)
            return
    }
    lastTenosynovitisReminderTime := now
    IniWrite("1", "health_status.ini", "Status", "Tenosynovitis")
}

CheckWaterReminder() {
    global
    if !FileExist("gui.ini")
        return
    enabled := IniRead("gui.ini", "Preferences", "WaterEnabled", "1")
    if (enabled != "1")
        return
    waterMins := Integer(IniRead("gui.ini", "Preferences", "WaterMinutes", "45"))
    cooldownMin := Integer(IniRead("gui.ini", "Preferences", "ReminderCooldown", "1"))
    now := A_Now
    if (lastWaterReminderTime = 0) {
        lastWaterReminderTime := now
        IniWrite("0", "health_status.ini", "Status", "Water")
        return
    }
    diffMins := -DateDiff(lastWaterReminderTime, now, "Minutes")
    if (diffMins < waterMins)
        return
    diffCooldown := -DateDiff(lastWaterReminderTime, now, "Minutes")
    if (diffCooldown < cooldownMin)
        return
    lastWaterReminderTime := now
    IniWrite("1", "health_status.ini", "Status", "Water")
}

; 启动时重置健康状态，避免重启后沿用上次的提醒状态
ResetHealthStatusOnStartup() {
    IniWrite("0", "health_status.ini", "Status", "Sitting")
    IniWrite("0", "health_status.ini", "Status", "Tenosynovitis")
    IniWrite("0", "health_status.ini", "Status", "Water")
}

WriteHealthStatus() {
    if !FileExist("health_status.ini") {
        IniWrite("0", "health_status.ini", "Status", "Sitting")
        IniWrite("0", "health_status.ini", "Status", "Tenosynovitis")
        IniWrite("0", "health_status.ini", "Status", "Water")
    }
}

;-------------------------
; GUI：悬浮框
;-------------------------
InitGui() {
    global isGuiShown := 1
    IniWrite("1", "gui.ini", "Floating", "Visible")
    widgetDir := A_ScriptDir "\widget"
    electronExe := widgetDir "\node_modules\electron\dist\electron.exe"
    if FileExist(electronExe) {
        try Run('"' electronExe '" .', widgetDir)
    } else {
        try Run('npx electron .', widgetDir)
    }
}

ShowGui(*) {
    global isGuiShown := 1
    IniWrite("1", "gui.ini", "Floating", "Visible")
}

HideGui(*) {
    global isGuiShown := 0
    IniWrite("0", "gui.ini", "Floating", "Visible")
}

^!h:: {
    global isGuiShown
    if (isGuiShown) {
        IniWrite("0", "gui.ini", "Floating", "Visible")
        isGuiShown := 0
    } else {
        IniWrite("1", "gui.ini", "Floating", "Visible")
        isGuiShown := 1
    }
}

;-------------------------
; 主题切换
;-------------------------
ToggleTheme(*) {
    current := IniRead("gui.ini", "Preferences", "Theme", "light")
    next := (current = "dark") ? "light" : "dark"
    IniWrite(next, "gui.ini", "Preferences", "Theme")
}

;-------------------------
; GUI：看板
;-------------------------
OpenDashboard(*) {
    global dashboardHash := ""
    OpenDashboardCore()
}

OpenDashboardToPrefs() {
    global dashboardHash := "#preferences"
    OpenDashboardCore()
}

ResolveElectronExe() {
    loginExe := A_ScriptDir "\login\node_modules\electron\dist\electron.exe"
    if FileExist(loginExe)
        return loginExe
    widgetExe := A_ScriptDir "\widget\node_modules\electron\dist\electron.exe"
    if FileExist(widgetExe)
        return widgetExe
    return ""
}

OpenDashboardCore() {
    global apiPid, dashboardPid, dashboardHash, apiPort
    SetWorkingDir(A_ScriptDir)
    hashPart := dashboardHash ?? ""
    ; 已打开则直接激活，避免重复冷启动 Electron
    if WinExist("KeyCounter Dashboard") {
        WinActivate("KeyCounter Dashboard")
        if (hashPart != "") {
            navFile := A_ScriptDir "\keycounter_dashboard_nav.txt"
            try FileDelete(navFile)
            try FileAppend(hashPart, navFile)
        }
        return
    }
    ; 不要“打开面板就重启 API”。优先复用已启动的 API；
    ; 如果 API 不可用，再启动一次并快速等待可用。
    resp := CloudHttp("GET", "/api/summary")
    if (resp["Status"] != 200) {
        StartApi()
        Loop 10 {
            Sleep(100)
            resp2 := CloudHttp("GET", "/api/summary")
            if (resp2["Status"] = 200)
                break
        }
    }
    dashboardDir := A_ScriptDir "\dashboard"
    electronExe := ResolveElectronExe()
    cmd := ""
    if (electronExe != "") {
        cmd := '"' electronExe '" "' dashboardDir '" ' apiPort
        if (hashPart != "")
            cmd .= ' "' hashPart '"'
        try Run(cmd, dashboardDir, , &dashboardPid)
    } else {
        cmd := 'npx --yes electron "' dashboardDir '" ' apiPort
        if (hashPart != "")
            cmd .= ' "' hashPart '"'
        try Run(cmd, dashboardDir, , &dashboardPid)
    }
    SetTimer(BringDashboardToFront, 200)
}

; 退出登录：关闭悬浮框和面板，弹出登录窗口
DoLogoutAndRestart() {
    global
    if SaveOnExit()
        return
    SetTimer(BackupCounter, 0)
    SetTimer(CheckWidgetCommand, 0)
    SetTimer(CheckHealthCommand, 0)
    SetTimer(FlushSave, 0)
    SetTimer(CheckHealthReminders, 0)
    if (apiPid && apiPid != 0) {
        try ProcessClose(apiPid)
        apiPid := 0
        Sleep(500)
    }
    CloseDashboardProcess()
    CloseWidgetProcess()
    try WinClose("KeyCounter Dashboard")
    try WinClose("KeyCounter Widget")
    Sleep(300)
    ; 清空托盘菜单，避免等待登录期间仍可打开 Dashboard
    A_TrayMenu.Delete()
    lang := StrLower(IniRead("gui.ini", "Preferences", "Language", "zh"))
    A_TrayMenu.Add((lang = "en") ? "Exit" : "退出", ExitAppLabel)
    ; 重新启动 API（登录窗口需要）
    StartApi(true)
    if (!ShowLoginElectron()) {
        ExitApp()
    }
    StartAfterLogin()
}

; 悬浮框居中：写入命令文件，由 Widget 读取并移动到主屏中央
CenterWidget(*) {
    centerFile := A_ScriptDir "\keycounter_center_widget.txt"
    try FileDelete(centerFile)
    try FileAppend("1", centerFile)
}

; 打开时置顶一次，不持续置顶
BringDashboardToFront() {
    static tries := 0
    tries += 1
    if WinExist("KeyCounter Dashboard") {
        WinActivate("KeyCounter Dashboard")
        SetTimer(BringDashboardToFront, 0)
        tries := 0
    } else if (tries >= 20) {
        SetTimer(BringDashboardToFront, 0)
        tries := 0
    }
}

;-------------------------
; 托盘菜单动作
;-------------------------
Preferences(*) {
    OpenDashboardToPrefs()
}

UpdateCheck(*) {
}

OpenSource(*) {
    Run("https://github.com/Van-Wu1/Viki-YourKeyCounter")
}

Reset(*) {
    global
    if SaveOnExit()
        return
    SetTimer(BackupCounter, 0)
    SetTimer(CheckWidgetCommand, 0)
    SetTimer(CheckHealthCommand, 0)
    SetTimer(FlushSave, 0)
    SetTimer(CheckHealthReminders, 0)
    if (apiPid && apiPid != 0) {
        try ProcessClose(apiPid)
        apiPid := 0
    }
    CloseDashboardProcess()
    CloseWidgetProcess()
    try WinClose("KeyCounter Dashboard")
    try WinClose("KeyCounter Widget")
    Reload()
}

ExitAppLabel(*) {
    global
    if SaveOnExit()
        return
    SetTimer(BackupCounter, 0)
    SetTimer(CheckWidgetCommand, 0)
    SetTimer(CheckHealthCommand, 0)
    SetTimer(FlushSave, 0)
    SetTimer(CheckHealthReminders, 0)
    if (apiPid && apiPid != 0) {
        try ProcessClose(apiPid)
        apiPid := 0
    }
    CloseDashboardProcess()
    CloseWidgetProcess()
    ; 关闭所有相关窗口（Dashboard、Widget、登录）
    try WinClose("KeyCounter Dashboard")
    try WinClose("KeyCounter Widget")
    try WinClose("KeyCounter 登录")
    ExitApp()
}

CloseWidgetProcess() {
    widgetPidFile := A_ScriptDir "\keycounter_widget_pid.txt"
    if FileExist(widgetPidFile) {
        widgetPid := Trim(FileRead(widgetPidFile))
        pid := Integer(widgetPid)
        if (pid > 0)
            try ProcessClose(pid)
        FileDelete(widgetPidFile)
    }
}

CloseDashboardProcess() {
    global dashboardPid
    dashboardPidFile := A_ScriptDir "\keycounter_dashboard_pid.txt"
    if FileExist(dashboardPidFile) {
        pid := Integer(Trim(FileRead(dashboardPidFile)))
        if (pid > 0)
            try ProcessClose(pid)
        FileDelete(dashboardPidFile)
    }
    if (dashboardPid && dashboardPid != 0) {
        try ProcessClose(dashboardPid)
        dashboardPid := 0
    }
}
