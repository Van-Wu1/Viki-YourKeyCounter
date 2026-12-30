#Requires AutoHotkey v2

StatsDay(stamp := A_Now) {
    return SubStr(DateAdd(stamp, -4, "Hours"), 1, 8)
}

; 统计按键次数，不保存键序或输入内容。左右修饰键分别去重。
class VikiCounter {
    static fields := ["Keyboard", "MouseLeft", "MouseRight", "WheelUp", "WheelDown"]

    __New(root, day := StatsDay()) {
        this.root := root
        this.summary := root "\count.ini"
        DirCreate(root "\data")
        this.held := Map()
        this.pendingDays := Map()
        this.busy := false
        this.active := false
        this.dirty := true
        this.total := Map()
        this.day := day
        this.today := Map()
        this.keys := Map()
        this.lastError := ""
        this.revision := 0
        if FileExist(this.summary) && RegExMatch(IniRead(this.summary, "Meta", "DayId", ""), "^\d{8}$") {
            for field in VikiCounter.fields
                this.total[field] := Integer(IniRead(this.summary, "Total", field, "0"))
            ; 若上次在日文件完成后、汇总替换前退出，从日文件恢复差额。
            saved := IniRead(this.summary, "Meta", "DayId", "")
            if RegExMatch(saved, "^\d{8}$") && FileExist(this.DayPath(saved)) {
                for field in VikiCounter.fields {
                    prev := Integer(IniRead(this.summary, "Today", field, "0"))
                    actual := Integer(IniRead(this.DayPath(saved), "Day", field, "0"))
                    this.total[field] += Max(0, actual - prev)
                }
            }
        } else {
            for field in VikiCounter.fields
                this.total[field] := 0
            loop files root "\data\????????.ini", "F" {
                if RegExMatch(A_LoopFileName, "^\d{8}\.ini$") {
                    for field in VikiCounter.fields
                        this.total[field] += Integer(IniRead(A_LoopFileFullPath, "Day", field, "0"))
                }
            }
        }
        this.LoadDay(day)
    }

    DayPath(day) => this.root "\data\" day ".ini"

    LoadDay(day) {
        file := this.DayPath(day)
        values := Map(), keys := Map()
        same := IniRead(this.summary, "Meta", "DayId", "") = day
        for field in VikiCounter.fields {
            saved := same ? Integer(IniRead(this.summary, "Today", field, "0")) : 0
            values[field] := Max(saved, Integer(IniRead(file, "Day", field, "0")))
        }
        for line in StrSplit(IniRead(file, "PerKey", , ""), "`n", "`r") {
            if line = ""
                continue
            if !RegExMatch(line, "^([^=]+)=(\d+)$", &pair)
                throw Error("Invalid PerKey section: " file)
            keys[pair[1]] := Integer(pair[2])
        }
        this.day := day
        this.today := values
        this.keys := keys
        this.dirty := true
        this.revision += 1
    }

    Press(code, label, day := StatsDay()) {
        if this.held.Has(code)
            return
        this.held[code] := true
        this.Record("Keyboard", label, day)
    }

    Release(code) {
        if this.held.Has(code)
            this.held.Delete(code)
    }

    Record(field, label := "", day := StatsDay()) {
        if day != this.day {
            ; 写盘失败或跨日时只排队聚合值，不保存输入顺序。
            if !this.pendingDays.Has(day)
                this.pendingDays[day] := Map()
            bucket := this.pendingDays[day]
            key := field = "Keyboard" ? "K:" label : field
            bucket[key] := bucket.Get(key, 0) + 1
            return
        }
        this.Add(field, label, 1)
    }

    Add(field, label, amount) {
        this.total[field] += amount
        this.today[field] += amount
        if field = "Keyboard"
            this.keys[label] := this.keys.Get(label, 0) + amount
        this.revision += 1
        this.dirty := true
    }

    ChangeDay(day) {
        if day = this.day
            return true
        ; 仅跨日时串行处理，旧日快照不能覆盖新日。
        previous := A_IsCritical
        Critical("On")
        try {
            if this.busy || !this.Save()
                return false
            this.Backup()
            this.LoadDay(day)
            return true
        } finally {
            Critical(previous)
        }
    }

    Flush(day := StatsDay()) {
        while this.pendingDays.Count {
            for queuedDay, events in this.pendingDays {
                pendingDay := queuedDay
                bucket := events
                break
            }
            if !this.ChangeDay(pendingDay)
                return false
            this.pendingDays.Delete(pendingDay)
            for key, amount in bucket {
                if SubStr(key, 1, 2) = "K:"
                    this.Add("Keyboard", SubStr(key, 3), amount)
                else
                    this.Add(key, "", amount)
            }
        }
        return this.ChangeDay(day) && this.Save()
    }

    static Section(name, values) {
        result := "[" name "]`r`n"
        for key, value in values
            result .= key "=" value "`r`n"
        return result
    }

    static Replace(path, content) {
        tmp := path ".tmp"
        stream := FileOpen(tmp, "w", "UTF-16")
        try {
            if stream.Write(content) != 2 * StrLen(content)
                throw Error("Incomplete write: " path)
        } finally {
            stream.Close()
        }
        FileMove(tmp, path, 1)
    }

    Save() {
        if this.busy
            return false
        if !this.dirty
            return true
        this.busy := true
        try {
            ; 仅复制内存时阻止中断。写盘期间的新事件进入下一批，不清空原表。
            previous := A_IsCritical
            Critical("On")
            try {
                rev := this.revision
                day := this.day
                today := this.today.Clone()
                keys := this.keys.Clone()
                total := this.total.Clone()
            } finally {
                Critical(previous)
            }
            meta := "[Meta]`r`nDayId=" day "`r`n"
            daily := meta "UpdatedAt=" A_Now "`r`n" VikiCounter.Section("Day", today) VikiCounter.Section("PerKey", keys)
            summary := meta VikiCounter.Section("Total", total) VikiCounter.Section("Today", today)
            VikiCounter.Replace(this.DayPath(day), daily)
            VikiCounter.Replace(this.summary, summary)
            this.dirty := this.revision != rev
            this.lastError := ""
            return true
        } catch as err {
            this.lastError := err.Message
            this.dirty := true
            return false
        } finally {
            this.busy := false
        }
    }

    Backup() {
        dest := this.root "\backups\" this.day
        try {
            DirCreate(dest)
            for source in [this.DayPath(this.day), this.summary] {
                if !FileExist(source)
                    continue
                SplitPath(source, &name)
                FileCopy(source, dest "\" name ".tmp", 1)
                FileMove(dest "\" name ".tmp", dest "\" name, 1)
            }
            return true
        } catch {
            return false
        }
    }
}
