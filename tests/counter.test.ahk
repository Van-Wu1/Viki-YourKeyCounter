#Requires AutoHotkey v2
#SingleInstance Off
#NoTrayIcon
#Include ..\counter.ahk
#Include ..\keyboard.ahk

Assert(ok, message) {
    if !ok
        throw Error(message)
}

; 模拟按键在复制快照后、替换文件前到达。
class InterruptedCounter extends VikiCounter {
    inject := false
    DayPath(day) {
        if this.inject {
            this.inject := false
            this.Record("Keyboard", "B", day)
        }
        return super.DayPath(day)
    }
}

RunTests() {
    global counter
    counter := 0
    Assert(StatsDay("20270101035959") = "20261231", "boundary")
    Assert(StatsDay("20270101040000") = "20270101", "04:00")
    Assert(StatsDay("20240301000100") = "20240229", "leap year")
    layout := KeyboardLayout()
    Assert(layout.Count = 104, "layout: " layout.Count)
    dir := A_Temp "\viki-091-" A_Now "-" A_TickCount
    day := "20261230"
    c := InterruptedCounter(dir, day)
    loop 5 {
        for key in StrSplit("ABCDEFGHIJK")
            c.Record("Keyboard", key, day)
        Assert(c.Save(), c.lastError)
    }
    c.Record("Keyboard", "A", day)
    c.inject := true
    Assert(c.Save() && c.dirty, "interrupted write")
    Assert(c.Save(), c.lastError)
    c := VikiCounter(dir, day)
    Assert(c.today["Keyboard"] = 57 && c.keys["A"] = 6 && c.keys["B"] = 6, "57 events")
    for code, label in layout {
        loop 5
            c.Press(code, label, day)
        c.Release(code)
    }
    c.Record("MouseLeft", "", day)
    Assert(c.Save(), c.lastError)
    c := VikiCounter(dir, day)
    sum := 0
    for label, value in c.keys
        sum += value
    Assert(sum = 161 && c.today["Keyboard"] = sum && c.today["MouseLeft"] = 1, "repeat / keys " sum)
    Assert(c.keys["Ctrl"] = 2 && c.keys["Shift"] = 2, "physical modifiers")
    c.Record("Keyboard", "Space", "20261231")
    Assert(c.Flush("20261231") && c.total["Keyboard"] = 162 && c.today["Keyboard"] = 1, "rollover")
    Assert(FileExist(dir "\backups\" day "\" day ".ini"), "backup")
    c.Record("Keyboard", "Space", "20261231")
    old := c.summary
    c.summary := dir "\missing\count.ini"
    Assert(!c.Save() && c.dirty, "failed write kept")
    c.summary := old
    recovered := VikiCounter(dir, "20261231")
    Assert(recovered.total["Keyboard"] = 163, "recover partial write")
    Assert(c.Save() && c.Save(), "retry")
    Assert(VikiCounter(dir, "20261231").keys["Space"] = 2, "retry without duplicate")
    c.Record("Keyboard", "Space", "20261231")
    c.summary := dir "\missing\count.ini"
    c.Record("Keyboard", "B", "20270101")
    Assert(!c.Flush("20270101") && c.pendingDays.Count = 1, "queue on failed rollover")
    c.summary := old
    Assert(c.Flush("20270101") && c.keys["B"] = 1 && c.today["Keyboard"] = 1, "queued day")
    Assert(c.total["Keyboard"] = 165, "total after rollover")
    RegisterKeyboard()
    FileAppend("PASS: counter, persistence, backup and calendar`n", "*")
}

try RunTests()
catch as err {
    FileAppend("FAIL " err.Message " line " err.Line " " err.Stack, "**")
    ExitApp(1)
}
ExitApp(0)
