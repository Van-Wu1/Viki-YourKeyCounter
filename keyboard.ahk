#Requires AutoHotkey v2

; 标准 ANSI 104 键的物理扫描码。标点使用名称，避免 INI 分隔符。
KeyboardLayout() {
    rows := [
        [0x001, "Esc 1 2 3 4 5 6 7 8 9 0 Minus Equal Backspace Tab"],
        [0x010, "Q W E R T Y U I O P BracketLeft BracketRight Enter Ctrl"],
        [0x01E, "A S D F G H J K L Semicolon Quote Backtick Shift Backslash"],
        [0x02C, "Z X C V B N M Comma Period Slash Shift NumpadMult Alt Space CapsLock"],
        [0x03B, "F1 F2 F3 F4 F5 F6 F7 F8 F9 F10"],
        [0x047, "Numpad7 Numpad8 Numpad9 NumpadSub Numpad4 Numpad5 Numpad6 NumpadAdd Numpad1 Numpad2 Numpad3 Numpad0 NumpadDot"],
        [0x057, "F11 F12"], [0x11C, "NumpadEnter Ctrl"], [0x135, "NumpadDiv"],
        [0x137, "PrintScreen Alt"], [0x147, "Home Up PgUp"], [0x14B, "Left"],
        [0x14D, "Right"], [0x14F, "End Down PgDn Insert Delete"], [0x15B, "LWin RWin AppsKey"]
    ]
    layout := Map("Pause", "Pause", "NumLock", "NumLock", "ScrollLock", "ScrollLock")
    for row in rows {
        for offset, label in StrSplit(row[2], " ")
            layout[Format("SC{:03X}", row[1] + offset - 1)] := label
    }
    return layout
}

RegisterKeyboard() {
    for code, label in KeyboardLayout() {
        Hotkey("~*" code, KeyDown.Bind(code, label))
        Hotkey("~*" code " Up", KeyUp.Bind(code))
    }
}

KeyDown(code, label, *) {
    global counter
    if IsObject(counter) && counter.active {
        counter.Press(code, label)
        ; Pause 在部分键盘上没有独立的释放事件。
        if code = "Pause"
            counter.Release(code)
    }
}

KeyUp(code, *) {
    global counter
    if IsObject(counter)
        counter.Release(code)
}
